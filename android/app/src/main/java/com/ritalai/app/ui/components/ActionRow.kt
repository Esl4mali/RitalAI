package com.ritalai.app.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Calculate
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.SmartLanguageOrder
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.model.WritingTone
import com.ritalai.app.core.popup.PopupPanel
import com.ritalai.app.core.popup.PopupResult
import com.ritalai.app.core.popup.PopupState
import com.ritalai.app.core.popup.RankContext
import com.ritalai.app.core.popup.SmartAction
import com.ritalai.app.core.popup.SmartActionRanker
import com.ritalai.app.core.popup.shortList
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.WorkbenchUiState
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens

/** Below these widths (at normal font size) icons, then the word "More", give way so three tools still fit. */
private val WidthForIcons = 390.dp
private val WidthForMoreLabel = 300.dp

private val BestTones = listOf(WritingTone.FORMAL, WritingTone.FRIENDLY, WritingTone.CONCISE)

private class RowOption(
    val id: String,
    val label: String,
    val isSelected: Boolean,
    val onClick: () -> Unit,
    val icon: ImageVector? = null,
    val emoji: String? = null,
)

/**
 * The row of the popup and of the main screen: three smart actions and "More". Languages, tones and
 * engines replace the actions in the same place, with Back in front and "…" for the rest.
 */
@Composable
fun ActionRow(
    vm: MainViewModel,
    ui: WorkbenchUiState,
    popup: PopupState,
    settings: RitalSettings,
    l10n: L10n,
    availableWidth: Dp = Dp.Unspecified,
    modifier: Modifier = Modifier,
    isEditable: Boolean = false,
    /** The main screen has its own converter card and question field. */
    isPopup: Boolean = true,
) {
    if (availableWidth == Dp.Unspecified) {
        BoxWithConstraints(modifier = modifier.fillMaxWidth()) {
            ActionRowContent(
                vm = vm,
                ui = ui,
                popup = popup,
                settings = settings,
                l10n = l10n,
                availableWidth = maxWidth,
                isEditable = isEditable,
                isPopup = isPopup,
            )
        }
    } else {
        ActionRowContent(
            vm = vm,
            ui = ui,
            popup = popup,
            settings = settings,
            l10n = l10n,
            availableWidth = availableWidth,
            modifier = modifier,
            isEditable = isEditable,
            isPopup = isPopup,
        )
    }
}

@Composable
private fun ActionRowContent(
    vm: MainViewModel,
    ui: WorkbenchUiState,
    popup: PopupState,
    settings: RitalSettings,
    l10n: L10n,
    availableWidth: Dp,
    modifier: Modifier = Modifier,
    isEditable: Boolean = false,
    isPopup: Boolean = true,
) {
    val hasResult = popup.result == PopupResult.TEXT
    when (popup.panel) {
        PopupPanel.ACTIONS -> {
            val services = settings.visibleServices()
            val hasConversion = isPopup && ui.smartContext != null
            val ranked = remember(
                ui.inputText, settings.uiLanguage, services, isEditable, hasConversion, settings.actionUseCounts,
            ) {
                SmartActionRanker.rank(
                    RankContext(
                        text = ui.inputText,
                        uiLanguage = settings.uiLanguage,
                        enabled = services,
                        isEditable = isEditable,
                        hasConversion = hasConversion,
                        useCounts = settings.actionUseCounts,
                    )
                )
            }
            val options = ranked.map { action ->
                when (action) {
                    SmartAction.Convert -> RowOption(
                        id = action.id,
                        label = l10n.convert,
                        isSelected = popup.result == PopupResult.CONVERSION,
                        onClick = { vm.pickAction(action, isPopup = isPopup) },
                        icon = Icons.Outlined.Calculate,
                    )
                    is SmartAction.Write -> RowOption(
                        id = action.id,
                        label = settings.customServiceTitles[action.id]?.takeIf { it.isNotBlank() }
                            ?: l10n.actionTitle(action.action),
                        isSelected = hasResult && ui.activeAction == action.action,
                        onClick = { vm.pickAction(action, isPopup = isPopup) },
                        icon = actionIcon(action.action),
                    )
                }
            }
            val context = LocalContext.current
            var copiedInput by remember(ui.inputText) { mutableStateOf(false) }
            LaunchedEffect(copiedInput) {
                if (copiedInput) {
                    delay(1400)
                    copiedInput = false
                }
            }
            val copyOption = if (isPopup && ui.inputText.isNotBlank()) {
                RowOption(
                    id = "copyInput",
                    label = if (copiedInput) l10n.copied else l10n.copy,
                    isSelected = false,
                    onClick = {
                        SystemHelpers.copyToClipboard(context, ui.inputText.trim())
                        copiedInput = true
                    },
                    icon = if (copiedInput) Icons.Outlined.Check else Icons.Outlined.ContentCopy,
                )
            } else {
                null
            }
            fun insertCopy(list: List<RowOption>): List<RowOption> {
                if (copyOption == null) return list
                val idx = list.indexOfFirst { it.id == WritingAction.TRANSLATE.rawValue }
                return list.toMutableList().apply {
                    if (idx >= 0) add(idx + 1, copyOption) else add(copyOption)
                }
            }
            val ask = RowOption(
                id = "ask",
                label = l10n.ask,
                isSelected = false,
                onClick = { vm.updatePopup { it.open(PopupPanel.ASK) } },
                icon = Icons.Outlined.AutoAwesome,
            )
            OptionRow(
                all = if (isPopup) insertCopy(options) + ask else options,
                best = insertCopy(options.take(SmartActionRanker.VISIBLE_COUNT)),
                vm = vm,
                popup = popup,
                l10n = l10n,
                availableWidth = availableWidth,
                modifier = modifier,
            )
        }

        PopupPanel.LANGUAGES -> {
            val languages = remember(ui.inputText, settings.defaultTranslateTarget, settings.uiLanguage) {
                SmartLanguageOrder.targetsFor(
                    inputText = ui.inputText,
                    defaultTarget = settings.defaultTranslateTarget,
                    uiLanguage = settings.uiLanguage,
                    recent = settings.recentTranslationLanguages,
                    pinned = settings.pinnedTranslationLanguages,
                )
            }
            val selected = ui.targetLanguage.resolvedTarget(ui.inputText)
                .takeIf { hasResult && ui.activeAction == WritingAction.TRANSLATE }
            var query by remember(popup.isExpanded) { mutableStateOf("") }
            fun option(language: TranslationLanguage) = RowOption(
                id = language.rawValue,
                label = if (settings.uiLanguage == AppLanguage.ARABIC) language.arabicName else language.englishName,
                isSelected = language == selected,
                onClick = { vm.pickLanguage(language) },
                emoji = language.flagEmoji,
            )
            Column(modifier = modifier, verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS)) {
                if (popup.isExpanded) {
                    PopupField(
                        value = query,
                        onValueChange = { query = it },
                        hint = l10n.searchLanguages,
                        l10n = l10n,
                        leadingIcon = Icons.Outlined.Search,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                val matches = languages.filter { it.matchesSearch(query) }
                OptionRow(
                    all = matches.map(::option),
                    best = shortList(languages, selected).map(::option),
                    vm = vm,
                    popup = popup,
                    l10n = l10n,
                    availableWidth = availableWidth,
                )
                if (matches.isEmpty()) {
                    Text(l10n.noResults, color = LocalRitalColors.current.textSecondary, fontSize = 13.sp)
                }
            }
        }

        PopupPanel.TONES -> {
            val tones = BestTones + (WritingTone.entries - BestTones.toSet())
            val selected = ui.activeTone.takeIf { hasResult && ui.activeAction == WritingAction.TONE }
            fun option(tone: WritingTone) = RowOption(
                id = tone.rawValue,
                label = l10n.toneTitle(tone),
                isSelected = tone == selected,
                onClick = { vm.pickTone(tone, isPopup = isPopup) },
            )
            OptionRow(
                tones.map(::option), shortList(tones, selected).map(::option), vm, popup, l10n, availableWidth, modifier,
            )
        }

        PopupPanel.ENGINES -> {
            val engines = settings.enabledTranslationEngines
            val selected = ui.activeEngine.takeIf { hasResult }
            val options = engines.map { engine ->
                RowOption(
                    id = engine.rawValue,
                    label = l10n.engineTitle(engine),
                    isSelected = engine == selected,
                    onClick = { vm.pickEngine(engine) },
                )
            }
            val best = shortList(engines, selected).map { engine -> options[engines.indexOf(engine)] }
            OptionRow(options, best, vm, popup, l10n, availableWidth, modifier)
        }

        PopupPanel.ASK -> {
            var question by rememberSaveable { mutableStateOf("") }
            val focus = remember { FocusRequester() }
            Row(
                modifier = modifier,
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
            ) {
                BackTile(l10n) { vm.updatePopup { it.leavePanel() } }
                PopupField(
                    value = question,
                    onValueChange = { question = it },
                    hint = l10n.askAboutText,
                    l10n = l10n,
                    maxLines = 3,
                    onSend = {
                        if (question.isNotBlank()) {
                            vm.runAction(WritingAction.ASK_AI, question = question, isFastTask = isPopup)
                        }
                    },
                    modifier = Modifier
                        .weight(1f)
                        .focusRequester(focus),
                )
            }
            LaunchedEffect(Unit) {
                if (popup.result == PopupResult.NONE) focus.requestFocus()
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun OptionRow(
    all: List<RowOption>,
    best: List<RowOption>,
    vm: MainViewModel,
    popup: PopupState,
    l10n: L10n,
    availableWidth: Dp,
    modifier: Modifier = Modifier,
) {
    val width = availableWidth / LocalDensity.current.fontScale
    val showsIcons = popup.isExpanded || width >= WidthForIcons
    val isActions = popup.panel == PopupPanel.ACTIONS
    val shown = if (popup.isExpanded) all else best
    val hasSelection = shown.any { it.isSelected }

    FlowRow(
        modifier = modifier,
        horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
        verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
    ) {
        key(popup.panel) {
            if (!isActions) BackTile(l10n) { vm.updatePopup { it.leavePanel() } }
            shown.forEachIndexed { index, option ->
                key(option.id) {
                    PopupTile(
                        label = option.label,
                        onClick = option.onClick,
                        icon = option.icon.takeIf { showsIcons },
                        emoji = option.emoji.takeIf { showsIcons },
                        style = when {
                            option.isSelected -> TileStyle.SELECTED
                            index == 0 && !hasSelection -> TileStyle.SUGGESTED
                            else -> TileStyle.NORMAL
                        },
                        order = index,
                    )
                }
            }
            if (all.size > best.size || popup.isExpanded) {
                val label = if (popup.isExpanded) l10n.less else l10n.more
                PopupTile(
                    label = label,
                    text = if (popup.isExpanded || (isActions && width >= WidthForMoreLabel)) label else "⋯",
                    onClick = { vm.updatePopup { it.toggleExpanded() } },
                    style = TileStyle.QUIET,
                    order = shown.size,
                )
            }
        }
    }
}

@Composable
fun BackTile(l10n: L10n, onClick: () -> Unit) {
    PopupTile(
        label = l10n.back,
        text = null,
        icon = Icons.AutoMirrored.Outlined.ArrowBack,
        onClick = onClick,
        style = TileStyle.QUIET,
    )
}
