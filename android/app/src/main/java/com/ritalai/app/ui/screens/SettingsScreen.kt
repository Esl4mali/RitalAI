package com.ritalai.app.ui.screens

import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ArrowDownward
import androidx.compose.material.icons.outlined.ArrowUpward
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.Download
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.OpenInNew
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Upload
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.BuildConfig
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.AccentTheme
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.AppearanceMode
import com.ritalai.app.core.model.BubbleEdge
import com.ritalai.app.core.model.CustomPrompt
import com.ritalai.app.core.model.GlassStyle
import com.ritalai.app.core.model.RGBColor
import com.ritalai.app.core.model.SavedModelProfile
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.ApkUpdater
import com.ritalai.app.system.RitalAccessibilityService
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.WorkbenchUiState
import com.ritalai.app.ui.components.RitalLogo
import com.ritalai.app.ui.theme.LocalRitalColors

@Composable
fun SettingsScreen(
    settings: RitalSettings,
    ui: WorkbenchUiState,
    vm: MainViewModel,
    l10n: L10n,
    initialTab: Int = 0,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    var tab by remember(initialTab) { mutableStateOf(initialTab) }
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
                Text(
                    text = label,
                    color = if (active) colors.onAccent else colors.textSecondary,
                    fontSize = 12.5.sp,
                    fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
                    modifier = Modifier
                        .clip(RoundedCornerShape(12.dp))
                        .background(if (active) colors.accent else colors.surfaceElevated)
                        .clickable { tab = idx }
                        .padding(horizontal = 12.dp, vertical = 7.dp),
                )
            }
        }

        Spacer(Modifier.height(12.dp))
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            when (tab) {
                0 -> ProvidersTab(settings, ui, vm, l10n)
                1 -> EnginesTab(settings, ui, vm, l10n)
                2 -> ServicesTab(settings, ui, vm, l10n)
                3 -> AppearanceTab(settings, vm, l10n)
                4 -> SystemTab(settings, ui, vm, l10n)
            }
            Spacer(Modifier.height(88.dp))
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ProvidersTab(settings: RitalSettings, ui: WorkbenchUiState, vm: MainViewModel, l10n: L10n) {
    val colors = LocalRitalColors.current
    val context = LocalContext.current
    val provider = settings.selectedProvider

    var apiKeyText by remember(provider) { mutableStateOf(vm.getApiKey(provider)) }
    var modelInput by remember(provider, settings.modelByProvider) { mutableStateOf(settings.activeModelFor(provider)) }
    var modelSearch by remember { mutableStateOf("") }
    var baseInput by remember(provider, settings.customBaseURL, settings.ollamaBaseURL) { mutableStateOf(settings.baseUrlFor(provider)) }
    var showModelMenu by remember { mutableStateOf(false) }
    var profileName by remember { mutableStateOf("") }

    SectionCard(l10n.provider) {
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            AIProvider.entries.forEach { p ->
                val selected = p == provider
                val brand = Color(p.brandHex)
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(if (selected) brand.copy(alpha = 0.22f) else colors.surfaceElevated)
                        .border(0.9.dp, if (selected) brand else colors.cardBorder, RoundedCornerShape(10.dp))
                        .clickable { vm.updateSettings { it.copy(selectedProvider = p) } }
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

    SectionCard(provider.displayName) {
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
            },
            label = { Text(l10n.apiKey) },
            supportingText = { Text(l10n.encryptedHint, fontSize = 11.sp, color = colors.textSecondary) },
            visualTransformation = PasswordVisualTransformation(),
            singleLine = true,
            colors = fieldColors(),
            modifier = Modifier.fillMaxWidth(),
        )

        if (provider == AIProvider.CUSTOM || provider == AIProvider.OLLAMA) {
            Spacer(Modifier.height(8.dp))
            OutlinedTextField(
                value = baseInput,
                onValueChange = {
                    baseInput = it
                    vm.updateSettings { cur ->
                        if (provider == AIProvider.CUSTOM) cur.copy(customBaseURL = it) else cur.copy(ollamaBaseURL = it)
                    }
                },
                label = { Text(l10n.baseURL) },
                singleLine = true,
                colors = fieldColors(),
                modifier = Modifier.fillMaxWidth(),
            )
        }

        Spacer(Modifier.height(8.dp))
        Box {
            OutlinedTextField(
                value = modelInput,
                onValueChange = {
                    modelInput = it
                    vm.updateSettings { cur -> cur.copy(modelByProvider = cur.modelByProvider + (provider.rawValue to it)) }
                },
                label = { Text(l10n.model) },
                singleLine = true,
                colors = fieldColors(),
                trailingIcon = {
                    IconButton(onClick = { showModelMenu = true }) {
                        Icon(Icons.Outlined.ArrowDownward, null, tint = colors.accent)
                    }
                },
                modifier = Modifier.fillMaxWidth(),
            )
            DropdownMenu(expanded = showModelMenu, onDismissRequest = { showModelMenu = false }) {
                OutlinedTextField(
                    value = modelSearch,
                    onValueChange = { modelSearch = it },
                    placeholder = { Text(l10n.searchModels, fontSize = 12.sp) },
                    singleLine = true,
                    colors = fieldColors(),
                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                )
                settings.modelsFor(provider)
                    .filter { modelSearch.isBlank() || it.id.contains(modelSearch, ignoreCase = true) }
                    .take(40)
                    .forEach { m ->
                        DropdownMenuItem(
                            text = { Text(m.id, fontSize = 12.5.sp) },
                            onClick = {
                                modelInput = m.id
                                modelSearch = ""
                                showModelMenu = false
                                vm.updateSettings { cur -> cur.copy(modelByProvider = cur.modelByProvider + (provider.rawValue to m.id)) }
                            },
                        )
                    }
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
                Text(if (ui.isFetchingModels) l10n.fetchingModels else l10n.fetchModels, fontSize = 11.5.sp)
            }
            Button(
                onClick = { vm.applyAutoFreeModel(provider) },
                colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
                modifier = Modifier.weight(1f),
            ) {
                Icon(Icons.Outlined.AutoAwesome, null, modifier = Modifier.size(15.dp))
                Spacer(Modifier.width(4.dp))
                Text(l10n.autoFreeModel, fontSize = 11.sp, maxLines = 1)
            }
        }
        ui.modelsStatus?.let {
            Spacer(Modifier.height(4.dp))
            Text(it, color = colors.accent, fontSize = 11.5.sp)
        }
    }

    SectionCard(l10n.savedModels) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = profileName,
                onValueChange = { profileName = it },
                placeholder = { Text(l10n.profileName, fontSize = 12.sp) },
                singleLine = true,
                colors = fieldColors(),
                modifier = Modifier.weight(1f),
            )
            Button(
                onClick = {
                    val label = profileName.trim().ifEmpty { "${provider.displayName} (${modelInput.take(18)})" }
                    val item = SavedModelProfile(
                        name = label,
                        provider = provider,
                        modelId = modelInput.ifBlank { provider.defaultModel },
                        baseURL = if (provider == AIProvider.CUSTOM || provider == AIProvider.OLLAMA) baseInput else null,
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
                    .padding(vertical = 4.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(if (isActive) colors.accent.copy(alpha = 0.14f) else colors.surfaceElevated)
                    .clickable { vm.activateSavedProfile(profile) }
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(profile.name, color = colors.textPrimary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                    Text("${profile.provider.displayName} • ${profile.modelId}", color = colors.textSecondary, fontSize = 11.sp)
                }
                IconButton(
                    onClick = { vm.updateSettings { cur -> cur.copy(savedModels = cur.savedModels.filterNot { it.id == profile.id }) } },
                    modifier = Modifier.size(30.dp),
                ) {
                    Icon(Icons.Outlined.DeleteOutline, null, tint = colors.danger, modifier = Modifier.size(17.dp))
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

    SectionCard(l10n.defaultEngine) {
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

    SectionCard(l10n.offlineModels) {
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

    SectionCard(l10n.enabledEngines) {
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

    SectionCard(l10n.libreURL) {
        OutlinedTextField(
            value = libreUrl,
            onValueChange = {
                libreUrl = it
                vm.updateSettings { cur -> cur.copy(libreTranslateURL = it) }
            },
            singleLine = true,
            colors = fieldColors(),
            modifier = Modifier.fillMaxWidth(),
        )
    }

    SectionCard(l10n.defaultTargetLang) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            TranslationLanguage.entries.take(12).forEach { lang ->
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

    SectionCard(l10n.customizeServices) {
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

    SectionCard(l10n.glossariesTitle) {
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
                colors = fieldColors(),
                modifier = Modifier.weight(0.9f),
            )
            OutlinedTextField(
                value = newDef,
                onValueChange = { newDef = it },
                placeholder = { Text(l10n.definitionLabel, fontSize = 11.5.sp) },
                singleLine = true,
                colors = fieldColors(),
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
        glossaries.take(20).forEach { entry ->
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
    }

    SectionCard(l10n.extensionsTitle) {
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
            colors = fieldColors(),
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(6.dp))
        OutlinedTextField(
            value = newExtUrl,
            onValueChange = { newExtUrl = it },
            label = { Text(l10n.extEndpoint) },
            singleLine = true,
            colors = fieldColors(),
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

    SectionCard(l10n.customPrompts) {
        OutlinedTextField(
            value = newTitle,
            onValueChange = { newTitle = it },
            label = { Text(l10n.promptTitle) },
            singleLine = true,
            colors = fieldColors(),
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(6.dp))
        OutlinedTextField(
            value = newInstruction,
            onValueChange = { newInstruction = it },
            label = { Text(l10n.promptInstruction) },
            minLines = 2,
            colors = fieldColors(),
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
                        colors = fieldColors(),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = editPrompt,
                        onValueChange = { editPrompt = it },
                        label = { Text(l10n.servicePrompt) },
                        minLines = 3,
                        colors = fieldColors(),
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

    SectionCard(l10n.uiLanguage) {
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

    SectionCard(l10n.appearanceMode) {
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

    SectionCard(l10n.accentTheme) {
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
            val c = settings.customAccentRGB
            Text("R", color = colors.textSecondary, fontSize = 11.sp)
            Slider(value = c.r, onValueChange = { r -> vm.updateSettings { it.copy(customAccentRGB = RGBColor(r, c.g, c.b)) } }, colors = SliderDefaults.colors(thumbColor = Color.Red, activeTrackColor = Color.Red))
            Text("G", color = colors.textSecondary, fontSize = 11.sp)
            Slider(value = c.g, onValueChange = { g -> vm.updateSettings { it.copy(customAccentRGB = RGBColor(c.r, g, c.b)) } }, colors = SliderDefaults.colors(thumbColor = Color.Green, activeTrackColor = Color.Green))
            Text("B", color = colors.textSecondary, fontSize = 11.sp)
            Slider(value = c.b, onValueChange = { b -> vm.updateSettings { it.copy(customAccentRGB = RGBColor(c.r, c.g, b)) } }, colors = SliderDefaults.colors(thumbColor = Color.Blue, activeTrackColor = Color.Blue))
        }
    }

    SectionCard(l10n.glassStyle) {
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

    SectionCard(l10n.livePreview) {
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
    val hasOverlay = SystemHelpers.canDrawOverlays(context)
    val a11yEnabled = RitalAccessibilityService.isEnabled(context)
    var updateNote by remember { mutableStateOf<String?>(null) }

    SectionCard(l10n.bubbleTitle) {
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
        Spacer(Modifier.height(8.dp))
        Text("${l10n.bubblePosition}: ${(settings.bubbleVerticalRatio * 100).toInt()}%", color = colors.textSecondary, fontSize = 11.5.sp)
        Slider(
            value = settings.bubbleVerticalRatio,
            onValueChange = { r -> vm.updateSettings { it.copy(bubbleVerticalRatio = r) } },
            valueRange = 0.12f..0.88f,
            colors = SliderDefaults.colors(thumbColor = colors.accent, activeTrackColor = colors.accent),
        )
        Text("${l10n.bubbleIdleOpacity}: ${(settings.bubbleIdleOpacity * 100).toInt()}%", color = colors.textSecondary, fontSize = 11.5.sp)
        Slider(
            value = settings.bubbleIdleOpacity,
            onValueChange = { op -> vm.updateSettings { it.copy(bubbleIdleOpacity = op) } },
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
        Text(l10n.bubblePhase2Note, color = colors.textSecondary, fontSize = 11.sp)
    }

    SectionCard(l10n.accessibilityTitle) {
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

    SectionCard(l10n.systemIntegration) {
        Text(l10n.processTextInfo, color = colors.textPrimary, fontSize = 13.sp)
        Spacer(Modifier.height(6.dp))
        Text(l10n.quickTileInfo, color = colors.textSecondary, fontSize = 12.5.sp)
    }

    SectionCard(l10n.updatesTitle) {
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
        ui.latestRelease?.let { rel ->
            Spacer(Modifier.height(8.dp))
            Text("${l10n.updateAvailable}: ${rel.tagName}", color = colors.success, fontSize = 13.sp, fontWeight = FontWeight.Bold)
            val apkUrl = rel.apkDownloadUrl
            if (apkUrl != null) {
                Button(
                    onClick = {
                        if (!ApkUpdater.canInstallPackages(context)) {
                            updateNote = l10n.installPermissionNote
                            ApkUpdater.openInstallPermissionSettings(context)
                        } else {
                            ApkUpdater.downloadAndInstall(context, apkUrl, rel.tagName)
                            updateNote = l10n.downloadStarted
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

private fun queryFileName(context: android.content.Context, uri: Uri): String? {
    return context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
        if (c.moveToFirst()) c.getString(0) else null
    }
}

@Composable
private fun SectionCard(title: String, content: @Composable () -> Unit) {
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
private fun fieldColors() = OutlinedTextFieldDefaults.colors(
    focusedBorderColor = LocalRitalColors.current.accent,
    unfocusedBorderColor = LocalRitalColors.current.cardBorder,
    focusedTextColor = LocalRitalColors.current.textPrimary,
    unfocusedTextColor = LocalRitalColors.current.textPrimary,
    focusedLabelColor = LocalRitalColors.current.accent,
    unfocusedLabelColor = LocalRitalColors.current.textSecondary,
)
