package com.ritalai.app.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.MoreHoriz
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.SmartLanguageOrder
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.ui.theme.LocalRitalColors

private val TranslateStripBlue = Color(0xFF1D84F5)

/**
 * Horizontal pill strip of smart-ordered languages shown directly above the ServiceTileGrid
 * whenever Translate is active/tapped. Auto-scrolls to keep the selected language visible.
 */
@Composable
fun SmartLanguageStrip(
    visible: Boolean,
    inputText: String,
    selectedLanguage: TranslationLanguage,
    uiLanguage: AppLanguage,
    recentLanguages: List<TranslationLanguage>,
    pinnedLanguages: List<TranslationLanguage>,
    onSelectLanguage: (TranslationLanguage) -> Unit,
    onOpenFullPicker: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    val listState = rememberLazyListState()
    val ordered = remember(inputText, selectedLanguage, uiLanguage, recentLanguages, pinnedLanguages) {
        SmartLanguageOrder.orderedForStrip(
            inputText = inputText,
            selectedTarget = selectedLanguage,
            uiLanguage = uiLanguage,
            recent = recentLanguages,
            pinned = pinnedLanguages,
        )
    }

    LaunchedEffect(selectedLanguage, ordered) {
        val idx = ordered.indexOf(selectedLanguage)
        if (idx >= 0) {
            runCatching { listState.animateScrollToItem(idx) }
        }
    }

    AnimatedVisibility(
        visible = visible,
        enter = expandVertically(spring(dampingRatio = 0.8f, stiffness = Spring.StiffnessMedium)) + fadeIn(),
        exit = shrinkVertically(spring(stiffness = Spring.StiffnessMedium)) + fadeOut(),
        modifier = modifier.fillMaxWidth(),
    ) {
        LazyRow(
            state = listState,
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(16.dp))
                .background(if (colors.isDark) Color(0xFF171A1F) else colors.surface)
                .border(0.8.dp, colors.cardBorder, RoundedCornerShape(16.dp))
                .padding(vertical = 7.dp),
            contentPadding = PaddingValues(horizontal = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            items(ordered, key = { it.rawValue }) { lang ->
                val isSelected = lang == selectedLanguage
                val chipShape = RoundedCornerShape(13.dp)
                val interaction = remember { MutableInteractionSource() }
                val pressed by interaction.collectIsPressedAsState()
                val scale by animateFloatAsState(
                    targetValue = if (pressed) 0.93f else 1f,
                    animationSpec = spring(dampingRatio = 0.65f, stiffness = Spring.StiffnessMedium),
                    label = "langPillScale",
                )
                val targetBg = when {
                    isSelected -> TranslateStripBlue.copy(alpha = 0.24f)
                    colors.isDark -> Color(0xFF262A32)
                    else -> colors.surfaceElevated
                }
                val bg by animateColorAsState(targetBg, spring(stiffness = Spring.StiffnessMediumLow), label = "langPillBg")
                val border = if (isSelected) TranslateStripBlue.copy(alpha = 0.85f) else Color.White.copy(alpha = 0.05f)
                val label = if (uiLanguage == AppLanguage.ARABIC) lang.arabicName else lang.englishName

                Row(
                    modifier = Modifier
                        .graphicsLayer { scaleX = scale; scaleY = scale }
                        .clip(chipShape)
                        .background(bg)
                        .border(if (isSelected) 1.1.dp else 0.7.dp, border, chipShape)
                        .clickable(interactionSource = interaction, indication = null) { onSelectLanguage(lang) }
                        .padding(horizontal = 13.dp, vertical = 9.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(text = lang.flagEmoji, fontSize = 16.sp)
                    Spacer(Modifier.width(7.dp))
                    Text(
                        text = label,
                        color = if (isSelected) (if (colors.isDark) Color.White else TranslateStripBlue) else colors.textPrimary,
                        fontSize = 13.5.sp,
                        fontWeight = if (isSelected) FontWeight.Bold else FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }

            item(key = "_more_langs") {
                val chipShape = RoundedCornerShape(13.dp)
                Row(
                    modifier = Modifier
                        .clip(chipShape)
                        .background(if (colors.isDark) Color(0xFF262A32) else colors.surfaceElevated)
                        .border(0.7.dp, Color.White.copy(alpha = 0.06f), chipShape)
                        .clickable(onClick = onOpenFullPicker)
                        .padding(horizontal = 11.dp, vertical = 9.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(
                        imageVector = Icons.Outlined.MoreHoriz,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
        }
    }
}
