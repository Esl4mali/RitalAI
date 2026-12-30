package com.ritalai.app.data

import android.content.Context
import androidx.compose.runtime.Immutable
import androidx.datastore.core.DataMigration
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.floatPreferencesKey
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.ritalai.app.RitalApplication
import com.ritalai.app.core.model.MenuItem
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.AccentTheme
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.AppearanceMode
import com.ritalai.app.core.model.BubbleEdge
import com.ritalai.app.core.model.CustomPrompt
import com.ritalai.app.core.model.GlassStyle
import com.ritalai.app.core.model.ModelCatalogs
import com.ritalai.app.core.model.ModelInfo
import com.ritalai.app.core.model.RGBColor
import com.ritalai.app.core.model.SavedModelProfile
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.service.optStringOrEmpty
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import org.json.JSONArray
import org.json.JSONObject

private val SELECTED_PROVIDER = stringPreferencesKey("selected_provider")
private val AUTO_PROVIDER_MIGRATED = booleanPreferencesKey("auto_provider_migrated")
private val OLDER_KEYS_BOUND = booleanPreferencesKey("older_keys_bound")
private val BASE_URLS = mapOf(
    AIProvider.CUSTOM to stringPreferencesKey("custom_base_url"),
    AIProvider.OLLAMA to stringPreferencesKey("ollama_base_url"),
)

/** The addresses at the first start of this version, kept only while the older keys can't be read. */
private val FIRST_URLS = BASE_URLS.mapValues { (_, name) -> stringPreferencesKey("first_${name.name}") }

/**
 * Runs before the first read, so no request can start with the wrong provider, and only once unless the
 * saved keys can't be read.
 */
private class AutoProviderMigration(private val context: Context) : DataMigration<Preferences> {
    override suspend fun shouldMigrate(currentData: Preferences): Boolean = currentData[AUTO_PROVIDER_MIGRATED] != true

    override suspend fun migrate(currentData: Preferences): Preferences {
        val keyStore = (context.applicationContext as RitalApplication).secureKeyStore
        val canReadKeys = keyStore.canReadKeys()
        // Nothing to keep yet, and nothing to decide on until the keys can be read.
        if (!canReadKeys && FIRST_URLS.values.containsAll(currentData.asMap().keys)) return currentData
        val provider = AIProvider.afterUpgrade(currentData[SELECTED_PROVIDER], canReadKeys) { keyStore.hasApiKey(it) }
        return currentData.toMutablePreferences().apply {
            this[SELECTED_PROVIDER] = provider.rawValue
            // Otherwise decided at the next start, when the Keystore may work again.
            if (canReadKeys) this[AUTO_PROVIDER_MIGRATED] = true
        }
    }

    override suspend fun cleanUp() = Unit
}

/** Keys from older versions belong to the server that was configured when this version first started. */
private class OlderKeyMigration(private val context: Context) : DataMigration<Preferences> {
    override suspend fun shouldMigrate(currentData: Preferences): Boolean = currentData[OLDER_KEYS_BOUND] != true

    override suspend fun migrate(currentData: Preferences): Preferences {
        val keyStore = (context.applicationContext as RitalApplication).secureKeyStore
        val servers = BASE_URLS.mapValues { (provider, name) ->
            currentData[FIRST_URLS.getValue(provider)]
                ?: currentData[name].orEmpty().ifBlank { provider.defaultBaseURL }
        }
        val unbound = servers.filterNot { (provider, url) -> keyStore.bindOlderKey(provider, url) }
        return currentData.toMutablePreferences().apply {
            if (unbound.isEmpty()) {
                FIRST_URLS.values.forEach { remove(it) }
                this[OLDER_KEYS_BOUND] = true
            } else {
                // The address may change before the keys can be read, and must not take the old key along.
                servers.forEach { (provider, url) -> this[FIRST_URLS.getValue(provider)] = url }
            }
        }
    }

    override suspend fun cleanUp() = Unit
}

private val Context.ritalDataStore: DataStore<Preferences> by preferencesDataStore(
    name = "rital_settings",
    produceMigrations = { context -> listOf(AutoProviderMigration(context), OlderKeyMigration(context)) },
)

@Immutable
data class RitalSettings(
    val selectedProvider: AIProvider = AIProvider.AUTO,
    /** The user agreed that the free source may keep and learn from the text they send. */
    val freeSourceConsent: Boolean = false,
    val modelByProvider: Map<String, String> = emptyMap(),
    val customBaseURL: String = AIProvider.CUSTOM.defaultBaseURL,
    val ollamaBaseURL: String = AIProvider.OLLAMA.defaultBaseURL,
    val cachedModelsByProvider: Map<String, List<ModelInfo>> = emptyMap(),
    val savedModels: List<SavedModelProfile> = emptyList(),
    val activeSavedModelId: String? = null,
    val uiLanguage: AppLanguage = AppLanguage.ARABIC,
    val defaultTranslateTarget: TranslationLanguage = TranslationLanguage.AUTO,
    val translationEngine: TranslationEngine = TranslationEngine.GOOGLE_DIRECT,
    val enabledTranslationEngines: List<TranslationEngine> = listOf(
        TranslationEngine.GOOGLE_DIRECT,
        TranslationEngine.MLKIT_ON_DEVICE,
        TranslationEngine.MY_MEMORY,
        TranslationEngine.AI_MODEL,
    ),
    val libreTranslateURL: String = "http://localhost:5000",
    val pinnedTranslationLanguages: List<TranslationLanguage> = TranslationLanguage.defaultPinned,
    val recentTranslationLanguages: List<TranslationLanguage> = emptyList(),
    val serviceOrder: List<WritingAction> = WritingAction.customizableServices,
    val disabledServices: Set<WritingAction> = emptySet(),
    val customServiceTitles: Map<String, String> = emptyMap(),
    val customServicePrompts: Map<String, String> = emptyMap(),
    val customPrompts: List<CustomPrompt> = emptyList(),
    val appearanceMode: AppearanceMode = AppearanceMode.DARK,
    val accentTheme: AccentTheme = AccentTheme.AURA,
    val useDynamicColor: Boolean = false,
    val customAccentRGB: RGBColor = RGBColor(0.13f, 0.83f, 0.93f),
    val glassStyle: GlassStyle = GlassStyle.LIQUID_GLASS,
    val autoCheckUpdates: Boolean = true,
    // Phase 2: Floating edge-peek bubble
    val showFloatingBubble: Boolean = false,
    val bubbleEdge: BubbleEdge = BubbleEdge.RIGHT,
    val bubbleVerticalRatio: Float = 0.36f,
    /** Of the floating icon and its popups: 1 is solid, never below half. */
    val opacity: Float = 1f,
    val startBubbleOnBoot: Boolean = false,
    val dragBubbleToSelectText: Boolean = true,
    /** Off by default, so dropping the bubble never sends text by itself. */
    val translateAfterDrop: Boolean = false,
    /** The menu opens on the translation, Arabic ⇄ the other language. */
    val autoTranslate: Boolean = true,
    /** "Translate", "Copy" and "Menu" under selected text; needs the accessibility service. */
    val showSelectionStrip: Boolean = false,
    val myLanguage: TranslationLanguage = TranslationLanguage.ARABIC,
    val otherLanguage: TranslationLanguage = TranslationLanguage.ENGLISH,
    /** Menu size in percent. */
    val uiScale: Int = 100,
    /** Length of the icon-to-bar motion. */
    val motionSeconds: Float = 0.9f,
    val hideBubbleWhenIdle: Boolean = true,
    /** A pinned free model id; blank switches between them by itself. */
    val freeModel: String = "",
    /** Ids of the tools before "More", at most [MenuItem.LIMIT]. */
    val menuItems: List<String> = MenuItem.defaults,
    /** Every tool in the user's order; empty until something is moved. */
    val toolOrder: List<String> = emptyList(),
    /** Tools and choices the user hid that are not a [WritingAction]. */
    val hiddenTools: Set<String> = emptySet(),
    /** "#rrggbb" for the floating icon; blank follows the accent theme. */
    val iconColor: String = "",
    /** How often each popup tool was used. Counts only, kept on this device. */
    val actionUseCounts: Map<String, Int> = emptyMap(),
) {
    fun activeModelFor(provider: AIProvider): String {
        val saved = modelByProvider[provider.rawValue]
        if (saved.isNullOrBlank() && provider.usesCustomBaseURL) {
            // Only the user's own server knows what is installed there.
            cachedModelsByProvider[provider.rawValue]?.firstOrNull()?.let { return it.id }
        }
        return ModelCatalogs.current.resolve(provider, saved)
    }

    fun baseUrlFor(provider: AIProvider): String = when (provider) {
        AIProvider.CUSTOM -> customBaseURL.ifBlank { provider.defaultBaseURL }
        AIProvider.OLLAMA -> ollamaBaseURL.ifBlank { provider.defaultBaseURL }
        else -> provider.defaultBaseURL
    }

    /** Selects the provider's default model, which a blank choice stands for. */
    fun withDefaultModel(provider: AIProvider): RitalSettings = copy(
        modelByProvider = modelByProvider + (provider.rawValue to ""),
        activeSavedModelId = activeSavedModelId.takeIf { selectedProvider != provider },
    )

    fun visibleServices(): List<WritingAction> {
        val merged = serviceOrder.filter { it in WritingAction.customizableServices } +
            WritingAction.customizableServices.filterNot { it in serviceOrder }
        return merged.filter { isShown(it.rawValue) }
    }

    fun effectiveIconRGB(): RGBColor = iconColor.removePrefix("#").takeIf { it.length == 6 }
        ?.toIntOrNull(16)
        ?.let { RGBColor((it shr 16 and 255) / 255f, (it shr 8 and 255) / 255f, (it and 255) / 255f) }
        ?: effectiveAccentRGB()

    fun effectiveAccentRGB(): RGBColor =
        if (accentTheme == AccentTheme.CUSTOM) customAccentRGB else accentTheme.primaryRGB

    fun modelsFor(provider: AIProvider): List<ModelInfo> {
        val cached = cachedModelsByProvider[provider.rawValue]
        val catalog = ModelCatalogs.current
        if (!cached.isNullOrEmpty()) return cached.filterNot { catalog.isRetired(provider, it.id) }
        return catalog.suggestedModels(provider).map { ModelInfo(it, it) }
    }
}

class SettingsStore(private val context: Context) {
    private object Keys {
        val selectedProvider = SELECTED_PROVIDER
        val freeSourceConsent = booleanPreferencesKey("free_source_consent")
        val modelByProvider = stringPreferencesKey("model_by_provider")
        val customBaseURL = BASE_URLS.getValue(AIProvider.CUSTOM)
        val ollamaBaseURL = BASE_URLS.getValue(AIProvider.OLLAMA)
        val cachedModels = stringPreferencesKey("cached_models")
        val savedModels = stringPreferencesKey("saved_models")
        val activeSavedModelId = stringPreferencesKey("active_saved_model_id")
        val uiLanguage = stringPreferencesKey("ui_language")
        val defaultTarget = stringPreferencesKey("default_target")
        val translationEngine = stringPreferencesKey("translation_engine")
        val enabledEngines = stringPreferencesKey("enabled_engines")
        val libreURL = stringPreferencesKey("libre_url")
        val pinnedLangs = stringPreferencesKey("pinned_langs")
        val recentLangs = stringPreferencesKey("recent_langs")
        val serviceOrder = stringPreferencesKey("service_order")
        val disabledServices = stringPreferencesKey("disabled_services")
        val customServiceTitles = stringPreferencesKey("custom_service_titles")
        val customServicePrompts = stringPreferencesKey("custom_service_prompts")
        val customPrompts = stringPreferencesKey("custom_prompts")
        val appearanceMode = stringPreferencesKey("appearance_mode")
        val accentTheme = stringPreferencesKey("accent_theme")
        val useDynamicColor = booleanPreferencesKey("use_dynamic_color")
        val customAccentRGB = stringPreferencesKey("custom_accent_rgb")
        val glassStyle = stringPreferencesKey("glass_style")
        val autoCheckUpdates = booleanPreferencesKey("auto_check_updates")
        val showFloatingBubble = booleanPreferencesKey("show_floating_bubble")
        val bubbleEdge = stringPreferencesKey("bubble_edge")
        val bubbleVerticalRatio = floatPreferencesKey("bubble_vertical_ratio")
        val opacity = floatPreferencesKey("ui_opacity")
        val startBubbleOnBoot = booleanPreferencesKey("start_bubble_on_boot")
        val dragBubbleToSelectText = booleanPreferencesKey("drag_bubble_to_select_text")
        val translateAfterDrop = booleanPreferencesKey("translate_after_drop")
        val actionUseCounts = stringPreferencesKey("action_use_counts")
        val autoTranslate = booleanPreferencesKey("auto_translate")
        val showSelectionStrip = booleanPreferencesKey("show_selection_strip")
        val myLanguage = stringPreferencesKey("my_language")
        val otherLanguage = stringPreferencesKey("other_language")
        val uiScale = intPreferencesKey("ui_scale")
        val motionSeconds = floatPreferencesKey("motion_seconds")
        val hideBubbleWhenIdle = booleanPreferencesKey("hide_bubble_when_idle")
        val freeModel = stringPreferencesKey("free_model")
        val menuItems = stringPreferencesKey("menu_items")
        val toolOrder = stringPreferencesKey("tool_order")
        val hiddenTools = stringPreferencesKey("hidden_tools")
        val menuMigrated = booleanPreferencesKey("menu_migrated")
        val iconColor = stringPreferencesKey("icon_color")
    }

    private fun readSettings(p: Preferences): RitalSettings = RitalSettings(
        selectedProvider = AIProvider.fromRaw(p[Keys.selectedProvider]),
        freeSourceConsent = p[Keys.freeSourceConsent] ?: false,
        modelByProvider = decodeStringMap(p[Keys.modelByProvider]),
        customBaseURL = p[Keys.customBaseURL] ?: AIProvider.CUSTOM.defaultBaseURL,
        ollamaBaseURL = p[Keys.ollamaBaseURL] ?: AIProvider.OLLAMA.defaultBaseURL,
        cachedModelsByProvider = decodeCachedModels(p[Keys.cachedModels]),
        savedModels = decodeSavedModels(p[Keys.savedModels]),
        activeSavedModelId = p[Keys.activeSavedModelId]?.ifEmpty { null },
        uiLanguage = AppLanguage.fromRaw(p[Keys.uiLanguage]),
        defaultTranslateTarget = TranslationLanguage.fromRaw(p[Keys.defaultTarget]),
        translationEngine = TranslationEngine.fromRaw(p[Keys.translationEngine]),
        enabledTranslationEngines = decodeStringList(p[Keys.enabledEngines])
            .map { TranslationEngine.fromRaw(it) }
            .distinct()
            .ifEmpty {
                listOf(
                    TranslationEngine.GOOGLE_DIRECT,
                    TranslationEngine.MLKIT_ON_DEVICE,
                    TranslationEngine.MY_MEMORY,
                    TranslationEngine.AI_MODEL,
                )
            },
        libreTranslateURL = p[Keys.libreURL] ?: "http://localhost:5000",
        pinnedTranslationLanguages = decodeStringList(p[Keys.pinnedLangs])
            .map { TranslationLanguage.fromRaw(it) }
            .distinct()
            .ifEmpty { TranslationLanguage.defaultPinned },
        recentTranslationLanguages = decodeStringList(p[Keys.recentLangs])
            .map { TranslationLanguage.fromRaw(it) }
            .filter { it != TranslationLanguage.AUTO }
            .distinct(),
        serviceOrder = decodeStringList(p[Keys.serviceOrder])
            .mapNotNull { WritingAction.fromRaw(it) }
            .distinct()
            .ifEmpty { WritingAction.customizableServices },
        disabledServices = decodeStringList(p[Keys.disabledServices])
            .mapNotNull { WritingAction.fromRaw(it) }
            .toSet(),
        customServiceTitles = decodeStringMap(p[Keys.customServiceTitles]),
        customServicePrompts = decodeStringMap(p[Keys.customServicePrompts]),
        customPrompts = decodeCustomPrompts(p[Keys.customPrompts]),
        appearanceMode = AppearanceMode.fromRaw(p[Keys.appearanceMode]),
        accentTheme = AccentTheme.fromRaw(p[Keys.accentTheme]),
        useDynamicColor = p[Keys.useDynamicColor] ?: false,
        customAccentRGB = decodeRGB(p[Keys.customAccentRGB]) ?: RGBColor(0.13f, 0.83f, 0.93f),
        glassStyle = GlassStyle.fromRaw(p[Keys.glassStyle]),
        autoCheckUpdates = p[Keys.autoCheckUpdates] ?: true,
        showFloatingBubble = p[Keys.showFloatingBubble] ?: false,
        bubbleEdge = BubbleEdge.fromRaw(p[Keys.bubbleEdge]),
        bubbleVerticalRatio = (p[Keys.bubbleVerticalRatio] ?: 0.36f).coerceIn(0.12f, 0.88f),
        opacity = (p[Keys.opacity] ?: 1f).coerceIn(0.5f, 1f),
        startBubbleOnBoot = p[Keys.startBubbleOnBoot] ?: false,
        dragBubbleToSelectText = p[Keys.dragBubbleToSelectText] ?: true,
        translateAfterDrop = p[Keys.translateAfterDrop] ?: false,
        actionUseCounts = decodeStringMap(p[Keys.actionUseCounts])
            .mapNotNull { (id, count) -> count.toIntOrNull()?.let { id to it } }
            .toMap(),
        autoTranslate = p[Keys.autoTranslate] ?: true,
        showSelectionStrip = p[Keys.showSelectionStrip] ?: false,
        myLanguage = p[Keys.myLanguage]?.let { TranslationLanguage.fromRaw(it) } ?: TranslationLanguage.ARABIC,
        otherLanguage = p[Keys.otherLanguage]?.let { TranslationLanguage.fromRaw(it) } ?: TranslationLanguage.ENGLISH,
        uiScale = (p[Keys.uiScale] ?: 100).coerceIn(80, 120),
        motionSeconds = (p[Keys.motionSeconds] ?: 0.9f).coerceIn(0.5f, 1.5f),
        hideBubbleWhenIdle = p[Keys.hideBubbleWhenIdle] ?: true,
        freeModel = p[Keys.freeModel].orEmpty(),
        menuItems = p[Keys.menuItems]?.let { raw -> decodeStringList(raw).map(MenuItem::renamed).distinct().take(MenuItem.LIMIT) }
            ?.let { if (p[Keys.menuMigrated] == true) it else MenuItem.migrated(it) }
            ?: MenuItem.defaults,
        toolOrder = decodeStringList(p[Keys.toolOrder]),
        hiddenTools = decodeStringList(p[Keys.hiddenTools]).toSet(),
        iconColor = p[Keys.iconColor].orEmpty(),
    )

    val settings: Flow<RitalSettings> = context.ritalDataStore.data.map { readSettings(it) }

    suspend fun setUseDynamicColor(enabled: Boolean) {
        update { it.copy(useDynamicColor = enabled) }
    }

    suspend fun update(block: (RitalSettings) -> RitalSettings) {
        context.ritalDataStore.edit { p ->
            val next = block(readSettings(p))
            p[Keys.selectedProvider] = next.selectedProvider.rawValue
            p[Keys.freeSourceConsent] = next.freeSourceConsent
            p[Keys.modelByProvider] = encodeStringMap(next.modelByProvider)
            p[Keys.customBaseURL] = next.customBaseURL
            p[Keys.ollamaBaseURL] = next.ollamaBaseURL
            p[Keys.cachedModels] = encodeCachedModels(next.cachedModelsByProvider)
            p[Keys.savedModels] = encodeSavedModels(next.savedModels)
            p[Keys.activeSavedModelId] = next.activeSavedModelId.orEmpty()
            p[Keys.uiLanguage] = next.uiLanguage.rawValue
            p[Keys.defaultTarget] = next.defaultTranslateTarget.rawValue
            p[Keys.translationEngine] = next.translationEngine.rawValue
            p[Keys.enabledEngines] = encodeStringList(next.enabledTranslationEngines.map { it.rawValue })
            p[Keys.libreURL] = next.libreTranslateURL
            p[Keys.pinnedLangs] = encodeStringList(next.pinnedTranslationLanguages.map { it.rawValue })
            p[Keys.recentLangs] = encodeStringList(next.recentTranslationLanguages.map { it.rawValue })
            p[Keys.serviceOrder] = encodeStringList(next.serviceOrder.map { it.rawValue })
            p[Keys.disabledServices] = encodeStringList(next.disabledServices.map { it.rawValue })
            p[Keys.customServiceTitles] = encodeStringMap(next.customServiceTitles)
            p[Keys.customServicePrompts] = encodeStringMap(next.customServicePrompts)
            p[Keys.customPrompts] = encodeCustomPrompts(next.customPrompts)
            p[Keys.appearanceMode] = next.appearanceMode.rawValue
            p[Keys.accentTheme] = next.accentTheme.rawValue
            p[Keys.useDynamicColor] = next.useDynamicColor
            p[Keys.customAccentRGB] = encodeRGB(next.customAccentRGB)
            p[Keys.glassStyle] = next.glassStyle.rawValue
            p[Keys.autoCheckUpdates] = next.autoCheckUpdates
            p[Keys.showFloatingBubble] = next.showFloatingBubble
            p[Keys.bubbleEdge] = next.bubbleEdge.rawValue
            p[Keys.bubbleVerticalRatio] = next.bubbleVerticalRatio.coerceIn(0.12f, 0.88f)
            p[Keys.opacity] = next.opacity.coerceIn(0.5f, 1f)
            p[Keys.startBubbleOnBoot] = next.startBubbleOnBoot
            p[Keys.dragBubbleToSelectText] = next.dragBubbleToSelectText
            p[Keys.translateAfterDrop] = next.translateAfterDrop
            p[Keys.actionUseCounts] = encodeStringMap(next.actionUseCounts.mapValues { it.value.toString() })
            p[Keys.autoTranslate] = next.autoTranslate
            p[Keys.showSelectionStrip] = next.showSelectionStrip
            p[Keys.myLanguage] = next.myLanguage.rawValue
            p[Keys.otherLanguage] = next.otherLanguage.rawValue
            p[Keys.uiScale] = next.uiScale.coerceIn(80, 120)
            p[Keys.motionSeconds] = next.motionSeconds.coerceIn(0.5f, 1.5f)
            p[Keys.hideBubbleWhenIdle] = next.hideBubbleWhenIdle
            p[Keys.freeModel] = next.freeModel
            p[Keys.menuItems] = encodeStringList(next.menuItems)
            p[Keys.toolOrder] = encodeStringList(next.toolOrder)
            p[Keys.hiddenTools] = encodeStringList(next.hiddenTools.toList())
            p[Keys.menuMigrated] = true
            p[Keys.iconColor] = next.iconColor
        }
    }

    private fun encodeStringMap(map: Map<String, String>): String = JSONObject(map).toString()
    private fun decodeStringMap(raw: String?): Map<String, String> = try {
        val obj = JSONObject(raw ?: return emptyMap())
        obj.keys().asSequence().associateWith { obj.optStringOrEmpty(it) }
    } catch (_: Exception) {
        emptyMap()
    }

    private fun encodeStringList(list: List<String>): String = JSONArray(list).toString()
    private fun decodeStringList(raw: String?): List<String> = try {
        val arr = JSONArray(raw ?: return emptyList())
        List(arr.length()) { arr.optStringOrEmpty(it) }.filter { it.isNotEmpty() }
    } catch (_: Exception) {
        emptyList()
    }

    private fun encodeCachedModels(map: Map<String, List<ModelInfo>>): String {
        val root = JSONObject()
        for ((k, list) in map) {
            val arr = JSONArray()
            for (m in list) arr.put(JSONObject().put("id", m.id).put("displayName", m.displayName))
            root.put(k, arr)
        }
        return root.toString()
    }

    private fun decodeCachedModels(raw: String?): Map<String, List<ModelInfo>> = try {
        val root = JSONObject(raw ?: return emptyMap())
        buildMap {
            for (k in root.keys()) {
                val arr = root.optJSONArray(k) ?: continue
                put(k, buildList {
                    for (i in 0 until arr.length()) {
                        val o = arr.optJSONObject(i) ?: continue
                        val id = o.optStringOrEmpty("id")
                        if (id.isNotEmpty()) add(ModelInfo(id, o.optStringOrEmpty("displayName", id)))
                    }
                })
            }
        }
    } catch (_: Exception) {
        emptyMap()
    }

    private fun encodeSavedModels(list: List<SavedModelProfile>): String {
        val arr = JSONArray()
        for (m in list) {
            arr.put(
                JSONObject()
                    .put("id", m.id)
                    .put("name", m.name)
                    .put("provider", m.provider.rawValue)
                    .put("modelId", m.modelId)
                    .put("baseURL", m.baseURL ?: "")
                    .put("isAutoFree", m.isAutoFree)
                    .put("createdAt", m.createdAtEpochMs)
            )
        }
        return arr.toString()
    }

    private fun decodeSavedModels(raw: String?): List<SavedModelProfile> = try {
        val arr = JSONArray(raw ?: return emptyList())
        buildList {
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                add(
                    SavedModelProfile(
                        id = o.optStringOrEmpty("id"),
                        name = o.optStringOrEmpty("name"),
                        provider = AIProvider.fromRaw(o.optStringOrEmpty("provider")),
                        modelId = o.optStringOrEmpty("modelId"),
                        baseURL = o.optStringOrEmpty("baseURL").ifEmpty { null },
                        isAutoFree = o.optBoolean("isAutoFree", false),
                        createdAtEpochMs = o.optLong("createdAt", 0L),
                    )
                )
            }
        }
    } catch (_: Exception) {
        emptyList()
    }

    private fun encodeCustomPrompts(list: List<CustomPrompt>): String {
        val arr = JSONArray()
        for (c in list) arr.put(JSONObject().put("id", c.id).put("title", c.title).put("instruction", c.instruction))
        return arr.toString()
    }

    private fun decodeCustomPrompts(raw: String?): List<CustomPrompt> = try {
        val arr = JSONArray(raw ?: return emptyList())
        buildList {
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                add(CustomPrompt(o.optStringOrEmpty("id"), o.optStringOrEmpty("title"), o.optStringOrEmpty("instruction")))
            }
        }
    } catch (_: Exception) {
        emptyList()
    }

    private fun encodeRGB(c: RGBColor): String = "${c.r},${c.g},${c.b}"
    private fun decodeRGB(raw: String?): RGBColor? {
        val parts = raw?.split(",") ?: return null
        if (parts.size != 3) return null
        val r = parts[0].toFloatOrNull() ?: return null
        val g = parts[1].toFloatOrNull() ?: return null
        val b = parts[2].toFloatOrNull() ?: return null
        return RGBColor(r, g, b)
    }
}
