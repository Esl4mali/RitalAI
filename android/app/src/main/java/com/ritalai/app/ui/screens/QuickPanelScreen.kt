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
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Bolt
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
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.platform.LocalConfiguration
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
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.core.popup.PopupResult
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
) {
    val colors = LocalRitalColors.current
    val context = LocalContext.current
    val popup by vm.popup.collectAsState()
    val extensions by vm.extensions.collectAsState()
    var showLanguagePicker by remember { mutableStateOf(false) }
    var showSwitcher by remember { mutableStateOf(false) }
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

            PopupTile(
                label = l10n.pickLanguage,
                text = null,
                icon = Icons.Outlined.Language,
                emoji = ui.targetLanguage.flagEmoji,
                onClick = { if (settings.savedModels.isEmpty()) showLanguagePicker = true else showSwitcher = true },
            )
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
                Row(modifier = Modifier.padding(bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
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

        // The same row as the popup: three smart actions, then languages or tones in place
        ActionRow(
            vm = vm,
            ui = ui,
            popup = popup,
            settings = settings,
            l10n = l10n,
            availableWidth = (LocalConfiguration.current.screenWidthDp - 32).dp,
            offersConversion = false,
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
            .heightIn(min = RitalTokens.TouchTarget)
            .clickable(interactionSource = interaction, indication = null, onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = colors.accent, modifier = Modifier.size(14.dp))
        Spacer(Modifier.width(5.dp))
        Text(label, color = colors.textPrimary, fontSize = 11.5.sp, fontWeight = FontWeight.Medium, maxLines = 1)
    }
}
