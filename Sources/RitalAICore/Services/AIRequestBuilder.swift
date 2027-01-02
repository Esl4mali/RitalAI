import Foundation
import RitalAIRustCore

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

    public static func isAllowedServerURLString(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("\\"),
              // The shared rules see the text as typed, before Foundation rewrites it.
              RitalAIRustCore.isAllowedServerUrl(url: trimmed),
              let components = URLComponents(string: trimmed),
              let url = components.url else {
            return false
        }
        return isAllowedServerURL(url)
    }

    public static func isAllowedServerURL(_ url: URL) -> Bool {
        guard url.user == nil,
              url.password == nil,
              let scheme = url.scheme?.lowercased(),
              let rawHost = url.host?.lowercased(),
              !rawHost.isEmpty,
              // Shared with Windows and Android; the checks below only add to it.
              RitalAIRustCore.isAllowedServerUrl(url: url.absoluteString) else {
            return false
        }
        let bareHost = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        // Reject link-local / cloud metadata addresses on both HTTP and HTTPS.
        if bareHost == "169.254.169.254" || bareHost.hasPrefix("169.254.") {
            return false
        }
        if scheme == "https" {
            return true
        }
        guard scheme == "http" else { return false }
        if bareHost == "localhost" || bareHost == "::1" {
            return true
        }
        let octets = bareHost.split(separator: ".", omittingEmptySubsequences: false)
        return octets.count == 4 && octets[0] == "127" && octets.allSatisfy { UInt8($0) != nil }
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
        omitTuning: Bool = false,
        reasoningEffort: String? = nil
    ) throws -> URLRequest {
        // The keyless source never gets credentials, whatever the caller passes.
        let trimmedKey = provider == .auto ? "" : apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if provider.requiresAPIKey && trimmedKey.isEmpty {
            throw BuilderError.missingAPIKey(provider)
        }

        let normalizedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard isAllowedServerURLString(normalizedBase) else {
            throw BuilderError.invalidURL(baseURL)
        }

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
                omitTuning: omitTuning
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
        case .auto, .openai, .openrouter, .deepseek, .xai, .groq, .mistral, .ollama, .custom:
            return try buildOpenAICompatibleRequest(
                provider: provider,
                baseURL: normalizedBase,
                model: model,
                apiKey: trimmedKey,
                systemPrompt: systemPrompt,
                messages: messages,
                stream: stream,
                isFastTask: isFastTask,
                omitTuning: omitTuning,
                reasoningEffort: reasoningEffort
            )
        }
    }

    /// Major version right after `prefix`: ("gpt-6.2-sol", "gpt-") gives 6.
    private static func leadingVersion(of name: String, after prefix: String) -> Int? {
        guard name.hasPrefix(prefix) else { return nil }
        return Int(name.dropFirst(prefix.count).prefix { $0.isASCII && $0.isNumber })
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
        omitTuning: Bool
    ) throws -> URLRequest {
        let cleanModel = model.replacingOccurrences(of: "models/", with: "")
        guard !cleanModel.isEmpty, !cleanModel.contains("..") else {
            throw BuilderError.invalidURL(model)
        }
        let segmentAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let encodedModel = cleanModel.addingPercentEncoding(withAllowedCharacters: segmentAllowed) ?? cleanModel
        let endpoint = stream
            ? "\(baseURL)/models/\(encodedModel):streamGenerateContent?alt=sse"
            : "\(baseURL)/models/\(encodedModel):generateContent"

        guard let url = URL(string: endpoint) else {
            throw BuilderError.invalidURL(endpoint)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = 30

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
        if isFastTask && !omitTuning {
            var genConfig: [String: Any] = ["temperature": 0.1]
            let lower = cleanModel.lowercased()
            if !lower.hasPrefix("gemma") {
                if lower.hasPrefix("gemini-2.5-flash") {
                    genConfig["thinkingConfig"] = [
                        "thinkingBudget": 0,
                        "includeThoughts": false
                    ]
                } else if (leadingVersion(of: lower, after: "gemini-") ?? 0) >= 3 || lower.contains("-latest") || lower.hasPrefix("gemini-omni") {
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
        isFastTask: Bool,
        omitTuning: Bool,
        reasoningEffort: String?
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
        if provider == .auto {
            // No cookies either: nothing that could identify the user goes to the free source.
            request.httpShouldHandleCookies = false
        }
        request.timeoutInterval = provider.isLocalServer(baseURL: baseURL) ? 120 : 30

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
        if !omitTuning {
            // Aggregators prefix the vendor: "openai/gpt-oss-20b".
            let name = model.lowercased().split(separator: "/").last.map(String.init) ?? ""
            let isGPT5OrNewer = (leadingVersion(of: name, after: "gpt-") ?? 0) >= 5
            let isOSeries = (leadingVersion(of: name, after: "o") ?? 0) >= 1
            if let reasoningEffort {
                body["reasoning_effort"] = reasoningEffort
            } else if isFastTask && (isGPT5OrNewer || name.hasPrefix("gpt-oss")) {
                body["reasoning_effort"] = "low"
            } else if isFastTask && provider == .openrouter && name.contains("nemotron") {
                body["reasoning_effort"] = "none"
            }
            if isFastTask && !isGPT5OrNewer && !isOSeries {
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
        request.timeoutInterval = 30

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
