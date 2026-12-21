package com.ritalai.app

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.screens.HistoryScreen
import com.ritalai.app.ui.screens.QuickPanelScreen
import com.ritalai.app.ui.screens.SettingsScreen
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTheme

class MainActivity : ComponentActivity() {
    private val vm: MainViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        handleIncomingImage(intent)

        setContent {
            val settings by vm.settings.collectAsState()
            val ui by vm.ui.collectAsState()
            val history by vm.history.collectAsState()
            val isSpeaking by vm.isSpeaking.collectAsState()
            val l10n = remember(settings.uiLanguage) { L10n(settings.uiLanguage) }

            var navIndex by remember { mutableIntStateOf(0) }
            var settingsTab by remember { mutableIntStateOf(0) }

            RitalTheme(settings = settings) {
                val colors = LocalRitalColors.current
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(colors.background)
                        .windowInsetsPadding(WindowInsets.safeDrawing),
                ) {
                    when (navIndex) {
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
                        2 -> SettingsScreen(
                            settings = settings,
                            ui = ui,
                            vm = vm,
                            l10n = l10n,
                            initialTab = settingsTab,
                        )
                    }

                    // Floating OLED Glass Bottom Bar
                    Row(
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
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

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIncomingImage(intent)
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
                vm.processImageForOcr(uri)
            }
        }
    }
}

@androidx.compose.runtime.Composable
private fun NavPill(
    icon: ImageVector,
    label: String,
    active: Boolean,
    onClick: () -> Unit,
) {
    val colors = LocalRitalColors.current
    Row(
        modifier = Modifier
            .clip(RoundedCornerShape(18.dp))
            .background(if (active) colors.accent.copy(alpha = 0.18f) else androidx.compose.ui.graphics.Color.Transparent)
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(
            imageVector = icon,
            contentDescription = label,
            tint = if (active) colors.accent else colors.textSecondary,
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
