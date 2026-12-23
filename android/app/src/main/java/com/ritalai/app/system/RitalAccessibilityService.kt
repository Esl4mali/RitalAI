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
import android.text.TextUtils
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import com.ritalai.app.core.model.SmartParagraphExtractor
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
    val originalText: String,
    val replacementText: String,
    val targetPackage: String?,
    val expiresAtMs: Long,
)

/**
 * Optional, opt-in AccessibilityService for:
 * - Live drag-and-drop paragraph hit-testing across apps (WebView/Chrome/Compose safe)
 * - Fallback reading & deferred substring replacement of text in apps without ACTION_PROCESS_TEXT
 * Battery-safe: only listens for selection/focus/window events with lightweight throttling.
 */
class RitalAccessibilityService : AccessibilityService() {
    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        val evtPkg = event.packageName?.toString().orEmpty()
        if (evtPkg == packageName) return

        when (event.eventType) {
            AccessibilityEvent.TYPE_VIEW_TEXT_SELECTION_CHANGED -> {
                val source = event.source ?: return
                try {
                    val full = source.text ?: return
                    val start = event.fromIndex
                    val end = event.toIndex
                    if (start in 0 until end && end <= full.length) {
                        val selected = full.subSequence(start, end).toString().trim()
                        if (selected.isNotEmpty()) {
                            _lastSelectedText.value = selected
                            lastSelectedAtMs = SystemClock.uptimeMillis()
                        }
                    }
                } finally {
                    recycleSafely(source)
                }
            }
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> {
                tryExecutePendingReplace(evtPkg)
            }
        }
    }

    override fun onInterrupt() {}

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    private fun hitTestPoint(screenX: Int, screenY: Int, ignorePackage: String): CapturedTextTarget? {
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
                val found = findBestTextNode(root, screenX, screenY, depth = 0)
                if (found != null) {
                    best = found
                    break
                }
            }
        } finally {
            candidateRoots.forEach { recycleSafely(it) }
        }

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
    ): CandidateNode? {
        var best: CandidateNode? = null
        val tmpRect = Rect()
        val expandedMargin = 80

        fun visit(node: AccessibilityNodeInfo, curDepth: Int) {
            if (curDepth > MAX_DEPTH) return
            if (!node.isVisibleToUser) return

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
        private const val REPLACE_TTL_MS = 2_500L

        @Volatile
        private var instance: RitalAccessibilityService? = null

        @Volatile
        private var lastSelectedAtMs: Long = 0L

        @Volatile
        private var pendingReplace: PendingReplaceRequest? = null

        private val mainHandler = Handler(Looper.getMainLooper())

        private val _lastSelectedText = MutableStateFlow("")
        val lastSelectedText: StateFlow<String> = _lastSelectedText.asStateFlow()

        fun freshSelectedText(): String {
            val age = SystemClock.uptimeMillis() - lastSelectedAtMs
            return if (lastSelectedAtMs > 0L && age in 0..SELECTION_TTL_MS) _lastSelectedText.value else ""
        }

        fun findTextTargetAtPoint(screenX: Int, screenY: Int, ignorePackage: String): CapturedTextTarget? {
            val svc = instance ?: return null
            return runCatching { svc.hitTestPoint(screenX, screenY, ignorePackage) }.getOrNull()
        }

        fun schedulePendingReplace(originalText: String, replacementText: String, targetPackage: String?) {
            if (replacementText.isBlank() || originalText.isBlank() || targetPackage.isNullOrBlank()) return
            pendingReplace = PendingReplaceRequest(
                originalText = originalText,
                replacementText = replacementText,
                targetPackage = targetPackage,
                expiresAtMs = SystemClock.uptimeMillis() + REPLACE_TTL_MS,
            )
            // Fallback attempt once the overlay finishes dismissing
            mainHandler.postDelayed({
                tryExecutePendingReplace(currentEventPkg = null)
            }, 220L)
        }

        private fun tryExecutePendingReplace(currentEventPkg: String?): Boolean {
            val req = pendingReplace ?: return false
            val svc = instance ?: return false
            if (SystemClock.uptimeMillis() > req.expiresAtMs) {
                pendingReplace = null
                return false
            }
            val root = runCatching { svc.rootInActiveWindow }.getOrNull() ?: return false
            val rootPkg = root.packageName?.toString().orEmpty()
            if (rootPkg == svc.packageName) {
                recycleSafely(root)
                return false
            }
            val targetPackage = req.targetPackage
            if (targetPackage.isNullOrBlank()) {
                recycleSafely(root)
                return false
            }
            // Always verify the package: the delayed fallback passes currentEventPkg=null, so
            // fall back to the active window's package instead of skipping the check.
            val observedPackage = currentEventPkg ?: rootPkg
            if (observedPackage != targetPackage) {
                recycleSafely(root)
                return false
            }

            val focused = root.findFocus(AccessibilityNodeInfo.FOCUS_INPUT) ?: run {
                recycleSafely(root)
                return false
            }
            return try {
                if (!focused.isEditable) return false
                val existing = focused.text?.toString().orEmpty()
                // Never clobber the whole field when the captured text no longer exists.
                if (req.originalText.isBlank() || !existing.contains(req.originalText)) return false
                val updated = existing.replaceFirst(req.originalText, req.replacementText)
                val args = Bundle().apply {
                    putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, updated)
                }
                val ok = focused.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
                if (ok) pendingReplace = null
                ok
            } finally {
                recycleSafely(focused)
                recycleSafely(root)
            }
        }

        fun replaceFocusedText(newText: String, originalText: String = ""): Boolean {
            val svc = instance ?: return false
            val root = svc.rootInActiveWindow ?: return false
            if (root.packageName?.toString() == svc.packageName) {
                recycleSafely(root)
                return false
            }
            val focused = root.findFocus(AccessibilityNodeInfo.FOCUS_INPUT) ?: run {
                recycleSafely(root)
                return false
            }
            return try {
                if (!focused.isEditable) return false
                val existing = focused.text?.toString().orEmpty()
                if (originalText.isBlank() || !existing.contains(originalText)) return false
                val updated = existing.replaceFirst(originalText, newText)
                val args = Bundle().apply {
                    putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, updated)
                }
                focused.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
            } finally {
                recycleSafely(focused)
                recycleSafely(root)
            }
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
