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
import androidx.compose.ui.graphics.StrokeCap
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
    val bgFill = if (isDark) Color(0xFF0E1420) else Color.White
    val borderColor = if (isDark) {
        Color.White.copy(alpha = if (circular) 0.14f else 0.12f)
    } else {
        Color(0xFF0F172A).copy(alpha = 0.12f)
    }
    val letterColor = if (isDark) Color.White else Color(0xFF0F172A)
    val sparkColor = colors.accentSecondary

    Box(
        modifier = modifier
            .size(size)
            .drawWithCache {
                val s = this.size.minDimension / 100f
                val borderStroke = Stroke(width = 2f * s)
                val waveStroke = Stroke(width = 5.2f * s, cap = StrokeCap.Round)

                val rectTopLeft = Offset(4f * s, 4f * s)
                val rectSize = Size(92f * s, 92f * s)
                val rectRadius = CornerRadius(21f * s, 21f * s)

                val rPath = Path().apply {
                    fillType = PathFillType.EvenOdd
                    moveTo(31f * s, 76f * s)
                    lineTo(31f * s, 37f * s)
                    lineTo(53f * s, 37f * s)
                    cubicTo(60.5f * s, 37f * s, 66f * s, 42.3f * s, 66f * s, 49.5f * s)
                    cubicTo(66f * s, 56.7f * s, 60.5f * s, 62f * s, 53f * s, 62f * s)
                    lineTo(41.5f * s, 62f * s)
                    lineTo(41.5f * s, 76f * s)
                    close()

                    moveTo(41.5f * s, 46f * s)
                    lineTo(41.5f * s, 53.2f * s)
                    lineTo(52f * s, 53.2f * s)
                    cubicTo(54.6f * s, 53.2f * s, 56.2f * s, 51.7f * s, 56.2f * s, 49.6f * s)
                    cubicTo(56.2f * s, 47.5f * s, 54.6f * s, 46f * s, 52f * s, 46f * s)
                    close()
                }

                val legPath = Path().apply {
                    moveTo(47f * s, 59.5f * s)
                    lineTo(57f * s, 59.5f * s)
                    lineTo(69.5f * s, 76f * s)
                    lineTo(58.8f * s, 76f * s)
                    close()
                }

                val wave = Path().apply {
                    moveTo(31f * s, 28.5f * s)
                    cubicTo(35.5f * s, 22.5f * s, 42.5f * s, 22.5f * s, 47f * s, 26.5f * s)
                    cubicTo(51.5f * s, 30.5f * s, 58.5f * s, 30.5f * s, 63f * s, 24.5f * s)
                }

                val spark = Path().apply {
                    moveTo(74f * s, 19f * s)
                    lineTo(76.1f * s, 24.4f * s)
                    lineTo(81.5f * s, 26.5f * s)
                    lineTo(76.1f * s, 28.6f * s)
                    lineTo(74f * s, 34f * s)
                    lineTo(71.9f * s, 28.6f * s)
                    lineTo(66.5f * s, 26.5f * s)
                    lineTo(71.9f * s, 24.4f * s)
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
                    drawPath(legPath, color = letterColor)
                    drawPath(wave, color = accentColor, style = waveStroke)
                    drawPath(spark, color = sparkColor)
                }
            },
    )
}
