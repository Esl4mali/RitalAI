import Foundation
import Testing
@testable import RitalAICore

@Suite("ModelCatalog")
struct ModelCatalogTests {
    private func catalogJSON(schema: Int = 1, updated: String, geminiDefault: String = "g-new") -> Data {
        Data("""
        {"schema":\(schema),"updated":"\(updated)","auto":[{"source":"kilo","model":"m1"},{"source":"unknown","model":"m2"}],
         "providers":{
           "gemini":{"default":"\(geminiDefault)","suggested":[],"retired":["old"]},
           "openai":{"default":"gpt-6-luna","suggested":[],"retired":[]},
           "anthropic":{"default":"claude-haiku-5-5","suggested":[],"retired":[]},
           "openrouter":{"default":"google/gemma-4-31b-it:free","suggested":[],"retired":[]},
           "deepseek":{"default":"deepseek-flash","suggested":[],"retired":[]},
           "xai":{"default":"grok-4.20-0309-non-reasoning","suggested":[],"retired":[]},
           "groq":{"default":"openai/gpt-oss-20b","suggested":[],"retired":[]},
           "mistral":{"default":"mistral-small-latest","suggested":[],"retired":[]}
         }}
        """.utf8)
    }

    @Test func rejectsPartialProviderMaps() {
        let partial = Data("""
        {"schema":1,"updated":"2026-12-26","auto":[{"source":"kilo","model":"m1"}],
         "providers":{"gemini":{"default":"g-new","suggested":[],"retired":[]}}}
        """.utf8)
        #expect(ModelCatalog.decode(partial) == nil)
    }

    @Test func embeddedCopyMatchesTheSharedFile() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("catalog/models.json")
        let shared = try #require(ModelCatalog.decode(Data(contentsOf: file)))
        #expect(shared == ModelCatalog.embedded, "Copy catalog/models.json into ModelCatalogEmbedded.swift")
    }

    @Test func everyKeyProviderHasADefaultThatIsNotRetired() {
        for provider in AIProvider.allCases where provider.requiresAPIKey {
            let models = ModelCatalog.embedded.models(for: provider)
            #expect(models != nil)
            #expect(!ModelCatalog.embedded.isRetired(models?.default ?? "", provider: provider))
        }
        #expect(!ModelCatalog.embedded.usableAutoEntries.isEmpty)
        #expect(AIProvider.allCases.first == .auto)
    }

    @Test func rejectsUnknownSchemasOldAndOversizedCopies() throws {
        let current = try #require(ModelCatalog.decode(catalogJSON(updated: "2026-12-23")))
        #expect(ModelCatalogStore.accept(catalogJSON(updated: "2026-12-24"), over: current) != nil)
        #expect(ModelCatalogStore.accept(catalogJSON(updated: "2026-12-22"), over: current) == nil)
        #expect(ModelCatalogStore.accept(catalogJSON(schema: 2, updated: "2026-12-24"), over: current) == nil)
        #expect(ModelCatalogStore.accept(Data("not json".utf8), over: current) == nil)
        let padded = catalogJSON(updated: "2026-12-24") + Data(repeating: 32, count: ModelCatalogStore.maxBytes)
        #expect(ModelCatalogStore.accept(padded, over: current) == nil)
    }

    @Test func unknownSourcesAreSkipped() throws {
        let catalog = try #require(ModelCatalog.decode(catalogJSON(updated: "2026-12-23")))
        #expect(catalog.usableAutoEntries.map(\.model) == ["m1"])
    }

    @Test func refreshRunsAtMostOnceADay() {
        let now = Date()
        #expect(ModelCatalogStore.isRefreshDue(last: nil, now: now))
        #expect(!ModelCatalogStore.isRefreshDue(last: now.addingTimeInterval(-3600), now: now))
        #expect(ModelCatalogStore.isRefreshDue(last: now.addingTimeInterval(-25 * 3600), now: now))
    }

    @Test func resolvesBlankAndRetiredModels() throws {
        let catalog = try #require(ModelCatalog.decode(catalogJSON(updated: "2026-12-23")))
        func resolve(_ model: String, _ provider: AIProvider = .gemini, live: [ModelInfo] = []) -> String {
            ModelCatalogService.resolveModel(model, for: provider, live: live, catalog: catalog)
        }
        #expect(resolve("  ") == "g-new")
        #expect(resolve("old") == "g-new")
        #expect(resolve("models/OLD") == "g-new")
        #expect(resolve("my-own-pick") == "my-own-pick")
        #expect(resolve("", .ollama, live: [ModelInfo(id: "qwen3")]) == "qwen3")
        #expect(resolve("", .ollama) == "llama3.3")
    }

    @Test func initialProviderMovesOnlyUsersWithoutAKey() {
        func initial(_ stored: AIProvider?, migrated: Bool = false, keyMissing: Bool) -> AIProvider {
            SettingsStore.initialProvider(stored: stored, alreadyMigrated: migrated) { _ in keyMissing }
        }
        #expect(initial(nil, keyMissing: true) == .auto)
        #expect(initial(nil, keyMissing: false) == .gemini)
        #expect(initial(.openai, keyMissing: true) == .auto)
        #expect(initial(.openai, keyMissing: false) == .openai)
        #expect(initial(.ollama, keyMissing: true) == .ollama)
        #expect(initial(.openai, migrated: true, keyMissing: true) == .openai)
    }

    @Test func detectsProvidersFromKeyPrefixes() {
        #expect(AIKeyDetector.provider(for: " sk-or-v1-abc ") == .openrouter)
        #expect(AIKeyDetector.provider(for: "sk-ant-abc") == .anthropic)
        #expect(AIKeyDetector.provider(for: "sk-proj-abc") == .openai)
        #expect(AIKeyDetector.provider(for: "gsk_abc") == .groq)
        #expect(AIKeyDetector.provider(for: "AIzaabc") == .gemini)
        #expect(AIKeyDetector.provider(for: "xai-abc") == .xai)
        #expect(AIKeyDetector.provider(for: "sk-abc") == nil)
        #expect(AIKeyDetector.isFreeLLMAPIKey("freellmapi-abc"))
    }
}
