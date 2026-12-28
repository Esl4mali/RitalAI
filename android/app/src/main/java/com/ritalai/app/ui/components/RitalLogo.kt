package com.ritalai.app.ui.components

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.ritalai.app.ui.theme.LocalRitalColors

@Composable
fun RitalLogo(
    size: Dp = 36.dp,
    circular: Boolean = false,
    accentColor: Color = LocalRitalColors.current.accent,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    val isDark = colors.isDark
    val bgFill = if (isDark) Color(0xFF0B1120) else Color.White
    val borderColor = if (isDark) {
        Color.White.copy(alpha = if (circular) 0.14f else 0.12f)
    } else {
        Color(0xFF0F172A).copy(alpha = 0.12f)
    }
    val letterColor = if (isDark) Color(0xFFF1F5F9) else Color(0xFF0F172A)
    val bevelColor = Color(0xFF0B1120).copy(alpha = 0.16f)
    val showBevel = size > 20.dp

    Box(
        modifier = modifier
            .size(size)
            .drawWithCache {
                val s = this.size.minDimension / 100f
                val borderStroke = Stroke(width = 2f * s)

                val rectTopLeft = Offset(4f * s, 4f * s)
                val rectSize = Size(92f * s, 92f * s)
                val rectRadius = CornerRadius(22f * s, 22f * s)

                // D1 — Mobius Fold R: Primary Ribbon (stem + upper arch + evenodd counter)
                val rPath = Path().apply {
                    fillType = PathFillType.EvenOdd
                    moveTo(26.5f * s, 20f * s)
                    lineTo(55f * s, 20f * s)
                    cubicTo(67.6f * s, 20f * s, 76f * s, 28f * s, 76f * s, 39f * s)
                    cubicTo(76f * s, 49.4f * s, 68.8f * s, 56f * s, 57.6f * s, 56f * s)
                    lineTo(38.5f * s, 56f * s)
                    lineTo(38.5f * s, 77.5f * s)
                    cubicTo(38.5f * s, 78.88f * s, 37.38f * s, 80f * s, 36f * s, 80f * s)
                    lineTo(26.5f * s, 80f * s)
                    cubicTo(25.12f * s, 80f * s, 24f * s, 78.88f * s, 24f * s, 77.5f * s)
                    lineTo(24f * s, 22.5f * s)
                    cubicTo(24f * s, 21.12f * s, 25.12f * s, 20f * s, 26.5f * s, 20f * s)
                    close()

                    // Inner counter cutout
                    moveTo(38.5f * s, 32.8f * s)
                    lineTo(54.6f * s, 32.8f * s)
                    cubicTo(58.35f * s, 32.8f * s, 61.4f * s, 35.48f * s, 61.4f * s, 38.9f * s)
                    cubicTo(61.4f * s, 42.32f * s, 58.35f * s, 45f * s, 54.6f * s, 45f * s)
                    lineTo(38.5f * s, 45f * s)
                    close()
                }

                // Secondary Ribbon: Folded Leg
                val legPath = Path().apply {
                    moveTo(46f * s, 62.5f * s)
                    lineTo(61.5f * s, 62.5f * s)
                    lineTo(75.4f * s, 76.9f * s)
                    cubicTo(76.5f * s, 78.1f * s, 75.7f * s, 80f * s, 74.1f * s, 80f * s)
                    lineTo(61.2f * s, 80f * s)
                    cubicTo(60.4f * s, 80f * s, 59.6f * s, 79.6f * s, 59.1f * s, 79f * s)
                    lineTo(46f * s, 62.5f * s)
                    close()
                }

                // Subtle flat fold-depth bevel
                val bevelPath = Path().apply {
                    moveTo(46f * s, 62.5f * s)
                    lineTo(61.5f * s, 62.5f * s)
                    lineTo(64.1f * s, 65.2f * s)
                    lineTo(48.1f * s, 65.2f * s)
                    lineTo(46f * s, 62.5f * s)
                    close()
                }

                onDrawBehind {
                    if (circular) {
                        drawCircle(color = bgFill, radius = 48f * s)
                        drawCircle(color = borderColor, radius = 48f * s, style = borderStroke)
                    } else {
                        drawRoundRect(color = bgFill, topLeft = rectTopLeft, size = rectSize, cornerRadius = rectRadius)
                        drawRoundRect(color = borderColor, topLeft = rectTopLeft, size = rectSize, cornerRadius = rectRadius, style = borderStroke)
                    }
                    drawPath(rPath, color = letterColor)
                    drawPath(legPath, color = accentColor)
                    if (showBevel) {
                        drawPath(bevelPath, color = bevelColor)
                    }
                }
            },
    )
}
