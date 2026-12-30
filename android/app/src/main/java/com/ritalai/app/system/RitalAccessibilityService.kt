package com.ritalai.app.system

import android.accessibilityservice.AccessibilityService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Rect
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.text.InputType
import android.text.TextUtils
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import android.widget.Toast
import com.ritalai.app.R
import com.ritalai.app.RitalApplication
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.core.model.SmartParagraphExtractor
import com.ritalai.app.core.popup.PopupEntry
import com.ritalai.app.core.service.TextReplaceMatcher
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

data class CapturedTextTarget(
    val text: String,
    val bounds: Rect,
    val isEditable: Boolean,
    val packageName: String? = null,
)

private data class PendingReplaceRequest(
    val appContext: Context,
    val originalText: String,
    val replacementText: String,
    val targetPackage: String,
    val expiresAtMs: Long,
)

/**
 * Optional, opt-in AccessibilityService for:
 * - Live drag-and-drop paragraph hit-testing across apps (WebView/Chrome/Compose safe)
 * - Fallback reading & deferred substring replacement of text in apps without ACTION_PROCESS_TEXT
 * Battery-safe: only listens for selection/focus/window events with lightweight throttling.
 */
class RitalAccessibilityService : AccessibilityService() {
    private val scope = MainScope()
    private var strip: SelectionStrip? = null
    private var stripSettings: RitalSettings? = null

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        strip = SelectionStrip(this)
        val app = application as RitalApplication
        scope.launch {
            app.settingsStore.settings.collect { s ->
                stripSettings = s
                if (!s.showSelectionStrip) strip?.hide()
            }
        }
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        val evtPkg = event.packageName?.toString().orEmpty()
        if (evtPkg == packageName) return

        when (event.eventType) {
            AccessibilityEvent.TYPE_VIEW_TEXT_SELECTION_CHANGED -> {
                if (event.fromIndex >= 0 && event.fromIndex == event.toIndex) {
                    // The user dropped the selection, so the bubble must not offer the old text.
                    if (evtPkg == lastSelectedPackage) clearSelection()
                    if (evtPkg == strip?.owner) strip?.hide()
                    return
                }
                val source = event.source ?: return
                try {
                    if (isSensitiveNode(source)) {
                        clearSelection()
                        strip?.hide()
                        return
                    }
                    val full = source.text ?: return
                    val start = event.fromIndex
                    val end = event.toIndex
                    if (start in 0 until end && end <= full.length) {
                        val selected = full.subSequence(start, end).toString().trim()
                        // Single letters, numbers and symbols must not arm the bubble's selection.
                        if (PopupEntry.isMeaningfulSelection(selected)) {
                            _lastSelectedText.value = selected
                            lastSelectedAtMs = SystemClock.uptimeMillis()
                            lastSelectedPackage = evtPkg
                            offerStrip(source, selected, evtPkg)
                        }
                    }
                } finally {
                    recycleSafely(source)
                }
            }
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> {
                tryExecutePendingReplace()
                // The strip leaves with the app it belongs to.
                val owner = strip?.owner.orEmpty()
                if (owner.isNotEmpty() && foregroundPackage(this) != owner) strip?.hide()
            }
        }
    }

    override fun onInterrupt() {}

    private fun offerStrip(source: AccessibilityNodeInfo, selected: String, pkg: String) {
        val settings = stripSettings?.takeIf { it.showSelectionStrip } ?: return
        val bounds = Rect().also(source::getBoundsInScreen)
        strip?.offer(selected, bounds, source.isEditable, pkg, L10n(settings.uiLanguage))
    }

    override fun onDestroy() {
        strip?.hide()
        scope.cancel()
        if (instance === this) instance = null
        super.onDestroy()
    }

    private fun hitTestPoint(
        screenX: Int,
        screenY: Int,
        ignorePackage: String,
        isCancelled: () -> Boolean,
    ): CapturedTextTarget? {
        val candidateRoots = mutableListOf<AccessibilityNodeInfo>()

        val windowList = runCatching { windows }.getOrNull().orEmpty()
            .sortedByDescending { it.layer }

        for (win in windowList) {
            if (win.type != AccessibilityWindowInfo.TYPE_APPLICATION &&
                win.type != AccessibilityWindowInfo.TYPE_SPLIT_SCREEN_DIVIDER
            ) continue
            val root = runCatching { win.root }.getOrNull() ?: continue
            val pkg = root.packageName?.toString().orEmpty()
            if (pkg == ignorePackage) {
                recycleSafely(root)
                continue
            }
            candidateRoots.add(root)
        }

        if (candidateRoots.isEmpty()) {
            val activeRoot = runCatching { rootInActiveWindow }.getOrNull()
            if (activeRoot != null) {
                if (activeRoot.packageName?.toString() != ignorePackage) {
                    candidateRoots.add(activeRoot)
                } else {
                    recycleSafely(activeRoot)
                }
            }
        }

        var best: CandidateNode? = null
        try {
            for (root in candidateRoots) {
                val found = findBestTextNode(root, screenX, screenY, depth = 0, isCancelled)
                if (found != null) {
                    best = found
                    break
                }
            }
        } finally {
            candidateRoots.forEach { recycleSafely(it) }
        }

        // A scan that was cut short may hold the wrong node.
        if (isCancelled()) return null
        val winner = best ?: return null
        val height = winner.bounds.height().coerceAtLeast(1)
        val relY = ((screenY - winner.bounds.top).toFloat() / height).coerceIn(0f, 1f)
        val paragraph = SmartParagraphExtractor.extractParagraph(winner.rawText, relY)
        if (!SmartParagraphExtractor.isMeaningfulText(paragraph)) return null

        return CapturedTextTarget(
            text = paragraph,
            bounds = winner.bounds,
            isEditable = winner.isEditable,
            packageName = winner.packageName,
        )
    }

    private data class CandidateNode(
        val rawText: String,
        val bounds: Rect,
        val isEditable: Boolean,
        val packageName: String?,
        val area: Long,
        val depth: Int,
        val fromTextField: Boolean,
    )

    private fun isUnprunableContainer(node: AccessibilityNodeInfo): Boolean {
        val cls = node.className?.toString().orEmpty()
        return cls.contains("WebView", ignoreCase = true) ||
            cls.contains("Scroll", ignoreCase = true) ||
            cls.contains("Recycler", ignoreCase = true) ||
            cls.contains("ComposeView", ignoreCase = true) ||
            cls.contains("ListView", ignoreCase = true) ||
            cls.contains("FrameLayout", ignoreCase = true) ||
            cls.contains("ViewGroup", ignoreCase = true)
    }

    private fun findBestTextNode(
        root: AccessibilityNodeInfo,
        screenX: Int,
        screenY: Int,
        depth: Int,
        isCancelled: () -> Boolean,
    ): CandidateNode? {
        var best: CandidateNode? = null
        val tmpRect = Rect()
        val expandedMargin = 80

        fun visit(node: AccessibilityNodeInfo, curDepth: Int) {
            if (curDepth > MAX_DEPTH || isCancelled()) return
            if (!node.isVisibleToUser || isSensitiveNode(node)) return

            node.getBoundsInScreen(tmpRect)
            val hasBounds = !tmpRect.isEmpty
            val containsPoint = hasBounds && tmpRect.contains(screenX, screenY)

            // Do not abort child traversal on empty/clipped parent bounds (breaks Chrome/Compose/WebView).
            if (hasBounds && !isUnprunableContainer(node)) {
                val farOutside = screenX < tmpRect.left - expandedMargin ||
                    screenX > tmpRect.right + expandedMargin ||
                    screenY < tmpRect.top - expandedMargin ||
                    screenY > tmpRect.bottom + expandedMargin
                if (farOutside) return
            }

            if (containsPoint) {
                val text = node.text?.toString()
                val desc = node.contentDescription?.toString()
                val chosenRaw: String?
                val fromText: Boolean
                when {
                    SmartParagraphExtractor.isMeaningfulText(text) -> {
                        chosenRaw = text
                        fromText = true
                    }
                    SmartParagraphExtractor.isMeaningfulText(desc) -> {
                        chosenRaw = desc
                        fromText = false
                    }
                    else -> {
                        chosenRaw = null
                        fromText = false
                    }
                }

                if (chosenRaw != null) {
                    val area = tmpRect.width().toLong() * tmpRect.height().toLong()
                    val candidate = CandidateNode(
                        rawText = chosenRaw,
                        bounds = Rect(tmpRect),
                        isEditable = node.isEditable,
                        packageName = node.packageName?.toString(),
                        area = area,
                        depth = curDepth,
                        fromTextField = fromText,
                    )
                    if (isBetterCandidate(candidate, best)) {
                        best = candidate
                    }
                }
            }

            val childCount = node.childCount
            for (i in 0 until childCount) {
                if (isCancelled()) return
                val child = runCatching { node.getChild(i) }.getOrNull() ?: continue
                try {
                    visit(child, curDepth + 1)
                } finally {
                    recycleSafely(child)
                }
            }
        }

        visit(root, depth)
        return best
    }

    private fun isBetterCandidate(candidate: CandidateNode, current: CandidateNode?): Boolean {
        if (current == null) return true
        // Prefer actual node.text over contentDescription when sizes are comparable
        if (candidate.fromTextField != current.fromTextField) {
            if (candidate.fromTextField && candidate.area <= current.area * 2) return true
            if (!candidate.fromTextField && current.area <= candidate.area * 2) return false
        }
        // Prefer tighter bounds (more specific paragraph/element under the finger)
        if (candidate.area < current.area * 0.85) return true
        if (current.area < candidate.area * 0.85) return false
        // Tie-break by deeper node
        return candidate.depth > current.depth
    }

    companion object {
        private const val MAX_DEPTH = 36
        private const val SELECTION_TTL_MS = 45_000L
        private const val REPLACE_TTL_MS = 4_000L
        private const val REPLACE_RETRY_MS = 250L

        @Volatile
        private var instance: RitalAccessibilityService? = null

        @Volatile
        private var lastSelectedAtMs: Long = 0L

        @Volatile
        private var lastSelectedPackage: String = ""

        @Volatile
        private var pendingReplace: PendingReplaceRequest? = null

        private val mainHandler = Handler(Looper.getMainLooper())

        private val _lastSelectedText = MutableStateFlow("")
        val lastSelectedText: StateFlow<String> = _lastSelectedText.asStateFlow()

        private fun clearSelection() {
            _lastSelectedText.value = ""
            lastSelectedAtMs = 0L
            lastSelectedPackage = ""
        }

        fun freshSelectedText(): String {
            val svc = instance ?: return ""
            if (lastSelectedAtMs == 0L) return ""
            return PopupEntry.usableSelection(
                text = _lastSelectedText.value,
                selectedIn = lastSelectedPackage,
                foreground = foregroundPackage(svc),
                ageMs = SystemClock.uptimeMillis() - lastSelectedAtMs,
                maxAgeMs = SELECTION_TTL_MS,
            )
        }

        /** The app in front, looking past our own popup. In split screen the focused half wins. */
        private fun foregroundPackage(svc: RitalAccessibilityService): String? {
            val appWindows = runCatching { svc.windows }.getOrNull().orEmpty()
                .filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
                .sortedWith(compareByDescending<AccessibilityWindowInfo> { it.isFocused }.thenByDescending { it.layer })
            for (window in appWindows) {
                val root = runCatching { window.root }.getOrNull() ?: continue
                val pkg = root.packageName?.toString()
                recycleSafely(root)
                if (!pkg.isNullOrBlank() && pkg != svc.packageName) return pkg
            }
            val activeRoot = runCatching { svc.rootInActiveWindow }.getOrNull() ?: return null
            val activePkg = activeRoot.packageName?.toString()
            recycleSafely(activeRoot)
            return activePkg?.takeIf { it.isNotBlank() && it != svc.packageName }
        }

        /** Walks another app's whole screen, so [isCancelled] is checked at every node. */
        fun findTextTargetAtPoint(
            screenX: Int,
            screenY: Int,
            ignorePackage: String,
            isCancelled: () -> Boolean,
        ): CapturedTextTarget? {
            val svc = instance ?: return null
            return runCatching { svc.hitTestPoint(screenX, screenY, ignorePackage, isCancelled) }.getOrNull()
        }

        /** Retries until the target app is back in front, then falls back to the clipboard. */
        private val replaceLoop = object : Runnable {
            override fun run() {
                val req = pendingReplace ?: return
                if (tryExecutePendingReplace()) return
                if (SystemClock.uptimeMillis() < req.expiresAtMs) {
                    mainHandler.postDelayed(this, REPLACE_RETRY_MS)
                    return
                }
                pendingReplace = null
                runCatching {
                    SystemHelpers.copyToClipboard(req.appContext, req.replacementText)
                    Toast.makeText(req.appContext, R.string.replace_fallback_copied, Toast.LENGTH_LONG).show()
                }
            }
        }

        fun schedulePendingReplace(
            context: Context,
            originalText: String,
            replacementText: String,
            targetPackage: String?,
        ) {
            if (replacementText.isBlank() || originalText.isBlank() || targetPackage.isNullOrBlank()) return
            pendingReplace = PendingReplaceRequest(
                appContext = context.applicationContext,
                originalText = originalText,
                replacementText = replacementText,
                targetPackage = targetPackage,
                expiresAtMs = SystemClock.uptimeMillis() + REPLACE_TTL_MS,
            )
            mainHandler.removeCallbacks(replaceLoop)
            mainHandler.postDelayed(replaceLoop, 220L)
        }

        private fun tryExecutePendingReplace(): Boolean {
            val req = pendingReplace ?: return false
            val svc = instance ?: return false
            val root = runCatching { svc.rootInActiveWindow }.getOrNull() ?: return false
            return try {
                // Only ever touch the app the text was captured from.
                if (root.packageName?.toString() != req.targetPackage) return false
                val replaced = replaceInWindow(root, req.originalText, req.replacementText)
                if (replaced) pendingReplace = null
                replaced
            } finally {
                recycleSafely(root)
            }
        }

        /** The focused field first; focus is often lost while the popup is open, so then any matching field. */
        private fun replaceInWindow(root: AccessibilityNodeInfo, original: String, replacement: String): Boolean {
            val focused = root.findFocus(AccessibilityNodeInfo.FOCUS_INPUT)
            if (focused != null) {
                try {
                    if (replaceInNode(focused, original, replacement)) return true
                } finally {
                    recycleSafely(focused)
                }
            }
            return replaceInDescendants(root, original, replacement, depth = 0)
        }

        private fun replaceInDescendants(
            node: AccessibilityNodeInfo,
            original: String,
            replacement: String,
            depth: Int,
        ): Boolean {
            if (depth > MAX_DEPTH) return false
            if (node.isVisibleToUser && replaceInNode(node, original, replacement)) return true
            for (i in 0 until node.childCount) {
                val child = runCatching { node.getChild(i) }.getOrNull() ?: continue
                try {
                    if (replaceInDescendants(child, original, replacement, depth + 1)) return true
                } finally {
                    recycleSafely(child)
                }
            }
            return false
        }

        /** Never capture or replace text inside password or sensitive fields. */
        private fun isSensitiveNode(node: AccessibilityNodeInfo): Boolean {
            if (node.isPassword) return true
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE && node.isAccessibilityDataSensitive) {
                return true
            }
            val inputType = node.inputType
            val cls = inputType and InputType.TYPE_MASK_CLASS
            val variation = inputType and InputType.TYPE_MASK_VARIATION
            return when (cls) {
                InputType.TYPE_CLASS_TEXT ->
                    variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                        variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
                        variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD
                InputType.TYPE_CLASS_NUMBER ->
                    variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
                else -> false
            }
        }

        /** Never clobbers the field when the captured text is no longer in it. */
        private fun replaceInNode(node: AccessibilityNodeInfo, original: String, replacement: String): Boolean {
            if (!node.isEditable || isSensitiveNode(node)) return false
            val updated = TextReplaceMatcher.replace(node.text?.toString().orEmpty(), original, replacement) ?: return false
            val args = Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, updated)
            }
            return node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
        }

        fun isEnabled(context: Context): Boolean {
            if (instance != null) return true
            val expected = ComponentName(context, RitalAccessibilityService::class.java)
            val enabled = Settings.Secure.getString(
                context.contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
            ) ?: return false
            val splitter = TextUtils.SimpleStringSplitter(':')
            splitter.setString(enabled)
            while (splitter.hasNext()) {
                val entry = splitter.next()
                val parsed = ComponentName.unflattenFromString(entry)
                if (parsed != null &&
                    parsed.packageName.equals(expected.packageName, ignoreCase = true) &&
                    parsed.className.equals(expected.className, ignoreCase = true)
                ) {
                    return true
                }
            }
            return false
        }

        fun openSettings(context: Context) {
            runCatching {
                context.startActivity(
                    Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                )
            }
        }

        private fun recycleSafely(node: AccessibilityNodeInfo) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                @Suppress("DEPRECATION")
                runCatching { node.recycle() }
            }
        }
    }
}
