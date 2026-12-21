import Foundation

public enum AIRequestBuilder {
    public enum BuilderError: Error, LocalizedError, Equatable {
        case invalidURL(String)
        case missingAPIKey(AIProvider)

        public var errorDescription: String? {
            switch self {
            case .invalidURL(let url): return "Invalid API URL: \(url)"
            case .missingAPIKey(let provider): return "Missing API key for \(provider.displayName)"
            }
        }
    }

    public static func makeStreamingRequest(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
        systemPrompt: String,
        messages: [ChatMessage],
        stream: Bool = true,
        isFastTask: Bool = false,
        omitThinkingConfig: Bool = false
    ) throws -> URLRequest {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if provider.requiresAPIKey && trimmedKey.isEmpty {
            throw BuilderError.missingAPIKey(provider)
        }

        let normalizedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        switch provider {
        case .gemini:
            return try buildGeminiRequest(
                baseURL: normalizedBase,
                model: model,
                apiKey: trimmedKey,
                systemPrompt: systemPrompt,
                messages: messages,
                stream: stream,
                isFastTask: isFastTask,
                omitThinkingConfig: omitThinkingConfig
            )
        case .anthropic:
            return try buildAnthropicRequest(
                baseURL: normalizedBase,
                model: model,
                apiKey: trimmedKey,
                systemPrompt: systemPrompt,
                messages: messages,
                stream: stream
            )
        case .openai, .openrouter, .deepseek, .xai, .groq, .mistral, .ollama, .custom:
            return try buildOpenAICompatibleRequest(
                provider: provider,
                baseURL: normalizedBase,
                model: model,
                apiKey: trimmedKey,
                systemPrompt: systemPrompt,
                messages: messages,
                stream: stream,
                isFastTask: isFastTask
            )
        }
    }

    // MARK: - Gemini
    private static func buildGeminiRequest(
        baseURL: String,
        model: String,
        apiKey: String,
        systemPrompt: String,
        messages: [ChatMessage],
        stream: Bool,
        isFastTask: Bool,
        omitThinkingConfig: Bool
    ) throws -> URLRequest {
        let cleanModel = model.replacingOccurrences(of: "models/", with: "")
        let endpoint = stream
            ? "\(baseURL)/models/\(cleanModel):streamGenerateContent?alt=sse"
            : "\(baseURL)/models/\(cleanModel):generateContent"

        guard let url = URL(string: endpoint) else {
            throw BuilderError.invalidURL(endpoint)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = 120

        let contents: [[String: Any]] = messages.map { msg in
            var parts: [[String: Any]] = []
            if let b64 = msg.imageBase64, !b64.isEmpty {
                parts.append([
                    "inline_data": [
                        "mime_type": msg.imageMimeType ?? "image/jpeg",
                        "data": b64
                    ]
                ])
            }
            if !msg.text.isEmpty {
                parts.append(["text": msg.text])
            }
            if parts.isEmpty {
                parts.append(["text": " "])
            }
            return [
                "role": msg.role == .assistant ? "model" : "user",
                "parts": parts
            ]
        }

        var body: [String: Any] = ["contents": contents]
        if !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["system_instruction"] = [
                "parts": [["text": systemPrompt]]
            ]
        }
        if isFastTask {
            var genConfig: [String: Any] = ["temperature": 0.1]
            let lower = cleanModel.lowercased()
            if !omitThinkingConfig && !lower.hasPrefix("gemma") {
                if lower.hasPrefix("gemini-2.5-flash") {
                    genConfig["thinkingConfig"] = [
                        "thinkingBudget": 0,
                        "includeThoughts": false
                    ]
                } else if lower.hasPrefix("gemini-3") || lower.hasPrefix("gemini-4") || lower.contains("-latest") || lower.hasPrefix("gemini-omni") {
                    genConfig["thinkingConfig"] = [
                        "thinkingLevel": "MINIMAL",
                        "includeThoughts": false
                    ]
                }
            }
            body["generationConfig"] = genConfig
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    // MARK: - OpenAI / OpenRouter / Custom
    private static func buildOpenAICompatibleRequest(
        provider: AIProvider,
        baseURL: String,
        model: String,
        apiKey: String,
        systemPrompt: String,
        messages: [ChatMessage],
        stream: Bool,
        isFastTask: Bool
    ) throws -> URLRequest {
        let endpoint = "\(baseURL)/chat/completions"
        guard let url = URL(string: endpoint) else {
            throw BuilderError.invalidURL(endpoint)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if provider == .openrouter {
            request.setValue("RitalAI-macOS", forHTTPHeaderField: "X-Title")
        }
        request.timeoutInterval = 120

        var payloadMessages: [[String: Any]] = []
        if !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            payloadMessages.append(["role": "system", "content": systemPrompt])
        }

        for msg in messages {
            let role = msg.role == .assistant ? "assistant" : "user"
            if let b64 = msg.imageBase64, !b64.isEmpty {
                let mime = msg.imageMimeType ?? "image/jpeg"
                var contentParts: [[String: Any]] = []
                if !msg.text.isEmpty {
                    contentParts.append(["type": "text", "text": msg.text])
                }
                contentParts.append([
                    "type": "image_url",
                    "image_url": ["url": "data:\(mime);base64,\(b64)"]
                ])
                payloadMessages.append(["role": role, "content": contentParts])
            } else {
                payloadMessages.append(["role": role, "content": msg.text])
            }
        }

        var body: [String: Any] = [
            "model": model,
            "messages": payloadMessages,
            "stream": stream
        ]
        if isFastTask {
            let lower = model.lowercased()
            if !lower.hasPrefix("o1") && !lower.hasPrefix("o3") && !lower.hasPrefix("o4") {
                body["temperature"] = 0.1
            }
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    // MARK: - Anthropic
    private static func buildAnthropicRequest(
        baseURL: String,
        model: String,
        apiKey: String,
        systemPrompt: String,
        messages: [ChatMessage],
        stream: Bool
    ) throws -> URLRequest {
        let endpoint = "\(baseURL)/messages"
        guard let url = URL(string: endpoint) else {
            throw BuilderError.invalidURL(endpoint)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.timeoutInterval = 120

        let payloadMessages: [[String: Any]] = messages.map { msg in
            let role = msg.role == .assistant ? "assistant" : "user"
            if let b64 = msg.imageBase64, !b64.isEmpty {
                var contentBlocks: [[String: Any]] = [
                    [
                        "type": "image",
                        "source": [
                            "type": "base64",
                            "media_type": msg.imageMimeType ?? "image/jpeg",
                            "data": b64
                        ]
                    ]
                ]
                if !msg.text.isEmpty {
                    contentBlocks.append(["type": "text", "text": msg.text])
                }
                return ["role": role, "content": contentBlocks]
            } else {
                return ["role": role, "content": msg.text]
            }
        }

        var body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "messages": payloadMessages,
            "stream": stream
        ]
        if !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["system"] = systemPrompt
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }
}
