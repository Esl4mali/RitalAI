package com.ritalai.app.ui.screens

import com.ritalai.app.ui.components.VoiceButton
import com.ritalai.app.ui.components.appendSpoken
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Button
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Bolt
import androidx.compose.material.icons.outlined.Clear
import androidx.compose.material.icons.outlined.ContentPaste
import androidx.compose.material.icons.outlined.DocumentScanner
import androidx.compose.material.icons.outlined.Download
import androidx.compose.material.icons.outlined.Extension
import androidx.compose.material.icons.outlined.ImageSearch
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.MenuBook
import androidx.compose.material.icons.outlined.Public
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Stop
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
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
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.LanguageDetector
import com.ritalai.app.core.model.TextDirection
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.popup.PopupResult
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.data.isShown
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.WorkbenchUiState
import com.ritalai.app.ui.components.ActionRow
import com.ritalai.app.ui.components.LanguagePickerDialog
import com.ritalai.app.ui.components.PopupTile
import com.ritalai.app.ui.components.ResultSection
import com.ritalai.app.ui.components.RitalLogo
import com.ritalai.app.ui.components.RitalPopup
import com.ritalai.app.ui.components.RitalPopupDialog
import com.ritalai.app.ui.components.SmartConverterCard
import com.ritalai.app.ui.components.StatusLine
import com.ritalai.app.ui.components.TileStyle
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun QuickPanelScreen(
    settings: RitalSettings,
    ui: WorkbenchUiState,
    isSpeaking: Boolean,
    vm: MainViewModel,
    l10n: L10n,
    onOpenSettingsProviders: () -> Unit,
    modifier: Modifier = Modifier,
    /** Opened from one card: only that tool is offered. */
    tool: WritingAction? = null,
) {
    val colors = LocalRitalColors.current
    val reduceMotion = LocalReduceMotion.current
    val haptic = LocalHapticFeedback.current
    val context = LocalContext.current
    val popup by vm.popup.collectAsStateWithLifecycle()
    val extensions by vm.extensions.collectAsStateWithLifecycle()
    var showLanguagePicker by remember { mutableStateOf(false) }
    var showSwitcher by remember { mutableStateOf(false) }
    var followUpText by remember { mutableStateOf("") }

    LaunchedEffect(ui.inputText) {
        followUpText = ""
    }

    val imagePicker = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.GetContent()
    ) { uri: Uri? ->
        if (uri != null) vm.processImageForOcr(uri)
    }

    val inputSample = ui.inputText.take(256)
    val inputDir = remember(inputSample, settings.uiLanguage) {
        if (LanguageDetector.writingDirection(inputSample, settings.uiLanguage) == TextDirection.RTL) {
            LayoutDirection.Rtl
        } else {
            LayoutDirection.Ltr
        }
    }

    val storedKeys by vm.providersWithKeys.collectAsStateWithLifecycle()
    val needsKey = settings.selectedProvider.requiresAPIKey &&
        storedKeys?.contains(settings.selectedProvider) == false
    val signIn = {
        vm.startOpenRouterSignIn()
        onOpenSettingsProviders()
    }

    val submitFollowUpOrAsk = {
        val q = followUpText.trim()
        if (q.isNotEmpty()) {
            if (ui.outputText.isNotEmpty()) {
                vm.sendFollowUp(q, isFastTask = false)
            } else {
                vm.runAction(WritingAction.ASK_AI, question = q, isFastTask = false)
            }
            followUpText = ""
        }
    }

    val modelLabel = settings.activeModelFor(settings.selectedProvider)
    val subtitleText = listOf(
        l10n.providerTitle(settings.selectedProvider),
        if (modelLabel.isNotEmpty()) "\u2066$modelLabel\u2069" else "",
    ).filter { it.isNotEmpty() }.joinToString(" • ")

    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val isTwoPane = maxWidth >= 840.dp
        val isMedium = maxWidth >= 600.dp && !isTwoPane

        val headerContent: @Composable () -> Unit = {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Row(
                    modifier = Modifier.weight(1f),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    RitalLogo(size = 38.dp, circular = true)
                    Column {
                        Text(
                            text = "RitalAI",
                            color = colors.textPrimary,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.semantics { heading() },
                        )
                        Text(
                            text = subtitleText,
                            color = colors.textSecondary,
                            fontSize = 11.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }

                Row(horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS), verticalAlignment = Alignment.CenterVertically) {
                    if (settings.savedModels.isNotEmpty()) {
                        PopupTile(
                            label = l10n.savedModels,
                            text = null,
                            icon = Icons.Outlined.Bolt,
                            onClick = {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                showSwitcher = true
                            },
                        )
                    }
                    PopupTile(
                        label = l10n.pickLanguage,
                        text = null,
                        icon = Icons.Outlined.Language,
                        emoji = ui.targetLanguage.flagEmoji,
                        onClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            showLanguagePicker = true
                        },
                    )
                }
            }
        }

        val inputPaneContent: @Composable () -> Unit = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (needsKey) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .defaultMinSize(minHeight = RitalTokens.TouchTarget)
                            .clip(RoundedCornerShape(12.dp))
                            .background(colors.warning.copy(alpha = 0.14f))
                            .border(0.8.dp, colors.warning.copy(alpha = 0.45f), RoundedCornerShape(12.dp))
                            .clickable(role = Role.Button, onClick = onOpenSettingsProviders)
                            .padding(horizontal = 12.dp, vertical = 9.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(Icons.Outlined.WarningAmber, null, tint = colors.warning, modifier = Modifier.size(17.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(l10n.missingAPIKeyBanner, color = colors.textPrimary, fontSize = 12.sp, modifier = Modifier.weight(1f))
                        Text(l10n.configureNow, color = colors.warning, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                    }
                }

                // Input Card
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(18.dp))
                        .background(colors.surface)
                        .border(1.dp, colors.cardBorder, RoundedCornerShape(18.dp))
                        .padding(10.dp),
                ) {
                    CompositionLocalProvider(LocalLayoutDirection provides inputDir) {
                        OutlinedTextField(
                            value = ui.inputText,
                            onValueChange = vm::setInputText,
                            placeholder = { Text(l10n.inputPlaceholder, color = colors.textSecondary, fontSize = 14.sp) },
                            minLines = 3,
                            maxLines = 7,
                            trailingIcon = {
                                VoiceButton(l10n, tint = colors.textSecondary) { vm.setInputText(appendSpoken(ui.inputText, it)) }
                            },
                            colors = OutlinedTextFieldDefaults.colors(
                                focusedBorderColor = Color.Transparent,
                                unfocusedBorderColor = Color.Transparent,
                                focusedTextColor = colors.textPrimary,
                                unfocusedTextColor = colors.textPrimary,
                                cursorColor = colors.accent,
                            ),
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }

                    if (!ui.pendingImageBase64.isNullOrEmpty()) {
                        Row(
                            modifier = Modifier.padding(bottom = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                        ) {
                            PopupTile(
                                label = l10n.visionAnalyze,
                                icon = Icons.Outlined.ImageSearch,
                                style = TileStyle.SUGGESTED,
                                onClick = vm::analyzePendingImage,
                            )
                            IconButton(onClick = vm::clearPendingImage) {
                                Icon(Icons.Outlined.Clear, l10n.clear, tint = colors.textSecondary, modifier = Modifier.size(18.dp))
                            }
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Row(horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS)) {
                            MiniChip(Icons.Outlined.ContentPaste, l10n.paste) {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                val pasted = SystemHelpers.readFromClipboard(context)
                                if (pasted.isNotBlank()) vm.setInputText(pasted)
                            }
                            MiniChip(Icons.Outlined.DocumentScanner, "OCR") {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                imagePicker.launch("image/*")
                            }
                            if (ui.inputText.isNotEmpty() || !ui.pendingImageBase64.isNullOrEmpty()) {
                                MiniChip(Icons.Outlined.Clear, l10n.clear) {
                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    vm.clearWorkspace()
                                }
                            }
                        }
                        Text(
                            text = "${ui.inputText.length}",
                            color = colors.textSecondary,
                            fontSize = 11.sp,
                        )
                    }
                }

                // Offline Smart Converter Card (HEX / Currency / Units / Temp / Math / JSON)
                ui.smartContext?.let { detection ->
                    SmartConverterCard(
                        detection = detection,
                        l10n = l10n,
                        onCopy = {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            SystemHelpers.copyToClipboard(context, it)
                        },
                    )
                }

                if (tool == null) {
                // Adaptive ActionRow using BoxWithConstraints internally
                ActionRow(
                    vm = vm,
                    ui = ui,
                    popup = popup,
                    settings = settings,
                    l10n = l10n,
                    isPopup = false,
                )

                // "More" also reveals the reference tools, extensions and custom prompts.
                if (popup.isExpanded) {
                    // Reference, External Extensions & Custom Prompts Row
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                    ) {
                        MiniChip(Icons.Outlined.MenuBook, l10n.dictionary) { vm.lookupDictionary() }
                        MiniChip(Icons.Outlined.Public, l10n.wikipedia) { vm.lookupWikipedia() }
                        if (settings.isShown("webSearch")) MiniChip(Icons.Outlined.Search, l10n.webSearch) {
                            if (ui.inputText.isNotBlank()) SystemHelpers.webSearch(context, ui.inputText)
                        }
                        extensions.filter { it.isEnabled }.forEach { ext ->
                            MiniChip(Icons.Outlined.Extension, ext.name) { vm.runExtension(ext) }
                        }
                        settings.customPrompts.filter { settings.isShown(it.id) }.forEach { cp ->
                            MiniChip(Icons.Outlined.AutoAwesome, cp.title) { vm.runCustomPrompt(cp, isFastTask = false) }
                        }
                    }
                }
                } else if (tool != WritingAction.ASK_AI) {
                    Button(
                        onClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            vm.runAction(tool, isFastTask = false)
                        },
                        enabled = ui.inputText.isNotBlank() && !ui.isLoading,
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth().height(48.dp),
                    ) {
                        Text(l10n.actionTitle(tool), fontWeight = FontWeight.Bold)
                    }
                }
            }
        }

        val resultPaneContent: @Composable () -> Unit = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (popup.result == PopupResult.TEXT) {
                    RitalPopup(Modifier.fillMaxWidth(), inline = true) {
                        ResultSection(
                            vm = vm,
                            ui = ui,
                            popup = popup,
                            uiLanguage = settings.uiLanguage,
                            isSpeaking = isSpeaking,
                            l10n = l10n,
                            onSignIn = signIn,
                            isPopup = false,
                        )
                    }
                } else if (ui.isLoading || ui.errorMessage != null || !ui.infoMessage.isNullOrBlank()) {
                    StatusLine(ui, l10n)
                }

                // Inline ML Kit pack download button when translation pack is missing/failed
                if (ui.mlKitError != null && ui.targetLanguage != TranslationLanguage.AUTO) {
                    OutlinedButton(
                        onClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            vm.downloadMlKitPackInline(ui.targetLanguage.isoCode)
                        },
                        modifier = Modifier.defaultMinSize(minHeight = RitalTokens.TouchTarget),
                    ) {
                        Icon(Icons.Outlined.Download, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(l10n.downloadPackNow, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }

                // Follow-up / Ask AI bar (deep mode: isFastTask = false)
                // A tool page has one field until there is a result.
                if (tool == null || tool == WritingAction.ASK_AI || ui.outputText.isNotEmpty() || ui.isLoading) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(16.dp))
                            .background(colors.surfaceElevated)
                            .border(0.8.dp, colors.cardBorder, RoundedCornerShape(16.dp))
                            .padding(start = 12.dp, end = 4.dp, top = 2.dp, bottom = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        OutlinedTextField(
                            value = followUpText,
                            onValueChange = { followUpText = it },
                            placeholder = {
                                Text(
                                    text = if (ui.outputText.isNotEmpty()) l10n.followUpPlaceholder else l10n.askAIPlaceholder,
                                    color = colors.textSecondary,
                                    fontSize = 13.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            },
                            singleLine = true,
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),
                            keyboardActions = KeyboardActions(onSend = { submitFollowUpOrAsk() }),
                            colors = OutlinedTextFieldDefaults.colors(
                                focusedBorderColor = Color.Transparent,
                                unfocusedBorderColor = Color.Transparent,
                                focusedTextColor = colors.textPrimary,
                                unfocusedTextColor = colors.textPrimary,
                            ),
                            modifier = Modifier.weight(1f),
                        )
                        VoiceButton(l10n, tint = colors.textSecondary) { followUpText = appendSpoken(followUpText, it) }
                        IconButton(
                            onClick = {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                if (ui.isLoading) vm.stopActive() else submitFollowUpOrAsk()
                            },
                            enabled = ui.isLoading || followUpText.isNotBlank(),
                        ) {
                            AnimatedContent(
                                targetState = ui.isLoading,
                                transitionSpec = {
                                    if (reduceMotion) fadeIn() togetherWith fadeOut()
                                    else (fadeIn(RitalTokens.effectsSpec(false)) + scaleIn(initialScale = 0.8f)) togetherWith
                                        (fadeOut(RitalTokens.exitSpec(false)) + scaleOut(targetScale = 0.8f))
                                },
                                label = "sendStopMorph",
                            ) { loading ->
                                Icon(
                                    imageVector = if (loading) Icons.Outlined.Stop else Icons.AutoMirrored.Outlined.Send,
                                    contentDescription = if (loading) l10n.stop else l10n.send,
                                    tint = if (loading) colors.danger else colors.accent,
                                )
                            }
                        }
                    }
                }
            }
        }

        if (isTwoPane) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 20.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                headerContent()
                Row(
                    modifier = Modifier.fillMaxSize(),
                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .verticalScroll(rememberScrollState()),
                    ) {
                        inputPaneContent()
                    }
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .verticalScroll(rememberScrollState()),
                    ) {
                        resultPaneContent()
                    }
                }
            }
        } else {
            Box(
                modifier = Modifier.fillMaxSize(),
                contentAlignment = Alignment.TopCenter,
            ) {
                Column(
                    modifier = Modifier
                        .then(if (isMedium) Modifier.widthIn(max = 720.dp) else Modifier)
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    headerContent()
                    inputPaneContent()
                    resultPaneContent()
                }
            }
        }
    }

    if (showLanguagePicker) {
        LanguagePickerDialog(
            selected = ui.targetLanguage,
            pinned = settings.pinnedTranslationLanguages,
            uiLanguage = settings.uiLanguage,
            l10n = l10n,
            onSelect = vm::switchTargetLanguage,
            onTogglePin = { lang ->
                vm.updateSettings { cur ->
                    val nextPinned = if (lang in cur.pinnedTranslationLanguages) {
                        cur.pinnedTranslationLanguages - lang
                    } else {
                        cur.pinnedTranslationLanguages + lang
                    }
                    cur.copy(pinnedTranslationLanguages = nextPinned.ifEmpty { listOf(TranslationLanguage.AUTO) })
                }
            },
            onDismiss = { showLanguagePicker = false },
        )
    }

    if (showSwitcher) {
        RitalPopupDialog(title = l10n.savedModels, l10n = l10n, onDismiss = { showSwitcher = false }) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
            ) {
                settings.savedModels.forEachIndexed { index, profile ->
                    PopupTile(
                        label = profile.name,
                        icon = Icons.Outlined.Bolt,
                        style = if (profile.id == settings.activeSavedModelId) TileStyle.SELECTED else TileStyle.NORMAL,
                        onClick = {
                            showSwitcher = false
                            vm.activateSavedProfile(profile)
                        },
                        order = index,
                    )
                }
                PopupTile(
                    label = l10n.pickLanguage,
                    icon = Icons.Outlined.Language,
                    style = TileStyle.QUIET,
                    onClick = {
                        showSwitcher = false
                        showLanguagePicker = true
                    },
                    order = settings.savedModels.size,
                )
            }
        }
    }
}

@Composable
private fun MiniChip(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    onClick: () -> Unit,
) {
    val colors = LocalRitalColors.current
    val reduceMotion = LocalReduceMotion.current
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed && !reduceMotion) 0.93f else 1f,
        animationSpec = RitalTokens.press(),
        label = "miniChipScale",
    )
    Row(
        modifier = Modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .defaultMinSize(minWidth = RitalTokens.TouchTarget, minHeight = RitalTokens.TouchTarget)
            .clip(RoundedCornerShape(10.dp))
            .background(colors.surfaceElevated)
            .border(0.7.dp, colors.cardBorder, RoundedCornerShape(10.dp))
            .clickable(
                interactionSource = interaction,
                indication = LocalIndication.current,
                role = Role.Button,
                onClick = onClick,
            )
            .padding(horizontal = 12.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = colors.accent, modifier = Modifier.size(15.dp))
        Spacer(Modifier.width(6.dp))
        Text(label, color = colors.textPrimary, fontSize = 12.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}
