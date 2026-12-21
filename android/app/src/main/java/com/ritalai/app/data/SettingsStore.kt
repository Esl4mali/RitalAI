package com.ritalai.app.data

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.AccentTheme
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.AppearanceMode
import com.ritalai.app.core.model.CustomPrompt
import com.ritalai.app.core.model.GlassStyle
import com.ritalai.app.core.model.ModelInfo
import com.ritalai.app.core.model.RGBColor
import com.ritalai.app.core.model.SavedModelProfile
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import org.json.JSONArray
import org.json.JSONObject

private val Context.ritalDataStore: DataStore<Preferences> by preferencesDataStore(name = "rital_settings")

data class RitalSettings(
    val selectedProvider: AIProvider = AIProvider.GEMINI,
    val modelByProvider: Map<String, String> = emptyMap(),
    val customBaseURL: String = AIProvider.CUSTOM.defaultBaseURL,
    val ollamaBaseURL: String = AIProvider.OLLAMA.defaultBaseURL,
    val cachedModelsByProvider: Map<String, List<ModelInfo>> = emptyMap(),
    val savedModels: List<SavedModelProfile> = emptyList(),
    val activeSavedModelId: String? = null,
    val uiLanguage: AppLanguage = AppLanguage.ARABIC,
    val defaultTranslateTarget: TranslationLanguage = TranslationLanguage.AUTO,
    val translationEngine: TranslationEngine = TranslationEngine.GOOGLE_DIRECT,
    val enabledTranslationEngines: List<TranslationEngine> = TranslationEngine.entries,
    val libreTranslateURL: String = "https://libretranslate.com",
    val pinnedTranslationLanguages: List<TranslationLanguage> = TranslationLanguage.defaultPinned,
    val serviceOrder: List<WritingAction> = WritingAction.customizableServices,
    val disabledServices: Set<WritingAction> = emptySet(),
    val customServiceTitles: Map<String, String> = emptyMap(),
    val customServicePrompts: Map<String, String> = emptyMap(),
    val customPrompts: List<CustomPrompt> = emptyList(),
    val appearanceMode: AppearanceMode = AppearanceMode.DARK,
    val accentTheme: AccentTheme = AccentTheme.AURA,
    val customAccentRGB: RGBColor = RGBColor(0.13f, 0.83f, 0.93f),
    val glassStyle: GlassStyle = GlassStyle.LIQUID_GLASS,
    val autoCheckUpdates: Boolean = true,
) {
    fun activeModelFor(provider: AIProvider): String =
        modelByProvider[provider.rawValue]?.takeIf { it.isNotBlank() } ?: provider.defaultModel

    fun baseUrlFor(provider: AIProvider): String = when (provider) {
        AIProvider.CUSTOM -> customBaseURL.ifBlank { provider.defaultBaseURL }
        AIProvider.OLLAMA -> ollamaBaseURL.ifBlank { provider.defaultBaseURL }
        else -> provider.defaultBaseURL
    }

    fun visibleServices(): List<WritingAction> {
        val merged = serviceOrder.filter { it in WritingAction.customizableServices } +
            WritingAction.customizableServices.filterNot { it in serviceOrder }
        return merged.filterNot { it in disabledServices }
    }

    fun effectiveAccentRGB(): RGBColor =
        if (accentTheme == AccentTheme.CUSTOM) customAccentRGB else accentTheme.primaryRGB

    fun modelsFor(provider: AIProvider): List<ModelInfo> {
        val cached = cachedModelsByProvider[provider.rawValue]
        if (!cached.isNullOrEmpty()) return cached
        return provider.suggestedModels.map { ModelInfo(it, it) }
    }
}

class SettingsStore(private val context: Context) {
    private object Keys {
        val selectedProvider = stringPreferencesKey("selected_provider")
        val modelByProvider = stringPreferencesKey("model_by_provider")
        val customBaseURL = stringPreferencesKey("custom_base_url")
        val ollamaBaseURL = stringPreferencesKey("ollama_base_url")
        val cachedModels = stringPreferencesKey("cached_models")
        val savedModels = stringPreferencesKey("saved_models")
        val activeSavedModelId = stringPreferencesKey("active_saved_model_id")
        val uiLanguage = stringPreferencesKey("ui_language")
        val defaultTarget = stringPreferencesKey("default_target")
        val translationEngine = stringPreferencesKey("translation_engine")
        val enabledEngines = stringPreferencesKey("enabled_engines")
        val libreURL = stringPreferencesKey("libre_url")
        val pinnedLangs = stringPreferencesKey("pinned_langs")
        val serviceOrder = stringPreferencesKey("service_order")
        val disabledServices = stringPreferencesKey("disabled_services")
        val customServiceTitles = stringPreferencesKey("custom_service_titles")
        val customServicePrompts = stringPreferencesKey("custom_service_prompts")
        val customPrompts = stringPreferencesKey("custom_prompts")
        val appearanceMode = stringPreferencesKey("appearance_mode")
        val accentTheme = stringPreferencesKey("accent_theme")
        val customAccentRGB = stringPreferencesKey("custom_accent_rgb")
        val glassStyle = stringPreferencesKey("glass_style")
        val autoCheckUpdates = booleanPreferencesKey("auto_check_updates")
    }

    val settings: Flow<RitalSettings> = context.ritalDataStore.data.map { p ->
        RitalSettings(
            selectedProvider = AIProvider.fromRaw(p[Keys.selectedProvider]),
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
                .ifEmpty { TranslationEngine.entries },
            libreTranslateURL = p[Keys.libreURL] ?: "https://libretranslate.com",
            pinnedTranslationLanguages = decodeStringList(p[Keys.pinnedLangs])
                .map { TranslationLanguage.fromRaw(it) }
                .distinct()
                .ifEmpty { TranslationLanguage.defaultPinned },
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
            customAccentRGB = decodeRGB(p[Keys.customAccentRGB]) ?: RGBColor(0.13f, 0.83f, 0.93f),
            glassStyle = GlassStyle.fromRaw(p[Keys.glassStyle]),
            autoCheckUpdates = p[Keys.autoCheckUpdates] ?: true,
        )
    }

    suspend fun update(block: (RitalSettings) -> RitalSettings) {
        context.ritalDataStore.edit { p ->
            val current = RitalSettings(
                selectedProvider = AIProvider.fromRaw(p[Keys.selectedProvider]),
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
                    .ifEmpty { TranslationEngine.entries },
                libreTranslateURL = p[Keys.libreURL] ?: "https://libretranslate.com",
                pinnedTranslationLanguages = decodeStringList(p[Keys.pinnedLangs])
                    .map { TranslationLanguage.fromRaw(it) }
                    .distinct()
                    .ifEmpty { TranslationLanguage.defaultPinned },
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
                customAccentRGB = decodeRGB(p[Keys.customAccentRGB]) ?: RGBColor(0.13f, 0.83f, 0.93f),
                glassStyle = GlassStyle.fromRaw(p[Keys.glassStyle]),
                autoCheckUpdates = p[Keys.autoCheckUpdates] ?: true,
            )
            val next = block(current)
            p[Keys.selectedProvider] = next.selectedProvider.rawValue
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
            p[Keys.serviceOrder] = encodeStringList(next.serviceOrder.map { it.rawValue })
            p[Keys.disabledServices] = encodeStringList(next.disabledServices.map { it.rawValue })
            p[Keys.customServiceTitles] = encodeStringMap(next.customServiceTitles)
            p[Keys.customServicePrompts] = encodeStringMap(next.customServicePrompts)
            p[Keys.customPrompts] = encodeCustomPrompts(next.customPrompts)
            p[Keys.appearanceMode] = next.appearanceMode.rawValue
            p[Keys.accentTheme] = next.accentTheme.rawValue
            p[Keys.customAccentRGB] = encodeRGB(next.customAccentRGB)
            p[Keys.glassStyle] = next.glassStyle.rawValue
            p[Keys.autoCheckUpdates] = next.autoCheckUpdates
        }
    }

    private fun encodeStringMap(map: Map<String, String>): String = JSONObject(map).toString()
    private fun decodeStringMap(raw: String?): Map<String, String> = try {
        val obj = JSONObject(raw ?: return emptyMap())
        obj.keys().asSequence().associateWith { obj.optString(it, "") }
    } catch (_: Exception) {
        emptyMap()
    }

    private fun encodeStringList(list: List<String>): String = JSONArray(list).toString()
    private fun decodeStringList(raw: String?): List<String> = try {
        val arr = JSONArray(raw ?: return emptyList())
        List(arr.length()) { arr.optString(it) }.filter { it.isNotEmpty() }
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
                        val id = o.optString("id", "")
                        if (id.isNotEmpty()) add(ModelInfo(id, o.optString("displayName", id)))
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
                        id = o.optString("id"),
                        name = o.optString("name"),
                        provider = AIProvider.fromRaw(o.optString("provider")),
                        modelId = o.optString("modelId"),
                        baseURL = o.optString("baseURL", "").ifEmpty { null },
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
                add(CustomPrompt(o.optString("id"), o.optString("title"), o.optString("instruction")))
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
