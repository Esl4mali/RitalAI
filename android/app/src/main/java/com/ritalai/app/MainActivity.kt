package com.ritalai.app

import android.Manifest
import android.app.LocaleManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.LocaleList
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.exclude
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.NavigationRailItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.system.ApkUpdater
import com.ritalai.app.system.FloatingBubbleService
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.screens.HistoryScreen
import com.ritalai.app.ui.screens.QuickPanelScreen
import com.ritalai.app.ui.screens.SettingsScreen
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTheme
import com.ritalai.app.ui.theme.RitalTokens
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val vm: MainViewModel by viewModels()
    private var openQuickCounter by mutableIntStateOf(0)
    private var openProvidersCounter by mutableIntStateOf(0)
    private var openSettingsCounter by mutableIntStateOf(0)

    private val notifPermLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { /* optional permission */ }

    @OptIn(ExperimentalLayoutApi::class, ExperimentalSharedTransitionApi::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (savedInstanceState == null) {
            handleIncomingImage(intent)
            handleHandoffToken(intent)
        }

        setContent {
            val settings by vm.settings.collectAsStateWithLifecycle()
            val settingsReady by vm.settingsReady.collectAsStateWithLifecycle()
            val ui by vm.ui.collectAsStateWithLifecycle()
            val history by vm.history.collectAsStateWithLifecycle()
            val isSpeaking by vm.isSpeaking.collectAsStateWithLifecycle()
            val l10n = remember(settings.uiLanguage) { L10n(settings.uiLanguage) }

            var navIndex by rememberSaveable { mutableIntStateOf(0) }
            var settingsTab by rememberSaveable { mutableIntStateOf(-1) }
            LaunchedEffect(openSettingsCounter) {
                if (openSettingsCounter > 0) {
                    settingsTab = -1
                    navIndex = 2
                }
            }

            LaunchedEffect(openQuickCounter) {
                if (openQuickCounter > 0) navIndex = 0
            }
            LaunchedEffect(openProvidersCounter) {
                if (openProvidersCounter > 0) {
                    settingsTab = 0
                    navIndex = 2
                }
            }

            // Keep platform app locale (API 33+) aligned with the user's UI language preference.
            LaunchedEffect(settingsReady, settings.uiLanguage) {
                if (settingsReady && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    val lm = getSystemService(LocaleManager::class.java)
                    val targetTag = settings.uiLanguage.rawValue
                    val currentTag = lm?.applicationLocales?.toLanguageTags().orEmpty()
                    if (!currentTag.startsWith(targetTag)) {
                        lm?.applicationLocales = LocaleList.forLanguageTags(targetTag)
                    }
                }
            }

            // Politely ask for POST_NOTIFICATIONS once on Android 13+ when floating bubble is enabled.
            LaunchedEffect(settingsReady, settings.showFloatingBubble) {
                if (settingsReady && settings.showFloatingBubble && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    val granted = ContextCompat.checkSelfPermission(
                        this@MainActivity,
                        Manifest.permission.POST_NOTIFICATIONS,
                    ) == PackageManager.PERMISSION_GRANTED
                    if (!granted) {
                        runCatching { notifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS) }
                    }
                }
            }

            BackHandler(enabled = navIndex != 0) {
                navIndex = 0
            }

            // Guard on settingsReady so initial cold-start never flashes wrong direction/theme defaults.
            if (!settingsReady) {
                Box(Modifier.fillMaxSize())
            } else RitalTheme(settings = settings) {
                val colors = LocalRitalColors.current
                val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
                val reduceMotion = LocalReduceMotion.current
                val haptic = LocalHapticFeedback.current
                val imeVisible = WindowInsets.isImeVisible
                val snackbarHostState = remember { SnackbarHostState() }

                LaunchedEffect(vm) {
                    vm.snackbarEvents.collect { event ->
                        val result = snackbarHostState.showSnackbar(
                            message = event.message,
                            actionLabel = event.actionLabel,
                            duration = if (event.actionLabel != null) SnackbarDuration.Long else SnackbarDuration.Short,
                        )
                        if (result == SnackbarResult.ActionPerformed) {
                            event.onUndo?.invoke()
                        }
                    }
                }

                run {
                    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
                        val useRail = maxWidth >= RitalTokens.ExpandedWidthBreakpoint

                        Scaffold(
                            containerColor = colors.background,
                            contentWindowInsets = WindowInsets.safeDrawing.exclude(WindowInsets.ime),
                            snackbarHost = { SnackbarHost(hostState = snackbarHostState) },
                            bottomBar = {
                                if (!useRail) {
                                    AnimatedVisibility(
                                        visible = !imeVisible,
                                        enter = RitalTokens.verticalBarEnter(),
                                        exit = RitalTokens.verticalBarExit(),
                                    ) {
                                        SharedTransitionLayout {
                                            Row(
                                                modifier = Modifier
                                                    .windowInsetsPadding(
                                                        WindowInsets.safeDrawing.only(
                                                            WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal
                                                        )
                                                    )
                                                    .padding(horizontal = 24.dp, vertical = 10.dp)
                                                    .clip(RoundedCornerShape(24.dp))
                                                    .background(colors.surface.copy(alpha = 0.94f))
                                                    .border(1.dp, colors.cardBorder, RoundedCornerShape(24.dp))
                                                    .padding(horizontal = 8.dp, vertical = 6.dp)
                                                    .selectableGroup()
                                                    .fillMaxWidth(),
                                                horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS, Alignment.CenterHorizontally),
                                                verticalAlignment = Alignment.CenterVertically,
                                            ) {
                                                NavPill(Icons.Outlined.AutoAwesome, l10n.navQuick, navIndex == 0, Modifier.weight(1f)) {
                                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                                    navIndex = 0
                                                }
                                                NavPill(Icons.Outlined.History, l10n.navHistory, navIndex == 1, Modifier.weight(1f)) {
                                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                                    navIndex = 1
                                                }
                                                NavPill(Icons.Outlined.Settings, l10n.navSettings, navIndex == 2, Modifier.weight(1f)) {
                                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                                    navIndex = 2
                                                }
                                            }
                                        }
                                    }
                                }
                            },
                        ) { innerPadding ->
                            Row(
                                modifier = Modifier
                                    .fillMaxSize()
                                    .padding(innerPadding)
                                    .consumeWindowInsets(innerPadding)
                                    .imePadding(),
                            ) {
                                if (useRail) {
                                    NavigationRail(
                                        containerColor = colors.surface,
                                        contentColor = colors.textPrimary,
                                        modifier = Modifier.selectableGroup(),
                                    ) {
                                        val railColors = NavigationRailItemDefaults.colors(
                                            selectedIconColor = colors.accent,
                                            selectedTextColor = colors.textPrimary,
                                            indicatorColor = colors.accent.copy(alpha = 0.18f),
                                            unselectedIconColor = colors.textSecondary,
                                            unselectedTextColor = colors.textSecondary,
                                        )
                                        NavigationRailItem(
                                            selected = navIndex == 0,
                                            onClick = {
                                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                                navIndex = 0
                                            },
                                            icon = { Icon(Icons.Outlined.AutoAwesome, contentDescription = null) },
                                            label = { Text(l10n.navQuick, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                                            colors = railColors,
                                        )
                                        NavigationRailItem(
                                            selected = navIndex == 1,
                                            onClick = {
                                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                                navIndex = 1
                                            },
                                            icon = { Icon(Icons.Outlined.History, contentDescription = null) },
                                            label = { Text(l10n.navHistory, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                                            colors = railColors,
                                        )
                                        NavigationRailItem(
                                            selected = navIndex == 2,
                                            onClick = {
                                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                                navIndex = 2
                                            },
                                            icon = { Icon(Icons.Outlined.Settings, contentDescription = null) },
                                            label = { Text(l10n.navSettings, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                                            colors = railColors,
                                        )
                                    }
                                }

                                AnimatedContent(
                                    targetState = navIndex,
                                    modifier = Modifier.weight(1f).fillMaxSize(),
                                    transitionSpec = {
                                        val baseDir = if (targetState > initialState) 1 else -1
                                        val dir = if (isRtl) -baseDir else baseDir
                                        RitalTokens.horizontalTabEnter(dir, reduceMotion) togetherWith RitalTokens.horizontalTabExit(dir, reduceMotion)
                                    },
                                    label = "mainNav",
                                ) { tab ->
                                    when (tab) {
                                        0 -> QuickPanelScreen(
                                            settings = settings,
                                            ui = ui,
                                            isSpeaking = isSpeaking,
                                            vm = vm,
                                            l10n = l10n,
                                            onOpenSettingsProviders = {
                                                settingsTab = 0
                                                navIndex = 2
                                            },
                                        )
                                        1 -> HistoryScreen(
                                            items = history,
                                            l10n = l10n,
                                            onSelect = { item ->
                                                vm.setInputText(item.inputText)
                                                navIndex = 0
                                            },
                                            onDelete = vm::deleteHistory,
                                            onClearAll = vm::clearHistory,
                                        )
                                        else -> SettingsScreen(
                                            settings = settings,
                                            ui = ui,
                                            vm = vm,
                                            l10n = l10n,
                                            activeTab = settingsTab,
                                            onTabChange = { settingsTab = it },
                                            onOpenHistory = { navIndex = 1 },
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        vm.onHostStart()
        vm.refreshAccountState()
        vm.maybeAutoCheckUpdates()
        lifecycleScope.launch {
            FloatingBubbleService.syncWithSettings(this@MainActivity)
            ApkUpdater.checkPending(applicationContext)
        }
    }

    override fun onStop() {
        super.onStop()
        vm.onHostStop()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingImage(intent)
        handleHandoffToken(intent)
    }

    /** Only accepts process-local single-use tokens generated by internal RitalAI activities. */
    private fun handleHandoffToken(intent: Intent?) {
        val token = intent?.getStringExtra(RitalApplication.EXTRA_HANDOFF_TOKEN) ?: return
        val handoff = (application as RitalApplication).consumeHandoffToken(token) ?: return
        if (handoff.openProviders) openProvidersCounter++
        if (handoff.openSettings) openSettingsCounter++
        if (handoff.openQuick) openQuickCounter++
        val prefill = handoff.prefillText?.trim()?.take(12_000)
        if (!prefill.isNullOrEmpty()) {
            openQuickCounter++
            vm.setInputText(prefill)
        }
    }

    private fun handleIncomingImage(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND && intent.type?.startsWith("image/") == true) {
            val uri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (uri != null) {
                openQuickCounter++
                vm.processImageForOcr(uri)
            }
        }
    }
}

@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
private fun SharedTransitionScope.NavPill(
    icon: ImageVector,
    label: String,
    active: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val colors = LocalRitalColors.current
    val reduceMotion = LocalReduceMotion.current
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed && !reduceMotion) 0.93f else 1f,
        animationSpec = RitalTokens.press(),
        label = "navPillScale",
    )
    val tint by animateColorAsState(
        targetValue = if (active) colors.accent else colors.textSecondary,
        animationSpec = RitalTokens.motion(),
        label = "navPillTint",
    )

    Box(
        modifier = modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .defaultMinSize(minWidth = RitalTokens.TouchTarget, minHeight = RitalTokens.TouchTarget)
            .clip(RoundedCornerShape(18.dp))
            .clickable(
                interactionSource = interaction,
                indication = LocalIndication.current,
                role = Role.Tab,
                onClick = onClick,
            )
            .semantics { selected = active },
        contentAlignment = Alignment.Center,
    ) {
        AnimatedVisibility(
            visible = active,
            enter = fadeIn(RitalTokens.effectsSpec(reduceMotion)),
            exit = fadeOut(RitalTokens.exitSpec(reduceMotion)),
            modifier = Modifier.matchParentSize(),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .sharedBounds(
                        sharedContentState = rememberSharedContentState("navActivePill"),
                        animatedVisibilityScope = this@AnimatedVisibility,
                        boundsTransform = { _, _ -> RitalTokens.spatialSpec(reduceMotion) },
                    )
                    .background(colors.accent.copy(alpha = 0.18f), RoundedCornerShape(18.dp)),
            )
        }
        Row(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = tint,
                modifier = Modifier.size(19.dp),
            )
            Text(
                text = label,
                color = if (active) colors.textPrimary else colors.textSecondary,
                fontSize = 12.5.sp,
                fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
