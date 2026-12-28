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
    val shadeBackReturn = Color.Black.copy(alpha = 0.30f)
    val shadeLowerFold = Color.Black.copy(alpha = 0.42f)
    val litTopRibbon = Color.White.copy(alpha = 0.22f)
    val shadeLeftStem = Color.Black.copy(alpha = 0.06f)
    val litDiagonalLeg = Color.White.copy(alpha = 0.12f)

    Box(
        modifier = modifier
            .size(size)
            .drawWithCache {
                val s = this.size.minDimension / 100f
                val borderStroke = Stroke(width = 2f * s)

                val rectTopLeft = Offset(4f * s, 4f * s)
                val rectSize = Size(92f * s, 92f * s)
                val rectRadius = CornerRadius(22f * s, 22f * s)

                // Back right return: (58,29)->(70,29)->(70,54)->(58,49)
                val backReturnPath = Path().apply {
                    moveTo(58f * s, 29f * s)
                    lineTo(70f * s, 29f * s)
                    lineTo(70f * s, 54f * s)
                    lineTo(58f * s, 49f * s)
                    close()
                }

                // Tucked lower fold: (41,53)->(58,44)->(70,54)->(49,62)
                val lowerFoldPath = Path().apply {
                    moveTo(41f * s, 53f * s)
                    lineTo(58f * s, 44f * s)
                    lineTo(70f * s, 54f * s)
                    lineTo(49f * s, 62f * s)
                    close()
                }

                // Front top ribbon: (24,27)->(38,16)->(64,16)->(70,29)->(38,29)
                val topRibbonPath = Path().apply {
                    moveTo(24f * s, 27f * s)
                    lineTo(38f * s, 16f * s)
                    lineTo(64f * s, 16f * s)
                    lineTo(70f * s, 29f * s)
                    lineTo(38f * s, 29f * s)
                    close()
                }

                // Front left stem: (24,27)->(38,16)->(38,84)->(24,84)
                val leftStemPath = Path().apply {
                    moveTo(24f * s, 27f * s)
                    lineTo(38f * s, 16f * s)
                    lineTo(38f * s, 84f * s)
                    lineTo(24f * s, 84f * s)
                    close()
                }

                // Front diagonal leg: (41,53)->(52,46)->(78,84)->(61,84)
                val diagonalLegPath = Path().apply {
                    moveTo(41f * s, 53f * s)
                    lineTo(52f * s, 46f * s)
                    lineTo(78f * s, 84f * s)
                    lineTo(61f * s, 84f * s)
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
                    // Theme-reactive folded-ribbon R: base accentColor + translucent shading layers
                    drawPath(backReturnPath, color = accentColor)
                    drawPath(backReturnPath, color = shadeBackReturn)
                    drawPath(lowerFoldPath, color = accentColor)
                    drawPath(lowerFoldPath, color = shadeLowerFold)
                    drawPath(topRibbonPath, color = accentColor)
                    drawPath(topRibbonPath, color = litTopRibbon)
                    drawPath(leftStemPath, color = accentColor)
                    drawPath(leftStemPath, color = shadeLeftStem)
                    drawPath(diagonalLegPath, color = accentColor)
                    drawPath(diagonalLegPath, color = litDiagonalLeg)
                }
            },
    )
}
