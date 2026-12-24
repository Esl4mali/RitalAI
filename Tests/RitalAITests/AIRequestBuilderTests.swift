import Foundation
import Testing
@testable import RitalAICore

@Suite("AIRequestBuilder")
struct AIRequestBuilderTests {
    @Test func geminiPutsAPIKeyInHeaderNotURL() throws {
        let req = try AIRequestBuilder.makeStreamingRequest(
            provider: .gemini,
            model: "gemini-2.5-flash",
            apiKey: "secret-gemini-key",
            baseURL: AIProvider.gemini.defaultBaseURL,
            systemPrompt: "Be concise",
            messages: [ChatMessage(role: .user, text: "Hi", imageBase64: "AAAA", imageMimeType: "image/jpeg")]
        )
        #expect(req.value(forHTTPHeaderField: "x-goog-api-key") == "secret-gemini-key")
        #expect(!(req.url?.absoluteString.contains("secret-gemini-key") ?? true))
        #expect(req.url?.absoluteString.contains("alt=sse") ?? false)

        let body = try #require(req.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["system_instruction"] != nil)
        #expect(json["contents"] != nil)
    }

    @Test func openAIAndAnthropicRequests() throws {
        let openAIReq = try AIRequestBuilder.makeStreamingRequest(
            provider: .openai,
            model: "gpt-4.1-mini",
            apiKey: "sk-test",
            baseURL: AIProvider.openai.defaultBaseURL,
            systemPrompt: "Sys",
            messages: [ChatMessage(role: .user, text: "Hello")]
        )
        #expect(openAIReq.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")

        let anthropicReq = try AIRequestBuilder.makeStreamingRequest(
            provider: .anthropic,
            model: "claude-sonnet-4-20250514",
            apiKey: "sk-ant",
            baseURL: AIProvider.anthropic.defaultBaseURL,
            systemPrompt: "Sys",
            messages: [ChatMessage(role: .user, text: "Hello")]
        )
        #expect(anthropicReq.value(forHTTPHeaderField: "x-api-key") == "sk-ant")
        #expect(anthropicReq.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
    }

    @Test func customProviderAllowsEmptyKeyForOllama() throws {
        let req = try AIRequestBuilder.makeStreamingRequest(
            provider: .custom,
            model: "llama3.2",
            apiKey: "",
            baseURL: "http://localhost:11434/v1",
            systemPrompt: "",
            messages: [ChatMessage(role: .user, text: "Test")]
        )
        #expect(req.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(req.url?.absoluteString == "http://localhost:11434/v1/chat/completions")
    }

    @Test func fastTaskConfiguresMinimalThinkingAndLowTemperature() throws {
        let gem4Req = try AIRequestBuilder.makeStreamingRequest(
            provider: .gemini,
            model: "gemini-4-neon",
            apiKey: "key",
            baseURL: AIProvider.gemini.defaultBaseURL,
            systemPrompt: "Translate",
            messages: [ChatMessage(role: .user, text: "Hello")],
            isFastTask: true
        )
        let g4Data = try #require(gem4Req.httpBody)
        let g4Body = try #require(try JSONSerialization.jsonObject(with: g4Data) as? [String: Any])
        let g4Cfg = try #require(g4Body["generationConfig"] as? [String: Any])
        let g4Think = try #require(g4Cfg["thinkingConfig"] as? [String: Any])
        #expect(g4Think["thinkingLevel"] as? String == "MINIMAL")

        let gem25Req = try AIRequestBuilder.makeStreamingRequest(
            provider: .gemini,
            model: "gemini-2.5-flash",
            apiKey: "key",
            baseURL: AIProvider.gemini.defaultBaseURL,
            systemPrompt: "Translate",
            messages: [ChatMessage(role: .user, text: "Hello")],
            isFastTask: true
        )
        let g25Data = try #require(gem25Req.httpBody)
        let g25Body = try #require(try JSONSerialization.jsonObject(with: g25Data) as? [String: Any])
        let g25Cfg = try #require(g25Body["generationConfig"] as? [String: Any])
        let g25Think = try #require(g25Cfg["thinkingConfig"] as? [String: Any])
        #expect(g25Think["thinkingBudget"] as? Int == 0)

        let oaiReq = try AIRequestBuilder.makeStreamingRequest(
            provider: .openai,
            model: "gpt-6.2-sol",
            apiKey: "key",
            baseURL: AIProvider.openai.defaultBaseURL,
            systemPrompt: "Translate",
            messages: [ChatMessage(role: .user, text: "Hello")],
            isFastTask: true
        )
        let oaiData = try #require(oaiReq.httpBody)
        let oaiBody = try #require(try JSONSerialization.jsonObject(with: oaiData) as? [String: Any])
        #expect(oaiBody["temperature"] == nil)
        #expect(oaiBody["reasoning_effort"] as? String == "low")
    }

    private func openAIBody(
        provider: AIProvider = .openai,
        model: String,
        isFastTask: Bool = true,
        omitTuning: Bool = false,
        reasoningEffort: String? = nil
    ) throws -> [String: Any] {
        let req = try AIRequestBuilder.makeStreamingRequest(
            provider: provider,
            model: model,
            apiKey: "key",
            baseURL: provider.defaultBaseURL,
            systemPrompt: "",
            messages: [ChatMessage(role: .user, text: "Hello")],
            isFastTask: isFastTask,
            omitTuning: omitTuning,
            reasoningEffort: reasoningEffort
        )
        let data = try #require(req.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func tuningDependsOnTheModelFamily() throws {
        let gptOSS = try openAIBody(provider: .groq, model: "openai/gpt-oss-20b")
        #expect(gptOSS["reasoning_effort"] as? String == "low")

        let old = try openAIBody(model: "gpt-4.1-mini")
        #expect(old["temperature"] as? Double == 0.1)
        #expect(old["reasoning_effort"] == nil)

        let oSeries = try openAIBody(model: "o3")
        #expect(oSeries["temperature"] == nil)

        let normal = try openAIBody(model: "gpt-6-luna", isFastTask: false)
        #expect(normal["reasoning_effort"] == nil)

        let retried = try openAIBody(model: "gpt-6-luna", omitTuning: true, reasoningEffort: "low")
        #expect(retried["reasoning_effort"] == nil)
        #expect(retried["temperature"] == nil)
    }

    @Test func autoNeverSendsCredentials() throws {
        let req = try AIRequestBuilder.makeStreamingRequest(
            provider: .auto,
            model: "some/model:free",
            apiKey: "must-not-leak",
            baseURL: AIProvider.auto.defaultBaseURL,
            systemPrompt: "",
            messages: [ChatMessage(role: .user, text: "Hello")],
            reasoningEffort: "low"
        )
        #expect(req.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(req.httpShouldHandleCookies == false)
        #expect(req.url?.absoluteString == "https://ai-gateway.kilo.ai/api/v1/chat/completions")
        #expect(req.timeoutInterval == 30)
        let data = try #require(req.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(body["reasoning_effort"] as? String == "low")
    }
}
