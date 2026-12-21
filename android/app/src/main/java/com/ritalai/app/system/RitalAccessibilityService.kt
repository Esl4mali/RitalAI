package com.ritalai.app.system

import android.accessibilityservice.AccessibilityService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Rect
import android.os.Build
import android.os.Bundle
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
)

/**
 * Optional, opt-in AccessibilityService for:
 * - Smart drag-and-drop paragraph hit-testing across apps
 * - Fallback reading/replacing of selected text in apps without ACTION_PROCESS_TEXT
 * Battery-safe: only listens for selection/focus events with 250ms throttle.
 */
class RitalAccessibilityService : AccessibilityService() {
    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        if (event.eventType == AccessibilityEvent.TYPE_VIEW_TEXT_SELECTION_CHANGED) {
            val source = event.source ?: return
            try {
                val full = source.text ?: return
                val start = event.fromIndex
                val end = event.toIndex
                if (start in 0 until end && end <= full.length) {
                    val selected = full.subSequence(start, end).toString().trim()
                    if (selected.isNotEmpty()) {
                        _lastSelectedText.value = selected
                    }
                }
            } finally {
                recycleSafely(source)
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
        )
    }

    private data class CandidateNode(
        val rawText: String,
        val bounds: Rect,
        val isEditable: Boolean,
        val area: Long,
        val depth: Int,
        val fromTextField: Boolean,
    )

    private fun findBestTextNode(
        root: AccessibilityNodeInfo,
        screenX: Int,
        screenY: Int,
        depth: Int,
    ): CandidateNode? {
        var best: CandidateNode? = null
        val tmpRect = Rect()

        fun visit(node: AccessibilityNodeInfo, curDepth: Int) {
            if (curDepth > MAX_DEPTH) return
            if (!node.isVisibleToUser) return

            node.getBoundsInScreen(tmpRect)
            if (tmpRect.isEmpty || !tmpRect.contains(screenX, screenY)) return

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
                    area = area,
                    depth = curDepth,
                    fromTextField = fromText,
                )
                if (isBetterCandidate(candidate, best)) {
                    best = candidate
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
        private const val MAX_DEPTH = 32

        @Volatile
        private var instance: RitalAccessibilityService? = null

        private val _lastSelectedText = MutableStateFlow("")
        val lastSelectedText: StateFlow<String> = _lastSelectedText.asStateFlow()

        fun findTextTargetAtPoint(screenX: Int, screenY: Int, ignorePackage: String): CapturedTextTarget? {
            val svc = instance ?: return null
            return runCatching { svc.hitTestPoint(screenX, screenY, ignorePackage) }.getOrNull()
        }

        fun replaceFocusedText(newText: String): Boolean {
            val svc = instance ?: return false
            val root = svc.rootInActiveWindow ?: return false
            val focused = root.findFocus(AccessibilityNodeInfo.FOCUS_INPUT) ?: run {
                recycleSafely(root)
                return false
            }
            return try {
                if (!focused.isEditable) return false
                val args = Bundle().apply {
                    putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, newText)
                }
                focused.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
            } finally {
                recycleSafely(focused)
                recycleSafely(root)
            }
        }

        fun isEnabled(context: Context): Boolean {
            if (instance != null) return true
            val expected = ComponentName(context, RitalAccessibilityService::class.java).flattenToString()
            val enabled = Settings.Secure.getString(
                context.contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
            ) ?: return false
            val splitter = TextUtils.SimpleStringSplitter(':')
            splitter.setString(enabled)
            while (splitter.hasNext()) {
                if (splitter.next().equals(expected, ignoreCase = true)) return true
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
