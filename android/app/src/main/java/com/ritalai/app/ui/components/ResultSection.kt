package com.ritalai.app.ui.components

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Login
import androidx.compose.material.icons.automirrored.outlined.OpenInNew
import androidx.compose.material.icons.automirrored.outlined.VolumeUp
import androidx.compose.material.icons.outlined.Bolt
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.CloseFullscreen
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.FindReplace
import androidx.compose.material.icons.outlined.OpenInFull
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.Stop
import androidx.compose.material.icons.outlined.Translate
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.LanguageDetector
import com.ritalai.app.core.model.TextDirection
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.popup.PopupPanel
import com.ritalai.app.core.popup.PopupState
import com.ritalai.app.core.service.AIErrorKind
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.WorkbenchUiState
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens
import kotlinx.coroutines.delay

/** Errors that signing in with OpenRouter solves. */
private val SIGN_IN_KINDS = setOf(
    AIErrorKind.FREE_EXHAUSTED,
    AIErrorKind.FREE_UNAVAILABLE,
    AIErrorKind.IMAGE_UNSUPPORTED,
    AIErrorKind.MISSING_KEY,
)

/**
 * Everything below the row once something was asked for: progress, the text, an error or the consent
 * question. Copy, Replace and Expand are always visible; the rest is behind "…".
 */
@OptIn(ExperimentalFoundationApi::class, ExperimentalLayoutApi::class)
@Composable
fun ResultSection(
    vm: MainViewModel,
    ui: WorkbenchUiState,
    popup: PopupState,
    uiLanguage: AppLanguage,
    isSpeaking: Boolean,
    l10n: L10n,
    onSignIn: () -> Unit,
    modifier: Modifier = Modifier,
    onReplace: (() -> Unit)? = null,
    /** Off on the main screen, which is already full size and has its own follow-up field. */
    isPopup: Boolean = true,
) {
    if (ui.awaitingFreeConsent) {
        FreeSourceConsent(l10n, onUseFree = vm::acceptFreeSource, onSignIn = onSignIn, modifier = modifier)
        return
    }

    val context = LocalContext.current
    val hasText = ui.outputText.isNotEmpty()
    val hasError = ui.errorMessage != null
    val intoView = remember { BringIntoViewRequester() }
    // The keyboard or a small screen can leave the answer outside the visible part.
    LaunchedEffect(ui.isLoading, hasText, hasError) { intoView.bringIntoView() }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .bringIntoViewRequester(intoView),
        verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
    ) {
        ResultText(ui, uiLanguage, l10n, isCapped = !popup.isFullScreen)

        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
            verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
        ) {
            if (ui.isLoading) {
                PopupTile(l10n.stop, vm::stopActive, icon = Icons.Outlined.Stop, style = TileStyle.DANGER)
            } else {
                if (hasError) {
                    if (ui.shownAiError?.kind in SIGN_IN_KINDS) {
                        PopupTile(
                            l10n.signInOpenRouter,
                            onSignIn,
                            icon = Icons.AutoMirrored.Outlined.Login,
                            style = TileStyle.SUGGESTED,
                        )
                    }
                    PopupTile(l10n.regenerate, vm::retryLast, icon = Icons.Outlined.Refresh)
                }
                if (hasText) {
                    CopyTile(l10n) { SystemHelpers.copyToClipboard(context, ui.outputText) }
                    if (ui.activeAction != WritingAction.TRANSLATE) {
                        PopupTile(
                            label = l10n.actionTitle(WritingAction.TRANSLATE),
                            onClick = vm::translateCurrentOutput,
                            icon = Icons.Outlined.Translate,
                        )
                    }
                    // A cut-off answer is worth copying, but not worth putting into the user's document.
                    if (onReplace != null && !hasError) {
                        PopupTile(l10n.replaceInApp, onReplace, icon = Icons.Outlined.FindReplace)
                    }
                }
                if (isPopup && (hasText || popup.isFullScreen)) {
                    PopupTile(
                        label = if (popup.isFullScreen) l10n.collapse else l10n.expand,
                        text = null,
                        icon = if (popup.isFullScreen) Icons.Outlined.CloseFullscreen else Icons.Outlined.OpenInFull,
                        onClick = { vm.updatePopup { it.toggleFullScreen() } },
                    )
                }
                if (!popup.isFullScreen) {
                    PopupTile(
                        label = if (popup.showsTools) l10n.less else l10n.more,
                        text = "⋯",
                        onClick = { vm.updatePopup { it.toggleTools() } },
                        style = if (popup.showsTools) TileStyle.SELECTED else TileStyle.QUIET,
                    )
                }
            }
        }

        if (!ui.isLoading && (popup.showsTools || popup.isFullScreen)) {
            ResultTools(vm, ui, isSpeaking, l10n, canRegenerate = !hasError, hasFollowUp = isPopup)
        }
    }
}

@Composable
private fun ResultText(ui: WorkbenchUiState, uiLanguage: AppLanguage, l10n: L10n, isCapped: Boolean) {
    val colors = LocalRitalColors.current
    val maxHeight = minOf(240f, LocalConfiguration.current.screenHeightDp * 0.4f).dp
    val direction = if (LanguageDetector.writingDirection(ui.outputText, uiLanguage) == TextDirection.RTL) {
        LayoutDirection.Rtl
    } else {
        LayoutDirection.Ltr
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 8.dp, end = 8.dp, top = 6.dp)
            // Announced once it is complete, not for every streamed word.
            .semantics { if (!ui.isLoading) liveRegion = LiveRegionMode.Polite },
        verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceXs),
    ) {
        if (!ui.infoMessage.isNullOrBlank()) {
            Text(ui.infoMessage, color = colors.textSecondary, fontSize = 12.sp)
        }
        when {
            ui.outputText.isEmpty() && ui.isLoading -> WorkingLine(l10n)
            ui.outputText.isNotEmpty() -> Box(
                modifier = if (isCapped) {
                    Modifier.heightIn(max = maxHeight).verticalScroll(rememberScrollState())
                } else {
                    Modifier
                },
            ) {
                CompositionLocalProvider(LocalLayoutDirection provides direction) {
                    SelectionContainer {
                        Text(
                            text = ui.outputText,
                            color = colors.textPrimary,
                            fontSize = 15.sp,
                            lineHeight = 23.sp,
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                }
            }
        }
        if (ui.errorMessage != null) {
            Text(ui.errorMessage, color = colors.danger, fontSize = 14.sp)
            ui.shownAiError?.details?.let { ErrorDetails(it, l10n) }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ResultTools(
    vm: MainViewModel,
    ui: WorkbenchUiState,
    isSpeaking: Boolean,
    l10n: L10n,
    canRegenerate: Boolean,
    hasFollowUp: Boolean,
) {
    val context = LocalContext.current
    val hasText = ui.outputText.isNotEmpty()
    var followUp by rememberSaveable { mutableStateOf("") }

    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
        verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
    ) {
        if (ui.activeAction == WritingAction.TRANSLATE) {
            PopupTile(
                label = "${l10n.changeEngine}: ${l10n.engineTitle(ui.activeEngine)}",
                text = l10n.engineTitle(ui.activeEngine),
                icon = Icons.Outlined.Translate,
                onClick = { vm.updatePopup { it.open(PopupPanel.ENGINES) } },
            )
        }
        if (canRegenerate) {
            PopupTile(l10n.regenerate, vm::retryLast, icon = Icons.Outlined.Refresh, order = 1)
        }
        if (hasText) {
            PopupTile(
                label = if (isSpeaking) l10n.stopSpeaking else l10n.readAloud,
                icon = if (isSpeaking) Icons.Outlined.Stop else Icons.AutoMirrored.Outlined.VolumeUp,
                onClick = { vm.toggleSpeak(ui.outputText) },
                order = 2,
            )
            PopupTile(
                label = l10n.share,
                icon = Icons.Outlined.Share,
                onClick = { SystemHelpers.shareText(context, ui.outputText) },
                order = 3,
            )
        }
        ui.dictionaryResult?.externalURL?.takeIf { it.isNotBlank() }?.let { url ->
            PopupTile(
                label = l10n.openLink,
                icon = Icons.AutoMirrored.Outlined.OpenInNew,
                onClick = { SystemHelpers.openUrl(context, url) },
                order = 4,
            )
        }
    }
    if (hasFollowUp && hasText) {
        PopupField(
            value = followUp,
            onValueChange = { followUp = it },
            hint = l10n.followUpPlaceholder,
            l10n = l10n,
            maxLines = 3,
            onSend = {
                if (followUp.isNotBlank()) {
                    vm.sendFollowUp(followUp)
                    followUp = ""
                }
            },
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun CopyTile(l10n: L10n, onCopy: () -> Unit) {
    var justCopied by remember { mutableStateOf(false) }
    LaunchedEffect(justCopied) {
        if (justCopied) {
            delay(1400)
            justCopied = false
        }
    }
    PopupTile(
        label = if (justCopied) l10n.copied else l10n.copy,
        icon = if (justCopied) Icons.Outlined.Check else Icons.Outlined.ContentCopy,
        style = TileStyle.SUGGESTED,
        onClick = {
            onCopy()
            justCopied = true
        },
    )
}

@Composable
fun WorkingLine(l10n: L10n) {
    val colors = LocalRitalColors.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier.padding(vertical = RitalTokens.SpaceXs),
    ) {
        CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp, color = colors.accent)
        Text(l10n.thinking, color = colors.textSecondary, fontSize = 13.5.sp)
    }
}

/** Progress, hint or error while there is no result yet, such as reading an image. */
@Composable
fun StatusLine(ui: WorkbenchUiState, l10n: L10n, modifier: Modifier = Modifier) {
    val colors = LocalRitalColors.current
    Box(modifier = modifier.semantics { liveRegion = LiveRegionMode.Polite }) {
        when {
            ui.isLoading -> WorkingLine(l10n)
            ui.errorMessage != null -> Text(ui.errorMessage, color = colors.danger, fontSize = 13.sp)
            !ui.infoMessage.isNullOrBlank() -> Text(ui.infoMessage, color = colors.textSecondary, fontSize = 13.sp)
        }
    }
}

/** Raw technical text, collapsed until the user asks for it. */
@Composable
fun ErrorDetails(details: String, l10n: L10n) {
    val colors = LocalRitalColors.current
    var expanded by remember(details) { mutableStateOf(false) }
    Column {
        Box(
            contentAlignment = Alignment.CenterStart,
            modifier = Modifier
                .heightIn(min = RitalTokens.TouchTarget)
                .clip(RitalTokens.TileShape)
                .clickable(role = Role.Button) { expanded = !expanded },
        ) {
            Text(
                text = if (expanded) l10n.hideDetails else l10n.showDetails,
                color = colors.textSecondary,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
            )
        }
        if (expanded) {
            SelectionContainer {
                Text(text = details, color = colors.textSecondary, fontSize = 12.sp)
            }
        }
    }
}

/** Asked once, inside the same popup, before anything is sent to the free source. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FreeSourceConsent(
    l10n: L10n,
    onUseFree: () -> Unit,
    onSignIn: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    Column(modifier = modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceM)) {
        Text(
            text = l10n.freeSourceConsent,
            color = colors.textPrimary,
            fontSize = 13.5.sp,
            lineHeight = 20.sp,
            modifier = Modifier.padding(start = 8.dp, end = 8.dp, top = 6.dp),
        )
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
            verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
        ) {
            PopupTile(l10n.useFreeSource, onUseFree, icon = Icons.Outlined.Bolt, style = TileStyle.SUGGESTED)
            PopupTile(l10n.signInOpenRouter, onSignIn, icon = Icons.AutoMirrored.Outlined.Login, order = 1)
        }
    }
}
