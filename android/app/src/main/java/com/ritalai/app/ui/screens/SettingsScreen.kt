package com.ritalai.app.ui.screens

import android.Manifest
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ArrowDownward
import androidx.compose.material.icons.outlined.ArrowUpward
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Bookmark
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.Download
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.ExpandLess
import androidx.compose.material.icons.outlined.ExpandMore
import androidx.compose.material.icons.outlined.OpenInNew
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Upload
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.ritalai.app.BuildConfig
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.AccentTheme
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.AppearanceMode
import com.ritalai.app.core.model.BubbleEdge
import com.ritalai.app.core.model.CustomPrompt
import com.ritalai.app.core.model.FreeLlmApiPreset
import com.ritalai.app.core.model.GlassStyle
import com.ritalai.app.core.model.RGBColor
import com.ritalai.app.core.model.SavedModelProfile
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.ApkUpdateState
import com.ritalai.app.system.ApkUpdater
import com.ritalai.app.system.RitalAccessibilityService
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.TestOrigin
import com.ritalai.app.ui.WorkbenchUiState
import com.ritalai.app.ui.components.RitalLogo
import com.ritalai.app.ui.components.SmartLanguagePickerSheet
import com.ritalai.app.ui.theme.LocalRitalColors

@Composable
fun SettingsScreen(
    settings: RitalSettings,
    ui: WorkbenchUiState,
    vm: MainViewModel,
    l10n: L10n,
    initialTab: Int = 0,
    openRequest: Int = 0,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    var tab by remember(initialTab, openRequest) { mutableStateOf(initialTab) }
    val tabs = listOf(
        l10n.settingsProviders,
        l10n.settingsEngines,
        l10n.settingsServices,
        l10n.settingsAppearance,
        l10n.settingsSystem,
    )

    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = 16.dp, vertical = 12.dp),
    ) {
        Text(l10n.navSettings, color = colors.textPrimary, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(10.dp))

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            tabs.forEachIndexed { idx, label ->
                val active = tab == idx
                val bg by animateColorAsState(
                    targetValue = if (active) colors.accent else colors.surfaceElevated,
                    animationSpec = spring(stiffness = Spring.StiffnessMediumLow),
                    label = "settingsTabBg",
                )
                val fg by animateColorAsState(
                    targetValue = if (active) colors.onAccent else colors.textSecondary,
                    animationSpec = spring(stiffness = Spring.StiffnessMediumLow),
                    label = "settingsTabFg",
                )
                Text(
                    text = label,
                    color = fg,
                    fontSize = 12.5.sp,
                    fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
                    modifier = Modifier
                        .clip(RoundedCornerShape(12.dp))
                        .background(bg)
                        .clickable { tab = idx }
                        .padding(horizontal = 12.dp, vertical = 7.dp),
                )
            }
        }

        Spacer(Modifier.height(12.dp))
        AnimatedContent(
            targetState = tab,
            transitionSpec = {
                val dir = if (targetState > initialState) 1 else -1
                (slideInHorizontally(
                    initialOffsetX = { it / 14 * dir },
                    animationSpec = spring(dampingRatio = 0.85f, stiffness = Spring.StiffnessMediumLow),
                ) + fadeIn(spring(stiffness = Spring.StiffnessMedium))) togetherWith
                    (slideOutHorizontally(
                        targetOffsetX = { -it / 16 * dir },
                        animationSpec = spring(stiffness = Spring.StiffnessMedium),
                    ) + fadeOut(spring(stiffness = Spring.StiffnessMedium)))
            },
            label = "settingsTabContent",
        ) { activeTab ->
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                when (activeTab) {
                    0 -> ProvidersTab(settings, ui, vm, l10n)
                    1 -> EnginesTab(settings, ui, vm, l10n)
                    2 -> ServicesTab(settings, ui, vm, l10n)
                    3 -> AppearanceTab(settings, vm, l10n)
                    else -> SystemTab(settings, ui, vm, l10n)
                }
                Spacer(Modifier.height(88.dp))
            }
        }
    }
}

@Composable
private fun ProvidersTab(settings: RitalSettings, ui: WorkbenchUiState, vm: MainViewModel, l10n: L10n) {
    val colors = LocalRitalColors.current
    var showAdvanced by rememberSaveable { mutableStateOf(false) }

    AutomaticProviderCard(settings, ui, vm, l10n)
    OpenRouterSignInCard(settings, vm, l10n)
    PasteKeyCard(ui, vm, l10n)

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(colors.surfaceElevated)
            .clickable { showAdvanced = !showAdvanced }
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(l10n.advanced, color = colors.textPrimary, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
        Icon(if (showAdvanced) Icons.Outlined.ExpandLess else Icons.Outlined.ExpandMore, null, tint = colors.textSecondary)
    }
    AnimatedVisibility(
        visible = showAdvanced,
        enter = expandVertically(spring(dampingRatio = 0.85f, stiffness = Spring.StiffnessMediumLow)) + fadeIn(),
        exit = shrinkVertically() + fadeOut(),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            AdvancedProviderSettings(settings, ui, vm, l10n)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class, ExperimentalMaterial3Api::class)
@Composable
private fun AdvancedProviderSettings(settings: RitalSettings, ui: WorkbenchUiState, vm: MainViewModel, l10n: L10n) {
    val colors = LocalRitalColors.current
    val context = LocalContext.current
    val provider = settings.selectedProvider

    val storedKeys by vm.providersWithKeys.collectAsState()
    val hasStoredKey = storedKeys?.contains(provider) == true
    val test = ui.connectionTest?.takeIf { it.origin == TestOrigin.ADVANCED && it.provider == provider }

    // Re-read when the key was added or removed by the cards above.
    var apiKeyText by remember(provider, hasStoredKey) { mutableStateOf(vm.getApiKey(provider)) }
    var showApiKey by remember(provider) { mutableStateOf(false) }
    var modelInput by remember(provider, settings.activeSavedModelId) { mutableStateOf(settings.modelByProvider[provider.rawValue].orEmpty()) }
    var baseInput by remember(provider, settings.activeSavedModelId) { mutableStateOf(settings.baseUrlFor(provider)) }
    var showModelSheet by remember { mutableStateOf(false) }
    var profileName by remember { mutableStateOf("") }
    var saveNicknameDraft by remember { mutableStateOf("") }
    var editingProfile by remember { mutableStateOf<SavedModelProfile?>(null) }
    var editProfName by remember { mutableStateOf("") }
    var editProfModel by remember { mutableStateOf("") }
    var editProfBase by remember { mutableStateOf("") }

    val persistedModelForProvider = settings.modelByProvider[provider.rawValue].orEmpty()
    val persistedBaseForProvider = settings.baseUrlFor(provider)
    LaunchedEffect(persistedModelForProvider) {
        if (settings.activeSavedModelId != null && modelInput != persistedModelForProvider) {
            modelInput = persistedModelForProvider
        }
    }
    LaunchedEffect(persistedBaseForProvider) {
        if (settings.activeSavedModelId != null && baseInput != persistedBaseForProvider) {
            baseInput = persistedBaseForProvider
        }
    }

    LaunchedEffect(test?.isSuccess, test?.model) {
        if (test?.isSuccess == true) {
            saveNicknameDraft = "${provider.shortName} · ${test.model}"
        }
    }

    SettingsSectionCard(l10n.provider) {
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            AIProvider.entries.filter { it != AIProvider.AUTO }.forEach { p ->
                val selected = p == provider
                val brand = Color(p.brandHex)
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(if (selected) brand.copy(alpha = 0.22f) else colors.surfaceElevated)
                        .border(0.9.dp, if (selected) brand else colors.cardBorder, RoundedCornerShape(10.dp))
                        .clickable {
                            vm.clearModelTestState()
                            vm.updateSettings { it.copy(selectedProvider = p, activeSavedModelId = null) }
                        }
                        .padding(horizontal = 9.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(Modifier.size(8.dp).clip(CircleShape).background(brand))
                    Spacer(Modifier.width(5.dp))
                    Text(p.displayName, color = colors.textPrimary, fontSize = 11.5.sp, fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium)
                }
            }
        }
    }

    if (provider != AIProvider.AUTO) SettingsSectionCard(provider.displayName) {
        if (provider.apiKeyURL != null) {
            OutlinedButton(
                onClick = { SystemHelpers.openUrl(context, provider.apiKeyURL) },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Icon(Icons.Outlined.OpenInNew, null, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text(l10n.getApiKey)
            }
            Spacer(Modifier.height(8.dp))
        }

        OutlinedTextField(
            value = apiKeyText,
            onValueChange = {
                apiKeyText = it
                vm.setApiKey(provider, it)
                vm.clearModelTestState()
            },
            label = { Text(l10n.apiKey) },
            supportingText = { Text(l10n.encryptedHint, fontSize = 11.sp, color = colors.textSecondary) },
            visualTransformation = if (showApiKey) VisualTransformation.None else PasswordVisualTransformation(),
            trailingIcon = {
                IconButton(onClick = { showApiKey = !showApiKey }) {
                    Icon(
                        imageVector = if (showApiKey) Icons.Outlined.VisibilityOff else Icons.Outlined.Visibility,
                        contentDescription = null,
                        tint = colors.textSecondary,
                    )
                }
            },
            singleLine = true,
            colors = settingsFieldColors(),
            modifier = Modifier.fillMaxWidth(),
        )

        if (provider == AIProvider.CUSTOM) {
            Spacer(Modifier.height(8.dp))
            OutlinedButton(
                onClick = {
                    vm.clearModelTestState()
                    baseInput = FreeLlmApiPreset.BASE_URL
                    modelInput = FreeLlmApiPreset.MODEL
                    vm.updateSettings { cur ->
                        cur.copy(
                            activeSavedModelId = null,
                            customBaseURL = FreeLlmApiPreset.BASE_URL,
                            modelByProvider = cur.modelByProvider + (provider.rawValue to FreeLlmApiPreset.MODEL),
                        )
                    }
                },
                modifier = Modifier.fillMaxWidth(),
            ) { Text(l10n.freeLlmPreset, fontSize = 12.sp) }
        }

        if (provider.usesCustomBaseURL) {
            Spacer(Modifier.height(8.dp))
            OutlinedTextField(
                value = baseInput,
                onValueChange = {
                    baseInput = it
                    vm.clearModelTestState()
                    vm.updateSettings { cur ->
                        if (provider == AIProvider.CUSTOM) cur.copy(customBaseURL = it) else cur.copy(ollamaBaseURL = it)
                    }
                },
                label = { Text(l10n.baseURL) },
                singleLine = true,
                colors = settingsFieldColors(),
                modifier = Modifier.fillMaxWidth(),
            )
        }

        Spacer(Modifier.height(8.dp))
        OutlinedTextField(
            value = modelInput,
            onValueChange = {
                modelInput = it
                vm.clearModelTestState()
                vm.updateSettings { cur ->
                    cur.copy(activeSavedModelId = null, modelByProvider = cur.modelByProvider + (provider.rawValue to it.trim()))
                }
            },
            label = { Text(l10n.model) },
            placeholder = { Text(l10n.autoBestFreeHint, fontSize = 12.sp, color = colors.textSecondary) },
            singleLine = true,
            colors = settingsFieldColors(),
            trailingIcon = {
                IconButton(onClick = { showModelSheet = true }) {
                    Icon(Icons.Outlined.ArrowDownward, null, tint = colors.accent)
                }
            },
            modifier = Modifier.fillMaxWidth(),
        )

        if (modelInput.isBlank()) {
            Spacer(Modifier.height(5.dp))
            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(10.dp))
                    .background(colors.accent.copy(alpha = 0.14f))
                    .padding(horizontal = 9.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                Icon(Icons.Outlined.AutoAwesome, null, tint = colors.accent, modifier = Modifier.size(13.dp))
                Text(
                    text = "${l10n.autoBestFreeBadge}: ${settings.activeModelFor(provider)}",
                    color = colors.accent,
                    fontSize = 11.sp,
                    fontFamily = FontFamily.Monospace,
                    fontWeight = FontWeight.SemiBold,
                )
            }
        }

        Spacer(Modifier.height(8.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
            OutlinedButton(
                onClick = { vm.fetchModels(provider) },
                enabled = !ui.isFetchingModels,
                modifier = Modifier.weight(1f),
            ) {
                Icon(Icons.Outlined.Refresh, null, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(4.dp))
                Text(if (ui.isFetchingModels) l10n.fetchingModels else l10n.fetchModels, fontSize = 11.5.sp, maxLines = 1)
            }
            OutlinedButton(
                onClick = {
                    modelInput = ""
                    vm.applyAutoFreeModel(provider)
                },
                modifier = Modifier.weight(1f),
            ) {
                Icon(Icons.Outlined.AutoAwesome, null, modifier = Modifier.size(15.dp))
                Spacer(Modifier.width(4.dp))
                Text(l10n.autoBestFreeBadge, fontSize = 11.sp, maxLines = 1)
            }
        }
        ui.modelsStatus?.let {
            Spacer(Modifier.height(4.dp))
            Text(it, color = colors.accent, fontSize = 11.5.sp)
        }

        Spacer(Modifier.height(10.dp))
        ConnectionTestSection(
            test = test,
            enabled = !provider.requiresAPIKey || apiKeyText.isNotBlank(),
            l10n = l10n,
            onTest = { vm.testModelConnection(TestOrigin.ADVANCED, provider, modelInput, apiKeyText, baseInput) },
            onCancel = vm::clearModelTestState,
        )

        AnimatedVisibility(
            visible = test?.isSuccess == true,
            enter = expandVertically(spring(dampingRatio = 0.8f, stiffness = Spring.StiffnessMedium)) + fadeIn(),
            exit = shrinkVertically() + fadeOut(),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 8.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .background(colors.success.copy(alpha = 0.12f))
                    .border(0.9.dp, colors.success.copy(alpha = 0.4f), RoundedCornerShape(12.dp))
                    .padding(10.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedTextField(
                    value = saveNicknameDraft,
                    onValueChange = { saveNicknameDraft = it },
                    placeholder = { Text(l10n.profileName, fontSize = 12.sp) },
                    singleLine = true,
                    colors = settingsFieldColors(),
                    modifier = Modifier.fillMaxWidth(),
                )
                Button(
                    onClick = {
                        val resolved = test?.model.orEmpty().ifBlank { settings.activeModelFor(provider) }
                        val label = saveNicknameDraft.trim().ifEmpty { "${provider.shortName} · $resolved" }
                        val profile = SavedModelProfile(
                            name = label,
                            provider = provider,
                            modelId = resolved,
                            baseURL = if (provider == AIProvider.CUSTOM || provider == AIProvider.OLLAMA) baseInput else null,
                            isAutoFree = resolved.endsWith(":free"),
                        )
                        vm.updateSettings { cur -> cur.copy(savedModels = cur.savedModels + profile, activeSavedModelId = profile.id) }
                        vm.clearModelTestState()
                    },
                    colors = ButtonDefaults.buttonColors(containerColor = colors.success, contentColor = Color.White),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Icon(Icons.Outlined.Bookmark, null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(l10n.saveModel, fontSize = 12.5.sp, fontWeight = FontWeight.Bold)
                }
            }
        }
    }

    SettingsSectionCard(l10n.savedModels) {
        if (provider != AIProvider.AUTO) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = profileName,
                onValueChange = { profileName = it },
                placeholder = { Text(l10n.profileName, fontSize = 12.sp) },
                singleLine = true,
                colors = settingsFieldColors(),
                modifier = Modifier.weight(1f),
            )
            Button(
                onClick = {
                    val chosenModel = modelInput.trim().ifBlank { settings.activeModelFor(provider) }
                    val label = profileName.trim().ifEmpty { "${provider.shortName} (${chosenModel.take(18)})" }
                    val item = SavedModelProfile(
                        name = label,
                        provider = provider,
                        modelId = chosenModel,
                        baseURL = if (provider == AIProvider.CUSTOM || provider == AIProvider.OLLAMA) baseInput else null,
                        isAutoFree = chosenModel.endsWith(":free"),
                    )
                    vm.updateSettings { cur -> cur.copy(savedModels = cur.savedModels + item, activeSavedModelId = item.id) }
                    profileName = ""
                },
                colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
            ) { Text(l10n.save) }
        }

        Spacer(Modifier.height(8.dp))
        settings.savedModels.forEach { profile ->
            val isActive = settings.activeSavedModelId == profile.id
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .animateContentSize()
                    .padding(vertical = 4.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(if (isActive) colors.accent.copy(alpha = 0.14f) else colors.surfaceElevated)
                    .border(0.7.dp, if (isActive) colors.accent.copy(alpha = 0.45f) else colors.cardBorder, RoundedCornerShape(10.dp))
                    .clickable {
                        vm.clearModelTestState()
                        vm.activateSavedProfile(profile)
                    }
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                        Text(profile.name, color = colors.textPrimary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        if (profile.isAutoFree) {
                            Text(
                                text = l10n.freeBadge,
                                color = colors.success,
                                fontSize = 9.sp,
                                fontWeight = FontWeight.Bold,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(6.dp))
                                    .background(colors.success.copy(alpha = 0.16f))
                                    .padding(horizontal = 5.dp, vertical = 1.dp),
                            )
                        }
                    }
                    Text("${profile.provider.displayName} • ${profile.modelId}", color = colors.textSecondary, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                IconButton(
                    onClick = {
                        editingProfile = profile
                        editProfName = profile.name
                        editProfModel = profile.modelId
                        editProfBase = profile.baseURL.orEmpty()
                    },
                    modifier = Modifier.size(30.dp),
                ) {
                    Icon(Icons.Outlined.Edit, l10n.editModel, tint = colors.accent, modifier = Modifier.size(16.dp))
                }
                IconButton(
                    onClick = {
                        vm.updateSettings { cur ->
                            cur.copy(
                                savedModels = cur.savedModels.filterNot { it.id == profile.id },
                                activeSavedModelId = if (cur.activeSavedModelId == profile.id) null else cur.activeSavedModelId,
                            )
                        }
                    },
                    modifier = Modifier.size(30.dp),
                ) {
                    Icon(Icons.Outlined.DeleteOutline, l10n.delete, tint = colors.danger, modifier = Modifier.size(17.dp))
                }
            }
        }
    }

    if (showModelSheet) {
        ModelPickerSheet(
            provider = provider,
            models = settings.modelsFor(provider),
            selectedModel = modelInput,
            l10n = l10n,
            onSelectAuto = {
                modelInput = ""
                vm.applyAutoFreeModel(provider)
                showModelSheet = false
            },
            onSelectModel = { id ->
                modelInput = id
                vm.clearModelTestState()
                vm.updateSettings { cur ->
                    cur.copy(activeSavedModelId = null, modelByProvider = cur.modelByProvider + (provider.rawValue to id))
                }
                showModelSheet = false
            },
            onDismiss = { showModelSheet = false },
        )
    }

    editingProfile?.let { profile ->
        AlertDialog(
            onDismissRequest = { editingProfile = null },
            containerColor = colors.surface.copy(alpha = 0.98f),
            title = { Text(l10n.editModel, color = colors.textPrimary, fontSize = 16.sp) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = editProfName,
                        onValueChange = { editProfName = it },
                        label = { Text(l10n.profileName) },
                        singleLine = true,
                        colors = settingsFieldColors(),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = editProfModel,
                        onValueChange = { editProfModel = it },
                        label = { Text(l10n.model) },
                        singleLine = true,
                        colors = settingsFieldColors(),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    if (profile.provider == AIProvider.CUSTOM || profile.provider == AIProvider.OLLAMA) {
                        OutlinedTextField(
                            value = editProfBase,
                            onValueChange = { editProfBase = it },
                            label = { Text(l10n.baseURL) },
                            singleLine = true,
                            colors = settingsFieldColors(),
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        val updated = profile.copy(
                            name = editProfName.trim().ifEmpty { profile.name },
                            modelId = editProfModel.trim().ifEmpty { profile.modelId },
                            baseURL = editProfBase.trim().ifEmpty { profile.baseURL },
                            isAutoFree = if (editProfModel.trim().isNotEmpty() && editProfModel.trim() != profile.modelId) false else profile.isAutoFree,
                        )
                        vm.updateSavedProfile(updated)
                        editingProfile = null
                    },
                ) { Text(l10n.save, color = colors.accent) }
            },
            dismissButton = {
                TextButton(onClick = { editingProfile = null }) { Text(l10n.cancel, color = colors.textSecondary) }
            },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ModelPickerSheet(
    provider: AIProvider,
    models: List<com.ritalai.app.core.model.ModelInfo>,
    selectedModel: String,
    l10n: L10n,
    onSelectAuto: () -> Unit,
    onSelectModel: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = LocalRitalColors.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    var query by remember { mutableStateOf("") }
    val filtered = remember(models, query) {
        val q = query.trim().lowercase()
        if (q.isEmpty()) models
        else models.filter { it.id.lowercase().contains(q) || it.displayName.lowercase().contains(q) }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.surface.copy(alpha = 0.98f),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .imePadding()
                .padding(horizontal = 16.dp)
                .padding(bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(
                text = "${provider.displayName} • ${l10n.model}",
                color = colors.textPrimary,
                fontSize = 17.sp,
                fontWeight = FontWeight.Bold,
            )
            OutlinedTextField(
                value = query,
                onValueChange = { query = it },
                placeholder = { Text(l10n.searchModels, fontSize = 13.sp, color = colors.textSecondary) },
                leadingIcon = { Icon(Icons.Outlined.Search, null, tint = colors.textSecondary) },
                singleLine = true,
                shape = RoundedCornerShape(14.dp),
                colors = settingsFieldColors(),
                modifier = Modifier.fillMaxWidth(),
            )
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(colors.accent.copy(alpha = 0.14f))
                    .border(0.8.dp, colors.accent.copy(alpha = 0.45f), RoundedCornerShape(12.dp))
                    .clickable(onClick = onSelectAuto)
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Outlined.AutoAwesome, null, tint = colors.accent, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(l10n.autoFreeModel, color = colors.accent, fontSize = 13.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                if (selectedModel.isBlank()) {
                    Icon(Icons.Outlined.Check, null, tint = colors.accent, modifier = Modifier.size(18.dp))
                }
            }
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 380.dp),
                verticalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                items(filtered, key = { it.id }) { m ->
                    val isSelected = m.id == selectedModel
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(11.dp))
                            .background(if (isSelected) colors.accent.copy(alpha = 0.14f) else colors.surfaceElevated)
                            .border(0.7.dp, if (isSelected) colors.accent.copy(alpha = 0.6f) else colors.cardBorder, RoundedCornerShape(11.dp))
                            .clickable { onSelectModel(m.id) }
                            .padding(horizontal = 12.dp, vertical = 9.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(
                                text = m.id,
                                color = colors.textPrimary,
                                fontSize = 12.5.sp,
                                fontFamily = FontFamily.Monospace,
                                fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Normal,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            if (m.displayName != m.id) {
                                Text(m.displayName, color = colors.textSecondary, fontSize = 10.5.sp, maxLines = 1)
                            }
                        }
                        if (m.id.lowercase().endsWith(":free")) {
                            Text(
                                text = l10n.freeBadge,
                                color = colors.success,
                                fontSize = 9.5.sp,
                                fontWeight = FontWeight.Bold,
                                modifier = Modifier
                                    .padding(end = 6.dp)
                                    .clip(RoundedCornerShape(6.dp))
                                    .background(colors.success.copy(alpha = 0.16f))
                                    .padding(horizontal = 6.dp, vertical = 2.dp),
                            )
                        }
                        if (isSelected) {
                            Icon(Icons.Outlined.Check, null, tint = colors.accent, modifier = Modifier.size(17.dp))
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun EnginesTab(settings: RitalSettings, ui: WorkbenchUiState, vm: MainViewModel, l10n: L10n) {
    val colors = LocalRitalColors.current
    var libreUrl by remember(settings.libreTranslateURL) { mutableStateOf(settings.libreTranslateURL) }

    SettingsSectionCard(l10n.defaultEngine) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            TranslationEngine.entries.forEach { eng ->
                val active = settings.translationEngine == eng
                Text(
                    text = l10n.engineTitle(eng),
                    color = if (active) colors.onAccent else colors.textPrimary,
                    fontSize = 12.5.sp,
                    fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(if (active) colors.accent else colors.surfaceElevated)
                        .clickable { vm.updateSettings { it.copy(translationEngine = eng) } }
                        .padding(horizontal = 12.dp, vertical = 7.dp),
                )
            }
        }
    }

    SettingsSectionCard(l10n.offlineModels) {
        Text(l10n.onDeviceNote, color = colors.textSecondary, fontSize = 11.5.sp)
        Spacer(Modifier.height(8.dp))
        val offlineLangs = listOf(
            TranslationLanguage.ARABIC,
            TranslationLanguage.ENGLISH,
            TranslationLanguage.FRENCH,
            TranslationLanguage.SPANISH,
            TranslationLanguage.GERMAN,
            TranslationLanguage.TURKISH,
            TranslationLanguage.ITALIAN,
            TranslationLanguage.RUSSIAN,
        )
        offlineLangs.forEach { lang ->
            val downloaded = lang.isoCode in ui.downloadedMlKitCodes
            val isDownloading = ui.downloadingMlKitCode == lang.isoCode
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 3.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(colors.surfaceElevated)
                    .padding(horizontal = 10.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = "${lang.flagEmoji} ${if (settings.uiLanguage == AppLanguage.ARABIC) lang.arabicName else lang.englishName}",
                    color = colors.textPrimary,
                    fontSize = 13.sp,
                )
                if (downloaded) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(l10n.downloaded, color = colors.success, fontSize = 11.5.sp, fontWeight = FontWeight.Bold)
                        IconButton(onClick = { vm.deleteMlKitModel(lang) }, modifier = Modifier.size(28.dp)) {
                            Icon(Icons.Outlined.DeleteOutline, null, tint = colors.danger, modifier = Modifier.size(16.dp))
                        }
                    }
                } else {
                    Text(
                        text = if (isDownloading) l10n.downloading else l10n.download,
                        color = colors.accent,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .clickable(enabled = !isDownloading) { vm.downloadMlKitModel(lang) }
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                    )
                }
            }
        }
    }

    SettingsSectionCard(l10n.enabledEngines) {
        TranslationEngine.entries.forEach { eng ->
            val enabled = eng in settings.enabledTranslationEngines
            Row(
                modifier = Modifier.fillMaxWidth().padding(vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(l10n.engineTitle(eng), color = colors.textPrimary, fontSize = 13.5.sp)
                Switch(
                    checked = enabled,
                    onCheckedChange = { checked ->
                        vm.updateSettings { cur ->
                            val next = if (checked) (cur.enabledTranslationEngines + eng).distinct()
                            else (cur.enabledTranslationEngines - eng).ifEmpty { listOf(TranslationEngine.GOOGLE_DIRECT) }
                            cur.copy(enabledTranslationEngines = next)
                        }
                    },
                    colors = SwitchDefaults.colors(checkedTrackColor = colors.accent),
                )
            }
        }
    }

    SettingsSectionCard(l10n.libreURL) {
        OutlinedTextField(
            value = libreUrl,
            onValueChange = {
                libreUrl = it
                vm.updateSettings { cur -> cur.copy(libreTranslateURL = it) }
            },
            singleLine = true,
            colors = settingsFieldColors(),
            modifier = Modifier.fillMaxWidth(),
        )
    }

    SettingsSectionCard(l10n.defaultTargetLang) {
        var showAllLangs by remember { mutableStateOf(false) }
        val previewLangs = remember(settings.pinnedTranslationLanguages, settings.defaultTranslateTarget) {
            (listOf(TranslationLanguage.AUTO, settings.defaultTranslateTarget) + settings.pinnedTranslationLanguages)
                .distinct()
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            previewLangs.forEach { lang ->
                val active = settings.defaultTranslateTarget == lang
                Text(
                    text = "${lang.flagEmoji} ${if (settings.uiLanguage == AppLanguage.ARABIC) lang.arabicName else lang.englishName}",
                    color = if (active) colors.onAccent else colors.textPrimary,
                    fontSize = 12.sp,
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(if (active) colors.accent else colors.surfaceElevated)
                        .clickable { vm.updateSettings { it.copy(defaultTranslateTarget = lang) } }
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                )
            }
            Text(
                text = l10n.allLanguages,
                color = colors.accent,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier
                    .clip(RoundedCornerShape(10.dp))
                    .background(colors.accent.copy(alpha = 0.14f))
                    .border(0.8.dp, colors.accent.copy(alpha = 0.45f), RoundedCornerShape(10.dp))
                    .clickable { showAllLangs = true }
                    .padding(horizontal = 10.dp, vertical = 6.dp),
            )
        }
        if (showAllLangs) {
            SmartLanguagePickerSheet(
                selected = settings.defaultTranslateTarget,
                pinned = settings.pinnedTranslationLanguages,
                uiLanguage = settings.uiLanguage,
                l10n = l10n,
                onSelect = { lang -> vm.updateSettings { it.copy(defaultTranslateTarget = lang) } },
                onTogglePin = { lang ->
                    vm.updateSettings { cur ->
                        val next = if (lang in cur.pinnedTranslationLanguages) cur.pinnedTranslationLanguages - lang
                        else cur.pinnedTranslationLanguages + lang
                        cur.copy(pinnedTranslationLanguages = next.ifEmpty { listOf(TranslationLanguage.AUTO) })
                    }
                },
                onDismiss = { showAllLangs = false },
            )
        }
    }
}

@Composable
private fun ServicesTab(settings: RitalSettings, ui: WorkbenchUiState, vm: MainViewModel, l10n: L10n) {
    val colors = LocalRitalColors.current
    val context = LocalContext.current
    val glossaries by vm.glossaries.collectAsState()
    val extensions by vm.extensions.collectAsState()

    val order = remember(settings.serviceOrder) {
        settings.serviceOrder.filter { it in WritingAction.customizableServices } +
            WritingAction.customizableServices.filterNot { it in settings.serviceOrder }
    }
    var editingAction by remember { mutableStateOf<WritingAction?>(null) }
    var editTitle by remember { mutableStateOf("") }
    var editPrompt by remember { mutableStateOf("") }

    var newTitle by remember { mutableStateOf("") }
    var newInstruction by remember { mutableStateOf("") }
    var newTerm by remember { mutableStateOf("") }
    var newDef by remember { mutableStateOf("") }
    var newExtName by remember { mutableStateOf("") }
    var newExtUrl by remember { mutableStateOf("") }

    val importGlossaryLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocument()
    ) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        runCatching {
            val name = queryFileName(context, uri) ?: "glossary.csv"
            val ext = name.substringAfterLast('.', "csv")
            val text = context.contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() }.orEmpty()
            vm.importGlossaryFromContent(text, ext)
        }
    }

    val exportGlossaryLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("text/csv")
    ) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        runCatching {
            val csv = vm.exportGlossaryCsv()
            context.contentResolver.openOutputStream(uri)?.use { it.write(csv.toByteArray()) }
        }
    }

    val importExtensionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocument()
    ) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        runCatching {
            val raw = context.contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() }.orEmpty()
            vm.importExtensionJson(raw)
        }
    }

    SettingsSectionCard(l10n.customizeServices) {
        order.forEachIndexed { idx, action ->
            val enabled = action !in settings.disabledServices
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 4.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(colors.surfaceElevated)
                    .padding(horizontal = 10.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = settings.customServiceTitles[action.rawValue]?.takeIf { it.isNotBlank() } ?: l10n.actionTitle(action),
                    color = colors.textPrimary,
                    fontSize = 13.5.sp,
                    modifier = Modifier.weight(1f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                IconButton(
                    onClick = {
                        editingAction = action
                        editTitle = settings.customServiceTitles[action.rawValue].orEmpty()
                        editPrompt = settings.customServicePrompts[action.rawValue].orEmpty()
                    },
                    modifier = Modifier.size(30.dp),
                ) { Icon(Icons.Outlined.Edit, null, tint = colors.accent, modifier = Modifier.size(16.dp)) }
                IconButton(
                    enabled = idx > 0,
                    onClick = {
                        val m = order.toMutableList()
                        val tmp = m[idx - 1]; m[idx - 1] = m[idx]; m[idx] = tmp
                        vm.updateSettings { it.copy(serviceOrder = m) }
                    },
                    modifier = Modifier.size(30.dp),
                ) { Icon(Icons.Outlined.ArrowUpward, null, tint = if (idx > 0) colors.textPrimary else colors.textSecondary.copy(0.3f), modifier = Modifier.size(16.dp)) }
                IconButton(
                    enabled = idx < order.lastIndex,
                    onClick = {
                        val m = order.toMutableList()
                        val tmp = m[idx + 1]; m[idx + 1] = m[idx]; m[idx] = tmp
                        vm.updateSettings { it.copy(serviceOrder = m) }
                    },
                    modifier = Modifier.size(30.dp),
                ) { Icon(Icons.Outlined.ArrowDownward, null, tint = if (idx < order.lastIndex) colors.textPrimary else colors.textSecondary.copy(0.3f), modifier = Modifier.size(16.dp)) }
                Switch(
                    checked = enabled,
                    onCheckedChange = { checked ->
                        vm.updateSettings { cur ->
                            val next = if (checked) cur.disabledServices - action else cur.disabledServices + action
                            cur.copy(disabledServices = next)
                        }
                    },
                    colors = SwitchDefaults.colors(checkedTrackColor = colors.accent),
                )
            }
        }
        Spacer(Modifier.height(6.dp))
        OutlinedButton(
            onClick = {
                vm.updateSettings {
                    it.copy(
                        serviceOrder = WritingAction.customizableServices,
                        disabledServices = emptySet(),
                        customServiceTitles = emptyMap(),
                        customServicePrompts = emptyMap(),
                    )
                }
            },
            modifier = Modifier.fillMaxWidth(),
        ) { Text(l10n.reset) }
    }

    SettingsSectionCard(l10n.glossariesTitle) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
            OutlinedButton(
                onClick = { importGlossaryLauncher.launch(arrayOf("*/*")) },
                modifier = Modifier.weight(1f),
            ) {
                Icon(Icons.Outlined.Upload, null, modifier = Modifier.size(15.dp))
                Spacer(Modifier.width(4.dp))
                Text(l10n.importGlossary, fontSize = 11.sp, maxLines = 1)
            }
            OutlinedButton(
                onClick = { exportGlossaryLauncher.launch("rital-glossary.csv") },
                enabled = glossaries.isNotEmpty(),
                modifier = Modifier.weight(1f),
            ) {
                Icon(Icons.Outlined.Download, null, modifier = Modifier.size(15.dp))
                Spacer(Modifier.width(4.dp))
                Text(l10n.exportGlossary, fontSize = 11.sp, maxLines = 1)
            }
        }
        ui.glossaryStatus?.let {
            Text(it, color = colors.accent, fontSize = 11.5.sp, modifier = Modifier.padding(top = 4.dp))
        }
        Spacer(Modifier.height(8.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = newTerm,
                onValueChange = { newTerm = it },
                placeholder = { Text(l10n.termLabel, fontSize = 11.5.sp) },
                singleLine = true,
                colors = settingsFieldColors(),
                modifier = Modifier.weight(0.9f),
            )
            OutlinedTextField(
                value = newDef,
                onValueChange = { newDef = it },
                placeholder = { Text(l10n.definitionLabel, fontSize = 11.5.sp) },
                singleLine = true,
                colors = settingsFieldColors(),
                modifier = Modifier.weight(1.3f),
            )
            Button(
                onClick = {
                    vm.addGlossaryEntry(newTerm, newDef)
                    newTerm = ""; newDef = ""
                },
                colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
            ) { Text("+") }
        }
        var showAllGlossaries by remember { mutableStateOf(false) }
        val displayedGlossaries = if (showAllGlossaries) glossaries else glossaries.take(20)
        displayedGlossaries.forEach { entry ->
            Row(modifier = Modifier.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(entry.term, color = colors.textPrimary, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
                    Text(entry.definition, color = colors.textSecondary, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                IconButton(onClick = { vm.deleteGlossaryEntry(entry.id) }, modifier = Modifier.size(28.dp)) {
                    Icon(Icons.Outlined.DeleteOutline, null, tint = colors.danger, modifier = Modifier.size(16.dp))
                }
            }
        }
        if (glossaries.size > 20) {
            TextButton(onClick = { showAllGlossaries = !showAllGlossaries }) {
                Text(
                    text = if (showAllGlossaries) l10n.close else "+${glossaries.size - 20}",
                    color = colors.accent,
                )
            }
        }
    }

    SettingsSectionCard(l10n.extensionsTitle) {
        OutlinedButton(
            onClick = { importExtensionLauncher.launch(arrayOf("*/*")) },
            modifier = Modifier.fillMaxWidth(),
        ) {
            Icon(Icons.Outlined.Upload, null, modifier = Modifier.size(15.dp))
            Spacer(Modifier.width(6.dp))
            Text(l10n.importExtension, fontSize = 12.sp)
        }
        Spacer(Modifier.height(6.dp))
        OutlinedTextField(
            value = newExtName,
            onValueChange = { newExtName = it },
            label = { Text(l10n.extName) },
            singleLine = true,
            colors = settingsFieldColors(),
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(6.dp))
        OutlinedTextField(
            value = newExtUrl,
            onValueChange = { newExtUrl = it },
            label = { Text(l10n.extEndpoint) },
            singleLine = true,
            colors = settingsFieldColors(),
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(6.dp))
        Button(
            onClick = {
                vm.addExtension(newExtName, newExtUrl)
                newExtName = ""; newExtUrl = ""
            },
            colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
            modifier = Modifier.fillMaxWidth(),
        ) { Text(l10n.add) }

        extensions.forEach { ext ->
            Row(
                modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text(ext.name, color = colors.textPrimary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                    Text(ext.endpoint, color = colors.textSecondary, fontSize = 10.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Switch(
                    checked = ext.isEnabled,
                    onCheckedChange = { vm.toggleExtension(ext.id, it) },
                    colors = SwitchDefaults.colors(checkedTrackColor = colors.accent),
                )
                IconButton(onClick = { vm.deleteExtension(ext.id) }, modifier = Modifier.size(28.dp)) {
                    Icon(Icons.Outlined.DeleteOutline, null, tint = colors.danger, modifier = Modifier.size(16.dp))
                }
            }
        }
    }

    SettingsSectionCard(l10n.customPrompts) {
        OutlinedTextField(
            value = newTitle,
            onValueChange = { newTitle = it },
            label = { Text(l10n.promptTitle) },
            singleLine = true,
            colors = settingsFieldColors(),
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(6.dp))
        OutlinedTextField(
            value = newInstruction,
            onValueChange = { newInstruction = it },
            label = { Text(l10n.promptInstruction) },
            minLines = 2,
            colors = settingsFieldColors(),
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(8.dp))
        Button(
            onClick = {
                if (newTitle.isNotBlank() && newInstruction.isNotBlank()) {
                    val prompt = CustomPrompt(title = newTitle.trim(), instruction = newInstruction.trim())
                    vm.updateSettings { cur -> cur.copy(customPrompts = cur.customPrompts + prompt) }
                    newTitle = ""; newInstruction = ""
                }
            },
            colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
            modifier = Modifier.fillMaxWidth(),
        ) { Text(l10n.addCustomPrompt) }

        settings.customPrompts.forEach { cp ->
            Row(
                modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text(cp.title, color = colors.textPrimary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                    Text(cp.instruction, color = colors.textSecondary, fontSize = 11.sp, maxLines = 2)
                }
                IconButton(onClick = { vm.updateSettings { cur -> cur.copy(customPrompts = cur.customPrompts.filterNot { it.id == cp.id }) } }) {
                    Icon(Icons.Outlined.DeleteOutline, null, tint = colors.danger, modifier = Modifier.size(18.dp))
                }
            }
        }
    }

    editingAction?.let { action ->
        AlertDialog(
            onDismissRequest = { editingAction = null },
            containerColor = colors.surface.copy(alpha = 0.98f),
            title = { Text("${l10n.editService}: ${l10n.actionTitle(action)}", color = colors.textPrimary, fontSize = 16.sp) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = editTitle,
                        onValueChange = { editTitle = it },
                        label = { Text(l10n.serviceTitle) },
                        singleLine = true,
                        colors = settingsFieldColors(),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = editPrompt,
                        onValueChange = { editPrompt = it },
                        label = { Text(l10n.servicePrompt) },
                        minLines = 3,
                        colors = settingsFieldColors(),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        vm.updateSettings { cur ->
                            val nextTitles = cur.customServiceTitles.toMutableMap()
                            if (editTitle.isBlank()) nextTitles.remove(action.rawValue) else nextTitles[action.rawValue] = editTitle.trim()
                            val nextPrompts = cur.customServicePrompts.toMutableMap()
                            if (editPrompt.isBlank()) nextPrompts.remove(action.rawValue) else nextPrompts[action.rawValue] = editPrompt.trim()
                            cur.copy(customServiceTitles = nextTitles, customServicePrompts = nextPrompts)
                        }
                        editingAction = null
                    },
                ) { Text(l10n.save, color = colors.accent) }
            },
            dismissButton = {
                TextButton(onClick = { editingAction = null }) { Text(l10n.cancel, color = colors.textSecondary) }
            },
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun AppearanceTab(settings: RitalSettings, vm: MainViewModel, l10n: L10n) {
    val colors = LocalRitalColors.current

    SettingsSectionCard(l10n.uiLanguage) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            AppLanguage.entries.forEach { lang ->
                val active = settings.uiLanguage == lang
                Text(
                    text = lang.displayName,
                    color = if (active) colors.onAccent else colors.textPrimary,
                    fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(12.dp))
                        .background(if (active) colors.accent else colors.surfaceElevated)
                        .clickable { vm.updateSettings { it.copy(uiLanguage = lang) } }
                        .padding(vertical = 10.dp),
                    textAlign = TextAlign.Center,
                )
            }
        }
    }

    SettingsSectionCard(l10n.appearanceMode) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            AppearanceMode.entries.forEach { mode ->
                val active = settings.appearanceMode == mode
                Text(
                    text = l10n.appearanceTitle(mode),
                    color = if (active) colors.onAccent else colors.textPrimary,
                    fontSize = 12.sp,
                    fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(10.dp))
                        .background(if (active) colors.accent else colors.surfaceElevated)
                        .clickable { vm.updateSettings { it.copy(appearanceMode = mode) } }
                        .padding(vertical = 9.dp),
                    textAlign = TextAlign.Center,
                )
            }
        }
    }

    SettingsSectionCard(l10n.accentTheme) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            AccentTheme.entries.forEach { theme ->
                val active = settings.accentTheme == theme
                val swatch = if (theme == AccentTheme.CUSTOM) {
                    Color(settings.customAccentRGB.r, settings.customAccentRGB.g, settings.customAccentRGB.b)
                } else {
                    Color(theme.primaryRGB.r, theme.primaryRGB.g, theme.primaryRGB.b)
                }
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(colors.surfaceElevated)
                        .border(if (active) 1.5.dp else 0.7.dp, if (active) colors.accent else colors.cardBorder, RoundedCornerShape(10.dp))
                        .clickable { vm.updateSettings { it.copy(accentTheme = theme) } }
                        .padding(horizontal = 9.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(Modifier.size(14.dp).clip(CircleShape).background(swatch).border(0.7.dp, Color.White.copy(0.3f), CircleShape))
                    Spacer(Modifier.width(6.dp))
                    Text(l10n.accentTitle(theme), color = colors.textPrimary, fontSize = 11.5.sp)
                }
            }
        }

        if (settings.accentTheme == AccentTheme.CUSTOM) {
            Spacer(Modifier.height(10.dp))
            var rVal by remember(settings.customAccentRGB.r) { mutableStateOf(settings.customAccentRGB.r) }
            var gVal by remember(settings.customAccentRGB.g) { mutableStateOf(settings.customAccentRGB.g) }
            var bVal by remember(settings.customAccentRGB.b) { mutableStateOf(settings.customAccentRGB.b) }
            Text("R", color = colors.textSecondary, fontSize = 11.sp)
            Slider(
                value = rVal,
                onValueChange = { rVal = it },
                onValueChangeFinished = { vm.updateSettings { it.copy(customAccentRGB = RGBColor(rVal, gVal, bVal)) } },
                colors = SliderDefaults.colors(thumbColor = Color.Red, activeTrackColor = Color.Red),
            )
            Text("G", color = colors.textSecondary, fontSize = 11.sp)
            Slider(
                value = gVal,
                onValueChange = { gVal = it },
                onValueChangeFinished = { vm.updateSettings { it.copy(customAccentRGB = RGBColor(rVal, gVal, bVal)) } },
                colors = SliderDefaults.colors(thumbColor = Color.Green, activeTrackColor = Color.Green),
            )
            Text("B", color = colors.textSecondary, fontSize = 11.sp)
            Slider(
                value = bVal,
                onValueChange = { bVal = it },
                onValueChangeFinished = { vm.updateSettings { it.copy(customAccentRGB = RGBColor(rVal, gVal, bVal)) } },
                colors = SliderDefaults.colors(thumbColor = Color.Blue, activeTrackColor = Color.Blue),
            )
        }
    }

    SettingsSectionCard(l10n.glassStyle) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            GlassStyle.entries.forEach { g ->
                val active = settings.glassStyle == g
                Text(
                    text = l10n.glassTitle(g),
                    color = if (active) colors.onAccent else colors.textPrimary,
                    fontSize = 12.sp,
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(if (active) colors.accent else colors.surfaceElevated)
                        .clickable { vm.updateSettings { it.copy(glassStyle = g) } }
                        .padding(horizontal = 12.dp, vertical = 7.dp),
                )
            }
        }
    }

    SettingsSectionCard(l10n.livePreview) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            RitalLogo(size = 42.dp, accentColor = colors.accent)
            Column {
                Text("RitalAI • OLED Obsidian", color = colors.textPrimary, fontSize = 14.sp, fontWeight = FontWeight.Bold)
                Text(l10n.batteryFriendlyNote, color = colors.textSecondary, fontSize = 11.5.sp)
            }
        }
    }
}

@Composable
private fun SystemTab(settings: RitalSettings, ui: WorkbenchUiState, vm: MainViewModel, l10n: L10n) {
    val colors = LocalRitalColors.current
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    var hasOverlay by remember { mutableStateOf(SystemHelpers.canDrawOverlays(context)) }
    var a11yEnabled by remember { mutableStateOf(RitalAccessibilityService.isEnabled(context)) }
    var updateNote by remember { mutableStateOf<String?>(null) }
    val apkState by ApkUpdater.state.collectAsState()
    val notificationPermission = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { /* optional: the install button below works without it */ }

    DisposableEffect(lifecycleOwner, context) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                hasOverlay = SystemHelpers.canDrawOverlays(context)
                a11yEnabled = RitalAccessibilityService.isEnabled(context)
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    SettingsSectionCard(l10n.bubbleTitle) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(l10n.overlayPermission, color = colors.textPrimary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            if (hasOverlay) {
                Text(l10n.granted, color = colors.success, fontSize = 12.sp, fontWeight = FontWeight.Bold)
            } else {
                OutlinedButton(onClick = { SystemHelpers.openOverlaySettings(context) }) {
                    Text(l10n.grantPermission, fontSize = 12.sp)
                }
            }
        }
        Spacer(Modifier.height(6.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(l10n.showBubble, color = colors.textPrimary, fontSize = 13.5.sp)
            Switch(
                checked = settings.showFloatingBubble && hasOverlay,
                onCheckedChange = { checked ->
                    if (checked && !hasOverlay) {
                        SystemHelpers.openOverlaySettings(context)
                    } else {
                        vm.setFloatingBubbleEnabled(checked)
                    }
                },
                colors = SwitchDefaults.colors(checkedTrackColor = colors.accent),
            )
        }
        Spacer(Modifier.height(6.dp))
        Text(l10n.bubbleEdge, color = colors.textSecondary, fontSize = 12.sp)
        Spacer(Modifier.height(4.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            BubbleEdge.entries.forEach { edge ->
                val active = settings.bubbleEdge == edge
                Text(
                    text = if (edge == BubbleEdge.LEFT) l10n.edgeLeft else l10n.edgeRight,
                    color = if (active) colors.onAccent else colors.textPrimary,
                    fontSize = 12.sp,
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(10.dp))
                        .background(if (active) colors.accent else colors.surfaceElevated)
                        .clickable { vm.updateSettings { it.copy(bubbleEdge = edge) } }
                        .padding(vertical = 7.dp),
                    textAlign = TextAlign.Center,
                )
            }
        }
        var bubbleRatioDraft by remember(settings.bubbleVerticalRatio) { mutableStateOf(settings.bubbleVerticalRatio) }
        var bubbleOpacityDraft by remember(settings.bubbleIdleOpacity) { mutableStateOf(settings.bubbleIdleOpacity) }
        Spacer(Modifier.height(8.dp))
        Text("${l10n.bubblePosition}: ${(bubbleRatioDraft * 100).toInt()}%", color = colors.textSecondary, fontSize = 11.5.sp)
        Slider(
            value = bubbleRatioDraft,
            onValueChange = { bubbleRatioDraft = it },
            onValueChangeFinished = { vm.updateSettings { it.copy(bubbleVerticalRatio = bubbleRatioDraft) } },
            valueRange = 0.12f..0.88f,
            colors = SliderDefaults.colors(thumbColor = colors.accent, activeTrackColor = colors.accent),
        )
        Text("${l10n.bubbleIdleOpacity}: ${(bubbleOpacityDraft * 100).toInt()}%", color = colors.textSecondary, fontSize = 11.5.sp)
        Slider(
            value = bubbleOpacityDraft,
            onValueChange = { bubbleOpacityDraft = it },
            onValueChangeFinished = { vm.updateSettings { it.copy(bubbleIdleOpacity = bubbleOpacityDraft) } },
            valueRange = 0.25f..1.0f,
            colors = SliderDefaults.colors(thumbColor = colors.accent, activeTrackColor = colors.accent),
        )
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(l10n.startOnBoot, color = colors.textSecondary, fontSize = 13.sp)
            Switch(
                checked = settings.startBubbleOnBoot,
                onCheckedChange = { checked -> vm.updateSettings { it.copy(startBubbleOnBoot = checked) } },
                colors = SwitchDefaults.colors(checkedTrackColor = colors.accent),
            )
        }
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
                Text(l10n.dragToSelectLabel, color = colors.textPrimary, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                Text(l10n.dragToSelectHint, color = colors.textSecondary, fontSize = 11.sp)
            }
            Switch(
                checked = settings.dragBubbleToSelectText,
                onCheckedChange = { checked -> vm.updateSettings { it.copy(dragBubbleToSelectText = checked) } },
                colors = SwitchDefaults.colors(checkedTrackColor = colors.accent),
            )
        }
        Spacer(Modifier.height(4.dp))
        Text(l10n.bubblePhase2Note, color = colors.textSecondary, fontSize = 11.sp)
    }

    SettingsSectionCard(l10n.accessibilityTitle) {
        Text(l10n.accessibilityHint, color = colors.textSecondary, fontSize = 12.sp)
        Spacer(Modifier.height(8.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = if (a11yEnabled) l10n.enabledLabel else l10n.disabledLabel,
                color = if (a11yEnabled) colors.success else colors.textSecondary,
                fontSize = 12.5.sp,
                fontWeight = FontWeight.Bold,
            )
            OutlinedButton(onClick = { RitalAccessibilityService.openSettings(context) }) {
                Text(l10n.openSettings, fontSize = 12.sp)
            }
        }
    }

    SettingsSectionCard(l10n.systemIntegration) {
        Text(l10n.processTextInfo, color = colors.textPrimary, fontSize = 13.sp)
        Spacer(Modifier.height(6.dp))
        Text(l10n.quickTileInfo, color = colors.textSecondary, fontSize = 12.5.sp)
    }

    SettingsSectionCard(l10n.updatesTitle) {
        Text("${l10n.versionLabel}: v${BuildConfig.VERSION_NAME}", color = colors.textPrimary, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.height(6.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(l10n.autoCheckUpdates, color = colors.textSecondary, fontSize = 13.sp)
            Switch(
                checked = settings.autoCheckUpdates,
                onCheckedChange = { checked -> vm.updateSettings { it.copy(autoCheckUpdates = checked) } },
                colors = SwitchDefaults.colors(checkedTrackColor = colors.accent),
            )
        }
        Spacer(Modifier.height(8.dp))
        Button(
            onClick = { vm.checkForUpdates(BuildConfig.VERSION_NAME) },
            enabled = !ui.isCheckingUpdate,
            colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
            modifier = Modifier.fillMaxWidth(),
        ) {
            Text(if (ui.isCheckingUpdate) l10n.checking else l10n.checkNow)
        }
        when (apkState) {
            ApkUpdateState.Idle -> Unit
            ApkUpdateState.Downloading -> UpdateStatusText(l10n.downloading, colors.accent)
            ApkUpdateState.Failed -> UpdateStatusText(l10n.updateDownloadFailed, colors.danger)
            ApkUpdateState.Rejected -> UpdateStatusText(l10n.updateRejected, colors.danger)
            ApkUpdateState.Ready -> {
                UpdateStatusText(l10n.updateReady, colors.success)
                Button(
                    onClick = {
                        if (!ApkUpdater.canInstallPackages(context)) {
                            ApkUpdater.openInstallPermissionSettings(context)
                        } else {
                            ApkUpdater.install(context)
                        }
                    },
                    colors = ButtonDefaults.buttonColors(containerColor = colors.success, contentColor = Color.White),
                    modifier = Modifier.fillMaxWidth().padding(top = 6.dp),
                ) { Text(l10n.installNow) }
            }
        }
        ui.latestRelease?.let { rel ->
            Spacer(Modifier.height(8.dp))
            Text("${l10n.updateAvailable}: ${rel.tagName}", color = colors.success, fontSize = 13.sp, fontWeight = FontWeight.Bold)
            val apkUrl = rel.apkDownloadUrl
            if (apkUrl != null && apkState != ApkUpdateState.Ready && apkState != ApkUpdateState.Downloading) {
                Button(
                    onClick = {
                        if (!ApkUpdater.canInstallPackages(context)) {
                            updateNote = l10n.installPermissionNote
                            ApkUpdater.openInstallPermissionSettings(context)
                        } else {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
                                PackageManager.PERMISSION_GRANTED
                            ) {
                                runCatching { notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS) }
                            }
                            val started = ApkUpdater.downloadAndInstall(context, apkUrl, rel.tagName, rel.apkSha256) >= 0L
                            updateNote = if (started) null else l10n.updateDownloadFailed
                        }
                    },
                    colors = ButtonDefaults.buttonColors(containerColor = colors.success, contentColor = Color.White),
                    modifier = Modifier.fillMaxWidth().padding(top = 6.dp),
                ) { Text(l10n.downloadAndInstall) }
            }
            OutlinedButton(
                onClick = { SystemHelpers.openUrl(context, apkUrl ?: rel.htmlUrl) },
                modifier = Modifier.fillMaxWidth().padding(top = 6.dp),
            ) { Text(l10n.openRelease) }
            updateNote?.let { Text(it, color = colors.accent, fontSize = 11.5.sp, modifier = Modifier.padding(top = 4.dp)) }
        } ?: run {
            if (ui.updateStatus == "latest") {
                Spacer(Modifier.height(6.dp))
                Text(l10n.upToDate, color = colors.success, fontSize = 12.5.sp)
            } else if (!ui.updateStatus.isNullOrBlank()) {
                Spacer(Modifier.height(6.dp))
                Text(ui.updateStatus, color = colors.danger, fontSize = 12.sp)
            }
        }
    }
}

@Composable
private fun UpdateStatusText(text: String, color: Color) {
    Text(text, color = color, fontSize = 12.5.sp, modifier = Modifier.padding(top = 8.dp))
}

private fun queryFileName(context: android.content.Context, uri: Uri): String? {
    return context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
        if (c.moveToFirst()) c.getString(0) else null
    }
}

@Composable
internal fun SettingsSectionCard(title: String, content: @Composable () -> Unit) {
    val colors = LocalRitalColors.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(18.dp))
            .background(colors.surface)
            .border(0.9.dp, colors.cardBorder, RoundedCornerShape(18.dp))
            .padding(14.dp),
    ) {
        Text(title, color = colors.accent, fontSize = 12.5.sp, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(10.dp))
        content()
    }
}

@Composable
internal fun settingsFieldColors() = OutlinedTextFieldDefaults.colors(
    focusedBorderColor = LocalRitalColors.current.accent,
    unfocusedBorderColor = LocalRitalColors.current.cardBorder,
    focusedTextColor = LocalRitalColors.current.textPrimary,
    unfocusedTextColor = LocalRitalColors.current.textPrimary,
    focusedLabelColor = LocalRitalColors.current.accent,
    unfocusedLabelColor = LocalRitalColors.current.textSecondary,
)
