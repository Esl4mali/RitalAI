import Foundation

@MainActor
public final class TranslationCache {
    private let maxEntries = 100
    private var storage: [String: String] = [:]
    private var order: [String] = []

    public init() {}

    private func makeKey(
        engine: TranslationEngine,
        provider: AIProvider,
        model: String,
        targetLanguage: TranslationLanguage,
        text: String
    ) -> String {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(engine.rawValue)|\(provider.rawValue)|\(model)|\(targetLanguage.rawValue)|\(normalized)"
    }

    public func get(
        engine: TranslationEngine = .aiModel,
        provider: AIProvider,
        model: String,
        targetLanguage: TranslationLanguage,
        text: String
    ) -> String? {
        let key = makeKey(engine: engine, provider: provider, model: model, targetLanguage: targetLanguage, text: text)
        return storage[key]
    }

    public func set(
        _ translation: String,
        engine: TranslationEngine = .aiModel,
        provider: AIProvider,
        model: String,
        targetLanguage: TranslationLanguage,
        text: String
    ) {
        let cleanOut = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanOut.isEmpty else { return }
        let key = makeKey(engine: engine, provider: provider, model: model, targetLanguage: targetLanguage, text: text)
        if storage[key] == nil {
            order.append(key)
            if order.count > maxEntries, let oldest = order.first {
                order.removeFirst()
                storage.removeValue(forKey: oldest)
            }
        }
        storage[key] = cleanOut
    }

    public func clear() {
        storage.removeAll()
        order.removeAll()
    }
}
