import Foundation
import Testing
@testable import RitalAICore

@Suite("ModelCatalogService")
struct ModelCatalogServiceTests {
    @Test func geminiModelsRequestUsesHeaderNotQueryParam() throws {
        let req = try ModelCatalogService.makeModelsListRequest(
            provider: .gemini,
            apiKey: "gem-secret",
            baseURL: AIProvider.gemini.defaultBaseURL
        )
        #expect(req.value(forHTTPHeaderField: "x-goog-api-key") == "gem-secret")
        #expect(!(req.url?.absoluteString.contains("gem-secret") ?? true))
        #expect(req.url?.absoluteString.contains("/models") ?? false)
    }

    @Test func openRouterAndOllamaAllowUnauthenticatedModelList() throws {
        let orReq = try ModelCatalogService.makeModelsListRequest(
            provider: .openrouter,
            apiKey: "",
            baseURL: AIProvider.openrouter.defaultBaseURL
        )
        #expect(orReq.value(forHTTPHeaderField: "Authorization") == nil)

        let olReq = try ModelCatalogService.makeModelsListRequest(
            provider: .ollama,
            apiKey: "",
            baseURL: AIProvider.ollama.defaultBaseURL
        )
        #expect(olReq.url?.absoluteString == "http://localhost:11434/v1/models")
    }

    @Test func parsesAndFiltersGeminiOpenAIAndOpenRouterModels() throws {
        let geminiJSON = """
        {"models":[
          {"name":"models/lyria-3.5","displayName":"Lyria 3.5","supportedGenerationMethods":["generateContent"]},
          {"name":"models/genie-4","displayName":"Genie 4","supportedGenerationMethods":["generateContent"]},
          {"name":"models/gemini-nano-banana-3","displayName":"Nano Banana 3","supportedGenerationMethods":["generateContent"]},
          {"name":"models/gemini-3.1-flash-image","displayName":"Image","supportedGenerationMethods":["generateContent"]},
          {"name":"models/gemini-transcribe-1","displayName":"Transcribe","supportedGenerationMethods":["generateContent"]},
          {"name":"models/deep-research-preview-04-2026","displayName":"Deep Research","supportedGenerationMethods":["generateContent"]},
          {"name":"models/antigravity-preview-latest","displayName":"Antigravity","supportedGenerationMethods":["generateContent"]},
          {"name":"models/gemma-4-31b-it","displayName":"Gemma 4","supportedGenerationMethods":["generateContent"]},
          {"name":"models/gemini-2.5-flash","displayName":"Gemini 2.5 Flash","supportedGenerationMethods":["generateContent"]},
          {"name":"models/gemini-3.8-flash","displayName":"Gemini 3.8 Flash","supportedGenerationMethods":["generateContent"]},
          {"name":"models/gemini-4-neon","displayName":"Gemini 4 Neon","supportedGenerationMethods":["generateContent"]}
        ]}
        """.data(using: .utf8)!
        let gemModels = try ModelCatalogService.parseModelsResponse(data: geminiJSON, provider: .gemini)
        #expect(gemModels.map(\.id) == ["gemini-4-neon", "gemini-3.8-flash", "gemini-2.5-flash", "gemma-4-31b-it"])

        let openAIJSON = """
        {"data":[
          {"id":"gpt-5","created":1750000000},
          {"id":"text-embedding-3-large","created":1760000000},
          {"id":"gpt-6.3-astra","created":1775000000}
        ]}
        """.data(using: .utf8)!
        let oaiModels = try ModelCatalogService.parseModelsResponse(data: openAIJSON, provider: .openai)
        #expect(oaiModels.map(\.id) == ["gpt-6.3-astra", "gpt-5"])

        let openRouterJSON = """
        {"data":[
          {"id":"google/gemini-4-neon","name":"Gemini 4 Neon"},
          {"id":"google/gemini-4-neon:batch","name":"Gemini 4 Neon Batch"},
          {"id":"deepseek/deepseek-v4.1-flash-1017:tee","name":"DeepSeek TEE"},
          {"id":"anthropic/claude-sonnet-5.5","name":"Claude Sonnet 5.5"}
        ]}
        """.data(using: .utf8)!
        let orModels = try ModelCatalogService.parseModelsResponse(data: openRouterJSON, provider: .openrouter)
        #expect(orModels.map(\.id) == ["google/gemini-4-neon", "anthropic/claude-sonnet-5.5"])
    }
}
