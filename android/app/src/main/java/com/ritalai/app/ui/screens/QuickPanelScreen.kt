package com.ritalai.app.ui.screens

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Clear
import androidx.compose.material.icons.outlined.ContentPaste
import androidx.compose.material.icons.outlined.DocumentScanner
import androidx.compose.material.icons.outlined.Extension
import androidx.compose.material.icons.outlined.ImageSearch
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.MenuBook
import androidx.compose.material.icons.outlined.Public
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.LanguageDetector
import com.ritalai.app.core.model.TextDirection
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.model.WritingTone
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.WorkbenchUiState
import com.ritalai.app.ui.components.ResultCard
import com.ritalai.app.ui.components.RitalLogo
import com.ritalai.app.ui.components.ServiceTileGrid
import com.ritalai.app.ui.components.FreeSourceConsentCard
import com.ritalai.app.ui.components.SmartConverterCard
import com.ritalai.app.ui.components.SmartLanguagePickerSheet
import com.ritalai.app.ui.components.SmartLanguageStrip
import com.ritalai.app.ui.theme.LocalRitalColors

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun QuickPanelScreen(
    settings: RitalSettings,
    ui: WorkbenchUiState,
    isSpeaking: Boolean,
    vm: MainViewModel,
    l10n: L10n,
    onOpenSettingsProviders: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    val context = LocalContext.current
    val extensions by vm.extensions.collectAsState()
    var showLanguagePicker by remember { mutableStateOf(false) }
    var showToneSheet by remember { mutableStateOf(false) }
    var showProfileMenu by remember { mutableStateOf(false) }
    var followUpText by remember { mutableStateOf("") }

    val imagePicker = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.GetContent()
    ) { uri: Uri? ->
        if (uri != null) vm.processImageForOcr(uri)
    }

    val inputDir = if (LanguageDetector.writingDirection(ui.inputText, settings.uiLanguage) == TextDirection.RTL) {
        LayoutDirection.Rtl
    } else {
        LayoutDirection.Ltr
    }

    val storedKeys by vm.providersWithKeys.collectAsState()
    val needsKey = settings.selectedProvider.requiresAPIKey &&
        storedKeys?.contains(settings.selectedProvider) == false
    val signIn = {
        vm.startOpenRouterSignIn()
        onOpenSettingsProviders()
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // Header with Logo + Active Model Profile Switcher
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                RitalLogo(size = 38.dp, circular = true, accentColor = colors.accent)
                Column {
                    Text("RitalAI", color = colors.textPrimary, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                    Text(
                        text = listOf(
                            l10n.providerTitle(settings.selectedProvider),
                            settings.activeModelFor(settings.selectedProvider),
                        ).filter { it.isNotEmpty() }.joinToString(" • "),
                        color = colors.textSecondary,
                        fontSize = 11.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }

            Box {
                Row(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(colors.surfaceElevated)
                        .border(0.8.dp, colors.cardBorder, CircleShape)
                        .clickable { showProfileMenu = true }
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.Outlined.Language, null, tint = colors.accent, modifier = Modifier.size(15.dp))
                    Spacer(Modifier.width(4.dp))
                    Text(text = ui.targetLanguage.flagEmoji, fontSize = 14.sp)
                }
                DropdownMenu(
                    expanded = showProfileMenu,
                    onDismissRequest = { showProfileMenu = false },
                ) {
                    DropdownMenuItem(
                        text = { Text(l10n.pickLanguage) },
                        onClick = { showProfileMenu = false; showLanguagePicker = true },
                    )
                    if (settings.savedModels.isNotEmpty()) {
                        settings.savedModels.forEach { profile ->
                            DropdownMenuItem(
                                text = { Text("⚡ ${profile.name}") },
                                onClick = { showProfileMenu = false; vm.activateSavedProfile(profile) },
                            )
                        }
                    }
                }
            }
        }

        // Missing API key warning banner (only relevant for AI actions)
        if (needsKey) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(colors.warning.copy(alpha = 0.14f))
                    .border(0.8.dp, colors.warning.copy(alpha = 0.45f), RoundedCornerShape(12.dp))
                    .clickable(onClick = onOpenSettingsProviders)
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
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(bottom = 8.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(colors.accent.copy(alpha = 0.14f))
                        .border(0.8.dp, colors.accent.copy(alpha = 0.45f), RoundedCornerShape(10.dp))
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Outlined.ImageSearch, null, tint = colors.accent, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(l10n.attachedImage, color = colors.textPrimary, fontSize = 11.5.sp)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(
                            text = l10n.visionAnalyze,
                            color = colors.accent,
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.clickable { vm.analyzePendingImage() },
                        )
                        Icon(
                            Icons.Outlined.Clear,
                            contentDescription = l10n.clear,
                            tint = colors.textSecondary,
                            modifier = Modifier.size(16.dp).clickable { vm.clearPendingImage() },
                        )
                    }
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    MiniChip(Icons.Outlined.ContentPaste, l10n.paste) {
                        val pasted = SystemHelpers.readFromClipboard(context)
                        if (pasted.isNotBlank()) vm.setInputText(pasted)
                    }
                    MiniChip(Icons.Outlined.DocumentScanner, "OCR") {
                        imagePicker.launch("image/*")
                    }
                    if (ui.inputText.isNotEmpty() || !ui.pendingImageBase64.isNullOrEmpty()) {
                        MiniChip(Icons.Outlined.Clear, l10n.clear) { vm.clearWorkspace() }
                    }
                }
                Text(
                    text = "${ui.inputText.length}",
                    color = colors.textSecondary.copy(alpha = 0.7f),
                    fontSize = 11.sp,
                )
            }
        }

        // Offline Smart Converter Card (HEX / Currency / Units / Temp / Math / JSON)
        ui.smartContext?.let { detection ->
            SmartConverterCard(
                detection = detection,
                onCopy = { SystemHelpers.copyToClipboard(context, it) },
            )
        }

        // Smart-ordered horizontal language pill strip directly ABOVE the ServiceTileGrid
        SmartLanguageStrip(
            visible = ui.showLanguageStrip,
            inputText = ui.inputText,
            selectedLanguage = ui.targetLanguage,
            uiLanguage = settings.uiLanguage,
            recentLanguages = settings.recentTranslationLanguages,
            pinnedLanguages = settings.pinnedTranslationLanguages,
            onSelectLanguage = vm::switchTargetLanguage,
            onOpenFullPicker = { showLanguagePicker = true },
        )

        // 5-Column Services Tile Grid
        ServiceTileGrid(
            actions = settings.visibleServices(),
            activeAction = ui.activeAction,
            customTitles = settings.customServiceTitles,
            l10n = l10n,
            onActionClick = { action ->
                when (action) {
                    WritingAction.TONE -> showToneSheet = true
                    WritingAction.TRANSLATE -> {
                        if (ui.inputText.isBlank()) {
                            vm.setLanguageStripVisible(!ui.showLanguageStrip)
                        } else {
                            vm.runAction(WritingAction.TRANSLATE)
                        }
                    }
                    else -> vm.runAction(action)
                }
            },
        )

        // Reference, External Extensions & Custom Prompts Row
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            MiniChip(Icons.Outlined.MenuBook, l10n.dictionary) { vm.lookupDictionary() }
            MiniChip(Icons.Outlined.Public, l10n.wikipedia) { vm.lookupWikipedia() }
            MiniChip(Icons.Outlined.Search, l10n.webSearch) {
                if (ui.inputText.isNotBlank()) SystemHelpers.webSearch(context, ui.inputText)
            }
            extensions.filter { it.isEnabled }.forEach { ext ->
                MiniChip(Icons.Outlined.Extension, ext.name) { vm.runExtension(ext) }
            }
            settings.customPrompts.forEach { cp ->
                MiniChip(Icons.Outlined.AutoAwesome, cp.title) { vm.runCustomPrompt(cp) }
            }
        }

        // Dynamic Result Card (expands smoothly up to 7 lines, then scrolls)
        if (ui.awaitingFreeConsent) {
            FreeSourceConsentCard(l10n = l10n, onUseFree = vm::acceptFreeSource, onSignIn = signIn)
        }
        if (ui.isLoading || ui.outputText.isNotEmpty() || ui.errorMessage != null) {
            ResultCard(
                outputText = ui.outputText,
                isLoading = ui.isLoading,
                errorMessage = ui.errorMessage,
                infoMessage = ui.infoMessage,
                activeAction = ui.activeAction,
                activeEngine = ui.activeEngine,
                enabledEngines = settings.enabledTranslationEngines,
                targetLanguage = ui.targetLanguage,
                uiLanguage = settings.uiLanguage,
                isSpeaking = isSpeaking,
                showReplaceButton = false,
                externalUrl = ui.dictionaryResult?.externalURL,
                l10n = l10n,
                onSelectEngine = vm::switchTranslationEngine,
                onOpenLanguagePicker = { showLanguagePicker = true },
                onCopy = { SystemHelpers.copyToClipboard(context, ui.outputText) },
                onReplace = null,
                onShare = { SystemHelpers.shareText(context, ui.outputText) },
                onToggleSpeak = { vm.toggleSpeak(ui.outputText) },
                onRetry = vm::retryLast,
                onStop = vm::cancelActive,
                onOpenExternal = { SystemHelpers.openUrl(context, it) },
                aiError = ui.shownAiError,
                onSignIn = signIn,
            )
        }

        // Follow-up / Ask AI bar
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
                colors = OutlinedTextFieldDefaults.colors(
                    focusedBorderColor = Color.Transparent,
                    unfocusedBorderColor = Color.Transparent,
                    focusedTextColor = colors.textPrimary,
                    unfocusedTextColor = colors.textPrimary,
                ),
                modifier = Modifier.weight(1f),
            )
            IconButton(
                onClick = {
                    val q = followUpText.trim()
                    if (q.isNotEmpty()) {
                        if (ui.outputText.isNotEmpty()) {
                            vm.sendFollowUp(q)
                        } else {
                            vm.runAction(WritingAction.ASK_AI, question = q)
                        }
                        followUpText = ""
                    }
                },
            ) {
                Icon(Icons.AutoMirrored.Outlined.Send, l10n.send, tint = colors.accent)
            }
        }

        Spacer(Modifier.height(84.dp))
    }

    if (showLanguagePicker) {
        SmartLanguagePickerSheet(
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

    if (showToneSheet) {
        ModalBottomSheet(
            onDismissRequest = { showToneSheet = false },
            containerColor = colors.surface.copy(alpha = 0.98f),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp)
                    .padding(bottom = 28.dp),
            ) {
                Text(l10n.pickTone, color = colors.textPrimary, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                Spacer(Modifier.height(12.dp))
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    WritingTone.entries.forEach { tone ->
                        Text(
                            text = l10n.toneTitle(tone),
                            color = colors.textPrimary,
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier
                                .clip(RoundedCornerShape(12.dp))
                                .background(colors.surfaceElevated)
                                .border(0.8.dp, colors.cardBorder, RoundedCornerShape(12.dp))
                                .clickable {
                                    showToneSheet = false
                                    vm.runAction(WritingAction.TONE, tone = tone)
                                }
                                .padding(horizontal = 14.dp, vertical = 9.dp),
                        )
                    }
                }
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
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed) 0.93f else 1f,
        animationSpec = spring(dampingRatio = 0.65f, stiffness = Spring.StiffnessMedium),
        label = "miniChipScale",
    )
    Row(
        modifier = Modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(RoundedCornerShape(10.dp))
            .background(colors.surfaceElevated)
            .border(0.7.dp, colors.cardBorder, RoundedCornerShape(10.dp))
            .clickable(interactionSource = interaction, indication = null, onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = colors.accent, modifier = Modifier.size(14.dp))
        Spacer(Modifier.width(5.dp))
        Text(label, color = colors.textPrimary, fontSize = 11.5.sp, fontWeight = FontWeight.Medium, maxLines = 1)
    }
}
