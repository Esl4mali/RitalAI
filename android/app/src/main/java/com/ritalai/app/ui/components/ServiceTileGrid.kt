package com.ritalai.app.ui.components

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.HelpOutline
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Autorenew
import androidx.compose.material.icons.outlined.Compress
import androidx.compose.material.icons.outlined.FormatQuote
import androidx.compose.material.icons.outlined.Palette
import androidx.compose.material.icons.outlined.ReplyAll
import androidx.compose.material.icons.outlined.Spellcheck
import androidx.compose.material.icons.outlined.Translate
import androidx.compose.material.icons.outlined.UnfoldMore
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.ui.theme.LocalRitalColors
import kotlinx.coroutines.delay

fun actionIcon(action: WritingAction): ImageVector = when (action) {
    WritingAction.TRANSLATE -> Icons.Outlined.Translate
    WritingAction.FIX_GRAMMAR -> Icons.Outlined.Spellcheck
    WritingAction.REWRITE -> Icons.Outlined.Autorenew
    WritingAction.TONE -> Icons.Outlined.Palette
    WritingAction.SUMMARIZE -> Icons.Outlined.Compress
    WritingAction.SMART_REPLY -> Icons.Outlined.ReplyAll
    WritingAction.EXPLAIN -> Icons.AutoMirrored.Outlined.HelpOutline
    WritingAction.EXPAND -> Icons.Outlined.UnfoldMore
    WritingAction.PARAPHRASE -> Icons.Outlined.FormatQuote
    WritingAction.ASK_AI, WritingAction.VISION_SEARCH -> Icons.Outlined.AutoAwesome
}

fun actionColor(action: WritingAction, fallbackAccent: Color): Color = when (action) {
    WritingAction.TRANSLATE -> Color(0xFF22D3EE)
    WritingAction.FIX_GRAMMAR -> Color(0xFF10B981)
    WritingAction.REWRITE -> Color(0xFF6366F1)
    WritingAction.TONE -> Color(0xFFF43F5E)
    WritingAction.SUMMARIZE -> Color(0xFFF59E0B)
    WritingAction.SMART_REPLY -> Color(0xFF3B82F6)
    WritingAction.EXPLAIN -> Color(0xFFA855F7)
    WritingAction.EXPAND -> Color(0xFF14B8A6)
    WritingAction.PARAPHRASE -> Color(0xFFEC4899)
    else -> fallbackAccent
}

@Composable
fun ServiceTileGrid(
    actions: List<WritingAction>,
    activeAction: WritingAction?,
    customTitles: Map<String, String>,
    l10n: L10n,
    onActionClick: (WritingAction) -> Unit,
    modifier: Modifier = Modifier,
) {
    val rows = actions.chunked(5)
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        rows.forEachIndexed { rowIdx, rowItems ->
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                rowItems.forEachIndexed { colIdx, action ->
                    val index = rowIdx * 5 + colIdx
                    ServiceTile(
                        action = action,
                        title = customTitles[action.rawValue]?.takeIf { it.isNotBlank() } ?: l10n.actionTitle(action),
                        isActive = activeAction == action,
                        staggerIndex = index,
                        onClick = { onActionClick(action) },
                        modifier = Modifier.weight(1f),
                    )
                }
                repeat(5 - rowItems.size) {
                    Spacer(modifier = Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun ServiceTile(
    action: WritingAction,
    title: String,
    isActive: Boolean,
    staggerIndex: Int,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    val tint = actionColor(action, colors.accent)
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()

    var appeared by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        delay((staggerIndex * 22L).coerceAtMost(180L))
        appeared = true
    }

    val scale by animateFloatAsState(
        targetValue = when {
            pressed -> 0.92f
            appeared -> 1f
            else -> 0.88f
        },
        animationSpec = spring(dampingRatio = 0.68f, stiffness = Spring.StiffnessMediumLow),
        label = "tileScale",
    )
    val alpha by animateFloatAsState(
        targetValue = if (appeared) 1f else 0f,
        animationSpec = spring(stiffness = Spring.StiffnessMedium),
        label = "tileAlpha",
    )

    val shape = RoundedCornerShape(14.dp)
    val isSolidTranslateActive = isActive && action == WritingAction.TRANSLATE
    val translateActiveBlue = Color(0xFF1D84F5)
    val bgBrush = when {
        isSolidTranslateActive -> Brush.verticalGradient(listOf(translateActiveBlue, Color(0xFF1472E0)))
        isActive -> Brush.verticalGradient(listOf(tint.copy(alpha = 0.28f), tint.copy(alpha = 0.14f)))
        else -> Brush.verticalGradient(listOf(colors.surfaceElevated, colors.surface))
    }

    Box(
        modifier = modifier
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
                this.alpha = alpha
            }
            .clip(shape)
            .background(bgBrush)
            .border(
                width = if (isActive) 1.2.dp else 0.8.dp,
                color = when {
                    isSolidTranslateActive -> Color(0xFF60A5FA).copy(alpha = 0.65f)
                    isActive -> tint.copy(alpha = 0.75f)
                    else -> colors.cardBorder
                },
                shape = shape,
            )
            .clickable(interactionSource = interaction, indication = null, onClick = onClick)
            .padding(vertical = 9.dp, horizontal = 3.dp),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            Box(
                modifier = Modifier
                    .size(30.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(
                        when {
                            isSolidTranslateActive -> Brush.linearGradient(listOf(Color.White.copy(alpha = 0.18f), Color.White.copy(alpha = 0.08f)))
                            action == WritingAction.TONE -> Brush.linearGradient(
                                listOf(Color(0xFFEC4899), Color(0xFFF59E0B), Color(0xFF22D3EE))
                            )
                            else -> Brush.linearGradient(listOf(tint.copy(alpha = 0.22f), tint.copy(alpha = 0.08f)))
                        }
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = actionIcon(action),
                    contentDescription = title,
                    tint = if (action == WritingAction.TONE || isSolidTranslateActive) Color.White else tint,
                    modifier = Modifier.size(18.dp),
                )
            }
            Spacer(Modifier.height(5.dp))
            Text(
                text = title,
                color = when {
                    isSolidTranslateActive -> Color.White
                    isActive -> colors.textPrimary
                    else -> colors.textSecondary
                },
                fontSize = 10.5.sp,
                fontWeight = if (isActive) FontWeight.Bold else FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center,
            )
        }
    }
}
