package com.ritalai.app.ui.theme

/** The bouncy curve of the drafts (CSS `linear()`, about 12% overshoot), shared by views and Compose. */
object Springs {
    private val points = floatArrayOf(
        0f, 0.04f, 0.142f, 0.281f, 0.435f, 0.589f, 0.731f, 0.853f, 0.953f, 1.028f, 1.079f, 1.111f,
        1.125f, 1.125f, 1.116f, 1.101f, 1.082f, 1.062f, 1.043f, 1.027f, 1.012f, 1.001f, 0.993f, 0.988f,
        0.985f, 0.984f, 0.985f, 0.986f, 0.988f, 0.991f, 1f,
    )

    fun bounce(t: Float): Float {
        val x = t.coerceIn(0f, 1f) * (points.size - 1)
        val i = x.toInt().coerceAtMost(points.size - 2)
        return points[i] + (points[i + 1] - points[i]) * (x - i)
    }
}
