package com.ritalai.app.ui.components

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.BoundsTransform
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.animateBounds
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Calculate
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Extension
import androidx.compose.material.icons.outlined.MenuBook
import androidx.compose.material.icons.outlined.Public
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.SwapHoriz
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
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.LookaheadScope
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.SmartContextDetection
import com.ritalai.app.core.model.SmartContextKind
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
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens
import kotlinx.coroutines.delay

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
    val isSuggestedOverride: Boolean = false,
)

private fun inlinePreviewFor(detection: SmartContextDetection): String = when (val kind = detection.kind) {
    is SmartContextKind.HexColor -> "${kind.hex} · ${detection.subtitle}"
    is SmartContextKind.Currency -> kind.conversions.firstOrNull()?.let { "${kind.sourceFormatted} → ${it.formatted}" }
        ?: detection.subtitle
    is SmartContextKind.UnitConversion -> kind.targetFormatted
    is SmartContextKind.MathResult -> "= ${kind.result}"
    is SmartContextKind.FormattedJSON -> detection.title
}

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

@OptIn(ExperimentalSharedTransitionApi::class)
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
    val reduceMotion = LocalReduceMotion.current
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val inputSample = remember(ui.inputText) { ui.inputText.take(512) }

    SharedTransitionLayout(modifier = modifier) {
        AnimatedContent(
            targetState = popup.panel,
            transitionSpec = {
                val forward = targetState != PopupPanel.ACTIONS && initialState == PopupPanel.ACTIONS
                val baseDir = if (forward) 1 else -1
                val dir = if (isRtl) -baseDir else baseDir
                val spec = if (reduceMotion) {
                    RitalTokens.reducedFadeEnter() togetherWith RitalTokens.reducedFadeExit()
                } else {
                    (slideInHorizontally(
                        initialOffsetX = { (it / 16) * dir },
                        animationSpec = RitalTokens.snappySpec<IntOffset>(false),
                    ) + fadeIn(RitalTokens.effectsSpec(false))) togetherWith (
                        slideOutHorizontally(
                            targetOffsetX = { (-it / 18) * dir },
                            animationSpec = RitalTokens.snappySpec<IntOffset>(false),
                        ) + fadeOut(RitalTokens.exitSpec(false))
                        )
                }
                spec.using(
                    SizeTransform(clip = true) { _, _ -> RitalTokens.snappySpec<IntSize>(reduceMotion) }
                )
            },
            label = "actionRowPanelMorph",
        ) { panel ->
            val anchorMod = Modifier.sharedBounds(
                sharedContentState = rememberSharedContentState("panelRowOrigin"),
                animatedVisibilityScope = this@AnimatedContent,
                boundsTransform = { _, _ -> RitalTokens.snappySpec<Rect>(reduceMotion) },
            )
            when (panel) {
                PopupPanel.ACTIONS -> {
                    val services = settings.visibleServices()
                    val hasConversion = isPopup && ui.smartContext != null
                    val ranked = remember(
                        inputSample, settings.uiLanguage, services, isEditable, hasConversion, settings.actionUseCounts,
                    ) {
                        SmartActionRanker.rank(
                            RankContext(
                                text = inputSample,
                                uiLanguage = settings.uiLanguage,
                                enabled = services,
                                isEditable = isEditable,
                                hasConversion = hasConversion,
                                useCounts = settings.actionUseCounts,
                            )
                        )
                    }
                    val context = LocalContext.current
                    val view = LocalView.current
                    var copiedInput by remember(ui.inputText) { mutableStateOf(false) }
                    var copiedPreview by remember(ui.smartContext?.formattedResult) { mutableStateOf(false) }
                    LaunchedEffect(copiedInput) {
                        if (copiedInput) {
                            delay(1400)
                            copiedInput = false
                        }
                    }
                    LaunchedEffect(copiedPreview) {
                        if (copiedPreview) {
                            delay(1400)
                            copiedPreview = false
                        }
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

                    val smartPreviewOption = if (isPopup) {
                        ui.smartContext?.let { detection ->
                            RowOption(
                                id = "smartPreviewCopy",
                                label = if (copiedPreview) l10n.copied else inlinePreviewFor(detection),
                                isSelected = copiedPreview,
                                isSuggestedOverride = !copiedPreview,
                                onClick = {
                                    RitalTokens.hapticConfirm(view)
                                    SystemHelpers.copyToClipboard(context, detection.formattedResult)
                                    copiedPreview = true
                                },
                                icon = if (copiedPreview) Icons.Outlined.Check else Icons.Outlined.ContentCopy,
                            )
                        }
                    } else {
                        null
                    }

                    val copyOption = if (isPopup && ui.inputText.isNotBlank()) {
                        RowOption(
                            id = "copyInput",
                            label = if (copiedInput) l10n.copied else l10n.copy,
                            isSelected = copiedInput,
                            onClick = {
                                RitalTokens.hapticConfirm(view)
                                SystemHelpers.copyToClipboard(context, ui.inputText.trim())
                                copiedInput = true
                            },
                            icon = if (copiedInput) Icons.Outlined.Check else Icons.Outlined.ContentCopy,
                        )
                    } else {
                        null
                    }

                    fun insertQuickOptions(list: List<RowOption>): List<RowOption> {
                        val out = list.toMutableList()
                        if (copyOption != null) {
                            val idx = out.indexOfFirst { it.id == WritingAction.TRANSLATE.rawValue }
                            if (idx >= 0) out.add(idx + 1, copyOption) else out.add(copyOption)
                        }
                        if (smartPreviewOption != null) {
                            out.add(0, smartPreviewOption)
                        }
                        return out
                    }

                    val ask = RowOption(
                        id = "ask",
                        label = l10n.ask,
                        isSelected = false,
                        onClick = { vm.updatePopup { it.open(PopupPanel.ASK) } },
                        icon = Icons.Outlined.AutoAwesome,
                    )

                    if (isPopup && popup.isExpanded) {
                        val extensions by vm.extensions.collectAsStateWithLifecycle()
                        val enabledExtensions = remember(extensions) { extensions.filter { it.isEnabled } }
                        val referenceOptions = listOf(
                            RowOption(
                                id = "ref_dict",
                                label = l10n.dictionary,
                                isSelected = false,
                                onClick = { vm.lookupDictionary() },
                                icon = Icons.Outlined.MenuBook,
                            ),
                            RowOption(
                                id = "ref_wiki",
                                label = l10n.wikipedia,
                                isSelected = false,
                                onClick = { vm.lookupWikipedia() },
                                icon = Icons.Outlined.Public,
                            ),
                            RowOption(
                                id = "ref_web",
                                label = l10n.webSearch,
                                isSelected = false,
                                onClick = {
                                    if (ui.inputText.isNotBlank()) SystemHelpers.webSearch(context, ui.inputText)
                                },
                                icon = Icons.Outlined.Search,
                            ),
                        )
                        val extensionOptions = enabledExtensions.map { ext ->
                            RowOption(
                                id = "ext_${ext.id}",
                                label = ext.name,
                                isSelected = false,
                                onClick = { vm.runExtension(ext) },
                                icon = Icons.Outlined.Extension,
                            )
                        }
                        ExpandedActionsGroups(
                            writingOptions = insertQuickOptions(options) + ask,
                            referenceOptions = referenceOptions,
                            extensionOptions = extensionOptions,
                            vm = vm,
                            l10n = l10n,
                            anchorModifier = anchorMod,
                        )
                    } else {
                        OptionRow(
                            all = if (isPopup) insertQuickOptions(options) + ask else options,
                            best = insertQuickOptions(options.take(SmartActionRanker.VISIBLE_COUNT)),
                            vm = vm,
                            popup = popup,
                            l10n = l10n,
                            availableWidth = availableWidth,
                            anchorModifier = anchorMod,
                        )
                    }
                }

                PopupPanel.LANGUAGES -> {
                    val languages = remember(
                        inputSample,
                        settings.defaultTranslateTarget,
                        settings.uiLanguage,
                        settings.recentTranslationLanguages,
                        settings.pinnedTranslationLanguages,
                    ) {
                        SmartLanguageOrder.targetsFor(
                            inputText = inputSample,
                            defaultTarget = settings.defaultTranslateTarget,
                            uiLanguage = settings.uiLanguage,
                            recent = settings.recentTranslationLanguages,
                            pinned = settings.pinnedTranslationLanguages,
                        )
                    }
                    val selected = ui.targetLanguage.resolvedTarget(inputSample)
                        .takeIf { hasResult && ui.activeAction == WritingAction.TRANSLATE }
                    var query by remember(popup.isExpanded) { mutableStateOf("") }
                    fun option(language: TranslationLanguage) = RowOption(
                        id = language.rawValue,
                        label = if (settings.uiLanguage == AppLanguage.ARABIC) language.arabicName else language.englishName,
                        isSelected = language == selected,
                        onClick = { vm.pickLanguage(language) },
                        emoji = language.flagEmoji,
                    )
                    val swapOption = RowOption(
                        id = "swapLang",
                        label = l10n.swapLanguages,
                        isSelected = false,
                        onClick = vm::swapTranslationLanguages,
                        icon = Icons.Outlined.SwapHoriz,
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS)) {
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
                            all = listOf(swapOption) + matches.map(::option),
                            best = listOf(swapOption) + shortList(languages, selected).map(::option),
                            vm = vm,
                            popup = popup,
                            l10n = l10n,
                            availableWidth = availableWidth,
                            anchorModifier = anchorMod,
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
                        all = tones.map(::option),
                        best = shortList(tones, selected).map(::option),
                        vm = vm,
                        popup = popup,
                        l10n = l10n,
                        availableWidth = availableWidth,
                        anchorModifier = anchorMod,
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
                    OptionRow(
                        all = options,
                        best = best,
                        vm = vm,
                        popup = popup,
                        l10n = l10n,
                        availableWidth = availableWidth,
                        anchorModifier = anchorMod,
                    )
                }

                PopupPanel.ASK -> {
                    var question by rememberSaveable { mutableStateOf("") }
                    val focus = remember { FocusRequester() }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                    ) {
                        BackTile(l10n, modifier = anchorMod) { vm.updatePopup { it.leavePanel() } }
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
                        if (popup.result == PopupResult.NONE) {
                            runCatching { focus.requestFocus() }
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class, ExperimentalSharedTransitionApi::class)
@Composable
private fun ExpandedActionsGroups(
    writingOptions: List<RowOption>,
    referenceOptions: List<RowOption>,
    extensionOptions: List<RowOption>,
    vm: MainViewModel,
    l10n: L10n,
    anchorModifier: Modifier,
) {
    val colors = LocalRitalColors.current
    val reduceMotion = LocalReduceMotion.current
    val boundsTransform = remember(reduceMotion) {
        BoundsTransform { _, _ -> RitalTokens.snappySpec<Rect>(reduceMotion) }
    }
    LookaheadScope {
        Column(verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS)) {
            GroupHeader(l10n.writingToolsGroup, colors.accent)
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
            ) {
                writingOptions.forEachIndexed { index, option ->
                    key(option.id) {
                        PopupTile(
                            label = option.label,
                            onClick = option.onClick,
                            icon = option.icon,
                            emoji = option.emoji,
                            style = when {
                                option.isSelected -> TileStyle.SELECTED
                                option.isSuggestedOverride -> TileStyle.SUGGESTED
                                else -> TileStyle.NORMAL
                            },
                            order = index,
                            modifier = (if (index == 0) anchorModifier else Modifier)
                                .animateBounds(this@LookaheadScope, boundsTransform = boundsTransform),
                        )
                    }
                }
            }
            GroupHeader(l10n.referenceToolsGroup, colors.textSecondary)
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
            ) {
                referenceOptions.forEachIndexed { index, option ->
                    key(option.id) {
                        PopupTile(
                            label = option.label,
                            onClick = option.onClick,
                            icon = option.icon,
                            style = TileStyle.NORMAL,
                            order = index,
                            modifier = Modifier.animateBounds(this@LookaheadScope, boundsTransform = boundsTransform),
                        )
                    }
                }
            }
            if (extensionOptions.isNotEmpty()) {
                GroupHeader(l10n.extensionsToolsGroup, colors.textSecondary)
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                    verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                ) {
                    extensionOptions.forEachIndexed { index, option ->
                        key(option.id) {
                            PopupTile(
                                label = option.label,
                                onClick = option.onClick,
                                icon = option.icon,
                                style = TileStyle.NORMAL,
                                order = index,
                                modifier = Modifier.animateBounds(this@LookaheadScope, boundsTransform = boundsTransform),
                            )
                        }
                    }
                }
            }
            PopupTile(
                label = l10n.less,
                text = l10n.less,
                onClick = { vm.updatePopup { it.toggleExpanded() } },
                style = TileStyle.QUIET,
                modifier = Modifier.animateBounds(this@LookaheadScope, boundsTransform = boundsTransform),
            )
        }
    }
}

@Composable
private fun GroupHeader(title: String, color: androidx.compose.ui.graphics.Color) {
    Text(
        text = title,
        color = color,
        fontSize = 12.sp,
        fontWeight = FontWeight.SemiBold,
        modifier = Modifier
            .padding(horizontal = 4.dp, vertical = 2.dp)
            .semantics { heading() },
    )
}

@OptIn(ExperimentalLayoutApi::class, ExperimentalSharedTransitionApi::class)
@Composable
private fun OptionRow(
    all: List<RowOption>,
    best: List<RowOption>,
    vm: MainViewModel,
    popup: PopupState,
    l10n: L10n,
    availableWidth: Dp,
    modifier: Modifier = Modifier,
    anchorModifier: Modifier = Modifier,
) {
    val width = availableWidth / LocalDensity.current.fontScale
    val showsIcons = popup.isExpanded || width >= WidthForIcons
    val isActions = popup.panel == PopupPanel.ACTIONS
    val shown = if (popup.isExpanded) all else best
    val hasSelection = shown.any { it.isSelected }
    val reduceMotion = LocalReduceMotion.current
    val boundsTransform = remember(reduceMotion) {
        BoundsTransform { _, _ -> RitalTokens.snappySpec<Rect>(reduceMotion) }
    }

    LookaheadScope {
        FlowRow(
            modifier = modifier,
            horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
            verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
        ) {
            if (!isActions) {
                BackTile(
                    l10n = l10n,
                    modifier = anchorModifier.animateBounds(this@LookaheadScope, boundsTransform = boundsTransform),
                ) { vm.updatePopup { it.leavePanel() } }
            }
            shown.forEachIndexed { index, option ->
                key(popup.panel, option.id) {
                    val slotAnchor = if (isActions && index == 0) anchorModifier else Modifier
                    PopupTile(
                        label = option.label,
                        onClick = option.onClick,
                        icon = option.icon.takeIf { showsIcons },
                        emoji = option.emoji.takeIf { showsIcons },
                        style = when {
                            option.isSelected -> TileStyle.SELECTED
                            option.isSuggestedOverride -> TileStyle.SUGGESTED
                            index == 0 && !hasSelection -> TileStyle.SUGGESTED
                            else -> TileStyle.NORMAL
                        },
                        order = index,
                        modifier = slotAnchor.animateBounds(this@LookaheadScope, boundsTransform = boundsTransform),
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
                    modifier = Modifier.animateBounds(this@LookaheadScope, boundsTransform = boundsTransform),
                )
            }
        }
    }
}

@Composable
fun BackTile(l10n: L10n, modifier: Modifier = Modifier, onClick: () -> Unit) {
    PopupTile(
        label = l10n.back,
        text = null,
        icon = Icons.AutoMirrored.Outlined.ArrowBack,
        onClick = onClick,
        style = TileStyle.QUIET,
        modifier = modifier,
    )
}
