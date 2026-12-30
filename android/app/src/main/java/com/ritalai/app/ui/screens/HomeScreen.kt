package com.ritalai.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.SystemUpdate
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.RitalAccessibilityService
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.WorkbenchUiState
import com.ritalai.app.ui.components.DropProblem
import com.ritalai.app.ui.components.Lucide
import com.ritalai.app.ui.components.QuickMenu
import com.ritalai.app.ui.components.UpdateCard
import com.ritalai.app.ui.components.VoiceButton
import com.ritalai.app.ui.components.appendSpoken
import com.ritalai.app.ui.components.menuColors
import com.ritalai.app.ui.theme.LocalRitalColors

private val Card = RoundedCornerShape(16.dp)

/** The start of the app: one large field, and under it everything the short menu offers. */
@Composable
fun HomeScreen(
    settings: RitalSettings,
    ui: WorkbenchUiState,
    isSpeaking: Boolean,
    vm: MainViewModel,
    l10n: L10n,
    onSignIn: () -> Unit,
    onHistory: () -> Unit,
    onSettings: () -> Unit,
    onEnableBubble: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    val context = LocalContext.current
    val arabic = l10n.lang == AppLanguage.ARABIC
    fun t(ar: String, en: String) = if (arabic) ar else en

    // Permissions are granted in system settings, so look again on every return.
    var accessibility by remember { mutableStateOf(RitalAccessibilityService.isEnabled(context)) }
    var overlay by remember { mutableStateOf(SystemHelpers.canDrawOverlays(context)) }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        accessibility = RitalAccessibilityService.isEnabled(context)
        overlay = SystemHelpers.canDrawOverlays(context)
    }
    val iconOn = settings.showFloatingBubble && overlay
    val working = iconOn && accessibility

    Column(
        modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                "RitalAI",
                color = colors.textPrimary,
                fontSize = 28.sp,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.weight(1f).semantics { heading() },
            )
            val release = ui.latestRelease
            if (release != null) {
                Box {
                    HeaderIcon(Icons.Outlined.SystemUpdate, "${l10n.updateAvailable}: ${release.tagName}", vm::showUpdate)
                    Box(Modifier.align(Alignment.TopEnd).padding(6.dp).size(9.dp).clip(CircleShape).background(colors.accent))
                }
            }
            HeaderIcon(Icons.Outlined.History, l10n.navHistory, onHistory)
            HeaderIcon(Lucide.Settings, l10n.navSettings, onSettings)
        }

        val release = ui.latestRelease
        val snoozed = release?.version == ui.snoozedUpdate && System.currentTimeMillis() < ui.updateSnoozedUntil
        if (release != null && !snoozed) UpdateCard(release, l10n, vm::snoozeUpdate)

        // Only worth the room while something is off.
        if (!working) {
            Row(
                Modifier.fillMaxWidth().clip(Card).border(1.dp, colors.cardBorder, Card).padding(horizontal = 14.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Box(Modifier.size(9.dp).clip(CircleShape).background(colors.warning))
                Text(t("الأيقونة العائمة متوقفة", "The floating icon is off"), color = colors.textPrimary, fontSize = 13.sp, modifier = Modifier.weight(1f))
                Text(
                    t("تفعيل", "Enable"),
                    color = Color(0xFF1A73E8),
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .clickable(role = Role.Button) {
                            if (!iconOn) onEnableBubble(true) else RitalAccessibilityService.openSettings(context)
                        }
                        .padding(8.dp),
                )
            }
        }

        Column(Modifier.fillMaxWidth().clip(Card).background(colors.surfaceElevated).padding(8.dp)) {
            OutlinedTextField(
                value = ui.inputText,
                onValueChange = vm::setInputText,
                placeholder = { Text(l10n.inputPlaceholder, color = colors.textSecondary, fontSize = 15.sp) },
                // English starts from the left and Arabic from the right, whatever the app's language.
                textStyle = LocalTextStyle.current.copy(
                    textDirection = if (ui.inputText.isEmpty()) TextDirection.Unspecified else TextDirection.Content,
                ),
                minLines = 6,
                maxLines = 12,
                colors = OutlinedTextFieldDefaults.colors(
                    focusedBorderColor = Color.Transparent,
                    unfocusedBorderColor = Color.Transparent,
                    focusedTextColor = colors.textPrimary,
                    unfocusedTextColor = colors.textPrimary,
                    cursorColor = colors.accent,
                ),
                modifier = Modifier.fillMaxWidth(),
            )
            // The picture goes along with a question, so it must not wait unseen.
            if (!ui.pendingImageBase64.isNullOrEmpty()) {
                FieldButton(t("صورة مرفقة ×", "Image attached ×"), vm::clearPendingImage)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                FieldButton(t("لصق", "Paste")) {
                    val clip = SystemHelpers.readFromClipboard(context)
                    if (clip.isNotBlank()) vm.setInputText(clip)
                }
                if (ui.inputText.isNotEmpty()) {
                    FieldButton(l10n.copy) { SystemHelpers.copyToClipboard(context, ui.inputText) }
                }
                if (ui.inputText.isNotEmpty() || !ui.pendingImageBase64.isNullOrEmpty()) {
                    FieldButton(l10n.clear) { vm.clearWorkspace() }
                }
                Spacer(Modifier.weight(1f))
                VoiceButton(l10n, tint = colors.textSecondary) { vm.setInputText(appendSpoken(ui.inputText, it)) }
            }
        }

        BoxWithConstraints(
            Modifier.fillMaxWidth().clip(Card).background(menuColors().bg).border(1.dp, colors.cardBorder, Card).padding(8.dp),
        ) {
            QuickMenu(
                vm = vm,
                ui = ui,
                settings = settings,
                l10n = l10n,
                isSpeaking = isSpeaking,
                availableWidth = maxWidth,
                dropProblem = DropProblem.NONE,
                startsTranslating = false,
                onReplace = null,
                onSignIn = onSignIn,
                onOpenSettings = onSettings,
                onOpenFullApp = {},
                page = true,
            )
        }
    }
}

@Composable
private fun HeaderIcon(icon: ImageVector, label: String, onClick: () -> Unit) {
    val colors = LocalRitalColors.current
    Box(
        Modifier.size(44.dp).clip(Card).background(colors.surfaceElevated).clickable(role = Role.Button, onClick = onClick),
        Alignment.Center,
    ) {
        Icon(icon, contentDescription = label, tint = colors.textPrimary, modifier = Modifier.size(22.dp))
    }
}

@Composable
private fun FieldButton(label: String, onClick: () -> Unit) {
    Text(
        label,
        color = LocalRitalColors.current.textPrimary,
        fontSize = 13.sp,
        fontWeight = FontWeight.Bold,
        modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 12.dp, vertical = 10.dp),
    )
}

/** The way home now that there is no bottom bar. */
@Composable
fun BackRow(title: String, label: String, onBack: () -> Unit) {
    val colors = LocalRitalColors.current
    Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier.size(44.dp).clip(CircleShape).clickable(onClickLabel = label, role = Role.Button, onClick = onBack),
            Alignment.Center,
        ) {
            Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = label, tint = colors.textPrimary)
        }
        Text(title, color = colors.textPrimary, fontSize = 16.sp, fontWeight = FontWeight.Bold)
    }
}
