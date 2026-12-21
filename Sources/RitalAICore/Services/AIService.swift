import Foundation

public enum AIServiceError: Error, LocalizedError {
    case invalidResponse
    case apiError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Invalid server response."
        case .apiError(let msg): return msg
        }
    }
}

public final class AIService: Sendable {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.networkServiceType = .responsiveData
            config.waitsForConnectivity = false
            config.httpMaximumConnectionsPerHost = 6
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: config)
        }
    }

    public func streamCompletion(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
        systemPrompt: String,
        messages: [ChatMessage],
        isFastTask: Bool = false
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.performStream(
                        provider: provider,
                        model: model,
                        apiKey: apiKey,
                        baseURL: baseURL,
                        systemPrompt: systemPrompt,
                        messages: messages,
                        isFastTask: isFastTask,
                        omitThinkingConfig: false,
                        allowThinkingFallback: provider == .gemini && isFastTask,
                        continuation: continuation
                    )
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    private func performStream(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
        systemPrompt: String,
        messages: [ChatMessage],
        isFastTask: Bool,
        omitThinkingConfig: Bool,
        allowThinkingFallback: Bool,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async throws {
        let request = try AIRequestBuilder.makeStreamingRequest(
            provider: provider,
            model: model,
            apiKey: apiKey,
            baseURL: baseURL,
            systemPrompt: systemPrompt,
            messages: messages,
            stream: true,
            isFastTask: isFastTask,
            omitThinkingConfig: omitThinkingConfig
        )

        let (bytes, response) = try await session.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIServiceError.invalidResponse
        }

        if !(200...299).contains(httpResponse.statusCode) {
            var errorData = Data()
            for try await byte in bytes {
                errorData.append(byte)
                if errorData.count > 8192 { break }
            }
            let msg = SSEParser.extractErrorMessage(from: errorData, statusCode: httpResponse.statusCode)
            if allowThinkingFallback && httpResponse.statusCode == 400 && msg.localizedCaseInsensitiveContains("thinking") {
                try await performStream(
                    provider: provider,
                    model: model,
                    apiKey: apiKey,
                    baseURL: baseURL,
                    systemPrompt: systemPrompt,
                    messages: messages,
                    isFastTask: isFastTask,
                    omitThinkingConfig: true,
                    allowThinkingFallback: false,
                    continuation: continuation
                )
                return
            }
            throw AIServiceError.apiError(msg)
        }

        for try await line in bytes.lines {
            try Task.checkCancellation()
            switch SSEParser.parseLine(line, style: provider.sseStyle) {
            case .delta(let chunk):
                continuation.yield(chunk)
            case .done:
                return
            case .error(let msg):
                throw AIServiceError.apiError(msg)
            case .ignore:
                break
            }
        }
    }

    public func testConnection(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String
    ) async throws -> String {
        let request = try AIRequestBuilder.makeStreamingRequest(
            provider: provider,
            model: model,
            apiKey: apiKey,
            baseURL: baseURL,
            systemPrompt: "Reply with OK.",
            messages: [ChatMessage(role: .user, text: "Ping")],
            stream: false
        )

        let start = Date()
        let (data, response) = try await session.data(for: request)
        let elapsedMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIServiceError.invalidResponse
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw AIServiceError.apiError(SSEParser.extractErrorMessage(from: data, statusCode: httpResponse.statusCode))
        }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let errObj = json["error"] as? [String: Any],
           let msg = errObj["message"] as? String, !msg.isEmpty {
            throw AIServiceError.apiError(msg)
        }
        return "\(model) • \(elapsedMs) ms"
    }
}
