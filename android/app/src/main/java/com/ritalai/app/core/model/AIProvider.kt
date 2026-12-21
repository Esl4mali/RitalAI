package com.ritalai.app.core.model

enum class SSEStyle {
    GEMINI,
    OPENAI_COMPATIBLE,
    ANTHROPIC,
}

enum class AIProvider(
    val rawValue: String,
    val displayName: String,
    val defaultBaseURL: String,
    val defaultModel: String,
    val bestFreeDefaultModel: String,
    val suggestedModels: List<String>,
    val apiKeyURL: String?,
    val sseStyle: SSEStyle,
    val brandHex: Long,
) {
    GEMINI(
        rawValue = "gemini",
        displayName = "Google Gemini",
        defaultBaseURL = "https://generativelanguage.googleapis.com/v1beta",
        defaultModel = "gemini-2.5-flash",
        bestFreeDefaultModel = "gemini-2.5-flash",
        suggestedModels = listOf(
            "gemini-2.5-flash",
            "gemini-2.5-pro",
            "gemini-2.0-flash",
            "gemini-4-neon",
            "gemini-4-carbon",
            "gemini-4-hydrogen",
            "gemini-3.1-pro-preview",
        ),
        apiKeyURL = "https://aistudio.google.com/apikey",
        sseStyle = SSEStyle.GEMINI,
        brandHex = 0xFF4285F4,
    ),
    OPENAI(
        rawValue = "openai",
        displayName = "OpenAI",
        defaultBaseURL = "https://api.openai.com/v1",
        defaultModel = "gpt-4.1-mini",
        bestFreeDefaultModel = "gpt-4.1-mini",
        suggestedModels = listOf(
            "gpt-5", "gpt-5-mini", "gpt-4.1", "gpt-4.1-mini", "gpt-4o", "gpt-4o-mini"
        ),
        apiKeyURL = "https://platform.openai.com/api-keys",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFF10A37F,
    ),
    ANTHROPIC(
        rawValue = "anthropic",
        displayName = "Anthropic Claude",
        defaultBaseURL = "https://api.anthropic.com/v1",
        defaultModel = "claude-sonnet-4-6",
        bestFreeDefaultModel = "claude-haiku-4-5",
        suggestedModels = listOf(
            "claude-opus-4-8", "claude-sonnet-4-6", "claude-haiku-4-5"
        ),
        apiKeyURL = "https://console.anthropic.com/settings/keys",
        sseStyle = SSEStyle.ANTHROPIC,
        brandHex = 0xFFD97757,
    ),
    OPENROUTER(
        rawValue = "openrouter",
        displayName = "OpenRouter (All Labs)",
        defaultBaseURL = "https://openrouter.ai/api/v1",
        defaultModel = "google/gemini-2.0-flash-exp:free",
        bestFreeDefaultModel = "google/gemini-2.0-flash-exp:free",
        suggestedModels = listOf(
            "google/gemini-2.0-flash-exp:free",
            "deepseek/deepseek-chat-v3-0324:free",
            "meta-llama/llama-3.3-70b-instruct:free",
            "openai/gpt-4.1-mini",
            "anthropic/claude-sonnet-4.6",
        ),
        apiKeyURL = "https://openrouter.ai/keys",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFF6366F1,
    ),
    DEEPSEEK(
        rawValue = "deepseek",
        displayName = "DeepSeek",
        defaultBaseURL = "https://api.deepseek.com/v1",
        defaultModel = "deepseek-chat",
        bestFreeDefaultModel = "deepseek-chat",
        suggestedModels = listOf("deepseek-chat", "deepseek-reasoner"),
        apiKeyURL = "https://platform.deepseek.com/api_keys",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFF4D6BFE,
    ),
    XAI(
        rawValue = "xai",
        displayName = "xAI (Grok)",
        defaultBaseURL = "https://api.x.ai/v1",
        defaultModel = "grok-3-mini",
        bestFreeDefaultModel = "grok-3-mini",
        suggestedModels = listOf("grok-3", "grok-3-mini"),
        apiKeyURL = "https://console.x.ai",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFFE2E8F0,
    ),
    GROQ(
        rawValue = "groq",
        displayName = "Groq (Ultra-Fast)",
        defaultBaseURL = "https://api.groq.com/openai/v1",
        defaultModel = "llama-3.3-70b-versatile",
        bestFreeDefaultModel = "llama-3.3-70b-versatile",
        suggestedModels = listOf(
            "llama-3.3-70b-versatile", "llama-3.1-8b-instant", "qwen/qwen3-32b"
        ),
        apiKeyURL = "https://console.groq.com/keys",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFFF55036,
    ),
    MISTRAL(
        rawValue = "mistral",
        displayName = "Mistral AI",
        defaultBaseURL = "https://api.mistral.ai/v1",
        defaultModel = "mistral-small-latest",
        bestFreeDefaultModel = "mistral-small-latest",
        suggestedModels = listOf(
            "mistral-large-latest", "mistral-small-latest", "codestral-latest", "ministral-8b-latest"
        ),
        apiKeyURL = "https://console.mistral.ai/api-keys",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFFFF7000,
    ),
    OLLAMA(
        rawValue = "ollama",
        displayName = "Ollama (Local)",
        defaultBaseURL = "http://127.0.0.1:11434/v1",
        defaultModel = "llama3.3",
        bestFreeDefaultModel = "llama3.3",
        suggestedModels = listOf("llama3.3", "qwen3", "gemma3", "deepseek-r1"),
        apiKeyURL = "https://ollama.com/download",
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFF94A3B8,
    ),
    CUSTOM(
        rawValue = "custom",
        displayName = "Custom (OpenAI-Compatible)",
        defaultBaseURL = "http://127.0.0.1:11434/v1",
        defaultModel = "llama3.3",
        bestFreeDefaultModel = "llama3.3",
        suggestedModels = listOf("llama3.3", "qwen3", "deepseek-chat"),
        apiKeyURL = null,
        sseStyle = SSEStyle.OPENAI_COMPATIBLE,
        brandHex = 0xFF22D3EE,
    );

    val requiresAPIKey: Boolean
        get() = this != OLLAMA && this != CUSTOM

    val allowsUnauthenticatedModelList: Boolean
        get() = this == OPENROUTER || this == OLLAMA || this == CUSTOM

    companion object {
        fun fromRaw(raw: String?): AIProvider = entries.firstOrNull { it.rawValue == raw } ?: GEMINI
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
