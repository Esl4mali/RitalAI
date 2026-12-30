package com.ritalai.app.system

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.WritingAction

/**
 * "Translate", "Copy" and "Menu" under a fresh selection. A small window that never takes the focus, so the
 * selection, its handles and the keyboard stay as they are.
 */
internal class SelectionStrip(private val service: AccessibilityService) {
    private class Selection(val text: String, val bounds: Rect, val editable: Boolean, val pkg: String, val l10n: L10n)

    private val handler = Handler(Looper.getMainLooper())
    private val windows = service.getSystemService(WindowManager::class.java)
    private var view: View? = null
    private var pending: Selection? = null

    /** The app whose selection is on offer, empty when there is none. */
    val owner: String get() = pending?.pkg.orEmpty()

    private val show = Runnable { pending?.let(::attach) }
    private val expire = Runnable { hide() }

    /** Waits for the selection to settle: every step of a dragged handle reports again. */
    fun offer(text: String, bounds: Rect, editable: Boolean, pkg: String, l10n: L10n) {
        hide()
        pending = Selection(text, bounds, editable, pkg, l10n)
        handler.postDelayed(show, SETTLE_MS)
    }

    fun hide() {
        handler.removeCallbacks(show)
        handler.removeCallbacks(expire)
        view?.let { runCatching { windows.removeView(it) } }
        view = null
        pending = null
    }

    private fun attach(selection: Selection) {
        val density = service.resources.displayMetrics.density
        fun dp(value: Int) = (value * density).toInt()
        fun button(label: String, onClick: () -> Unit) = TextView(service).apply {
            text = label
            setTextColor(Color.WHITE)
            textSize = 14f
            gravity = Gravity.CENTER
            minWidth = dp(72)
            minHeight = dp(44)
            setPadding(dp(14), 0, dp(14), 0)
            isClickable = true
            isFocusable = true
            setOnClickListener { onClick() }
        }
        val strip = LinearLayout(service).apply {
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#F215171C"))
                cornerRadius = dp(22).toFloat()
                setStroke(dp(1), Color.parseColor("#33FFFFFF"))
            }
            layoutDirection = View.LAYOUT_DIRECTION_LOCALE
            addView(button(selection.l10n.actionTitle(WritingAction.TRANSLATE)) { open(selection, translate = true) })
            addView(button(selection.l10n.copy) {
                SystemHelpers.copyToClipboard(service, selection.text)
                hide()
            })
            addView(button(selection.l10n.text("القائمة", "Menu")) { open(selection, translate = false) })
        }
        val height = service.resources.displayMetrics.heightPixels
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT,
        ).apply {
            // Below the text; Android's own selection toolbar sits above it.
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = (selection.bounds.bottom + dp(8)).coerceIn(dp(48), (height - dp(120)).coerceAtLeast(dp(48)))
        }
        if (runCatching { windows.addView(strip, params) }.isSuccess) {
            view = strip
            handler.postDelayed(expire, VISIBLE_MS)
        }
    }

    /** The popup of a dropped paragraph, with the selection in place of the paragraph. */
    private fun open(selection: Selection, translate: Boolean) {
        hide()
        val height = service.resources.displayMetrics.heightPixels.coerceAtLeast(1)
        val intent = Intent(service, BubbleQuickActivity::class.java).apply {
            action = ProcessTextActivity.ACTION_BUBBLE_QUICK
            putExtra(ProcessTextActivity.EXTRA_FROM_BUBBLE, true)
            putExtra(ProcessTextActivity.EXTRA_DRAG_DROP_MODE, true)
            putExtra(ProcessTextActivity.EXTRA_START_TRANSLATING, translate)
            putExtra(ProcessTextActivity.EXTRA_CAPTURED_TEXT, selection.text)
            putExtra(ProcessTextActivity.EXTRA_CAPTURED_EDITABLE, selection.editable)
            putExtra(ProcessTextActivity.EXTRA_CAPTURED_PACKAGE, selection.pkg)
            putExtra(ProcessTextActivity.EXTRA_ANCHOR_Y, (selection.bounds.bottom.toFloat() / height).coerceIn(0f, 1f))
            putExtra(ProcessTextActivity.EXTRA_TARGET_TOP, selection.bounds.top)
            putExtra(ProcessTextActivity.EXTRA_TARGET_BOTTOM, selection.bounds.bottom)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        runCatching { service.startActivity(intent) }
    }

    private companion object {
        const val SETTLE_MS = 500L
        const val VISIBLE_MS = 6_000L
    }
}
