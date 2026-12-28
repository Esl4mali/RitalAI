package com.ritalai.app.ui.components

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.ritalai.app.ui.theme.LocalRitalColors

@Composable
fun RitalLogo(
    size: Dp = 36.dp,
    circular: Boolean = false,
    /** The brand color: the app logo does not follow the theme. */
    accentColor: Color = Color(0xFF22D3EE),
    modifier: Modifier = Modifier,
    /** Off draws the mark alone, for surfaces that are already the circle. */
    background: Boolean = true,
) {
    val colors = LocalRitalColors.current
    val isDark = colors.isDark
    val bgFill = if (isDark) Color.Black else Color.White
    val borderColor = if (isDark) {
        Color.White.copy(alpha = if (circular) 0.16f else 0.14f)
    } else {
        Color(0xFF0F172A).copy(alpha = 0.12f)
    }

    Box(
        modifier = modifier
            .size(size)
            .drawWithCache {
                val base = this.size.minDimension / 100f
                val s = base * if (!background) 0.69f else if (circular) 0.85f else 0.90f
                val ox = (this.size.width - 100f * s) * 0.5f
                val oy = (this.size.height - 100f * s) * 0.5f
                val borderStroke = Stroke(width = 2f * base)
                val markStroke = Stroke(width = 3f * s, join = StrokeJoin.Round)
                val rectTopLeft = Offset(2f * base, 2f * base)
                val rectSize = Size(96f * base, 96f * base)
                val rectRadius = CornerRadius(22f * base, 22f * base)

                fun px(v: Float) = ox + v * s
                fun py(v: Float) = oy + v * s

                val logoPath = Path().apply {
                    fillType = PathFillType.EvenOdd
                    // Outer speech-bubble R
                    moveTo(px(21f), py(83f))
                    lineTo(px(21f), py(31f))
                    quadraticTo(px(21f), py(17f), px(35f), py(17f))
                    lineTo(px(57f), py(17f))
                    arcTo(
                        rect = Rect(px(34.5f), py(17f), px(79.5f), py(62f)),
                        startAngleDegrees = -90f,
                        sweepAngleDegrees = 177f,
                        forceMoveTo = false,
                    )
                    cubicTo(px(62f), py(68f), px(70f), py(74f), px(79f), py(74f))
                    lineTo(px(79f), py(83f))
                    cubicTo(px(66f), py(83f), px(54f), py(75f), px(47.6f), py(62f))
                    lineTo(px(39.8f), py(62f))
                    lineTo(px(30.5f), py(70f))
                    lineTo(px(30.5f), py(83f))
                    close()

                    // Inner speech-bubble cutout
                    moveTo(px(30.5f), py(57.5f))
                    lineTo(px(30.5f), py(31f))
                    quadraticTo(px(30.5f), py(26.5f), px(35f), py(26.5f))
                    lineTo(px(56f), py(26.5f))
                    arcTo(
                        rect = Rect(px(43f), py(26.5f), px(69f), py(52.5f)),
                        startAngleDegrees = -90f,
                        sweepAngleDegrees = 180f,
                        forceMoveTo = false,
                    )
                    lineTo(px(40.5f), py(52.5f))
                    quadraticTo(px(39f), py(52.5f), px(37.8f), py(53.7f))
                    lineTo(px(31.8f), py(58.5f))
                    quadraticTo(px(30.5f), py(59.3f), px(30.5f), py(57.5f))
                    close()
                }

                fun buildStar(cx: Float, cy: Float, r: Float): Path {
                    val k = r * 0.24f
                    return Path().apply {
                        moveTo(px(cx), py(cy - r))
                        quadraticTo(px(cx + k), py(cy - k), px(cx + r), py(cy))
                        quadraticTo(px(cx + k), py(cy + k), px(cx), py(cy + r))
                        quadraticTo(px(cx - k), py(cy + k), px(cx - r), py(cy))
                        quadraticTo(px(cx - k), py(cy - k), px(cx), py(cy - r))
                        close()
                    }
                }
                val stars = listOf(
                    buildStar(41.0f, 39.5f, 3.5f),
                    buildStar(50.0f, 39.5f, 4.9f),
                    buildStar(59.0f, 39.5f, 3.5f),
                )

                onDrawBehind {
                    if (!background) {
                        // The caller's surface is the background.
                    } else if (circular) {
                        drawCircle(color = bgFill, radius = 48f * base)
                        drawCircle(color = borderColor, radius = 48f * base, style = borderStroke)
                    } else {
                        drawRoundRect(color = bgFill, topLeft = rectTopLeft, size = rectSize, cornerRadius = rectRadius)
                        drawRoundRect(color = borderColor, topLeft = rectTopLeft, size = rectSize, cornerRadius = rectRadius, style = borderStroke)
                    }
                    drawPath(logoPath, color = accentColor)
                    drawPath(logoPath, color = accentColor, style = markStroke)
                    for (star in stars) {
                        drawPath(star, color = accentColor)
                    }
                }
            },
    )
}
