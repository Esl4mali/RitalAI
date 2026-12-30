package com.ritalai.app

import androidx.compose.runtime.mutableStateOf
import androidx.compose.foundation.layout.Column
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.ui.screens.BackRow
import com.ritalai.app.ui.screens.HomeScreen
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
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.exclude
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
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
    private var openHomeCounter by mutableIntStateOf(0)

    private val notifPermLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { /* optional permission */ }

    @OptIn(ExperimentalLayoutApi::class)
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
            /** Keeps the open card on home through a visit to settings, history or sign-in. */
            val homeState = rememberSaveableStateHolder()
            var settingsTab by rememberSaveable { mutableIntStateOf(-1) }
            LaunchedEffect(openHomeCounter) {
                if (openHomeCounter > 0) navIndex = 0
            }
            LaunchedEffect(openSettingsCounter) {
                if (openSettingsCounter > 0) {
                    settingsTab = -1
                    navIndex = 2
                }
            }

            /** The tool picked on the home screen; blank shows all of them. */
            var workspaceTool by rememberSaveable { mutableStateOf("") }

            LaunchedEffect(openQuickCounter) {
                if (openQuickCounter > 0) {
                    workspaceTool = ""
                    navIndex = 3
                }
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
                        ) { innerPadding ->
                            Row(
                                modifier = Modifier
                                    .fillMaxSize()
                                    .padding(innerPadding)
                                    .consumeWindowInsets(innerPadding)
                                    .imePadding(),
                            ) {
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
                                        0 -> homeState.SaveableStateProvider("home") {
                                            HomeScreen(
                                            settings = settings,
                                            ui = ui,
                                            isSpeaking = isSpeaking,
                                            vm = vm,
                                            l10n = l10n,
                                            onSignIn = {
                                                vm.startOpenRouterSignIn()
                                                settingsTab = 0
                                                navIndex = 2
                                            },
                                            onHistory = { navIndex = 1 },
                                            onSettings = {
                                                settingsTab = -1
                                                navIndex = 2
                                            },
                                            onEnableBubble = { on ->
                                                if (on && !SystemHelpers.canDrawOverlays(this@MainActivity)) {
                                                    settingsTab = 4
                                                    navIndex = 2
                                                } else {
                                                    vm.setFloatingBubbleEnabled(on)
                                                }
                                            },
                                        )
                                        }
                                        3 -> Column {
                                            val tool = WritingAction.fromRaw(workspaceTool)
                                            BackRow(tool?.let(l10n::actionTitle) ?: l10n.appName, l10n.back) { navIndex = 0 }
                                            QuickPanelScreen(
                                                settings = settings,
                                                ui = ui,
                                                isSpeaking = isSpeaking,
                                                vm = vm,
                                                l10n = l10n,
                                                onOpenSettingsProviders = {
                                                    settingsTab = 0
                                                    navIndex = 2
                                                },
                                                tool = tool,
                                                modifier = Modifier.weight(1f),
                                            )
                                        }
                                        1 -> Column {
                                            BackRow("", l10n.back) { navIndex = 0 }
                                            Box(Modifier.weight(1f)) {
                                                HistoryScreen(
                                                    items = history,
                                                    l10n = l10n,
                                                    onSelect = { item ->
                                                        vm.openHistory(item)
                                                        workspaceTool = ""
                                                        navIndex = 3
                                                    },
                                                    onDelete = vm::deleteHistory,
                                                    onClearAll = vm::clearHistory,
                                                )
                                            }
                                        }
                                        else -> Column {
                                            if (settingsTab == -1) BackRow("", l10n.back) { navIndex = 0 }
                                            Box(Modifier.weight(1f)) {
                                                                                    SettingsScreen(
                                            settings = settings,
                                            ui = ui,
                                            vm = vm,
                                            l10n = l10n,
                                            activeTab = settingsTab,
                                            onTabChange = { settingsTab = it },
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
        if (handoff.openHome) openHomeCounter++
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
