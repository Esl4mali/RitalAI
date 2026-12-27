package com.ritalai.app.ui.components

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.SmartContextDetection
import com.ritalai.app.core.model.SmartContextKind
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens
import kotlinx.coroutines.delay

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SmartConverterCard(
    detection: SmartContextDetection,
    onCopy: (String) -> Unit,
    modifier: Modifier = Modifier,
    l10n: L10n? = null,
) {
    val colors = LocalRitalColors.current
    val reduceMotion = LocalReduceMotion.current
    val view = LocalView.current
    val shape = RitalTokens.CardShape
    val copyLabel = l10n?.copy
    val copiedLabel = l10n?.copied ?: copyLabel
    var headerCopied by remember(detection.formattedResult) { mutableStateOf(false) }
    var copiedChipCode by remember(detection.formattedResult) { mutableStateOf<String?>(null) }

    LaunchedEffect(headerCopied) {
        if (headerCopied) {
            delay(1400)
            headerCopied = false
        }
    }
    LaunchedEffect(copiedChipCode) {
        if (copiedChipCode != null) {
            delay(1400)
            copiedChipCode = null
        }
    }

    val isCurrency = detection.kind is SmartContextKind.Currency
    val headerClick: () -> Unit = {
        RitalTokens.hapticConfirm(view)
        onCopy(detection.formattedResult)
        headerCopied = true
    }

    val cardModifier = modifier
        .fillMaxWidth()
        .clip(shape)
        .background(colors.accent.copy(alpha = 0.10f))
        .border(1.dp, colors.accent.copy(alpha = 0.35f), shape)

    // Avoid nested clickables: Currency cards expose independent header + chip click targets.
    Column(
        modifier = if (isCurrency) {
            cardModifier.padding(12.dp)
        } else {
            cardModifier
                .clickable(onClickLabel = copyLabel, role = Role.Button, onClick = headerClick)
                .padding(12.dp)
        },
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .then(
                    if (isCurrency) {
                        Modifier
                            .defaultMinSize(minHeight = RitalTokens.TouchTarget)
                            .clip(RitalTokens.TileShape)
                            .clickable(onClickLabel = copyLabel, role = Role.Button, onClick = headerClick)
                            .padding(horizontal = 4.dp)
                    } else {
                        Modifier
                    }
                ),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (detection.kind is SmartContextKind.HexColor) {
                Box(
                    modifier = Modifier
                        .size(28.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(Color(detection.kind.r, detection.kind.g, detection.kind.b))
                        .border(1.dp, colors.cardBorder, RoundedCornerShape(8.dp)),
                )
                Spacer(Modifier.width(10.dp))
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = if (headerCopied && copiedLabel != null) copiedLabel else detection.title,
                    color = if (headerCopied) colors.success else colors.accent,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                )
                Text(
                    text = detection.subtitle,
                    color = colors.textPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                )
            }
            val iconTint by animateColorAsState(
                targetValue = if (headerCopied) colors.success else colors.accent,
                animationSpec = RitalTokens.effectsSpec(reduceMotion),
                label = "converterCopyTint",
            )
            AnimatedContent(
                targetState = headerCopied,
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
                label = "converterCopyIcon",
            ) { copied ->
                Icon(
                    imageVector = if (copied) Icons.Outlined.Check else Icons.Outlined.ContentCopy,
                    contentDescription = null,
                    tint = iconTint,
                    modifier = Modifier.size(17.dp),
                )
            }
        }

        when (val kind = detection.kind) {
            is SmartContextKind.HexColor -> {
                Spacer(Modifier.height(6.dp))
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    Text(
                        text = "${kind.hex}  •  ${kind.hslText}",
                        color = colors.textSecondary,
                        fontSize = 12.sp,
                        fontFamily = FontFamily.Monospace,
                    )
                }
            }
            is SmartContextKind.Currency -> {
                Spacer(Modifier.height(8.dp))
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                        verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                    ) {
                        kind.conversions.forEach { item ->
                            val chipCopied = copiedChipCode == item.code
                            val interaction = remember { MutableInteractionSource() }
                            val chipBg by animateColorAsState(
                                targetValue = if (chipCopied) colors.success.copy(alpha = 0.18f) else colors.surfaceElevated,
                                animationSpec = RitalTokens.effectsSpec(reduceMotion),
                                label = "convChipBg",
                            )
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                modifier = Modifier
                                    .defaultMinSize(minWidth = RitalTokens.TouchTarget, minHeight = RitalTokens.TouchTarget)
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(chipBg)
                                    .clickable(
                                        interactionSource = interaction,
                                        indication = LocalIndication.current,
                                        onClickLabel = copyLabel,
                                        role = Role.Button,
                                    ) {
                                        RitalTokens.hapticConfirm(view)
                                        onCopy(item.formatted)
                                        copiedChipCode = item.code
                                    }
                                    .semantics {
                                        if (chipCopied && copiedLabel != null) {
                                            contentDescription = "${item.formatted}, $copiedLabel"
                                        }
                                    }
                                    .padding(horizontal = 12.dp, vertical = 6.dp),
                            ) {
                                if (chipCopied) {
                                    Icon(
                                        imageVector = Icons.Outlined.Check,
                                        contentDescription = null,
                                        tint = colors.success,
                                        modifier = Modifier.size(14.dp),
                                    )
                                }
                                Text(
                                    text = item.formatted,
                                    color = if (chipCopied) colors.success else colors.textPrimary,
                                    fontSize = 12.5.sp,
                                    fontWeight = FontWeight.Medium,
                                )
                            }
                        }
                    }
                }
            }
            is SmartContextKind.FormattedJSON -> {
                Spacer(Modifier.height(6.dp))
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    Text(
                        text = kind.pretty.take(260),
                        color = colors.textSecondary,
                        fontSize = 12.sp,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 5,
                    )
                }
            }
            else -> Unit
        }
    }
}
