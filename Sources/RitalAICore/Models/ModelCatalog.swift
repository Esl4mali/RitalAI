import Foundation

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
    private static let allowedReasoningEfforts: Set<String> = ["none", "minimal", "low", "medium", "high"]
    private static let modelIDRegex = try! NSRegularExpression(pattern: "^[A-Za-z0-9~][A-Za-z0-9._:/~@-]{0,159}$")

    public let schema: Int
    public let updated: String
    public let auto: [AutoEntry]
    public let providers: [String: ProviderModels]

    public static func isValidModelID(_ id: String) -> Bool {
        guard !id.isEmpty, !id.contains("..") else { return false }
        let range = NSRange(id.startIndex..<id.endIndex, in: id)
        return modelIDRegex.firstMatch(in: id, options: [], range: range) != nil
    }

    /// Decodes and validates a catalogue. Returns nil for unknown schemas, partial provider maps, or invalid model IDs.
    public static func decode(_ data: Data) -> ModelCatalog? {
        guard let catalog = try? JSONDecoder().decode(ModelCatalog.self, from: data),
              catalog.schema == 1,
              !catalog.updated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        for key in requiredProviders {
            guard catalog.providers[key] != nil else { return nil }
        }

        for providerModels in catalog.providers.values {
            guard isValidModelID(providerModels.default) else { return nil }
            guard providerModels.suggested.allSatisfy(isValidModelID),
                  providerModels.retired.allSatisfy(isValidModelID) else {
                return nil
            }
        }

        for entry in catalog.auto {
            guard isValidModelID(entry.model) else { return nil }
            if let effort = entry.reasoningEffort, !allowedReasoningEfforts.contains(effort) {
                return nil
            }
        }

        return catalog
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
