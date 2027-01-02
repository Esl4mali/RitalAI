import Foundation
import RitalAIRustCore

/// Hosts that may serve the keyless `auto` provider. They are hard-coded on purpose: a remote
/// catalogue can change model ids, but it can never redirect user text to another server.
public enum AutoSource: String, Sendable {
    case kilo

    public var baseURL: String {
        switch self {
        case .kilo: return "https://ai-gateway.kilo.ai/api/v1"
        }
    }
}

/// Shared model catalogue (`catalog/models.json`). The only place model ids are maintained.
public struct ModelCatalog: Codable, Equatable, Sendable {
    public struct AutoEntry: Codable, Equatable, Sendable {
        public let source: String
        public let model: String
        public let reasoningEffort: String?

        public init(source: String, model: String, reasoningEffort: String? = nil) {
            self.source = source
            self.model = model
            self.reasoningEffort = reasoningEffort
        }

        public var id: String { "\(source)|\(model)" }
        public var autoSource: AutoSource? { AutoSource(rawValue: source) }
    }

    public struct ProviderModels: Codable, Equatable, Sendable {
        public let `default`: String
        public let suggested: [String]
        public let retired: [String]
    }

    public static let requiredProviders: [String] = [
        "gemini", "openai", "anthropic", "openrouter", "deepseek", "xai", "groq", "mistral"
    ]

    public let schema: Int
    public let updated: String
    public let auto: [AutoEntry]
    public let providers: [String: ProviderModels]

    public static func isValidModelID(_ id: String) -> Bool {
        RitalAIRustCore.isValidModelId(id: id)
    }

    /// Parses a catalogue, skipping bad entries. Returns nil for unknown schemas or when a required provider is missing.
    public static func decode(_ data: Data) -> ModelCatalog? {
        guard let raw = String(data: data, encoding: .utf8),
              let parsed = RitalAIRustCore.parseCatalog(raw: raw),
              // `accept` compares dates, so a catalogue without one is unusable.
              !parsed.updated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return ModelCatalog(
            schema: 1,
            updated: parsed.updated,
            auto: parsed.auto.map {
                AutoEntry(source: $0.source, model: $0.model, reasoningEffort: $0.reasoningEffort)
            },
            providers: parsed.providers.mapValues {
                ProviderModels(default: $0.`default`, suggested: $0.suggested, retired: $0.retired)
            }
        )
    }

    public static let embedded: ModelCatalog = {
        guard let catalog = decode(Data(embeddedJSON.utf8)) else {
            preconditionFailure("Embedded model catalogue is invalid")
        }
        return catalog
    }()

    /// Entries whose source is known to this version of the app.
    public var usableAutoEntries: [AutoEntry] {
        auto.filter { $0.autoSource != nil && Self.isValidModelID($0.model) }
    }

    public func models(for provider: AIProvider) -> ProviderModels? {
        providers[provider.rawValue]
    }

    public func isRetired(_ model: String, provider: AIProvider) -> Bool {
        guard let retired = models(for: provider)?.retired else { return false }
        let id = Self.normalized(model)
        return retired.contains { Self.normalized($0) == id }
    }

    private static func normalized(_ model: String) -> String {
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return id.hasPrefix("models/") ? String(id.dropFirst(7)) : id
    }
}
