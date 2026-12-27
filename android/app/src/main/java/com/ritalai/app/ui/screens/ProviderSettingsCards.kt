package com.ritalai.app.ui.screens

import androidx.compose.foundation.LocalIndication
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
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Login
import androidx.compose.material.icons.outlined.Bolt
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.ApiKeyDetector
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.ui.ConnectionTestState
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.SignInStep
import com.ritalai.app.ui.TestOrigin
import com.ritalai.app.ui.WorkbenchUiState
import com.ritalai.app.ui.components.ErrorDetails
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens
import kotlinx.coroutines.delay

private const val AUTO_TEST_DELAY_MS = 700L
private const val MIN_KEY_LENGTH = 16

internal val PASSWORD_KEYBOARD_OPTIONS = KeyboardOptions(
    keyboardType = KeyboardType.Password,
    autoCorrectEnabled = false,
)

/** "In use" when this provider is selected, otherwise a button that selects it. */
@Composable
private fun UseProviderButton(provider: AIProvider, settings: RitalSettings, vm: MainViewModel, l10n: L10n) {
    val colors = LocalRitalColors.current
    if (settings.selectedProvider == provider) {
        Text(l10n.inUse, color = colors.success, fontSize = 12.5.sp, fontWeight = FontWeight.Bold)
    } else {
        OutlinedButton(
            onClick = {
                vm.clearModelTestState()
                vm.updateSettings { it.copy(selectedProvider = provider, activeSavedModelId = null) }
            },
            modifier = Modifier.defaultMinSize(minHeight = RitalTokens.TouchTarget),
        ) { Text(l10n.use, fontSize = 12.sp) }
    }
}

@Composable
internal fun AutomaticProviderCard(settings: RitalSettings, ui: WorkbenchUiState, vm: MainViewModel, l10n: L10n) {
    val colors = LocalRitalColors.current
    SettingsSectionCard(l10n.autoProvider) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(l10n.autoProviderHint, color = colors.textPrimary, fontSize = 12.5.sp, modifier = Modifier.weight(1f))
                UseProviderButton(AIProvider.AUTO, settings, vm, l10n)
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Column(Modifier.weight(1f)) {
                    Text(l10n.allowFreeSource, color = colors.textPrimary, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                    Text(l10n.freeSourceConsent, color = colors.textSecondary, fontSize = 11.sp)
                }
                Switch(
                    checked = settings.freeSourceConsent,
                    onCheckedChange = { allowed ->
                        vm.clearModelTestState()
                        vm.updateSettings { it.copy(freeSourceConsent = allowed) }
                    },
                    colors = SwitchDefaults.colors(checkedTrackColor = colors.accent),
                )
            }
            if (settings.freeSourceConsent) {
                ConnectionTestSection(
                    test = ui.connectionTest?.takeIf { it.origin == TestOrigin.AUTOMATIC },
                    enabled = true,
                    l10n = l10n,
                    onTest = { vm.testModelConnection(TestOrigin.AUTOMATIC, AIProvider.AUTO) },
                    onCancel = vm::clearModelTestState,
                )
            }
        }
    }
}

@Composable
internal fun OpenRouterSignInCard(settings: RitalSettings, vm: MainViewModel, l10n: L10n) {
    val colors = LocalRitalColors.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val keys by vm.providersWithKeys.collectAsStateWithLifecycle()
    val signIn by vm.signIn.collectAsStateWithLifecycle()
    var code by remember { mutableStateOf("") }
    var showCode by remember { mutableStateOf(false) }
    val signedIn = keys?.contains(AIProvider.OPENROUTER) == true

    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_PAUSE) showCode = false
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    LaunchedEffect(signIn.step) {
        if (signIn.step == SignInStep.IDLE) {
            code = ""
            showCode = false
        }
    }

    SettingsSectionCard(l10n.signInOpenRouter) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (signIn.step != SignInStep.IDLE) {
                val exchanging = signIn.step == SignInStep.EXCHANGING
                Text(l10n.signInSteps, color = colors.textPrimary, fontSize = 12.5.sp)
                OutlinedTextField(
                    value = code,
                    onValueChange = { code = it },
                    label = { Text(l10n.signInCode) },
                    singleLine = true,
                    enabled = !exchanging,
                    visualTransformation = if (showCode) VisualTransformation.None else PasswordVisualTransformation(),
                    keyboardOptions = PASSWORD_KEYBOARD_OPTIONS,
                    trailingIcon = {
                        IconButton(onClick = { showCode = !showCode }) {
                            Icon(
                                imageVector = if (showCode) Icons.Outlined.VisibilityOff else Icons.Outlined.Visibility,
                                contentDescription = if (showCode) l10n.hideKey else l10n.showKey,
                                tint = colors.textSecondary,
                            )
                        }
                    },
                    colors = settingsFieldColors(),
                    modifier = Modifier.fillMaxWidth(),
                )
                Button(
                    onClick = { vm.submitOpenRouterCode(code) },
                    enabled = !exchanging && code.isNotBlank(),
                    colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = RitalTokens.TouchTarget),
                ) {
                    if (exchanging) {
                        CircularProgressIndicator(modifier = Modifier.size(15.dp), strokeWidth = 2.dp, color = colors.onAccent)
                    } else {
                        Text(l10n.confirm, fontSize = 12.5.sp, fontWeight = FontWeight.Bold)
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS)) {
                    TextButton(
                        onClick = { vm.startOpenRouterSignIn() },
                        enabled = !exchanging,
                        modifier = Modifier.defaultMinSize(minHeight = RitalTokens.TouchTarget),
                    ) {
                        Text(l10n.startOver, color = colors.accent, fontSize = 12.sp)
                    }
                    TextButton(
                        onClick = vm::cancelOpenRouterSignIn,
                        modifier = Modifier.defaultMinSize(minHeight = RitalTokens.TouchTarget),
                    ) {
                        Text(l10n.cancel, color = colors.textSecondary, fontSize = 12.sp)
                    }
                }
            } else if (signedIn) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = l10n.signedIn,
                        color = colors.success,
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.weight(1f),
                    )
                    UseProviderButton(AIProvider.OPENROUTER, settings, vm, l10n)
                    TextButton(
                        onClick = vm::signOutOpenRouter,
                        modifier = Modifier.defaultMinSize(minHeight = RitalTokens.TouchTarget),
                    ) {
                        Text(l10n.signOut, color = colors.danger, fontSize = 12.sp)
                    }
                }
            } else {
                Text(l10n.signInOpenRouterHint, color = colors.textPrimary, fontSize = 12.5.sp)
                Button(
                    onClick = { vm.startOpenRouterSignIn() },
                    colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = RitalTokens.TouchTarget),
                ) {
                    Icon(Icons.AutoMirrored.Outlined.Login, null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(l10n.signInOpenRouter, fontSize = 12.5.sp, fontWeight = FontWeight.Bold)
                }
            }
            signIn.errorKind?.let { Text(l10n.signInError(it), color = colors.danger, fontSize = 12.sp) }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun PasteKeyCard(settings: RitalSettings, ui: WorkbenchUiState, vm: MainViewModel, l10n: L10n) {
    val colors = LocalRitalColors.current
    val lifecycleOwner = LocalLifecycleOwner.current
    var draft by remember { mutableStateOf("") }
    var showDraft by remember { mutableStateOf(false) }
    var chosen by remember { mutableStateOf<AIProvider?>(null) }

    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_PAUSE) showDraft = false
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    val key = draft.trim()
    val detected = ApiKeyDetector.detect(key)
    val selectedFallback = settings.selectedProvider.takeIf { it != AIProvider.AUTO && key.startsWith("sk-") }
    val target = detected ?: chosen ?: selectedFallback
    val longEnough = key.length >= MIN_KEY_LENGTH
    val test = ui.connectionTest?.takeIf { it.origin == TestOrigin.PASTED_KEY }

    LaunchedEffect(key, target) {
        if (longEnough && target != null) {
            delay(AUTO_TEST_DELAY_MS)
            vm.testPastedKey(target, key)
        }
    }
    LaunchedEffect(test?.isSuccess) {
        if (test?.isSuccess == true) {
            draft = ""
            showDraft = false
            chosen = null
        }
    }

    SettingsSectionCard(l10n.pasteKeyTitle) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(l10n.pasteKeyHint, color = colors.textPrimary, fontSize = 12.5.sp)
            OutlinedTextField(
                value = draft,
                onValueChange = {
                    draft = it
                    chosen = null
                    vm.clearModelTestState()
                },
                label = { Text(l10n.apiKey) },
                supportingText = {
                    Text(target?.displayName ?: l10n.encryptedHint, fontSize = 11.sp, color = colors.textSecondary)
                },
                visualTransformation = if (showDraft) VisualTransformation.None else PasswordVisualTransformation(),
                keyboardOptions = PASSWORD_KEYBOARD_OPTIONS,
                trailingIcon = {
                    IconButton(onClick = { showDraft = !showDraft }) {
                        Icon(
                            imageVector = if (showDraft) Icons.Outlined.VisibilityOff else Icons.Outlined.Visibility,
                            contentDescription = if (showDraft) l10n.hideKey else l10n.showKey,
                            tint = colors.textSecondary,
                        )
                    }
                },
                singleLine = true,
                colors = settingsFieldColors(),
                modifier = Modifier.fillMaxWidth(),
            )
            if (longEnough && detected == null) {
                Text(l10n.chooseKeyProvider, color = colors.warning, fontSize = 12.sp)
                FlowRow(
                    modifier = Modifier.selectableGroup(),
                    horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                    verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                ) {
                    AIProvider.entries.filter { it != AIProvider.AUTO }.forEach { p ->
                        val isChosen = target == p
                        val interaction = remember { MutableInteractionSource() }
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .defaultMinSize(minWidth = RitalTokens.TouchTarget, minHeight = RitalTokens.TouchTarget)
                                .clip(RoundedCornerShape(10.dp))
                                .background(if (isChosen) colors.accent.copy(alpha = 0.18f) else colors.surfaceElevated)
                                .border(
                                    if (isChosen) 1.2.dp else 0.8.dp,
                                    if (isChosen) colors.accent else colors.cardBorder,
                                    RoundedCornerShape(10.dp),
                                )
                                .clickable(
                                    interactionSource = interaction,
                                    indication = LocalIndication.current,
                                    role = Role.RadioButton,
                                ) { chosen = p }
                                .semantics { selected = isChosen }
                                .padding(horizontal = 12.dp, vertical = 6.dp),
                        ) {
                            Text(
                                text = p.shortName,
                                color = colors.textPrimary,
                                fontSize = 12.sp,
                                fontWeight = if (isChosen) FontWeight.Bold else FontWeight.Medium,
                            )
                        }
                    }
                }
            }
            if (test != null || (longEnough && target != null)) {
                ConnectionTestSection(
                    test = test,
                    enabled = longEnough && target != null,
                    l10n = l10n,
                    onTest = { if (target != null) vm.testPastedKey(target, key) },
                    onCancel = vm::clearModelTestState,
                )
            }
        }
    }
}

/** Test button that turns into Cancel while running, with the result and collapsed technical details. */
@Composable
internal fun ConnectionTestSection(
    test: ConnectionTestState?,
    enabled: Boolean,
    l10n: L10n,
    onTest: () -> Unit,
    onCancel: () -> Unit,
) {
    val colors = LocalRitalColors.current
    val running = test?.isRunning == true
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Button(
            onClick = if (running) onCancel else onTest,
            enabled = running || enabled,
            colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = RitalTokens.TouchTarget),
        ) {
            if (running) {
                CircularProgressIndicator(modifier = Modifier.size(15.dp), strokeWidth = 2.dp, color = colors.onAccent)
                Spacer(Modifier.width(8.dp))
                Text("${l10n.testingConnection} ${l10n.cancel}", fontSize = 12.5.sp, fontWeight = FontWeight.Bold)
            } else {
                Icon(Icons.Outlined.Bolt, null, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text(l10n.testConnection, fontSize = 12.5.sp, fontWeight = FontWeight.Bold)
            }
        }
        if (test != null && !running) {
            val errorKind = test.errorKind
            if (errorKind != null) {
                Text(l10n.aiError(errorKind), color = colors.danger, fontSize = 12.sp, fontWeight = FontWeight.Medium)
                if (!test.details.isNullOrBlank()) ErrorDetails(test.details, l10n)
            } else {
                Text(
                    text = l10n.testSucceeded(test.model, test.elapsedMs),
                    color = colors.success,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                )
                test.unavailableModel?.let {
                    Text(l10n.testUsedDefault(it), color = colors.warning, fontSize = 12.sp)
                }
            }
        }
    }
}
