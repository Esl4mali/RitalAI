package com.ritalai.app.ui.screens

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.AppearanceMode
import com.ritalai.app.core.model.MenuItem
import com.ritalai.app.core.model.ModelCatalogs
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.WorkbenchUiState
import com.ritalai.app.ui.components.Lucide
import com.ritalai.app.ui.components.MenuColors
import com.ritalai.app.ui.components.RitalLogo
import com.ritalai.app.ui.components.menuColors
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.accessibleAccent

/** Pages of the one-page settings. 0..4 are the older detailed sections, reached from "Advanced". */
object SettingsPage {
    const val HOME = -1
    const val TRANSLATION = 10
    const val AI = 11
    const val MENU = 12
    const val LOOK = 13
    const val ADVANCED = 14

    fun parent(page: Int): Int = if (page in 0..4) ADVANCED else HOME
}

private val IconColors = listOf("#21d4ed", "#3b82f5", "#0fba82", "#fa7317", "#8c5cf5")

/** The free models offered by name; the rest of the list only serves "automatic". */
private val NamedFreeModels = listOf(
    Triple("nvidia/nemotron-3.5-super-vl:free", "Nemotron Super", "nvidia"),
    Triple("upstage/solar-mini-4-5-free", "Solar Mini", "upstage"),
    Triple("nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free", "Nemotron Nano", "nvidia"),
)

@Composable
internal fun SettingsPageContent(
    page: Int,
    settings: RitalSettings,
    ui: WorkbenchUiState,
    vm: MainViewModel,
    l10n: L10n,
    onOpen: (Int) -> Unit,
    onOpenHistory: () -> Unit,
) {
    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(top = 6.dp, bottom = 20.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        when (page) {
            SettingsPage.TRANSLATION -> TranslationPage(settings, ui, vm, l10n)
            SettingsPage.AI -> AiPage(settings, vm, l10n, onOpen)
            SettingsPage.MENU -> MenuPage(settings, vm, l10n)
            SettingsPage.LOOK -> LookPage(settings, vm, l10n)
            SettingsPage.ADVANCED -> AdvancedPage(l10n, onOpen, onOpenHistory)
            else -> HomePage(settings, vm, l10n, onOpen)
        }
    }
}

private fun L10n.text(ar: String, en: String) = if (lang == AppLanguage.ARABIC) ar else en

private fun L10n.providerName(provider: AIProvider) =
    if (provider == AIProvider.AUTO) text("مجاني تلقائي", "Free automatic") else provider.displayName

private fun TranslationLanguage.name(l10n: L10n) = l10n.text(arabicName, englishName)

@Composable
private fun HomePage(settings: RitalSettings, vm: MainViewModel, l10n: L10n, onOpen: (Int) -> Unit) {
    val context = LocalContext.current
    Group {
        Toggle(l10n.text("ترجمة تلقائية", "Auto translate"), settings.autoTranslate) { on ->
            vm.updateSettings { it.copy(autoTranslate = on) }
        }
        Toggle(l10n.text("الأيقونة العائمة", "Floating icon"), settings.showFloatingBubble) { on ->
            // Without the overlay permission, the system page has the steps to grant it.
            if (on && !SystemHelpers.canDrawOverlays(context)) onOpen(4) else vm.setFloatingBubbleEnabled(on)
        }
    }
    Group {
        Nav(l10n.text("الترجمة", "Translation"), l10n.engineTitle(settings.translationEngine)) { onOpen(SettingsPage.TRANSLATION) }
        Nav(l10n.text("الذكاء الاصطناعي", "AI"), l10n.providerName(settings.selectedProvider)) { onOpen(SettingsPage.AI) }
        Nav(l10n.text("أزرار القايمة", "Menu buttons"), settings.menuItems.size.toString()) { onOpen(SettingsPage.MENU) }
        Nav(l10n.text("الشكل والحركة", "Look and motion"), l10n.themeName(settings.appearanceMode)) { onOpen(SettingsPage.LOOK) }
    }
    Group { Nav(l10n.text("متقدم", "Advanced")) { onOpen(SettingsPage.ADVANCED) } }
}

private fun L10n.themeName(mode: AppearanceMode) = when (mode) {
    AppearanceMode.SYSTEM -> text("تلقائي", "System")
    AppearanceMode.DARK -> text("غامق", "Dark")
    AppearanceMode.LIGHT -> text("فاتح", "Light")
}

@Composable
private fun TranslationPage(settings: RitalSettings, ui: WorkbenchUiState, vm: MainViewModel, l10n: L10n) {
    var open by rememberSaveable { mutableStateOf("") }
    fun toggle(key: String) {
        open = if (open == key) "" else key
    }
    val languages = TranslationLanguage.entries.filter { it != TranslationLanguage.AUTO }
    Group(l10n.text("الترجمة التلقائية بتتنقل بينهم", "Auto translate switches between these")) {
        Unfold(l10n.text("لغتي", "My language"), settings.myLanguage, languages, open == "my", { it.name(l10n) }, { toggle("my") }) { pick ->
            open = ""
            vm.updateSettings { it.copy(myLanguage = pick) }
        }
        Unfold(l10n.text("اللغة التانية", "Other language"), settings.otherLanguage, languages, open == "other", { it.name(l10n) }, { toggle("other") }) { pick ->
            open = ""
            vm.updateSettings { it.copy(otherLanguage = pick) }
        }
    }
    Group {
        val engines = TranslationEngine.entries.toList()
        Unfold(l10n.text("المحرك", "Engine"), settings.translationEngine, engines, open == "engine", l10n::engineTitle, { toggle("engine") }) { pick ->
            open = ""
            vm.updateSettings {
                it.copy(translationEngine = pick, enabledTranslationEngines = (it.enabledTranslationEngines + pick).distinct())
            }
        }
        if (settings.translationEngine == TranslationEngine.MLKIT_ON_DEVICE) {
            val pair = listOf(settings.myLanguage, settings.otherLanguage)
            val ready = pair.all { it.isoCode in ui.downloadedMlKitCodes }
            val busy = pair.any { it.isoCode in ui.downloadingMlKitCodes }
            Line(
                l10n.text("حزمة اللغة (من غير إنترنت)", "Offline language pack"),
                value = when {
                    busy -> l10n.downloading
                    ready -> l10n.text("جاهزة", "Ready")
                    else -> l10n.text("تنزيل", "Download")
                },
            ) { if (!ready && !busy) pair.forEach(vm::downloadMlKitModel) }
            ui.mlKitError?.let { Caption(it) }
        }
        if (settings.translationEngine == TranslationEngine.LIBRE_TRANSLATE) {
            var url by remember { mutableStateOf(settings.libreTranslateURL) }
            Field(url, l10n.text("رابط خادم LibreTranslate", "LibreTranslate server")) {
                url = it
                vm.setLibreTranslateUrlDebounced(it)
            }
        }
    }
}

@Composable
private fun AiPage(settings: RitalSettings, vm: MainViewModel, l10n: L10n, onOpen: (Int) -> Unit) {
    var choosing by rememberSaveable { mutableStateOf(false) }
    val provider = settings.selectedProvider
    Group {
        Unfold(l10n.text("المزود", "Provider"), provider, AIProvider.entries.toList(), choosing, l10n::providerName, { choosing = !choosing }) { pick ->
            choosing = false
            vm.clearModelTestState()
            vm.updateSettings { it.copy(selectedProvider = pick, activeSavedModelId = null) }
        }
    }
    if (provider == AIProvider.AUTO) {
        Group(l10n.text("الموديل المجاني (من غير مفتاح ولا تسجيل)", "Free model (no key, no account)")) {
            val listed = ModelCatalogs.current.auto.map { it.model }
            Choice(l10n.text("تلقائي", "Automatic"), l10n.text("لو موديل وقع بيبدل لوحده", "Switches by itself when one fails"), settings.freeModel.isEmpty()) {
                vm.updateSettings { it.copy(freeModel = "") }
            }
            NamedFreeModels.filter { it.first in listed }.forEach { (id, name, vendor) ->
                val note = if (id == listed.firstOrNull()) "$vendor · " + l10n.text("الافتراضي", "default") else vendor
                Choice(name, note, settings.freeModel == id) { vm.updateSettings { it.copy(freeModel = id) } }
            }
        }
        Group {
            Toggle(l10n.text("موافق على الخدمة المجانية", "Allow the free service"), settings.freeSourceConsent) { on ->
                vm.updateSettings { it.copy(freeSourceConsent = on) }
            }
        }
        Caption(l10n.text("النص بيتبعت لخدمة Kilo، وممكن مزود الموديل يسجله. متبعتش بيانات حساسة.", "Text is sent to Kilo and the model host may log it. Don't send sensitive data."))
    } else {
        Group {
            val needsKey = provider.apiKeyURL != null || provider == AIProvider.CUSTOM
            if (provider == AIProvider.CUSTOM) {
                var url by remember(provider) { mutableStateOf(settings.customBaseURL) }
                Field(url, l10n.text("رابط الخادم", "Server URL")) {
                    url = it
                    vm.setCustomBaseUrlDebounced(it)
                }
            }
            if (needsKey) {
                val base = settings.baseUrlFor(provider)
                var key by remember(provider, base) { mutableStateOf("") }
                LaunchedEffect(provider, base) { key = vm.loadApiKey(provider, base) }
                Field(
                    value = key,
                    hint = l10n.text("مفتاح API (بيتحفظ مشفر)", "API key (stored encrypted)"),
                    secret = true,
                    onDone = { vm.setApiKey(provider, key.trim(), base) },
                ) { key = it }
            }
            // Model list, connection test, sign-in and saved profiles live on the detailed page.
            Nav(l10n.text("الموديل وباقي الخيارات", "Model and more"), settings.activeModelFor(provider)) { onOpen(0) }
        }
    }
}

@Composable
private fun MenuPage(settings: RitalSettings, vm: MainViewModel, l10n: L10n) {
    Group(
        l10n.text(
            "بحد أقصى ${MenuItem.LIMIT} (مختار ${settings.menuItems.size}). الباقي تحت \"المزيد\".",
            "Up to ${MenuItem.LIMIT} (${settings.menuItems.size} picked). The rest is under \"More\".",
        ),
    ) {
        MenuItem.entries.forEach { item ->
            Toggle(l10n.menuItem(item), item in settings.menuItems) { on ->
                vm.updateSettings {
                    val next = if (on) (it.menuItems + item).distinct() else it.menuItems - item
                    if (next.size > MenuItem.LIMIT) it else it.copy(menuItems = next)
                }
            }
        }
    }
}

private fun hex(color: Color): String = "#%06x".format(color.toArgb() and 0xFFFFFF)

@Composable
private fun LookPage(settings: RitalSettings, vm: MainViewModel, l10n: L10n) {
    val colors = menuColors()
    val rgb = settings.effectiveIconRGB()
    val current = Color(rgb.r, rgb.g, rgb.b)
    val currentHex = settings.iconColor.ifEmpty { hex(current) }.lowercase()
    val custom = currentHex !in IconColors
    Group(l10n.text("لون الأيقونة", "Icon color")) {
        Row(Modifier.fillMaxWidth().padding(top = 14.dp), Arrangement.spacedBy(24.dp, Alignment.CenterHorizontally)) {
            Preview(l10n.text("العائمة", "Floating"), colors) {
                Box(
                    Modifier.size(52.dp).clip(CircleShape).background(colors.bg).border(1.5.dp, current, CircleShape),
                    Alignment.Center,
                ) {
                    RitalLogo(size = 40.dp, accentColor = accessibleAccent(current, LocalRitalColors.current.isDark, colors.bg), background = false)
                }
            }
            // The app icon keeps the brand color.
            Preview(l10n.text("التطبيق", "App"), colors) {
                Box(Modifier.size(52.dp).clip(RoundedCornerShape(14.dp)).background(Color.Black), Alignment.Center) {
                    RitalLogo(size = 40.dp, accentColor = Color(0xFF22D3EE), background = false)
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(12.dp), Arrangement.spacedBy(14.dp, Alignment.CenterHorizontally)) {
            IconColors.forEach { value ->
                val color = Color(android.graphics.Color.parseColor(value))
                Swatch(value, currentHex == value, Modifier.background(color)) { vm.updateSettings { it.copy(iconColor = value) } }
            }
            Swatch(
                l10n.text("لون مخصص", "Custom color"),
                custom,
                Modifier.background(Brush.sweepGradient(listOf(Color.Red, Color.Yellow, Color.Green, Color.Cyan, Color.Blue, Color.Magenta, Color.Red))),
            ) { vm.updateSettings { it.copy(iconColor = hex(Color.hsl(188f, 0.8f, 0.55f))) } }
        }
        if (custom) {
            val hsv = remember(currentHex) { FloatArray(3).also { android.graphics.Color.colorToHSV(current.toArgb(), it) } }
            var hue by remember(currentHex) { mutableFloatStateOf(hsv[0]) }
            val rainbow = Brush.horizontalGradient(listOf(Color.Red, Color.Yellow, Color.Green, Color.Cyan, Color.Blue, Color.Magenta, Color.Red))
            Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 8.dp), Alignment.Center) {
                Box(Modifier.fillMaxWidth().height(8.dp).clip(RoundedCornerShape(4.dp)).background(rainbow))
                Slider(
                    value = hue,
                    onValueChange = { hue = it },
                    onValueChangeFinished = { vm.updateSettings { it.copy(iconColor = hex(Color.hsl(hue, 0.8f, 0.55f))) } },
                    valueRange = 0f..360f,
                    colors = SliderDefaults.colors(
                        thumbColor = Color.White,
                        activeTrackColor = Color.Transparent,
                        inactiveTrackColor = Color.Transparent,
                    ),
                    modifier = Modifier.semantics { contentDescription = l10n.text("اختار اللون", "Pick the color") },
                )
            }
        }
    }
    Group(l10n.text("المظهر", "Appearance")) {
        Row(
            modifier = Modifier.padding(8.dp).clip(RoundedCornerShape(11.dp)).background(colors.line).padding(2.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            AppearanceMode.entries.forEach { mode ->
                val on = settings.appearanceMode == mode
                Box(
                    Modifier
                        .weight(1f)
                        .height(32.dp)
                        .clip(RoundedCornerShape(9.dp))
                        .background(if (on) colors.bg else Color.Transparent)
                        .clickable(role = Role.RadioButton) { vm.updateSettings { it.copy(appearanceMode = mode) } },
                    Alignment.Center,
                ) {
                    Text(l10n.themeName(mode), color = if (on) colors.text else colors.muted, fontSize = 12.sp)
                }
            }
        }
    }
    Group {
        Slide(l10n.text("الحجم", "Size"), settings.uiScale.toFloat(), 80f..120f, steps = 7, label = { "${it.toInt()}%" }) { value ->
            vm.updateSettings { it.copy(uiScale = Math.round(value / 5f) * 5) }
        }
        Slide(l10n.text("الحركة", "Motion"), settings.motionSeconds, 0.5f..1.5f, steps = 9, label = { "%.1f".format(it) + l10n.text("ث", "s") }) { value ->
            vm.updateSettings { it.copy(motionSeconds = Math.round(value * 10f) / 10f) }
        }
    }
    Group(l10n.text("الأيقونة العائمة", "Floating icon")) {
        Toggle(l10n.text("الأيقونة تستخبى وقت الخمول", "Hide half of the icon when idle"), settings.hideBubbleWhenIdle) { on ->
            vm.updateSettings { it.copy(hideBubbleWhenIdle = on) }
        }
    }
}

@Composable
private fun AdvancedPage(l10n: L10n, onOpen: (Int) -> Unit, onOpenHistory: () -> Unit) {
    Group {
        Nav(l10n.text("القواميس والأوامر المخصصة والإضافات", "Glossaries, custom commands, extensions")) { onOpen(2) }
        Nav(l10n.text("الموديلات المحفوظة والمفاتيح", "Saved models and keys")) { onOpen(0) }
        Nav(l10n.text("محركات الترجمة وحزمها", "Translation engines and packs")) { onOpen(1) }
        Nav(l10n.text("لغة الواجهة", "Interface language")) { onOpen(3) }
        Nav(l10n.text("الأيقونة والصلاحيات والتحديثات", "Icon, permissions, updates")) { onOpen(4) }
        Nav(l10n.text("السجل", "History"), onClick = onOpenHistory)
    }
}

@Composable
private fun Group(caption: String? = null, content: @Composable ColumnScope.() -> Unit) {
    val colors = menuColors()
    Column {
        if (caption != null) Caption(caption)
        Column(
            modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(LocalRitalColors.current.surface).animateContentSize().padding(vertical = 2.dp),
            content = content,
        )
    }
}

@Composable
private fun Caption(text: String) {
    Text(text, color = menuColors().muted, fontSize = 12.sp, modifier = Modifier.padding(horizontal = 6.dp).padding(bottom = 6.dp))
}

@Composable
private fun Line(
    title: String,
    modifier: Modifier = Modifier,
    value: String = "",
    trailing: @Composable () -> Unit = {},
    onClick: () -> Unit,
) {
    val colors = menuColors()
    Column {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable(role = Role.Button, onClick = onClick)
                .then(modifier)
                .heightIn(min = 52.dp)
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(title, color = colors.text, fontSize = 14.sp, modifier = Modifier.weight(1f))
            if (value.isNotEmpty()) {
                Text(value, color = colors.muted, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 160.dp))
            }
            trailing()
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(colors.line))
    }
}

@Composable
private fun Nav(title: String, value: String = "", onClick: () -> Unit) {
    val ltr = LocalLayoutDirection.current == LayoutDirection.Ltr
    val muted = menuColors().muted
    Line(
        title,
        value = value,
        trailing = {
            Icon(
                Lucide.ChevronRight,
                contentDescription = null,
                tint = muted,
                modifier = Modifier.size(16.dp).graphicsLayer { rotationZ = if (ltr) 0f else 180f },
            )
        },
        onClick = onClick,
    )
}

@Composable
private fun Toggle(title: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    val colors = menuColors()
    Line(
        title,
        trailing = {
            Switch(
                checked = checked,
                onCheckedChange = onChange,
                colors = SwitchDefaults.colors(
                    checkedTrackColor = colors.strong,
                    checkedThumbColor = colors.bg,
                    uncheckedTrackColor = colors.line,
                    uncheckedThumbColor = colors.muted,
                    uncheckedBorderColor = colors.line,
                ),
            )
        },
        onClick = { onChange(!checked) },
    )
}

/** A row that unfolds its choices in place. */
@Composable
private fun <T> Unfold(
    title: String,
    selected: T,
    options: List<T>,
    open: Boolean,
    name: (T) -> String,
    onToggle: () -> Unit,
    onPick: (T) -> Unit,
) {
    val muted = menuColors().muted
    Line(
        title,
        value = name(selected),
        trailing = { Icon(Lucide.ChevronDown, contentDescription = null, tint = muted, modifier = Modifier.size(16.dp)) },
        onClick = onToggle,
    )
    if (open) {
        options.forEach { option ->
            Line(
                name(option),
                Modifier.padding(start = 14.dp),
                trailing = { if (option == selected) Check() },
                onClick = { onPick(option) },
            )
        }
    }
}

@Composable
private fun Choice(title: String, note: String, selected: Boolean, onClick: () -> Unit) {
    val colors = menuColors()
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(role = Role.RadioButton, onClick = onClick)
            .heightIn(min = 52.dp)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(title, color = colors.text, fontSize = 14.sp)
            Text(note, color = colors.muted, fontSize = 11.sp)
        }
        if (selected) Check()
    }
}

@Composable
private fun Check() {
    Icon(Lucide.Check, contentDescription = null, tint = menuColors().text, modifier = Modifier.size(16.dp))
}

@Composable
private fun Field(
    value: String,
    hint: String,
    secret: Boolean = false,
    onDone: () -> Unit = {},
    onChange: (String) -> Unit,
) {
    var hadFocus by remember { mutableStateOf(false) }
    OutlinedTextField(
        value = value,
        onValueChange = onChange,
        placeholder = { Text(hint, fontSize = 13.sp) },
        singleLine = true,
        visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { onDone() }),
        colors = settingsFieldColors(),
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = 6.dp)
            // Leaving the field saves too.
            .onFocusChanged {
                if (hadFocus && !it.isFocused) onDone()
                hadFocus = it.isFocused
            },
    )
}

@Composable
private fun Slide(
    title: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    steps: Int,
    label: (Float) -> String,
    onDone: (Float) -> Unit,
) {
    val colors = menuColors()
    var draft by remember(value) { mutableFloatStateOf(value) }
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, color = colors.text, fontSize = 14.sp, fontWeight = FontWeight.Normal)
        Slider(
            value = draft,
            onValueChange = { draft = it },
            onValueChangeFinished = { onDone(draft) },
            valueRange = range,
            steps = steps,
            colors = SliderDefaults.colors(
                thumbColor = colors.strong,
                activeTrackColor = colors.strong,
                inactiveTrackColor = colors.line,
                activeTickColor = Color.Transparent,
                inactiveTickColor = Color.Transparent,
            ),
            modifier = Modifier.weight(1f).padding(horizontal = 10.dp).semantics { contentDescription = title },
        )
        Text(label(draft), color = colors.muted, fontSize = 12.sp, modifier = Modifier.width(40.dp))
    }
}

@Composable
private fun Preview(title: String, colors: MenuColors, content: @Composable () -> Unit) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        content()
        Text(title, color = colors.muted, fontSize = 10.sp)
    }
}

@Composable
private fun Swatch(label: String, selected: Boolean, fill: Modifier, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .size(34.dp)
            .border(2.dp, if (selected) menuColors().text else Color.Transparent, CircleShape)
            .padding(3.dp)
            .clip(CircleShape)
            .then(fill)
            .clickable(onClickLabel = label, role = Role.RadioButton, onClick = onClick)
            .semantics { contentDescription = label },
    )
}
