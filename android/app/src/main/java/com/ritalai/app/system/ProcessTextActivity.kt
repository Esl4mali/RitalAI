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
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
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
import androidx.compose.material.icons.outlined.ContentPaste
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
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
import com.ritalai.app.core.model.WritingTone
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.components.ResultCard
import com.ritalai.app.ui.components.RitalLogo
import com.ritalai.app.ui.components.ServiceTileGrid
import com.ritalai.app.ui.components.SmartConverterCard
import com.ritalai.app.ui.components.SmartLanguagePickerSheet
import com.ritalai.app.ui.components.SmartLanguageStrip
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTheme

/**
 * Native Android translucent sheet launched from:
 * - Text selection toolbar (`ACTION_PROCESS_TEXT`)
 * - Share sheet (`ACTION_SEND`)
 * - Floating edge-peek bubble (`ACTION_BUBBLE_QUICK`)
 */
class ProcessTextActivity : ComponentActivity() {
    private val vm: MainViewModel by viewModels()

    @OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val fromBubble = intent?.getBooleanExtra(EXTRA_FROM_BUBBLE, false) == true ||
            intent?.action == ACTION_BUBBLE_QUICK
        val isReadOnly = intent?.getBooleanExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, true) ?: true
        val incomingText = when (intent?.action) {
            Intent.ACTION_PROCESS_TEXT -> intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString()
            Intent.ACTION_SEND -> intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
            else -> if (fromBubble) RitalAccessibilityService.lastSelectedText.value else null
        }?.trim().orEmpty()

        if (incomingText.isEmpty() && !fromBubble) {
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
            var showToneSheet by remember { mutableStateOf(false) }

            LaunchedEffect(Unit) {
                if (incomingText.isNotEmpty()) {
                    vm.setInputText(incomingText)
                    vm.runAction(WritingAction.TRANSLATE)
                } else {
                    vm.setLanguageStripVisible(true)
                }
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
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                if (fromBubble) {
                                    IconButton(
                                        onClick = {
                                            val clip = SystemHelpers.readFromClipboard(context)
                                            if (clip.isNotBlank()) {
                                                vm.setInputText(clip)
                                                vm.runAction(WritingAction.TRANSLATE)
                                            }
                                        },
                                        modifier = Modifier.size(32.dp),
                                    ) {
                                        Icon(Icons.Outlined.ContentPaste, l10n.paste, tint = colors.accent, modifier = Modifier.size(18.dp))
                                    }
                                }
                                IconButton(onClick = { finish() }, modifier = Modifier.size(32.dp)) {
                                    Icon(Icons.Outlined.Close, l10n.close, tint = colors.textSecondary, modifier = Modifier.size(18.dp))
                                }
                            }
                        }

                        if (fromBubble) {
                            OutlinedTextField(
                                value = ui.inputText,
                                onValueChange = vm::setInputText,
                                placeholder = { Text(l10n.inputPlaceholder, color = colors.textSecondary, fontSize = 13.sp) },
                                minLines = 2,
                                maxLines = 4,
                                colors = OutlinedTextFieldDefaults.colors(
                                    focusedBorderColor = colors.accent,
                                    unfocusedBorderColor = colors.cardBorder,
                                    focusedTextColor = colors.textPrimary,
                                    unfocusedTextColor = colors.textPrimary,
                                ),
                                shape = RoundedCornerShape(14.dp),
                                modifier = Modifier.fillMaxWidth(),
                            )
                        } else {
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
                        }

                        ui.smartContext?.let { detection ->
                            SmartConverterCard(
                                detection = detection,
                                onCopy = { SystemHelpers.copyToClipboard(context, it) },
                            )
                        }

                        // Smart-ordered horizontal language pill strip directly ABOVE the ServiceTileGrid
                        SmartLanguageStrip(
                            visible = ui.showLanguageStrip,
                            inputText = ui.inputText,
                            selectedLanguage = ui.targetLanguage,
                            uiLanguage = settings.uiLanguage,
                            recentLanguages = settings.recentTranslationLanguages,
                            pinnedLanguages = settings.pinnedTranslationLanguages,
                            onSelectLanguage = vm::switchTargetLanguage,
                            onOpenFullPicker = { showLangPicker = true },
                        )

                        ServiceTileGrid(
                            actions = settings.visibleServices().take(if (fromBubble) 10 else 5),
                            activeAction = ui.activeAction,
                            customTitles = settings.customServiceTitles,
                            l10n = l10n,
                            onActionClick = { action ->
                                when (action) {
                                    WritingAction.TONE -> showToneSheet = true
                                    WritingAction.TRANSLATE -> {
                                        if (ui.inputText.isBlank()) {
                                            vm.setLanguageStripVisible(!ui.showLanguageStrip)
                                        } else {
                                            vm.runAction(WritingAction.TRANSLATE)
                                        }
                                    }
                                    else -> vm.runAction(action)
                                }
                            },
                        )

                        if (ui.isLoading || ui.outputText.isNotEmpty() || ui.errorMessage != null) {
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
                                onRetry = { vm.runAction(ui.activeAction ?: WritingAction.TRANSLATE, tone = ui.activeTone) },
                                onStop = vm::cancelActive,
                                onOpenExternal = { SystemHelpers.openUrl(context, it) },
                            )
                        }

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

                if (showToneSheet) {
                    ModalBottomSheet(
                        onDismissRequest = { showToneSheet = false },
                        containerColor = colors.surface.copy(alpha = 0.98f),
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp)
                                .padding(bottom = 28.dp),
                        ) {
                            Text(l10n.pickTone, color = colors.textPrimary, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                            Spacer(Modifier.height(12.dp))
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                WritingTone.entries.forEach { tone ->
                                    Text(
                                        text = l10n.toneTitle(tone),
                                        color = colors.textPrimary,
                                        fontSize = 13.5.sp,
                                        fontWeight = FontWeight.Medium,
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(colors.surfaceElevated)
                                            .border(0.8.dp, colors.cardBorder, RoundedCornerShape(12.dp))
                                            .clickable {
                                                showToneSheet = false
                                                vm.runAction(WritingAction.TONE, tone = tone)
                                            }
                                            .padding(horizontal = 14.dp, vertical = 9.dp),
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    companion object {
        const val ACTION_BUBBLE_QUICK = "com.ritalai.app.action.BUBBLE_QUICK"
        const val EXTRA_FROM_BUBBLE = "extra_from_bubble"
    }
}
