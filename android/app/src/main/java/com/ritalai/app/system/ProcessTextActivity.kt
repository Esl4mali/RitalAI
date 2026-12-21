package com.ritalai.app.system

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.components.ResultCard
import com.ritalai.app.ui.components.RitalLogo
import com.ritalai.app.ui.components.ServiceTileGrid
import com.ritalai.app.ui.components.SmartConverterCard
import com.ritalai.app.ui.components.SmartLanguagePickerSheet
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTheme

/**
 * Native Android system text selection sheet (`ACTION_PROCESS_TEXT`) and Share receiver (`ACTION_SEND`).
 * Zero background battery drain — launches instantaneously on top of any app.
 */
class ProcessTextActivity : ComponentActivity() {
    private val vm: MainViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val isReadOnly = intent?.getBooleanExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, true) ?: true
        val incomingText = when (intent?.action) {
            Intent.ACTION_PROCESS_TEXT -> intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString()
            Intent.ACTION_SEND -> intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
            else -> null
        }?.trim().orEmpty()

        if (incomingText.isEmpty()) {
            finish()
            return
        }

        val canReplace = intent?.action == Intent.ACTION_PROCESS_TEXT && !isReadOnly

        setContent {
            val settings by vm.settings.collectAsState()
            val ui by vm.ui.collectAsState()
            val isSpeaking by vm.isSpeaking.collectAsState()
            val l10n = remember(settings.uiLanguage) { L10n(settings.uiLanguage) }
            val context = LocalContext.current
            var showLangPicker by remember { mutableStateOf(false) }

            LaunchedEffect(incomingText) {
                vm.setInputText(incomingText)
                vm.runAction(WritingAction.TRANSLATE)
            }

            RitalTheme(settings = settings) {
                val colors = LocalRitalColors.current
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .windowInsetsPadding(WindowInsets.safeDrawing)
                        .imePadding()
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                        ) { finish() },
                    contentAlignment = Alignment.BottomCenter,
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 14.dp)
                            .clip(RoundedCornerShape(24.dp))
                            .background(colors.surface.copy(alpha = 0.96f))
                            .border(1.dp, colors.cardBorder, RoundedCornerShape(24.dp))
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null,
                            ) { /* consume tap */ }
                            .verticalScroll(rememberScrollState())
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                RitalLogo(size = 28.dp, circular = true, accentColor = colors.accent)
                                Spacer(Modifier.width(8.dp))
                                Text("RitalAI", color = colors.textPrimary, fontSize = 15.5.sp, fontWeight = FontWeight.Bold)
                            }
                            IconButton(onClick = { finish() }, modifier = Modifier.size(32.dp)) {
                                Icon(Icons.Outlined.Close, l10n.close, tint = colors.textSecondary, modifier = Modifier.size(18.dp))
                            }
                        }

                        Text(
                            text = incomingText,
                            color = colors.textSecondary,
                            fontSize = 12.5.sp,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(10.dp))
                                .background(colors.surfaceElevated)
                                .padding(horizontal = 10.dp, vertical = 7.dp),
                        )

                        ui.smartContext?.let { detection ->
                            SmartConverterCard(
                                detection = detection,
                                onCopy = { SystemHelpers.copyToClipboard(context, it) },
                            )
                        }

                        ServiceTileGrid(
                            actions = settings.visibleServices().take(5),
                            activeAction = ui.activeAction,
                            customTitles = settings.customServiceTitles,
                            l10n = l10n,
                            onActionClick = { vm.runAction(it) },
                        )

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
                            showReplaceButton = canReplace,
                            externalUrl = ui.dictionaryResult?.externalURL,
                            l10n = l10n,
                            onSelectEngine = vm::switchTranslationEngine,
                            onOpenLanguagePicker = { showLangPicker = true },
                            onCopy = { SystemHelpers.copyToClipboard(context, ui.outputText) },
                            onReplace = if (canReplace) {
                                {
                                    val result = Intent().putExtra(Intent.EXTRA_PROCESS_TEXT, ui.outputText)
                                    setResult(Activity.RESULT_OK, result)
                                    finish()
                                }
                            } else null,
                            onShare = { SystemHelpers.shareText(context, ui.outputText) },
                            onToggleSpeak = { vm.toggleSpeak(ui.outputText) },
                            onRetry = { vm.runAction(ui.activeAction ?: WritingAction.TRANSLATE) },
                            onStop = vm::cancelActive,
                            onOpenExternal = { SystemHelpers.openUrl(context, it) },
                        )

                        if (canReplace) {
                            Text(
                                text = l10n.processTextHint,
                                color = colors.textSecondary.copy(alpha = 0.8f),
                                fontSize = 11.sp,
                            )
                        }
                        Spacer(Modifier.height(2.dp))
                    }
                }

                if (showLangPicker) {
                    SmartLanguagePickerSheet(
                        selected = ui.targetLanguage,
                        pinned = settings.pinnedTranslationLanguages,
                        uiLanguage = settings.uiLanguage,
                        l10n = l10n,
                        onSelect = vm::switchTargetLanguage,
                        onTogglePin = { lang ->
                            vm.updateSettings { cur ->
                                val next = if (lang in cur.pinnedTranslationLanguages) cur.pinnedTranslationLanguages - lang
                                else cur.pinnedTranslationLanguages + lang
                                cur.copy(pinnedTranslationLanguages = next.ifEmpty { listOf(TranslationLanguage.AUTO) })
                            }
                        },
                        onDismiss = { showLangPicker = false },
                    )
                }
            }
        }
    }
}
