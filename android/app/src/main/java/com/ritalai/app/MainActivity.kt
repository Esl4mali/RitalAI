package com.ritalai.app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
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
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.system.ApkUpdater
import com.ritalai.app.system.FloatingBubbleService
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.screens.HistoryScreen
import com.ritalai.app.ui.screens.QuickPanelScreen
import com.ritalai.app.ui.screens.SettingsScreen
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTheme
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val vm: MainViewModel by viewModels()
    private var openQuickCounter by mutableIntStateOf(0)
    private var openProvidersCounter by mutableIntStateOf(0)

    private val notifPermLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { /* optional permission */ }

    @OptIn(ExperimentalLayoutApi::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (savedInstanceState == null) {
            handleIncomingImage(intent)
            handleOpenProviders(intent)
            handleOpenQuick(intent)
        }

        setContent {
            val settings by vm.settings.collectAsState()
            val ui by vm.ui.collectAsState()
            val history by vm.history.collectAsState()
            val isSpeaking by vm.isSpeaking.collectAsState()
            val l10n = remember(settings.uiLanguage) { L10n(settings.uiLanguage) }

            var navIndex by rememberSaveable { mutableIntStateOf(0) }
            var settingsTab by rememberSaveable { mutableIntStateOf(0) }

            LaunchedEffect(openQuickCounter) {
                if (openQuickCounter > 0) navIndex = 0
            }
            LaunchedEffect(openProvidersCounter) {
                if (openProvidersCounter > 0) {
                    settingsTab = 0
                    navIndex = 2
                }
            }

            // Politely ask for POST_NOTIFICATIONS once on Android 13+ when floating bubble is enabled.
            LaunchedEffect(settings.showFloatingBubble) {
                if (settings.showFloatingBubble && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    val granted = ContextCompat.checkSelfPermission(
                        this@MainActivity,
                        Manifest.permission.POST_NOTIFICATIONS,
                    ) == PackageManager.PERMISSION_GRANTED
                    if (!granted) {
                        runCatching { notifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS) }
                    }
                }
            }

            RitalTheme(settings = settings) {
                val colors = LocalRitalColors.current
                val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
                val imeVisible = WindowInsets.isImeVisible

                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(colors.background)
                        .windowInsetsPadding(WindowInsets.statusBars),
                ) {
                    AnimatedContent(
                        targetState = navIndex,
                        modifier = Modifier
                            .fillMaxSize()
                            .navigationBarsPadding()
                            .imePadding(),
                        transitionSpec = {
                            val baseDir = if (targetState > initialState) 1 else -1
                            val dir = if (isRtl) -baseDir else baseDir
                            (slideInHorizontally(
                                initialOffsetX = { it / 12 * dir },
                                animationSpec = spring(dampingRatio = 0.86f, stiffness = Spring.StiffnessMediumLow),
                            ) + fadeIn(animationSpec = spring(stiffness = Spring.StiffnessMedium))) togetherWith
                                (slideOutHorizontally(
                                    targetOffsetX = { -it / 16 * dir },
                                    animationSpec = spring(stiffness = Spring.StiffnessMedium),
                                ) + fadeOut(animationSpec = spring(stiffness = Spring.StiffnessMedium)))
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
                                initialTab = settingsTab,
                                openRequest = openProvidersCounter,
                            )
                        }
                    }

                    // Floating OLED Glass Bottom Bar (hides cleanly when soft keyboard is open)
                    AnimatedVisibility(
                        visible = !imeVisible,
                        enter = slideInVertically { it } + fadeIn(),
                        exit = slideOutVertically { it } + fadeOut(),
                        modifier = Modifier.align(Alignment.BottomCenter),
                    ) {
                        Row(
                            modifier = Modifier
                                .padding(horizontal = 24.dp, vertical = 10.dp)
                                .navigationBarsPadding()
                                .clip(RoundedCornerShape(24.dp))
                                .background(colors.surface.copy(alpha = 0.94f))
                                .border(1.dp, colors.cardBorder, RoundedCornerShape(24.dp))
                                .padding(horizontal = 8.dp, vertical = 6.dp)
                                .fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceEvenly,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            NavPill(Icons.Outlined.AutoAwesome, l10n.navQuick, navIndex == 0) { navIndex = 0 }
                            NavPill(Icons.Outlined.History, l10n.navHistory, navIndex == 1) { navIndex = 1 }
                            NavPill(Icons.Outlined.Settings, l10n.navSettings, navIndex == 2) { navIndex = 2 }
                        }
                    }
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        vm.refreshAccountState()
        vm.maybeAutoCheckUpdates()
        lifecycleScope.launch {
            FloatingBubbleService.syncWithSettings(this@MainActivity)
            ApkUpdater.checkPending(applicationContext)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingImage(intent)
        handleOpenProviders(intent)
        handleOpenQuick(intent)
    }

    /** Only navigates: this activity is exported, so an extra must never start a sign-in by itself. */
    private fun handleOpenProviders(intent: Intent?) {
        if (intent?.getBooleanExtra(EXTRA_OPEN_PROVIDERS, false) == true) openProvidersCounter++
    }

    private fun handleOpenQuick(intent: Intent?) {
        if (intent?.getBooleanExtra(EXTRA_OPEN_QUICK, false) == true) openQuickCounter++
        val prefill = intent?.getStringExtra(EXTRA_PREFILL_TEXT)?.trim()?.take(12_000)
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

    companion object {
        const val EXTRA_OPEN_PROVIDERS = "extra_open_providers"
        const val EXTRA_OPEN_QUICK = "extra_open_quick"
        const val EXTRA_PREFILL_TEXT = "extra_prefill_text"
    }
}

@Composable
private fun NavPill(
    icon: ImageVector,
    label: String,
    active: Boolean,
    onClick: () -> Unit,
) {
    val colors = LocalRitalColors.current
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed) 0.93f else 1f,
        animationSpec = spring(dampingRatio = 0.65f, stiffness = Spring.StiffnessMedium),
        label = "navPillScale",
    )
    val bg by animateColorAsState(
        targetValue = if (active) colors.accent.copy(alpha = 0.18f) else Color.Transparent,
        animationSpec = spring(stiffness = Spring.StiffnessMediumLow),
        label = "navPillBg",
    )
    val tint by animateColorAsState(
        targetValue = if (active) colors.accent else colors.textSecondary,
        animationSpec = spring(stiffness = Spring.StiffnessMediumLow),
        label = "navPillTint",
    )

    Row(
        modifier = Modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(RoundedCornerShape(18.dp))
            .background(bg)
            .clickable(interactionSource = interaction, indication = null, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(
            imageVector = icon,
            contentDescription = label,
            tint = tint,
            modifier = Modifier.size(19.dp),
        )
        Text(
            text = label,
            color = if (active) colors.textPrimary else colors.textSecondary,
            fontSize = 12.5.sp,
            fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
        )
    }
}
