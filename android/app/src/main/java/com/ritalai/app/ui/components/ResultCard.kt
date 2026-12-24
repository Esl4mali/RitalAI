package com.ritalai.app.ui.components

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Bolt
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.FindReplace
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Login
import androidx.compose.material.icons.outlined.Memory
import androidx.compose.material.icons.outlined.OpenInNew
import androidx.compose.material.icons.outlined.Public
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.Storage
import androidx.compose.material.icons.outlined.Stop
import androidx.compose.material.icons.outlined.VolumeUp
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.LanguageDetector
import com.ritalai.app.core.model.TextDirection
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.service.AIErrorKind
import com.ritalai.app.ui.AiErrorInfo
import com.ritalai.app.ui.theme.LocalRitalColors
import kotlinx.coroutines.delay

@Composable
fun ResultCard(
    outputText: String,
    isLoading: Boolean,
    errorMessage: String?,
    infoMessage: String?,
    activeAction: WritingAction?,
    activeEngine: TranslationEngine,
    enabledEngines: List<TranslationEngine>,
    targetLanguage: TranslationLanguage,
    uiLanguage: AppLanguage,
    isSpeaking: Boolean,
    showReplaceButton: Boolean,
    externalUrl: String?,
    l10n: L10n,
    onSelectEngine: (TranslationEngine) -> Unit,
    onOpenLanguagePicker: () -> Unit,
    onCopy: () -> Unit,
    onReplace: (() -> Unit)?,
    onShare: () -> Unit,
    onToggleSpeak: () -> Unit,
    onRetry: () -> Unit,
    onStop: () -> Unit,
    onOpenExternal: ((String) -> Unit)? = null,
    aiError: AiErrorInfo? = null,
    onSignIn: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    val shape = RoundedCornerShape(18.dp)
    var justCopied by remember { mutableStateOf(false) }

    LaunchedEffect(justCopied) {
        if (justCopied) {
            delay(1400)
            justCopied = false
        }
    }

    val textDir = if (LanguageDetector.writingDirection(outputText, uiLanguage) == TextDirection.RTL) {
        LayoutDirection.Rtl
    } else {
        LayoutDirection.Ltr
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .animateContentSize(animationSpec = spring(dampingRatio = 0.8f, stiffness = Spring.StiffnessMediumLow))
            .clip(shape)
            .background(colors.surface)
            .border(1.dp, colors.cardBorder, shape)
            .padding(12.dp),
    ) {
        // Engine switcher + language picker when translating
        if (activeAction == WritingAction.TRANSLATE) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                enabledEngines.forEach { engine ->
                    val selected = engine == activeEngine
                    val engineTint = when (engine) {
                        TranslationEngine.GOOGLE_DIRECT -> Color(0xFF4285F4)
                        TranslationEngine.MLKIT_ON_DEVICE -> Color(0xFF10B981)
                        TranslationEngine.MY_MEMORY -> Color(0xFF38BDF8)
                        TranslationEngine.LIBRE_TRANSLATE -> Color(0xFFF59E0B)
                        TranslationEngine.AI_MODEL -> colors.accent
                    }
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .background(if (selected) engineTint.copy(alpha = 0.22f) else colors.surfaceElevated)
                            .border(0.8.dp, if (selected) engineTint else colors.cardBorder, RoundedCornerShape(10.dp))
                            .clickable { onSelectEngine(engine) }
                            .padding(horizontal = 8.dp, vertical = 5.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(
                            imageVector = when (engine) {
                                TranslationEngine.GOOGLE_DIRECT -> Icons.Outlined.Bolt
                                TranslationEngine.MLKIT_ON_DEVICE -> Icons.Outlined.Memory
                                TranslationEngine.MY_MEMORY -> Icons.Outlined.Public
                                TranslationEngine.LIBRE_TRANSLATE -> Icons.Outlined.Storage
                                TranslationEngine.AI_MODEL -> Icons.Outlined.AutoAwesome
                            },
                            contentDescription = null,
                            tint = if (selected) engineTint else colors.textSecondary,
                            modifier = Modifier.size(13.dp),
                        )
                        Spacer(Modifier.width(4.dp))
                        Text(
                            text = l10n.engineTitle(engine),
                            color = if (selected) colors.textPrimary else colors.textSecondary,
                            fontSize = 11.sp,
                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                        )
                    }
                }

                // Smart Language Picker trigger
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(colors.accent.copy(alpha = 0.14f))
                        .border(0.8.dp, colors.accent.copy(alpha = 0.45f), RoundedCornerShape(10.dp))
                        .clickable(onClick = onOpenLanguagePicker)
                        .padding(horizontal = 8.dp, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.Outlined.Language, null, tint = colors.accent, modifier = Modifier.size(13.dp))
                    Spacer(Modifier.width(4.dp))
                    Text(
                        text = "${targetLanguage.flagEmoji} ${if (uiLanguage == AppLanguage.ARABIC) targetLanguage.arabicName else targetLanguage.englishName}",
                        color = colors.textPrimary,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                    )
                }
            }
            Spacer(Modifier.height(10.dp))
        }

        if (!infoMessage.isNullOrBlank()) {
            Text(
                text = infoMessage,
                color = colors.warning,
                fontSize = 11.sp,
                modifier = Modifier.padding(bottom = 6.dp),
            )
        }

        // Dynamic result box (grows smoothly from 1 line up to ~7 lines max, then scrolls)
        val scrollState = rememberScrollState()
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 36.dp, max = 182.dp)
                .verticalScroll(scrollState),
        ) {
            when {
                errorMessage != null -> {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(text = errorMessage, color = colors.danger, fontSize = 13.5.sp)
                        if (aiError?.details != null) ErrorDetails(aiError.details, l10n)
                    }
                }
                outputText.isEmpty() && isLoading -> {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp, color = colors.accent)
                        Text(l10n.thinking, color = colors.textSecondary, fontSize = 13.5.sp)
                    }
                }
                else -> {
                    CompositionLocalProvider(LocalLayoutDirection provides textDir) {
                        SelectionContainer {
                            Text(
                                text = outputText,
                                color = colors.textPrimary,
                                fontSize = 15.sp,
                                lineHeight = 23.sp,
                            )
                        }
                    }
                }
            }
        }

        Spacer(Modifier.height(10.dp))

        // Action toolbar
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                if (isLoading) {
                    SmallActionPill(Icons.Outlined.Stop, l10n.stop, colors.danger, onStop)
                } else {
                    if (onSignIn != null && aiError != null && aiError.kind in SIGN_IN_KINDS) {
                        SmallActionPill(Icons.Outlined.Login, l10n.signInOpenRouter, colors.accent, onSignIn)
                    }
                    if (outputText.isNotEmpty() && errorMessage == null) {
                        SmallActionPill(
                            icon = if (justCopied) Icons.Outlined.Check else Icons.Outlined.ContentCopy,
                            label = if (justCopied) l10n.copied else l10n.copy,
                            tint = if (justCopied) colors.success else colors.accent,
                            onClick = { onCopy(); justCopied = true },
                        )
                    }
                    if (showReplaceButton && onReplace != null && outputText.isNotEmpty()) {
                        SmallActionPill(Icons.Outlined.FindReplace, l10n.replaceInApp, colors.accentSecondary, onReplace)
                    }
                }
            }

            Row(verticalAlignment = Alignment.CenterVertically) {
                if (outputText.isNotEmpty()) {
                    IconButton(onClick = onToggleSpeak, modifier = Modifier.size(34.dp)) {
                        Icon(
                            imageVector = if (isSpeaking) Icons.Outlined.Stop else Icons.Outlined.VolumeUp,
                            contentDescription = l10n.readAloud,
                            tint = if (isSpeaking) colors.accent else colors.textSecondary,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                    IconButton(onClick = onShare, modifier = Modifier.size(34.dp)) {
                        Icon(Icons.Outlined.Share, l10n.share, tint = colors.textSecondary, modifier = Modifier.size(17.dp))
                    }
                }
                if (!externalUrl.isNullOrBlank() && onOpenExternal != null) {
                    IconButton(onClick = { onOpenExternal(externalUrl) }, modifier = Modifier.size(34.dp)) {
                        Icon(Icons.Outlined.OpenInNew, null, tint = colors.accent, modifier = Modifier.size(17.dp))
                    }
                }
                IconButton(onClick = onRetry, modifier = Modifier.size(34.dp)) {
                    Icon(Icons.Outlined.Refresh, l10n.regenerate, tint = colors.textSecondary, modifier = Modifier.size(18.dp))
                }
            }
        }
    }
}

/** Errors that signing in with OpenRouter solves. */
private val SIGN_IN_KINDS = setOf(
    AIErrorKind.FREE_EXHAUSTED,
    AIErrorKind.IMAGE_UNSUPPORTED,
    AIErrorKind.MISSING_KEY,
)

/** Raw technical text, collapsed until the user asks for it. */
@Composable
fun ErrorDetails(details: String, l10n: L10n) {
    val colors = LocalRitalColors.current
    var expanded by remember(details) { mutableStateOf(false) }
    Column {
        Text(
            text = if (expanded) l10n.hideDetails else l10n.showDetails,
            color = colors.textSecondary,
            fontSize = 11.5.sp,
            fontWeight = FontWeight.SemiBold,
            modifier = Modifier
                .clip(RoundedCornerShape(8.dp))
                .clickable { expanded = !expanded }
                .padding(vertical = 4.dp),
        )
        if (expanded) {
            SelectionContainer {
                Text(text = details, color = colors.textSecondary, fontSize = 11.5.sp)
            }
        }
    }
}

/** Asked once, inside the same popup, before anything is sent to the free source. */
@Composable
fun FreeSourceConsentCard(
    l10n: L10n,
    onUseFree: () -> Unit,
    onSignIn: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    val shape = RoundedCornerShape(18.dp)
    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.surface)
            .border(1.dp, colors.cardBorder, shape)
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(l10n.freeSourceConsent, color = colors.textPrimary, fontSize = 13.sp, lineHeight = 19.sp)
        SmallActionPill(Icons.Outlined.Bolt, l10n.useFreeSource, colors.accent, onUseFree)
        SmallActionPill(Icons.Outlined.Login, l10n.signInOpenRouter, colors.accentSecondary, onSignIn)
    }
}

@Composable
private fun SmallActionPill(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    tint: Color,
    onClick: () -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed) 0.92f else 1f,
        animationSpec = spring(dampingRatio = 0.65f, stiffness = Spring.StiffnessMedium),
        label = "actionPillScale",
    )
    Row(
        modifier = Modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(RoundedCornerShape(10.dp))
            .background(tint.copy(alpha = 0.16f))
            .border(0.8.dp, tint.copy(alpha = 0.4f), RoundedCornerShape(10.dp))
            .clickable(interactionSource = interaction, indication = null, onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = tint, modifier = Modifier.size(14.dp))
        Spacer(Modifier.width(5.dp))
        Text(label, color = tint, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
    }
}
