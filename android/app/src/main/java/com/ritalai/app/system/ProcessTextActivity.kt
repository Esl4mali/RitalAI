package com.ritalai.app.system

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AccessibilityNew
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.ContentPaste
import androidx.compose.material.icons.outlined.ExpandLess
import androidx.compose.material.icons.outlined.ExpandMore
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.MainActivity
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.model.WritingTone
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.components.FreeSourceConsentCard
import com.ritalai.app.ui.components.ResultCard
import com.ritalai.app.ui.components.RitalLogo
import com.ritalai.app.ui.components.ServiceTileGrid
import com.ritalai.app.ui.components.SmartConverterCard
import com.ritalai.app.ui.components.SmartLanguagePickerSheet
import com.ritalai.app.ui.components.SmartLanguageStrip
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTheme

/**
 * Native Android translucent sheet launched from:
 * - Text selection toolbar (`ACTION_PROCESS_TEXT`)
 * - Share sheet (`ACTION_SEND`)
 * - Floating edge-peek bubble (`ACTION_BUBBLE_QUICK`, tap or drag-and-drop paragraph capture)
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
    )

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
        )
    }

    @OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val savedId = savedInstanceState?.getLong(KEY_PAYLOAD_ID, 0L) ?: 0L
        val initial = parsePayload(intent, if (savedId != 0L) savedId else System.nanoTime())
        if (initial.incomingText.isEmpty() && !initial.fromBubble) {
            finish()
            return
        }
        payloadState = initial

        setContent {
            val payload = payloadState ?: return@setContent
            val settings by vm.settings.collectAsState()
            val settingsReady by vm.settingsReady.collectAsState()
            val ui by vm.ui.collectAsState()
            val isSpeaking by vm.isSpeaking.collectAsState()
            val l10n = remember(settings.uiLanguage) { L10n(settings.uiLanguage) }
            val context = LocalContext.current
            val screenHeightDp = LocalConfiguration.current.screenHeightDp
            var showLangPicker by remember { mutableStateOf(false) }
            var showToneSheet by remember { mutableStateOf(false) }
            var sheetVisible by remember { mutableStateOf(false) }
            var expandAllTiles by remember(payload.id) { mutableStateOf(payload.fromBubble) }

            val canReplace = payload.canReplaceProcessText || payload.canReplaceAccessibility

            // Waits for the first DataStore emission before auto-translating so the user's engine and target
            // language are honored. A rotation keeps the same payload id, so nothing is run or paid for twice.
            LaunchedEffect(payload.id, settingsReady) {
                sheetVisible = true
                if (vm.handledPayloadId == payload.id) return@LaunchedEffect
                if (payload.incomingText.isEmpty()) {
                    vm.handledPayloadId = payload.id
                    vm.setLanguageStripVisible(true)
                    return@LaunchedEffect
                }
                vm.setInputText(payload.incomingText)
                if (settingsReady) {
                    vm.handledPayloadId = payload.id
                    vm.runAction(WritingAction.TRANSLATE)
                }
            }

            RitalTheme(settings = settings) {
                val colors = LocalRitalColors.current
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .windowInsetsPadding(WindowInsets.safeDrawing)
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                        ) { finish() },
                    contentAlignment = Alignment.BottomCenter,
                ) {
                    AnimatedVisibility(
                        visible = sheetVisible,
                        enter = slideInVertically(
                            initialOffsetY = { it / 3 },
                            animationSpec = spring(dampingRatio = 0.82f, stiffness = Spring.StiffnessMediumLow),
                        ) + fadeIn(animationSpec = spring(stiffness = Spring.StiffnessMedium)),
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(max = (screenHeightDp * 0.82f).dp)
                                .padding(horizontal = 12.dp, vertical = 14.dp)
                                .clip(RoundedCornerShape(24.dp))
                                .background(colors.surface.copy(alpha = 0.96f))
                                .border(1.dp, colors.cardBorder, RoundedCornerShape(24.dp))
                                .clickable(
                                    interactionSource = remember { MutableInteractionSource() },
                                    indication = null,
                                ) { /* consume tap */ }
                                .verticalScroll(rememberScrollState())
                                .padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween,
                            ) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    RitalLogo(size = 28.dp, circular = true, accentColor = colors.accent)
                                    Spacer(Modifier.width(8.dp))
                                    Text("RitalAI", color = colors.textPrimary, fontSize = 15.5.sp, fontWeight = FontWeight.Bold)
                                }
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    if (payload.fromBubble) {
                                        IconButton(
                                            onClick = {
                                                val clip = SystemHelpers.readFromClipboard(context)
                                                if (clip.isNotBlank()) {
                                                    vm.setInputText(clip)
                                                    vm.runAction(WritingAction.TRANSLATE)
                                                }
                                            },
                                            modifier = Modifier.size(32.dp),
                                        ) {
                                            Icon(Icons.Outlined.ContentPaste, l10n.paste, tint = colors.accent, modifier = Modifier.size(18.dp))
                                        }
                                    }
                                    IconButton(onClick = { finish() }, modifier = Modifier.size(32.dp)) {
                                        Icon(Icons.Outlined.Close, l10n.close, tint = colors.textSecondary, modifier = Modifier.size(18.dp))
                                    }
                                }
                            }

                            if (payload.dragDropMode && payload.a11yMissing) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(colors.accent.copy(alpha = 0.14f))
                                        .border(0.8.dp, colors.accent.copy(alpha = 0.45f), RoundedCornerShape(12.dp))
                                        .clickable { RitalAccessibilityService.openSettings(context) }
                                        .padding(horizontal = 10.dp, vertical = 8.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    Icon(Icons.Outlined.AccessibilityNew, null, tint = colors.accent, modifier = Modifier.size(18.dp))
                                    Text(
                                        text = l10n.accessibilityDragBanner,
                                        color = colors.textPrimary,
                                        fontSize = 11.5.sp,
                                        modifier = Modifier.weight(1f),
                                    )
                                    Text(
                                        text = l10n.enableNow,
                                        color = colors.accent,
                                        fontSize = 11.5.sp,
                                        fontWeight = FontWeight.Bold,
                                    )
                                }
                            } else if (payload.dragDropMode && payload.incomingText.isEmpty() && ui.inputText.isEmpty()) {
                                Text(
                                    text = l10n.noTextFoundHint,
                                    color = colors.warning,
                                    fontSize = 11.5.sp,
                                )
                            }

                            if (payload.fromBubble) {
                                OutlinedTextField(
                                    value = ui.inputText,
                                    onValueChange = vm::setInputText,
                                    placeholder = { Text(l10n.inputPlaceholder, color = colors.textSecondary, fontSize = 13.sp) },
                                    minLines = 2,
                                    maxLines = 4,
                                    colors = OutlinedTextFieldDefaults.colors(
                                        focusedBorderColor = colors.accent,
                                        unfocusedBorderColor = colors.cardBorder,
                                        focusedTextColor = colors.textPrimary,
                                        unfocusedTextColor = colors.textPrimary,
                                    ),
                                    shape = RoundedCornerShape(14.dp),
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            } else {
                                Text(
                                    text = payload.incomingText,
                                    color = colors.textSecondary,
                                    fontSize = 12.5.sp,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(10.dp))
                                        .background(colors.surfaceElevated)
                                        .padding(horizontal = 10.dp, vertical = 7.dp),
                                )
                            }

                            ui.smartContext?.let { detection ->
                                SmartConverterCard(
                                    detection = detection,
                                    onCopy = { SystemHelpers.copyToClipboard(context, it) },
                                )
                            }

                            SmartLanguageStrip(
                                visible = ui.showLanguageStrip,
                                inputText = ui.inputText,
                                selectedLanguage = ui.targetLanguage,
                                uiLanguage = settings.uiLanguage,
                                recentLanguages = settings.recentTranslationLanguages,
                                pinnedLanguages = settings.pinnedTranslationLanguages,
                                onSelectLanguage = vm::switchTargetLanguage,
                                onOpenFullPicker = { showLangPicker = true },
                            )

                            val allVisible = settings.visibleServices()
                            val shownServices = allVisible.take(if (expandAllTiles) 10 else 5)
                            ServiceTileGrid(
                                actions = shownServices,
                                activeAction = ui.activeAction,
                                customTitles = settings.customServiceTitles,
                                l10n = l10n,
                                onActionClick = { action ->
                                    when (action) {
                                        WritingAction.TONE -> showToneSheet = true
                                        WritingAction.TRANSLATE -> {
                                            if (ui.inputText.isBlank()) {
                                                vm.setLanguageStripVisible(!ui.showLanguageStrip)
                                            } else {
                                                vm.runAction(WritingAction.TRANSLATE)
                                            }
                                        }
                                        else -> vm.runAction(action)
                                    }
                                },
                            )
                            if (!payload.fromBubble && allVisible.size > 5) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(10.dp))
                                        .clickable { expandAllTiles = !expandAllTiles }
                                        .padding(vertical = 2.dp),
                                    horizontalArrangement = Arrangement.Center,
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Icon(
                                        imageVector = if (expandAllTiles) Icons.Outlined.ExpandLess else Icons.Outlined.ExpandMore,
                                        contentDescription = null,
                                        tint = colors.textSecondary,
                                        modifier = Modifier.size(16.dp),
                                    )
                                }
                            }

                            val signInFromPopup = {
                                // The code is pasted in settings, so that screen has to be behind the browser.
                                vm.startOpenRouterSignIn(beforeOpen = {
                                    context.startActivity(
                                        Intent(context, MainActivity::class.java)
                                            .putExtra(MainActivity.EXTRA_OPEN_PROVIDERS, true)
                                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                                    )
                                })
                            }
                            if (ui.awaitingFreeConsent) {
                                FreeSourceConsentCard(
                                    l10n = l10n,
                                    onUseFree = vm::acceptFreeSource,
                                    onSignIn = signInFromPopup,
                                )
                            }

                            if (ui.isLoading || ui.outputText.isNotEmpty() || ui.errorMessage != null) {
                                ResultCard(
                                    outputText = ui.outputText,
                                    isLoading = ui.isLoading,
                                    errorMessage = ui.errorMessage,
                                    infoMessage = ui.infoMessage,
                                    activeAction = ui.activeAction,
                                    activeEngine = ui.activeEngine,
                                    enabledEngines = settings.enabledTranslationEngines,
                                    targetLanguage = ui.targetLanguage,
                                    uiLanguage = settings.uiLanguage,
                                    isSpeaking = isSpeaking,
                                    showReplaceButton = canReplace,
                                    externalUrl = ui.dictionaryResult?.externalURL,
                                    l10n = l10n,
                                    onSelectEngine = vm::switchTranslationEngine,
                                    onOpenLanguagePicker = { showLangPicker = true },
                                    onCopy = { SystemHelpers.copyToClipboard(context, ui.outputText) },
                                    onReplace = if (canReplace) {
                                        {
                                            if (payload.canReplaceProcessText) {
                                                val result = Intent().putExtra(Intent.EXTRA_PROCESS_TEXT, ui.outputText)
                                                setResult(Activity.RESULT_OK, result)
                                            } else if (payload.canReplaceAccessibility) {
                                                RitalAccessibilityService.schedulePendingReplace(
                                                    context = context,
                                                    originalText = payload.incomingText,
                                                    replacementText = ui.outputText,
                                                    targetPackage = payload.capturedPackage,
                                                )
                                            }
                                            finish()
                                        }
                                    } else null,
                                    onShare = { SystemHelpers.shareText(context, ui.outputText) },
                                    onToggleSpeak = { vm.toggleSpeak(ui.outputText) },
                                    onRetry = vm::retryLast,
                                    onStop = vm::cancelActive,
                                    onOpenExternal = { SystemHelpers.openUrl(context, it) },
                                    aiError = ui.shownAiError,
                                    onSignIn = signInFromPopup,
                                )
                            }

                            if (canReplace) {
                                Text(
                                    text = l10n.processTextHint,
                                    color = colors.textSecondary.copy(alpha = 0.8f),
                                    fontSize = 11.sp,
                                )
                            }
                            Spacer(Modifier.height(2.dp))
                        }
                    }
                }

                if (showLangPicker) {
                    SmartLanguagePickerSheet(
                        selected = ui.targetLanguage,
                        pinned = settings.pinnedTranslationLanguages,
                        uiLanguage = settings.uiLanguage,
                        l10n = l10n,
                        onSelect = vm::switchTargetLanguage,
                        onTogglePin = { lang ->
                            vm.updateSettings { cur ->
                                val next = if (lang in cur.pinnedTranslationLanguages) cur.pinnedTranslationLanguages - lang
                                else cur.pinnedTranslationLanguages + lang
                                cur.copy(pinnedTranslationLanguages = next.ifEmpty { listOf(TranslationLanguage.AUTO) })
                            }
                        },
                        onDismiss = { showLangPicker = false },
                    )
                }

                if (showToneSheet) {
                    ModalBottomSheet(
                        onDismissRequest = { showToneSheet = false },
                        containerColor = colors.surface.copy(alpha = 0.98f),
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp)
                                .padding(bottom = 28.dp),
                        ) {
                            Text(l10n.pickTone, color = colors.textPrimary, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                            Spacer(Modifier.height(12.dp))
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                WritingTone.entries.forEach { tone ->
                                    Text(
                                        text = l10n.toneTitle(tone),
                                        color = colors.textPrimary,
                                        fontSize = 13.5.sp,
                                        fontWeight = FontWeight.Medium,
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(colors.surfaceElevated)
                                            .border(0.8.dp, colors.cardBorder, RoundedCornerShape(12.dp))
                                            .clickable {
                                                showToneSheet = false
                                                vm.runAction(WritingAction.TONE, tone = tone)
                                            }
                                            .padding(horizontal = 14.dp, vertical = 9.dp),
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val next = parsePayload(intent)
        val current = payloadState
        // Tapping the bubble again brings nothing new, so keep what the user already has on screen.
        if (next.incomingText.isEmpty() && (!next.fromBubble || vm.ui.value.inputText.isNotEmpty())) return
        if (current != null && next.incomingText.isNotEmpty() &&
            next.incomingText == current.incomingText && next.capturedPackage == current.capturedPackage
        ) return
        setIntent(intent)
        payloadState = next
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        payloadState?.let { outState.putLong(KEY_PAYLOAD_ID, it.id) }
    }

    companion object {
        private const val KEY_PAYLOAD_ID = "payload_id"
        const val ACTION_BUBBLE_QUICK = "com.ritalai.app.action.BUBBLE_QUICK"
        const val EXTRA_FROM_BUBBLE = "extra_from_bubble"
        const val EXTRA_DRAG_DROP_MODE = "extra_drag_drop_mode"
        const val EXTRA_CAPTURED_TEXT = "extra_captured_text"
        const val EXTRA_CAPTURED_EDITABLE = "extra_captured_editable"
        const val EXTRA_CAPTURED_PACKAGE = "extra_captured_package"
        const val EXTRA_A11Y_MISSING = "extra_a11y_missing"
    }
}
