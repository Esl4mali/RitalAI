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

    public let schema: Int
    public let updated: String
    public let auto: [AutoEntry]
    public let providers: [String: ProviderModels]

    /// Decodes and validates a catalogue. Returns nil for unknown schemas or unusable content.
    public static func decode(_ data: Data) -> ModelCatalog? {
        guard let catalog = try? JSONDecoder().decode(ModelCatalog.self, from: data),
              catalog.schema == 1,
              !catalog.providers.isEmpty,
              catalog.providers.values.allSatisfy({ !$0.default.isEmpty }) else {
            return nil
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
        auto.filter { $0.autoSource != nil && !$0.model.isEmpty }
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
