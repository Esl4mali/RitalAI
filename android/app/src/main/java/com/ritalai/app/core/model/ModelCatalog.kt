package com.ritalai.app.core.model

import com.ritalai.app.core.rustcore.isValidModelId as coreIsValidModelId
import com.ritalai.app.core.service.optStringOrEmpty
import org.json.JSONArray
import org.json.JSONObject

/** Key-less sources used by [AIProvider.AUTO]. Hosts are fixed here; the catalogue can't add new ones. */
enum class AutoSource(val rawValue: String, val baseURL: String) {
    KILO("kilo", "https://ai-gateway.kilo.ai/api/v1");

    companion object {
        fun fromRaw(raw: String): AutoSource? = entries.firstOrNull { it.rawValue == raw }
    }
}

data class AutoEntry(
    val source: AutoSource,
    val model: String,
    val reasoningEffort: String? = null,
) {
    val key: String get() = "${source.rawValue}/$model"
}

data class ProviderModels(
    val default: String,
    val suggested: List<String>,
    val retired: Set<String>,
)

/** Parsed `catalog/models.json`. See `catalog/README.md` for the rules shared by all platforms. */
data class ModelCatalog(
    val updated: String = "",
    val auto: List<AutoEntry> = emptyList(),
    val providers: Map<String, ProviderModels> = emptyMap(),
) {
    fun defaultModel(provider: AIProvider): String =
        providers[provider.rawValue]?.default ?: provider.localModels.firstOrNull().orEmpty()

    fun suggestedModels(provider: AIProvider): List<String> =
        providers[provider.rawValue]?.suggested?.takeIf { it.isNotEmpty() } ?: provider.localModels

    fun isRetired(provider: AIProvider, model: String): Boolean {
        val normalized = model.trim().removePrefix("models/")
        return providers[provider.rawValue]?.retired?.any { it.equals(normalized, ignoreCase = true) } == true
    }

    /** Blank or retired models become the provider default; any other choice is respected. */
    fun resolve(provider: AIProvider, savedModel: String?): String {
        val saved = savedModel?.trim().orEmpty()
        return if (saved.isEmpty() || isRetired(provider, saved)) defaultModel(provider) else saved
    }

    /** Fills anything this copy doesn't define from [base], so a partial file can't remove a provider. */
    fun mergedOver(base: ModelCatalog): ModelCatalog = copy(
        auto = auto.ifEmpty { base.auto },
        providers = base.providers + providers,
    )

    companion object {
        private const val SUPPORTED_SCHEMA = 1
        private val EFFORTS = setOf("none", "minimal", "low", "medium", "high")
        val REQUIRED_PROVIDERS = setOf(
            "gemini", "openai", "anthropic", "openrouter",
            "deepseek", "xai", "groq", "mistral",
        )

        /** The rule lives in the shared core (`crates/ritalai-core`). */
        fun isValidModelId(id: String): Boolean = coreIsValidModelId(id)

        /** Returns null for anything that isn't a usable schema 1 catalogue. */
        fun parse(raw: String): ModelCatalog? {
            val root = try {
                JSONObject(raw)
            } catch (_: Exception) {
                return null
            }
            if (root.optInt("schema", -1) != SUPPORTED_SCHEMA) return null

            val auto = mutableListOf<AutoEntry>()
            val autoArray = root.optJSONArray("auto") ?: JSONArray()
            for (i in 0 until autoArray.length()) {
                val item = autoArray.optJSONObject(i) ?: continue
                val source = AutoSource.fromRaw(item.optStringOrEmpty("source")) ?: continue
                val model = item.optStringOrEmpty("model")
                if (!isValidModelId(model)) continue
                auto.add(AutoEntry(source, model, item.optStringOrEmpty("reasoningEffort").takeIf { it in EFFORTS }))
            }

            val providers = mutableMapOf<String, ProviderModels>()
            val providersObject = root.optJSONObject("providers") ?: JSONObject()
            for (key in providersObject.keys()) {
                val item = providersObject.optJSONObject(key) ?: continue
                val default = item.optStringOrEmpty("default")
                val retired = modelIds(item.optJSONArray("retired")).toSet()
                if (!isValidModelId(default) || retired.any { it.equals(default, ignoreCase = true) }) continue
                providers[key] = ProviderModels(default, modelIds(item.optJSONArray("suggested")), retired)
            }
            if (!REQUIRED_PROVIDERS.all { it in providers }) return null
            if (auto.isEmpty() && providers.isEmpty()) return null
            return ModelCatalog(root.optStringOrEmpty("updated"), auto, providers)
        }

        private fun modelIds(arr: JSONArray?): List<String> {
            if (arr == null) return emptyList()
            return List(arr.length()) { arr.optStringOrEmpty(it) }.filter { isValidModelId(it) }.distinct()
        }
    }
}

/** The catalogue in use. Installed at start-up from the bundled asset, then from the refreshed copy. */
object ModelCatalogs {
    @Volatile
    var current: ModelCatalog = ModelCatalog()
        private set

    @Volatile
    private var bundled: ModelCatalog = ModelCatalog()

    fun installBundled(catalog: ModelCatalog) {
        bundled = catalog
        current = catalog
    }

    fun canInstallRefreshed(catalog: ModelCatalog): Boolean =
        catalog.updated.isNotEmpty() &&
            catalog.updated >= bundled.updated &&
            catalog.updated >= current.updated

    /** Ignores a cached or remote copy older than the bundled or already-installed catalogue. */
    @Synchronized
    fun installRefreshed(catalog: ModelCatalog): Boolean {
        if (!canInstallRefreshed(catalog)) return false
        current = catalog.mergedOver(bundled)
        return true
    }
}
