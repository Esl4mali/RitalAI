package com.ritalai.app.system

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.PredictiveBackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.ritalai.app.core.model.GlassStyle
import kotlin.coroutines.cancellation.CancellationException
import com.ritalai.app.MainActivity
import com.ritalai.app.RitalApplication
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.popup.PopupAnchor
import com.ritalai.app.core.popup.PopupEntry
import com.ritalai.app.core.popup.Relaunch
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.components.DropProblem
import com.ritalai.app.ui.components.PopupContent
import com.ritalai.app.ui.components.RitalPopupHost
import com.ritalai.app.ui.theme.RitalTheme

/**
 * The one popup of the app, on a translucent window. Launched from:
 * - Text selection toolbar (`ACTION_PROCESS_TEXT`)
 * - Share sheet (`ACTION_SEND`)
 * - Floating edge-peek bubble (`ACTION_BUBBLE_QUICK`, tap or drag-and-drop paragraph capture)
 * - Quick Settings tile
 *
 * It opens with a row of actions and sends nothing until one of them is tapped.
 */
open class ProcessTextActivity : ComponentActivity() {
    private val vm: MainViewModel by viewModels()

    private data class LaunchPayload(
        val id: Long,
        val fromBubble: Boolean,
        val dragDropMode: Boolean,
        val a11yMissing: Boolean,
        val incomingText: String,
        val capturedPackage: String?,
        val canReplaceProcessText: Boolean,
        val canReplaceAccessibility: Boolean,
        /** Null without a bubble, which puts the popup at the bottom centre. */
        val anchor: PopupAnchor?,
    )

    /** Covered or left since it was last in front. Android delivers a new intent before resuming. */
    private var leftScreen = true
    private var suppressedBubble = false
    private var isClosingState by mutableStateOf(false)

    private var payloadState by mutableStateOf<LaunchPayload?>(null)

    /**
     * Only [BubbleQuickActivity] (exported=false) is allowed to pass internal bubble/capture extras.
     * The exported [ProcessTextActivity] must never trust EXTRA_CAPTURED_* supplied by another app.
     */
    protected open fun isInternalBubbleActivity(): Boolean = false

    private fun parsePayload(intent: Intent?, id: Long = System.nanoTime()): LaunchPayload {
        val trustedInternal = isInternalBubbleActivity()
        val fromBubble = trustedInternal && (
            intent?.getBooleanExtra(EXTRA_FROM_BUBBLE, false) == true ||
                intent?.action == ACTION_BUBBLE_QUICK
            )
        val dragDropMode = trustedInternal && intent?.getBooleanExtra(EXTRA_DRAG_DROP_MODE, false) == true
        val a11yMissing = trustedInternal && intent?.getBooleanExtra(EXTRA_A11Y_MISSING, false) == true
        val isReadOnly = intent?.getBooleanExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, true) ?: true
        val capturedEditable = trustedInternal && intent?.getBooleanExtra(EXTRA_CAPTURED_EDITABLE, false) == true
        val capturedExtra = if (trustedInternal) intent?.getStringExtra(EXTRA_CAPTURED_TEXT)?.trim() else null
        val capturedPkg = if (trustedInternal) {
            intent?.getStringExtra(EXTRA_CAPTURED_PACKAGE)?.trim()?.ifEmpty { null }
        } else {
            null
        }

        val incomingText = when {
            trustedInternal && !capturedExtra.isNullOrEmpty() -> capturedExtra
            intent?.action == Intent.ACTION_PROCESS_TEXT -> intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString()
            intent?.action == Intent.ACTION_SEND -> intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
            fromBubble && !dragDropMode -> RitalAccessibilityService.freshSelectedText()
            else -> null
        }?.trim().orEmpty()

        return LaunchPayload(
            id = id,
            fromBubble = fromBubble,
            dragDropMode = dragDropMode,
            a11yMissing = a11yMissing,
            incomingText = incomingText,
            capturedPackage = capturedPkg,
            canReplaceProcessText = intent?.action == Intent.ACTION_PROCESS_TEXT && !isReadOnly,
            canReplaceAccessibility = fromBubble &&
                capturedEditable &&
                !capturedPkg.isNullOrBlank() &&
                RitalAccessibilityService.isEnabled(this),
            anchor = if (trustedInternal && intent?.hasExtra(EXTRA_ANCHOR_Y) == true) {
                PopupAnchor(
                    onRight = intent.getBooleanExtra(EXTRA_ANCHOR_ON_RIGHT, true),
                    yFraction = intent.getFloatExtra(EXTRA_ANCHOR_Y, 0f),
                )
            } else {
                null
            },
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        val savedId = savedInstanceState?.getLong(KEY_PAYLOAD_ID, 0L) ?: 0L
        val savedText = savedInstanceState?.getString(KEY_PAYLOAD_TEXT)
        val parsed = parsePayload(intent, if (savedId != 0L) savedId else System.nanoTime())
        val initial = if (!savedText.isNullOrEmpty() && parsed.incomingText.isEmpty()) {
            parsed.copy(incomingText = savedText)
        } else {
            parsed
        }
        if (initial.incomingText.isEmpty() && !initial.fromBubble) {
            finish()
            return
        }
        payloadState = initial

        setContent {
            val payload = payloadState ?: return@setContent
            val settings by vm.settings.collectAsStateWithLifecycle()
            val settingsReady by vm.settingsReady.collectAsStateWithLifecycle()
            val ui by vm.ui.collectAsStateWithLifecycle()
            val popup by vm.popup.collectAsStateWithLifecycle()
            val isSpeaking by vm.isSpeaking.collectAsStateWithLifecycle()
            val l10n = remember(settings.uiLanguage) { L10n(settings.uiLanguage) }
            var backProgress by remember { mutableFloatStateOf(0f) }

            LaunchedEffect(payload.id, settingsReady) {
                if (!settingsReady || vm.handledPayloadId == payload.id) return@LaunchedEffect
                vm.handledPayloadId = payload.id
                vm.startPopup(
                    text = payload.incomingText,
                    translateNow = payload.dragDropMode && vm.settings.value.translateAfterDrop,
                )
            }
            LaunchedEffect(settingsReady, settings.glassStyle) {
                if (!settingsReady || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return@LaunchedEffect
                val blurEnabled = windowManager.isCrossWindowBlurEnabled && settings.glassStyle != GlassStyle.SOLID
                window.setBackgroundBlurRadius(if (blurEnabled) 24 else 0)
            }
            PredictiveBackHandler(enabled = !isClosingState) { progress ->
                try {
                    progress.collect { event ->
                        backProgress = event.progress.coerceIn(0f, 1f)
                    }
                    backProgress = 0f
                    if (!vm.popupBack()) requestClose()
                } catch (_: CancellationException) {
                    backProgress = 0f
                }
            }

            if (!settingsReady) return@setContent

            RitalTheme(settings = settings, isTranslucentPopup = true) {
                if (vm.handledPayloadId == payload.id) {
                    RitalPopupHost(
                        anchor = payload.anchor,
                        isFullScreen = popup.isFullScreen,
                        isClosing = isClosingState,
                        payloadId = payload.id,
                        backProgress = backProgress,
                        onSwipeDismiss = ::requestClose,
                        onDismiss = ::finish,
                    ) { availableWidth ->
                        PopupContent(
                            vm = vm,
                            ui = ui,
                            popup = popup,
                            settings = settings,
                            isSpeaking = isSpeaking,
                            l10n = l10n,
                            availableWidth = availableWidth,
                            dropProblem = when {
                                !payload.dragDropMode || payload.incomingText.isNotEmpty() -> DropProblem.NONE
                                payload.a11yMissing -> DropProblem.ACCESSIBILITY_OFF
                                else -> DropProblem.NO_TEXT
                            },
                            onReplace = if (payload.canReplaceProcessText || payload.canReplaceAccessibility) {
                                { replaceText(payload, ui.outputText) }
                            } else {
                                null
                            },
                            onSignIn = ::signInWithOpenRouter,
                            onOpenFullApp = { openFullApp(ui.inputText) },
                            onClose = ::requestClose,
                        )
                    }
                }
            }
        }
    }

    private fun replaceText(payload: LaunchPayload, replacement: String) {
        if (payload.canReplaceProcessText) {
            setResult(Activity.RESULT_OK, Intent().putExtra(Intent.EXTRA_PROCESS_TEXT, replacement))
        } else {
            RitalAccessibilityService.schedulePendingReplace(
                context = this,
                originalText = payload.incomingText,
                replacementText = replacement,
                targetPackage = payload.capturedPackage,
            )
        }
        finish()
    }

    private fun requestClose() {
        FloatingBubbleService.requestPrepareMorphReturn()
        isClosingState = true
    }

    private fun releaseBubbleSuppression() {
        if (suppressedBubble) {
            suppressedBubble = false
            FloatingBubbleService.setSuppressedByPopup(false)
        }
    }

    private fun openFullApp(currentText: String) {
        val clean = currentText.trim()
        val token = (application as RitalApplication).createHandoffToken(
            openQuick = true,
            prefillText = clean.ifEmpty { null },
        )
        val intent = Intent(this, MainActivity::class.java).apply {
            putExtra(RitalApplication.EXTRA_HANDOFF_TOKEN, token)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        runCatching { startActivity(intent) }
        requestClose()
    }

    /** The code is pasted in settings, so that screen has to be behind the browser. */
    private fun signInWithOpenRouter() {
        vm.startOpenRouterSignIn(beforeOpen = {
            val token = (application as RitalApplication).createHandoffToken(openProviders = true)
            startActivity(
                Intent(this, MainActivity::class.java)
                    .putExtra(RitalApplication.EXTRA_HANDOFF_TOKEN, token)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            )
        })
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val next = parsePayload(intent)
        val relaunch = PopupEntry.relaunch(
            wasVisible = !leftScreen,
            isDrop = next.dragDropMode,
            isBubbleTap = next.anchor != null,
            hasText = next.incomingText.isNotEmpty(),
        )
        when (relaunch) {
            Relaunch.KEEP -> Unit
            Relaunch.CLOSE -> requestClose()
            Relaunch.RESTART -> {
                isClosingState = false
                setIntent(intent)
                payloadState = next
            }
        }
    }

    override fun onStart() {
        super.onStart()
        vm.onHostStart()
    }

    override fun onResume() {
        super.onResume()
        leftScreen = false
        if (payloadState?.fromBubble == true && !suppressedBubble) {
            suppressedBubble = true
            FloatingBubbleService.setSuppressedByPopup(true)
        }
    }

    override fun onStop() {
        super.onStop()
        leftScreen = true
        vm.onHostStop()
        releaseBubbleSuppression()
    }

    override fun finish() {
        releaseBubbleSuppression()
        super.finish()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        payloadState?.let {
            outState.putLong(KEY_PAYLOAD_ID, it.id)
            outState.putString(KEY_PAYLOAD_TEXT, it.incomingText)
        }
    }

    companion object {
        private const val KEY_PAYLOAD_ID = "payload_id"
        private const val KEY_PAYLOAD_TEXT = "payload_text"
        const val ACTION_BUBBLE_QUICK = "com.ritalai.app.action.BUBBLE_QUICK"
        const val EXTRA_FROM_BUBBLE = "extra_from_bubble"
        const val EXTRA_DRAG_DROP_MODE = "extra_drag_drop_mode"
        const val EXTRA_CAPTURED_TEXT = "extra_captured_text"
        const val EXTRA_CAPTURED_EDITABLE = "extra_captured_editable"
        const val EXTRA_CAPTURED_PACKAGE = "extra_captured_package"
        const val EXTRA_A11Y_MISSING = "extra_a11y_missing"
        const val EXTRA_ANCHOR_ON_RIGHT = "extra_anchor_on_right"
        const val EXTRA_ANCHOR_Y = "extra_anchor_y"
    }
}
