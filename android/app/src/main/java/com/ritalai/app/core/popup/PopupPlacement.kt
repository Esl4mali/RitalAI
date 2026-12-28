package com.ritalai.app.core.popup

/** Where the bubble is docked. Kept relative to the screen so it still fits after a rotation. */
data class PopupAnchor(
    val onRight: Boolean,
    val yFraction: Float,
    /** Screen edges of the paragraph the icon was dropped on; the popup then opens under it. */
    val targetTop: Int = 0,
    val targetBottom: Int = 0,
) {
    val underTarget: Boolean get() = targetBottom > targetTop
}

/** Window size, safe-area insets and gaps, all in pixels. */
data class PopupBounds(
    val width: Int,
    val height: Int,
    val left: Int = 0,
    val top: Int = 0,
    val right: Int = 0,
    val bottom: Int = 0,
    val margin: Int = 0,
    /** How far the bubble, plus a gap, reaches in from its screen edge. */
    val bubbleReach: Int = 0,
)

/** Pure geometry for the popup: beside the bubble, or bottom centre without one. */
object PopupPlacement {
    private fun leftLimit(b: PopupBounds, anchor: PopupAnchor?): Int {
        val safe = b.left + b.margin
        return if (anchor != null && !anchor.onRight) maxOf(safe, b.bubbleReach) else safe
    }

    private fun rightLimit(b: PopupBounds, anchor: PopupAnchor?): Int {
        val safe = b.width - b.right - b.margin
        return if (anchor != null && anchor.onRight) minOf(safe, b.width - b.bubbleReach) else safe
    }

    fun maxWidth(b: PopupBounds, anchor: PopupAnchor?, cap: Int): Int =
        anchor?.takeUnless { it.underTarget }.let { side ->
            (rightLimit(b, side) - leftLimit(b, side)).coerceIn(0, cap)
        }

    fun maxHeight(b: PopupBounds): Int = (b.height - b.top - b.bottom - 2 * b.margin).coerceAtLeast(0)

    fun place(b: PopupBounds, anchor: PopupAnchor?, popupWidth: Int, popupHeight: Int): Pair<Int, Int> {
        if (anchor != null && anchor.underTarget) {
            val x = (b.left + b.width - b.right - popupWidth) / 2
            val minY = b.top + b.margin
            val maxY = (b.height - b.bottom - b.margin - popupHeight).coerceAtLeast(minY)
            val below = anchor.targetBottom + b.margin
            // Above the paragraph when there is no room under it.
            val y = if (below <= maxY) below else anchor.targetTop - b.margin - popupHeight
            return x.coerceAtLeast(b.left + b.margin) to y.coerceIn(minY, maxY)
        }
        val left = leftLimit(b, anchor)
        val right = rightLimit(b, anchor)
        val x = when {
            anchor == null -> (left + right - popupWidth) / 2
            anchor.onRight -> right - popupWidth
            else -> left
        }
        val minY = b.top + b.margin
        val maxY = (b.height - b.bottom - b.margin - popupHeight).coerceAtLeast(minY)
        val y = if (anchor == null) maxY else (b.height * anchor.yFraction).toInt()
        return x.coerceAtLeast(left) to y.coerceIn(minY, maxY)
    }

    /** Normalized vertical origin in [0.12f, 0.88f] for morphing from the bubble into the popup. */
    fun morphAnchorYFraction(bubbleCenterY: Float, popupTopY: Float, popupHeight: Float): Float =
        ((bubbleCenterY - popupTopY) / popupHeight.coerceAtLeast(1f)).coerceIn(0.12f, 0.88f)
}
