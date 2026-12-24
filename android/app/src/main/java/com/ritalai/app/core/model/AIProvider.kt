package com.ritalai.app.core.model

enum class SSEStyle {
    GEMINI,
    OPENAI_COMPATIBLE,
    ANTHROPIC,
}

/**
 * Supported AI providers. Model ids are deliberately not listed here: they come from the shared
 * catalogue (`catalog/models.json`), so a retired model never needs a new app release.
 */
enum class AIProvider(
    val rawValue: String,
    val displayName: String,
    val defaultBaseURL: String,
    val apiKeyURL: String?,
    val sseStyle: SSEStyle,
    val brandHex: Long,
    /** Only for servers the user runs, where no shared catalogue can know what is installed. */
    val localModels: List<String> = emptyList(),
) {
    AUTO(
        rawValue = "auto",
        displayName = "Automatic (free)",
        defaultBaseURL = "",
        apiKeyURL = null,
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFF22D3EE,
    ),
    GEMINI(
        rawValue = "gemini",
        displayName = "Google Gemini",
        defaultBaseURL = "https://generativelanguage.googleapis.com/v1beta",
        apiKeyURL = "https://aistudio.google.com/apikey",
        sseStyle = SSEStyle.GEMINI,
        brandHex = 0xFF4285F4,
    ),
    OPENAI(
        rawValue = "openai",
        displayName = "OpenAI",
        defaultBaseURL = "https://api.openai.com/v1",
        apiKeyURL = "https://platform.openai.com/api-keys",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFF10A37F,
    ),
    ANTHROPIC(
        rawValue = "anthropic",
        displayName = "Anthropic Claude",
        defaultBaseURL = "https://api.anthropic.com/v1",
        apiKeyURL = "https://console.anthropic.com/settings/keys",
        sseStyle = SSEStyle.ANTHROPIC,
        brandHex = 0xFFD97757,
    ),
    OPENROUTER(
        rawValue = "openrouter",
        displayName = "OpenRouter (All Labs)",
        defaultBaseURL = "https://openrouter.ai/api/v1",
        apiKeyURL = "https://openrouter.ai/keys",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFF6366F1,
    ),
    DEEPSEEK(
        rawValue = "deepseek",
        displayName = "DeepSeek",
        defaultBaseURL = "https://api.deepseek.com/v1",
        apiKeyURL = "https://platform.deepseek.com/api_keys",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFF4D6BFE,
    ),
    XAI(
        rawValue = "xai",
        displayName = "xAI (Grok)",
        defaultBaseURL = "https://api.x.ai/v1",
        apiKeyURL = "https://console.x.ai",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFFE2E8F0,
    ),
    GROQ(
        rawValue = "groq",
        displayName = "Groq (Ultra-Fast)",
        defaultBaseURL = "https://api.groq.com/openai/v1",
        apiKeyURL = "https://console.groq.com/keys",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFFF55036,
    ),
    MISTRAL(
        rawValue = "mistral",
        displayName = "Mistral AI",
        defaultBaseURL = "https://api.mistral.ai/v1",
        apiKeyURL = "https://console.mistral.ai/api-keys",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFFFF7000,
    ),
    OLLAMA(
        rawValue = "ollama",
        displayName = "Ollama (Local)",
        defaultBaseURL = "http://127.0.0.1:11434/v1",
        apiKeyURL = "https://ollama.com/download",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFF94A3B8,
        localModels = listOf("llama3.3", "qwen3", "gemma3", "deepseek-r1"),
    ),
    CUSTOM(
        rawValue = "custom",
        displayName = "Custom (OpenAI-Compatible)",
        defaultBaseURL = "http://127.0.0.1:11434/v1",
        apiKeyURL = null,
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFF94A3B8,
        localModels = listOf("llama3.3", "qwen3"),
    );

    val requiresAPIKey: Boolean
        get() = this != AUTO && this != OLLAMA && this != CUSTOM

    val allowsUnauthenticatedModelList: Boolean
        get() = this == OPENROUTER || this == OLLAMA || this == CUSTOM

    val usesCustomBaseURL: Boolean
        get() = this == OLLAMA || this == CUSTOM

    val shortName: String
        get() = displayName.substringBefore(" (")

    companion object {
        fun fromRawOrNull(raw: String?): AIProvider? = entries.firstOrNull { it.rawValue == raw }
        fun fromRaw(raw: String?): AIProvider = fromRawOrNull(raw) ?: AUTO

        /**
         * One-time choice for the version that introduced [AUTO]. Earlier versions defaulted to Gemini
         * without storing it, so a missing value still means Gemini when a Gemini key exists.
         * While the keys can't be read, nothing is known about them, so the provider stays as it was.
         */
        fun afterUpgrade(
            storedRaw: String?,
            canReadKeys: Boolean = true,
            hasKey: (AIProvider) -> Boolean,
        ): AIProvider {
            val previous = fromRawOrNull(storedRaw) ?: GEMINI
            return if (canReadKeys && previous.requiresAPIKey && !hasKey(previous)) AUTO else previous
        }
    }
}

/** Ready-made settings for a locally running FreeLLMAPI router (Custom provider). */
object FreeLlmApiPreset {
    const val BASE_URL = "http://localhost:3001/v1"
    const val MODEL = "auto"
    const val KEY_PREFIX = "freellmapi-"
}

/** Recognises a provider from the documented prefix of its API keys. */
object ApiKeyDetector {
    private val PREFIXES = listOf(
        "sk-or-" to AIProvider.OPENROUTER,
        "sk-ant-" to AIProvider.ANTHROPIC,
        "sk-proj-" to AIProvider.OPENAI,
        "gsk_" to AIProvider.GROQ,
        "AIza" to AIProvider.GEMINI,
        "xai-" to AIProvider.XAI,
        FreeLlmApiPreset.KEY_PREFIX to AIProvider.CUSTOM,
    )

    /** Null when the prefix is ambiguous (plain `sk-`) or unknown. */
    fun detect(rawKey: String): AIProvider? {
        val key = rawKey.trim()
        return PREFIXES.firstOrNull { (prefix, _) -> key.startsWith(prefix) }?.second
    }
}

data class SavedModelProfile(
    val id: String = java.util.UUID.randomUUID().toString(),
    val name: String,
    val provider: AIProvider,
    val modelId: String,
    val baseURL: String? = null,
    val isAutoFree: Boolean = false,
    val createdAtEpochMs: Long = System.currentTimeMillis(),
)

data class ModelInfo(
    val id: String,
    val displayName: String = id,
)
