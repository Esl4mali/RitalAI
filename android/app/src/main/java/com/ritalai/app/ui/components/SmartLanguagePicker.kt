package com.ritalai.app.ui.components

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PushPin
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.PushPin
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens

@Composable
fun LanguagePickerDialog(
    selected: TranslationLanguage,
    pinned: List<TranslationLanguage>,
    uiLanguage: AppLanguage,
    l10n: L10n,
    onSelect: (TranslationLanguage) -> Unit,
    onTogglePin: (TranslationLanguage) -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = LocalRitalColors.current
    val reduceMotion = LocalReduceMotion.current
    var query by remember { mutableStateOf("") }

    val filtered = remember(query) {
        TranslationLanguage.entries.filter { it.matchesSearch(query) }
    }
    val pinnedMatches = remember(filtered, pinned) {
        filtered.filter { it in pinned }
    }
    val otherMatches = remember(filtered, pinned) {
        filtered.filterNot { it in pinned }
    }
    val fadeSpec = RitalTokens.effectsSpec<Float>(reduceMotion)
    val placementSpec = RitalTokens.spatialSpec<IntOffset>(reduceMotion)

    RitalPopupDialog(title = l10n.pickLanguage, l10n = l10n, onDismiss = onDismiss, scrollable = false) {
        PopupField(
            value = query,
            onValueChange = { query = it },
            hint = l10n.searchLanguages,
            l10n = l10n,
            leadingIcon = Icons.Outlined.Search,
            modifier = Modifier.fillMaxWidth(),
        )
        LazyColumn(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f, fill = false)
                .heightIn(max = 420.dp),
            verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
        ) {
            if (pinnedMatches.isNotEmpty()) {
                item(key = "hdr_pinned") {
                    Text(
                        text = l10n.pinnedLanguages,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = colors.accent,
                        modifier = Modifier
                            .padding(vertical = 4.dp)
                            .semantics { heading() },
                    )
                }
                items(pinnedMatches, key = { "pin_${it.rawValue}" }) { lang ->
                    LanguageRow(
                        lang = lang,
                        isSelected = lang == selected,
                        isPinned = true,
                        uiLanguage = uiLanguage,
                        l10n = l10n,
                        onClick = { onSelect(lang); onDismiss() },
                        onTogglePin = { onTogglePin(lang) },
                        modifier = if (reduceMotion) {
                            Modifier
                        } else {
                            Modifier.animateItem(
                                fadeInSpec = fadeSpec,
                                placementSpec = placementSpec,
                                fadeOutSpec = fadeSpec,
                            )
                        },
                    )
                }
            }
            if (otherMatches.isNotEmpty()) {
                item(key = "hdr_all") {
                    Text(
                        text = l10n.allLanguages,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = colors.textSecondary,
                        modifier = Modifier
                            .padding(top = 8.dp, bottom = 4.dp)
                            .semantics { heading() },
                    )
                }
                items(otherMatches, key = { "all_${it.rawValue}" }) { lang ->
                    LanguageRow(
                        lang = lang,
                        isSelected = lang == selected,
                        isPinned = false,
                        uiLanguage = uiLanguage,
                        l10n = l10n,
                        onClick = { onSelect(lang); onDismiss() },
                        onTogglePin = { onTogglePin(lang) },
                        modifier = if (reduceMotion) {
                            Modifier
                        } else {
                            Modifier.animateItem(
                                fadeInSpec = fadeSpec,
                                placementSpec = placementSpec,
                                fadeOutSpec = fadeSpec,
                            )
                        },
                    )
                }
            }
            if (pinnedMatches.isEmpty() && otherMatches.isEmpty()) {
                item(key = "empty_langs") {
                    Text(
                        text = l10n.noResults,
                        color = colors.textSecondary,
                        fontSize = 13.sp,
                        modifier = Modifier.padding(vertical = 20.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun LanguageRow(
    lang: TranslationLanguage,
    isSelected: Boolean,
    isPinned: Boolean,
    uiLanguage: AppLanguage,
    l10n: L10n,
    onClick: () -> Unit,
    onTogglePin: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    val reduceMotion = LocalReduceMotion.current
    val view = LocalView.current
    val shape = RitalTokens.TileShape
    Row(
        modifier = modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = RitalTokens.TouchTarget)
            .clip(shape)
            .background(if (isSelected) colors.accent.copy(alpha = 0.14f) else colors.surfaceElevated)
            .border(0.8.dp, if (isSelected) colors.accent.copy(alpha = 0.6f) else colors.cardBorder, shape)
            .clickable(role = Role.Button) {
                RitalTokens.hapticTick(view)
                onClick()
            }
            .semantics { selected = isSelected }
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(lang.flagEmoji, fontSize = 20.sp)
        Spacer(Modifier.width(10.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = if (uiLanguage == AppLanguage.ARABIC) lang.arabicName else lang.englishName,
                color = colors.textPrimary,
                fontSize = 14.sp,
                fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = "\u2066${lang.nativeName}\u2069  •  \u2066${lang.isoCode.uppercase()}\u2069",
                color = colors.textSecondary,
                fontSize = 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (isSelected) {
            Icon(Icons.Outlined.Check, null, tint = colors.accent, modifier = Modifier.size(18.dp))
        }
        IconButton(
            onClick = {
                RitalTokens.hapticTick(view)
                onTogglePin()
            },
        ) {
            AnimatedContent(
                targetState = isPinned,
                transitionSpec = {
                    if (reduceMotion) {
                        RitalTokens.reducedFadeEnter() togetherWith RitalTokens.reducedFadeExit()
                    } else {
                        (scaleIn(RitalTokens.snappySpec(false), initialScale = 0.78f) +
                            fadeIn(RitalTokens.effectsSpec(false))) togetherWith
                            (scaleOut(RitalTokens.exitSpec(false), targetScale = 0.78f) +
                                fadeOut(RitalTokens.exitSpec(false)))
                    }
                },
                label = "pinMorph",
            ) { pinned ->
                Icon(
                    imageVector = if (pinned) Icons.Filled.PushPin else Icons.Outlined.PushPin,
                    contentDescription = if (pinned) l10n.unpin else l10n.pin,
                    tint = if (pinned) colors.accent else colors.textSecondary.copy(alpha = 0.6f),
                    modifier = Modifier.size(18.dp),
                )
            }
        }
    }
}
