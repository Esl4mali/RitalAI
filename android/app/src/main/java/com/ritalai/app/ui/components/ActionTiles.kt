package com.ritalai.app.ui.components

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens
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

enum class TileStyle { NORMAL, SUGGESTED, SELECTED, QUIET, DANGER }

/**
 * The one button used in every popup row. Without [text] it is icon-only and [label] is what TalkBack reads.
 * [order] is the position in the row and only delays the entrance.
 */
@Composable
fun PopupTile(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    text: String? = label,
    icon: ImageVector? = null,
    emoji: String? = null,
    style: TileStyle = TileStyle.NORMAL,
    order: Int = 0,
) {
    val colors = LocalRitalColors.current
    val reduceMotion = LocalReduceMotion.current
    val view = LocalView.current
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    var entered by remember { mutableStateOf(reduceMotion) }
    LaunchedEffect(reduceMotion) {
        if (reduceMotion) {
            entered = true
        } else if (!entered) {
            delay(order.coerceAtMost(8) * RitalTokens.STAGGER_MS)
            entered = true
        }
    }
    val enter by animateFloatAsState(
        targetValue = if (entered || reduceMotion) 1f else 0f,
        animationSpec = RitalTokens.snappySpec(reduceMotion),
        label = "tileIn",
    )
    val press by animateFloatAsState(
        targetValue = if (pressed && !reduceMotion) 0.95f else 1f,
        animationSpec = RitalTokens.press(),
        label = "tilePress",
    )

    val targetForeground = when (style) {
        TileStyle.QUIET -> colors.textSecondary
        TileStyle.DANGER -> colors.danger
        else -> colors.textPrimary
    }
    val targetBorder = when (style) {
        TileStyle.SUGGESTED -> colors.accent.copy(alpha = 0.6f)
        TileStyle.SELECTED -> colors.accent
        TileStyle.DANGER -> colors.danger.copy(alpha = 0.5f)
        else -> Color.Transparent
    }
    val targetFill = if (style == TileStyle.SELECTED) colors.accent.copy(alpha = 0.18f) else colors.surfaceElevated
    val colorSpec = RitalTokens.effectsSpec<Color>(reduceMotion)
    val foreground by animateColorAsState(targetForeground, colorSpec, label = "tileFg")
    val border by animateColorAsState(targetBorder, colorSpec, label = "tileBorder")
    val fill by animateColorAsState(targetFill, colorSpec, label = "tileFill")
    val iconTint by animateColorAsState(
        if (style == TileStyle.QUIET || style == TileStyle.DANGER) targetForeground else colors.accent,
        colorSpec,
        label = "tileIconTint",
    )

    Row(
        modifier = modifier
            .graphicsLayer {
                if (reduceMotion) {
                    scaleX = 1f
                    scaleY = 1f
                    alpha = 1f
                } else {
                    val scale = (0.94f + 0.06f * enter) * press
                    scaleX = scale
                    scaleY = scale
                    alpha = enter.coerceIn(0f, 1f)
                }
            }
            .defaultMinSize(minWidth = RitalTokens.TouchTarget, minHeight = RitalTokens.TouchTarget)
            .clip(RitalTokens.TileShape)
            .background(fill)
            .border(1.dp, border, RitalTokens.TileShape)
            .clickable(
                interactionSource = interaction,
                indication = LocalIndication.current,
                role = Role.Button,
                onClick = {
                    RitalTokens.hapticTick(view)
                    onClick()
                },
            )
            .semantics {
                contentDescription = label
                if (style == TileStyle.SELECTED) selected = true
            }
            .padding(horizontal = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS, Alignment.CenterHorizontally),
    ) {
        if (icon != null) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = iconTint,
                modifier = Modifier.size(RitalTokens.IconSize),
            )
        }
        if (emoji != null) Text(emoji, fontSize = 15.sp, modifier = Modifier.clearAndSetSemantics { })
        if (text != null) {
            Text(
                text = text,
                color = foreground,
                fontSize = 13.5.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.clearAndSetSemantics { },
            )
        }
    }
}
