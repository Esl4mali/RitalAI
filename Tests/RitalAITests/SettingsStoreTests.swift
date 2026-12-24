import Foundation
import Testing
@testable import RitalAICore

@Suite("SettingsStore")
@MainActor
struct SettingsStoreTests {
    private func makeStore() throws -> SettingsStore {
        let suite = "ritalai-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(true, forKey: "rital.migratedLegacy")
        return SettingsStore(defaults: defaults)
    }

    @Test func serverComparisonIgnoresOnlySpelling() {
        let base = SettingsStore.normalizedServer("http://localhost:3001/v1")
        #expect(SettingsStore.normalizedServer(" HTTP://LocalHost:3001/v1/ ") == base)
        #expect(SettingsStore.normalizedServer("http://localhost:3002/v1") != base)
        #expect(SettingsStore.normalizedServer("https://localhost:3001/v1") != base)
        #expect(SettingsStore.normalizedServer("http://example.com:3001/v1") != base)
    }

    @Test func anUnavailableModelIsReplacedOnlyWhereItIsPicked() throws {
        let store = try makeStore()
        store.modelByProvider = ["openai": "gone", "groq": "gone"]
        store.fastTranslationModelByProvider = ["openai": "mine"]
        store.replaceUnavailableModel("gone", with: "new", for: .openai)
        #expect(store.modelByProvider == ["openai": "new", "groq": "gone"])
        #expect(store.fastTranslationModelByProvider == ["openai": "mine"])
    }
}
