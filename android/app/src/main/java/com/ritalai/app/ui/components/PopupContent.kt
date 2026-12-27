package com.ritalai.app.ui.components

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AccessibilityNew
import androidx.compose.material.icons.outlined.Apps
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.ContentPaste
import androidx.compose.material.icons.outlined.DocumentScanner
import androidx.compose.material.icons.outlined.ImageSearch
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.popup.PopupResult
import com.ritalai.app.core.popup.PopupState
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.RitalAccessibilityService
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.WorkbenchUiState
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens

/** Why a drop brought no text. */
enum class DropProblem { NONE, ACCESSIBILITY_OFF, NO_TEXT }

private enum class HeaderMode { INPUT, PREVIEW, EMPTY }
private enum class BodyMode { ASKING, ACTIONS, EMPTY }

/** Everything inside the popup: optional input, the one row, and the result below it. */
@OptIn(ExperimentalLayoutApi::class, ExperimentalSharedTransitionApi::class)
@Composable
fun PopupContent(
    vm: MainViewModel,
    ui: WorkbenchUiState,
    popup: PopupState,
    settings: RitalSettings,
    isSpeaking: Boolean,
    l10n: L10n,
    availableWidth: Dp,
    dropProblem: DropProblem,
    onReplace: (() -> Unit)?,
    onSignIn: () -> Unit,
    onOpenFullApp: () -> Unit = {},
    onClose: () -> Unit = {},
) {
    val context = LocalContext.current
    val reduceMotion = LocalReduceMotion.current
    val hasText = ui.inputText.isNotBlank()
    val inputFocus = remember { FocusRequester() }
    val imagePicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri: Uri? ->
        if (uri != null) vm.processImageForOcr(uri)
    }
    val ask = { if (ui.inputText.isNotBlank()) vm.runAction(WritingAction.ASK_AI, isFastTask = true) }

    val headerMode = when {
        popup.showsInput -> HeaderMode.INPUT
        hasText -> HeaderMode.PREVIEW
        else -> HeaderMode.EMPTY
    }
    val bodyMode = when {
        popup.isAsking && popup.result == PopupResult.NONE -> BodyMode.ASKING
        hasText -> BodyMode.ACTIONS
        else -> BodyMode.EMPTY
    }

    Column(verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS)) {
        if (!hasText && dropProblem != DropProblem.NONE) DropHint(dropProblem, l10n)

        SharedTransitionLayout {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
            ) {
                AnimatedContent(
                    targetState = headerMode,
                    modifier = Modifier.weight(1f),
                    transitionSpec = {
                        val enter = if (reduceMotion) RitalTokens.reducedFadeEnter() else fadeIn(RitalTokens.effectsSpec(false))
                        val exit = if (reduceMotion) RitalTokens.reducedFadeExit() else fadeOut(RitalTokens.exitSpec(false))
                        (enter togetherWith exit).using(
                            SizeTransform(clip = true) { _, _ -> RitalTokens.spatialSpec<IntSize>(reduceMotion) }
                        )
                    },
                    label = "popupHeaderMorph",
                ) { mode ->
                    when (mode) {
                        HeaderMode.INPUT -> {
                            PopupField(
                                value = ui.inputText,
                                onValueChange = vm::setInputText,
                                hint = if (popup.isAsking) l10n.askQuestion else l10n.inputPlaceholder,
                                l10n = l10n,
                                maxLines = 4,
                                onSend = ask.takeIf { popup.isAsking },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .sharedBounds(
                                        sharedContentState = rememberSharedContentState("inputContainer"),
                                        animatedVisibilityScope = this@AnimatedContent,
                                        boundsTransform = { _, _ -> RitalTokens.spatialSpec(reduceMotion) },
                                    )
                                    .focusRequester(inputFocus),
                            )
                            LaunchedEffect(popup.isAsking, popup.isEditing) {
                                if (popup.isAsking || popup.isEditing) {
                                    runCatching { inputFocus.requestFocus() }
                                }
                            }
                        }
                        HeaderMode.PREVIEW -> TextPreview(
                            text = ui.inputText,
                            l10n = l10n,
                            modifier = Modifier
                                .fillMaxWidth()
                                .sharedBounds(
                                    sharedContentState = rememberSharedContentState("inputContainer"),
                                    animatedVisibilityScope = this@AnimatedContent,
                                    boundsTransform = { _, _ -> RitalTokens.spatialSpec(reduceMotion) },
                                ),
                        ) { vm.updatePopup { it.edit() } }
                        HeaderMode.EMPTY -> Box(Modifier.fillMaxWidth())
                    }
                }
                HeaderIconButton(Icons.Outlined.Apps, l10n.openFullApp, onOpenFullApp)
                HeaderIconButton(Icons.Outlined.Close, l10n.close, onClose)
            }
        }

        AnimatedVisibility(
            visible = !ui.pendingImageBase64.isNullOrEmpty() && popup.result == PopupResult.NONE && !ui.isLoading,
            enter = if (reduceMotion) RitalTokens.reducedFadeEnter() else expandVertically(RitalTokens.spatialSpec(false)) + fadeIn(RitalTokens.effectsSpec(false)),
            exit = if (reduceMotion) RitalTokens.reducedFadeExit() else shrinkVertically(RitalTokens.exitSpec(false)) + fadeOut(RitalTokens.exitSpec(false)),
        ) {
            PopupTile(
                label = l10n.visionAnalyze,
                icon = Icons.Outlined.ImageSearch,
                onClick = vm::analyzePendingImage,
                style = if (hasText && !ui.ocrLowConfidence) TileStyle.NORMAL else TileStyle.SUGGESTED,
            )
        }

        AnimatedContent(
            targetState = bodyMode,
            transitionSpec = {
                val enter = if (reduceMotion) RitalTokens.reducedFadeEnter() else fadeIn(RitalTokens.effectsSpec(false))
                val exit = if (reduceMotion) RitalTokens.reducedFadeExit() else fadeOut(RitalTokens.exitSpec(false))
                (enter togetherWith exit).using(
                    SizeTransform(clip = true) { _, _ -> RitalTokens.snappySpec<IntSize>(reduceMotion) }
                )
            },
            label = "popupBodyMorph",
        ) { mode ->
            when (mode) {
                BodyMode.ASKING -> FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                    verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                ) {
                    BackTile(l10n) { vm.popupBack() }
                    PopupTile(
                        label = l10n.actionTitle(WritingAction.ASK_AI),
                        icon = Icons.Outlined.AutoAwesome,
                        onClick = ask,
                        style = TileStyle.SUGGESTED,
                        order = 1,
                    )
                }
                BodyMode.ACTIONS -> ActionRow(
                    vm = vm,
                    ui = ui,
                    popup = popup,
                    settings = settings,
                    l10n = l10n,
                    availableWidth = availableWidth,
                    isEditable = onReplace != null,
                    isPopup = true,
                )
                BodyMode.EMPTY -> FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                    verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                ) {
                    PopupTile(
                        label = l10n.paste,
                        icon = Icons.Outlined.ContentPaste,
                        style = TileStyle.SUGGESTED,
                        onClick = {
                            val clip = SystemHelpers.readFromClipboard(context)
                            if (clip.isNotBlank()) vm.setInputText(clip)
                        },
                    )
                    PopupTile(
                        label = l10n.scanImageOcr,
                        text = "OCR",
                        icon = Icons.Outlined.DocumentScanner,
                        onClick = { imagePicker.launch("image/*") },
                        order = 1,
                    )
                    PopupTile(
                        label = l10n.ask,
                        icon = Icons.Outlined.AutoAwesome,
                        onClick = { vm.updatePopup { it.ask() } },
                        order = 2,
                    )
                }
            }
        }

        AnimatedContent(
            targetState = popup.result,
            transitionSpec = {
                val enter = if (reduceMotion) RitalTokens.reducedFadeEnter() else fadeIn(RitalTokens.effectsSpec(false))
                val exit = if (reduceMotion) RitalTokens.reducedFadeExit() else fadeOut(RitalTokens.exitSpec(false))
                (enter togetherWith exit).using(
                    SizeTransform(clip = true) { _, _ -> RitalTokens.spatialSpec<IntSize>(reduceMotion) }
                )
            },
            label = "popupResultMorph",
        ) { resultKind ->
            when (resultKind) {
                PopupResult.NONE -> if (ui.isLoading || ui.errorMessage != null || !ui.infoMessage.isNullOrBlank()) {
                    StatusLine(ui, l10n, Modifier.padding(horizontal = 8.dp))
                }
                PopupResult.CONVERSION -> ui.smartContext?.let { detection ->
                    SmartConverterCard(detection, l10n = l10n, onCopy = { SystemHelpers.copyToClipboard(context, it) })
                }
                PopupResult.TEXT -> ResultSection(
                    vm = vm,
                    ui = ui,
                    popup = popup,
                    uiLanguage = settings.uiLanguage,
                    isSpeaking = isSpeaking,
                    l10n = l10n,
                    onSignIn = onSignIn,
                    onReplace = onReplace,
                    isPopup = true,
                )
            }
        }
    }
}

@Composable
private fun HeaderIconButton(icon: ImageVector, label: String, onClick: () -> Unit) {
    val view = LocalView.current
    val interaction = remember { MutableInteractionSource() }
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(RitalTokens.TouchTarget)
            .clip(RitalTokens.TileShape)
            .clickable(
                interactionSource = interaction,
                indication = LocalIndication.current,
                onClickLabel = label,
                role = Role.Button,
                onClick = {
                    RitalTokens.hapticTick(view)
                    onClick()
                },
            ),
    ) {
        Icon(
            imageVector = icon,
            contentDescription = label,
            tint = LocalRitalColors.current.textSecondary,
            modifier = Modifier.size(19.dp),
        )
    }
}

/** One line of what the actions below will work on, so nothing is ever sent unseen. */
@Composable
private fun TextPreview(text: String, l10n: L10n, modifier: Modifier = Modifier, onEdit: () -> Unit) {
    val view = LocalView.current
    val line = remember(text) { text.trim().take(300).replace(Regex("\\s+"), " ") }
    Box(
        contentAlignment = Alignment.CenterStart,
        modifier = modifier
            .heightIn(min = RitalTokens.TouchTarget)
            .clip(RitalTokens.TileShape)
            .clickable(onClickLabel = l10n.edit, role = Role.Button) {
                RitalTokens.hapticTick(view)
                onEdit()
            }
            .padding(horizontal = 8.dp),
    ) {
        Text(
            text = line,
            color = LocalRitalColors.current.textSecondary,
            fontSize = 13.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun DropHint(problem: DropProblem, l10n: L10n) {
    val colors = LocalRitalColors.current
    val context = LocalContext.current
    Column(verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS)) {
        Text(
            text = if (problem == DropProblem.ACCESSIBILITY_OFF) l10n.accessibilityDragBanner else l10n.noTextFoundHint,
            color = colors.textSecondary,
            fontSize = 13.sp,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = RitalTokens.SpaceXs),
        )
        if (problem == DropProblem.ACCESSIBILITY_OFF) {
            PopupTile(
                label = l10n.enableNow,
                icon = Icons.Outlined.AccessibilityNew,
                onClick = { RitalAccessibilityService.openSettings(context) },
            )
        }
    }
}
