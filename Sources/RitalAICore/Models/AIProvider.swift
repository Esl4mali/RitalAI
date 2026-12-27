import Foundation

public enum AIProvider: String, CaseIterable, Codable, Identifiable, Sendable {
    /// Keyless free models behind a first-use consent. See `AutoFreeRouter`.
    case auto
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
        case .auto: return "Automatic (Free)"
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
        case .auto: return AutoSource.kilo.baseURL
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

    /// Recommended model from the shared catalogue (`catalog/models.json`).
    public var defaultModel: String {
        switch self {
        case .auto: return "auto"
        case .ollama, .custom: return "llama3.3"
        case .gemini, .openai, .anthropic, .openrouter, .deepseek, .xai, .groq, .mistral:
            return (ModelCatalogStore.shared.current.models(for: self) ?? ModelCatalog.embedded.models(for: self))?.default ?? ""
        }
    }

    public var suggestedModels: [String] {
        switch self {
        case .auto: return []
        case .ollama: return ["llama3.3", "qwen3", "gemma3", "deepseek-r1"]
        case .custom: return ["llama3.3", "qwen3"]
        case .gemini, .openai, .anthropic, .openrouter, .deepseek, .xai, .groq, .mistral:
            return (ModelCatalogStore.shared.current.models(for: self) ?? ModelCatalog.embedded.models(for: self))?.suggested ?? []
        }
    }

    public var requiresAPIKey: Bool {
        self != .auto && self != .ollama && self != .custom
    }

    /// The user chooses the server, so its models are not in the catalogue and its key belongs to one URL.
    var hasUserServer: Bool {
        self == .ollama || self == .custom
    }

    /// Loading a model on the user's own machine can take a while before the first token.
    func isLocalServer(baseURL: String) -> Bool {
        if self == .ollama { return true }
        guard self == .custom,
              let host = URLComponents(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased() else {
            return false
        }
        let bare = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if bare == "localhost" || bare.hasSuffix(".localhost") || bare == "::1" { return true }
        let parts = bare.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts[0] == "127" && parts.allSatisfy { UInt8($0) != nil }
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
        case .auto, .custom: return nil
        }
    }

    public var sseStyle: SSEStyle {
        switch self {
        case .gemini: return .gemini
        case .anthropic: return .anthropic
        case .auto, .openai, .openrouter, .deepseek, .xai, .groq, .mistral, .ollama, .custom:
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
    public var keyFromSignIn: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        provider: AIProvider,
        modelID: String,
        baseURL: String? = nil,
        isAutoFree: Bool = false,
        keyFromSignIn: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.modelID = modelID
        self.baseURL = baseURL
        self.isAutoFree = isAutoFree
        self.keyFromSignIn = keyFromSignIn
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, provider, modelID, baseURL, isAutoFree, keyFromSignIn, createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        provider = try c.decode(AIProvider.self, forKey: .provider)
        modelID = try c.decode(String.self, forKey: .modelID)
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL)
        isAutoFree = try c.decodeIfPresent(Bool.self, forKey: .isAutoFree) ?? false
        keyFromSignIn = try c.decodeIfPresent(Bool.self, forKey: .keyFromSignIn) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

public enum SSEStyle: Sendable {
    case gemini
    case openAICompatible
    case anthropic
}
