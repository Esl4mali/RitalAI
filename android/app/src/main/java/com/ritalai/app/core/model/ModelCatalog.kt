package com.ritalai.app.core.model

import com.ritalai.app.core.rustcore.isValidModelId as coreIsValidModelId
import com.ritalai.app.core.rustcore.parseCatalog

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
        /** The rules for both live in the shared core (`crates/ritalai-core`). */
        fun isValidModelId(id: String): Boolean = coreIsValidModelId(id)

        /** Returns null for anything that isn't a usable schema 1 catalogue. */
        fun parse(raw: String): ModelCatalog? {
            val data = parseCatalog(raw) ?: return null
            return ModelCatalog(
                updated = data.updated,
                auto = data.auto.mapNotNull { entry ->
                    AutoSource.fromRaw(entry.source)?.let { AutoEntry(it, entry.model, entry.reasoningEffort) }
                },
                providers = data.providers.mapValues { (_, p) ->
                    ProviderModels(p.default, p.suggested, p.retired.toSet())
                },
            )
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
