import Foundation

public enum AIProvider: String, CaseIterable, Codable, Identifiable, Sendable {
    case gemini
    case openai
    case anthropic
    case openrouter
    case deepseek
    case xai
    case groq
    case mistral
    case ollama
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gemini: return "Google Gemini"
        case .openai: return "OpenAI"
        case .anthropic: return "Anthropic Claude"
        case .openrouter: return "OpenRouter (All Labs)"
        case .deepseek: return "DeepSeek"
        case .xai: return "xAI (Grok)"
        case .groq: return "Groq (Ultra-Fast)"
        case .mistral: return "Mistral AI"
        case .ollama: return "Ollama (Local)"
        case .custom: return "Custom (OpenAI-Compatible)"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .openai: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .deepseek: return "https://api.deepseek.com/v1"
        case .xai: return "https://api.x.ai/v1"
        case .groq: return "https://api.groq.com/openai/v1"
        case .mistral: return "https://api.mistral.ai/v1"
        case .ollama: return "http://localhost:11434/v1"
        case .custom: return "http://localhost:11434/v1"
        }
    }

    public var defaultModel: String {
        switch self {
        case .gemini: return "gemini-4-neon"
        case .openai: return "gpt-6.2-sol"
        case .anthropic: return "claude-sonnet-5-5"
        case .openrouter: return "google/gemini-4-neon"
        case .deepseek: return "deepseek-flash"
        case .xai: return "grok-4.7"
        case .groq: return "openai/gpt-oss-120b"
        case .mistral: return "mistral-large-latest"
        case .ollama: return "llama3.3"
        case .custom: return "llama3.3"
        }
    }

    public var suggestedModels: [String] {
        switch self {
        case .gemini:
            return [
                "gemini-4-neon",
                "gemini-4-carbon",
                "gemini-4-hydrogen",
                "gemini-3.8-flash",
                "gemini-3.6-flash",
                "gemini-3.5-flash-lite",
                "gemini-3.1-pro-preview"
            ]
        case .openai:
            return [
                "gpt-6.3-astra",
                "gpt-6.2-sol",
                "gpt-6.1-terra",
                "gpt-6-luna",
                "gpt-5",
                "gpt-5-mini",
                "gpt-4.1",
                "gpt-4.1-mini"
            ]
        case .anthropic:
            return [
                "claude-opus-5-5",
                "claude-sonnet-5-5",
                "claude-haiku-5-5",
                "claude-fable-5-2",
                "claude-mythos-5-2",
                "claude-opus-4-8",
                "claude-sonnet-4-6"
            ]
        case .openrouter:
            return [
                "google/gemini-4-neon",
                "google/gemini-4-hydrogen",
                "openai/gpt-6.3-astra",
                "openai/gpt-6.2-sol-pro",
                "anthropic/claude-sonnet-5.5",
                "anthropic/claude-haiku-5.5",
                "deepseek/deepseek-v4.1-flash",
                "x-ai/grok-4.7",
                "mistralai/mistral-large-4-0"
            ]
        case .deepseek:
            return ["deepseek-flash", "deepseek-v4-pro", "deepseek-chat", "deepseek-reasoner"]
        case .xai:
            return ["grok-4.7", "grok-4.3", "grok-4.20"]
        case .groq:
            return ["openai/gpt-oss-120b", "openai/gpt-oss-20b", "qwen/qwen3.8-27b"]
        case .mistral:
            return ["mistral-large-latest", "mistral-small-latest", "codestral-latest", "ministral-8b-latest"]
        case .ollama:
            return ["llama3.3", "qwen3", "gemma3", "deepseek-r1"]
        case .custom:
            return ["llama3.3", "qwen3", "deepseek-flash"]
        }
    }

    public var requiresAPIKey: Bool {
        self != .ollama && self != .custom
    }

    public var allowsUnauthenticatedModelList: Bool {
        self == .openrouter || self == .ollama || self == .custom
    }

    public var apiKeyURL: String? {
        switch self {
        case .gemini: return "https://aistudio.google.com/apikey"
        case .openai: return "https://platform.openai.com/api-keys"
        case .anthropic: return "https://console.anthropic.com/settings/keys"
        case .openrouter: return "https://openrouter.ai/keys"
        case .deepseek: return "https://platform.deepseek.com/api_keys"
        case .xai: return "https://console.x.ai"
        case .groq: return "https://console.groq.com/keys"
        case .mistral: return "https://console.mistral.ai/api-keys"
        case .ollama: return "https://ollama.com/download"
        case .custom: return nil
        }
    }

    public var bestFreeDefaultModel: String {
        switch self {
        case .gemini: return "gemini-2.5-flash"
        case .openai: return "gpt-4.1-mini"
        case .anthropic: return "claude-haiku-4-5"
        case .openrouter: return "google/gemini-2.0-flash-exp:free"
        case .deepseek: return "deepseek-chat"
        case .xai: return "grok-3-mini"
        case .groq: return "llama-3.3-70b-versatile"
        case .mistral: return "mistral-small-latest"
        case .ollama: return "llama3.3"
        case .custom: return "llama3.3"
        }
    }

    public var sseStyle: SSEStyle {
        switch self {
        case .gemini: return .gemini
        case .anthropic: return .anthropic
        case .openai, .openrouter, .deepseek, .xai, .groq, .mistral, .ollama, .custom:
            return .openAICompatible
        }
    }
}

public struct SavedModelProfile: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var provider: AIProvider
    public var modelID: String
    public var baseURL: String?
    public var isAutoFree: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        provider: AIProvider,
        modelID: String,
        baseURL: String? = nil,
        isAutoFree: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.modelID = modelID
        self.baseURL = baseURL
        self.isAutoFree = isAutoFree
        self.createdAt = createdAt
    }
}

public enum SSEStyle: Sendable {
    case gemini
    case openAICompatible
    case anthropic
}
