import Foundation

public struct ModelInfo: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let displayName: String

    public init(id: String, displayName: String? = nil) {
        self.id = id
        self.displayName = (displayName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? displayName!
            : id
    }
}

public enum ModelCatalogService {
    public static func makeModelsListRequest(
        provider: AIProvider,
        apiKey: String,
        baseURL: String
    ) throws -> URLRequest {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !provider.allowsUnauthenticatedModelList && trimmedKey.isEmpty {
            throw AIRequestBuilder.BuilderError.missingAPIKey(provider)
        }

        let normalizedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        let endpoint: String
        switch provider {
        case .gemini:
            endpoint = "\(normalizedBase)/models?pageSize=100"
        case .anthropic:
            endpoint = "\(normalizedBase)/models?limit=100"
        case .auto, .openai, .openrouter, .deepseek, .xai, .groq, .mistral, .ollama, .custom:
            endpoint = "\(normalizedBase)/models"
        }

        guard let url = URL(string: endpoint), AIRequestBuilder.isAllowedServerURLString(endpoint) else {
            throw AIRequestBuilder.BuilderError.invalidURL(endpoint)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15

        switch provider {
        case .gemini:
            request.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")
        case .anthropic:
            request.setValue(trimmedKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .auto, .openai, .openrouter, .deepseek, .xai, .groq, .mistral, .ollama, .custom:
            if !trimmedKey.isEmpty {
                request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
            }
            if provider == .openrouter {
                request.setValue("RitalAI-macOS", forHTTPHeaderField: "X-Title")
            }
        }
        return request
    }

    public static func parseModelsResponse(data: Data, provider: AIProvider) throws -> [ModelInfo] {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        switch provider {
        case .gemini:
            guard let models = json["models"] as? [[String: Any]] else { return [] }
            let excludedSubstrings = [
                "embedding", "aqa", "imagen", "veo", "tts", "bison", "gecko",
                "lyria", "genie", "nano-banana", "-image", "transcribe",
                "robotics", "computer-use", "deep-research", "antigravity",
                "decision", "live"
            ]
            var result: [ModelInfo] = []
            var seen = Set<String>()
            for item in models {
                guard let rawName = item["name"] as? String else { continue }
                let id = rawName.replacingOccurrences(of: "models/", with: "")
                let lower = id.lowercased()
                if excludedSubstrings.contains(where: { lower.contains($0) }) { continue }
                if let methods = item["supportedGenerationMethods"] as? [String],
                   !methods.contains("generateContent") {
                    continue
                }
                if seen.insert(id).inserted {
                    let display = item["displayName"] as? String
                    result.append(ModelInfo(id: id, displayName: display))
                }
            }
            return result.sorted { lhs, rhs in
                let r1 = geminiPriorityRank(lhs.id)
                let r2 = geminiPriorityRank(rhs.id)
                if r1 != r2 { return r1 > r2 }
                return lhs.id.localizedStandardCompare(rhs.id) == .orderedDescending
            }

        case .anthropic:
            guard let list = json["data"] as? [[String: Any]] else { return [] }
            var result: [ModelInfo] = []
            var seen = Set<String>()
            for item in list {
                guard let id = item["id"] as? String, !id.isEmpty else { continue }
                if seen.insert(id).inserted {
                    let display = item["display_name"] as? String
                    result.append(ModelInfo(id: id, displayName: display))
                }
            }
            return result

        case .openai:
            guard let list = json["data"] as? [[String: Any]] else { return [] }
            let excludedSubstrings = [
                "embedding", "tts", "whisper", "dall-e", "moderation",
                "babbage", "davinci", "audio", "transcribe", "realtime", "sora", "image"
            ]
            var rows: [(ModelInfo, Int)] = []
            var seen = Set<String>()
            for item in list {
                guard let id = item["id"] as? String, !id.isEmpty else { continue }
                let lower = id.lowercased()
                let isOSeries = lower.range(of: "^o\\d+", options: .regularExpression) != nil
                let isChatFamily = lower.hasPrefix("gpt-") || lower.hasPrefix("chatgpt-") || isOSeries
                guard isChatFamily else { continue }
                if excludedSubstrings.contains(where: { lower.contains($0) }) { continue }
                if seen.insert(id).inserted {
                    let created = item["created"] as? Int ?? 0
                    rows.append((ModelInfo(id: id, displayName: id), created))
                }
            }
            return rows.sorted {
                if $0.1 != $1.1 { return $0.1 > $1.1 }
                return $0.0.id.localizedStandardCompare($1.0.id) == .orderedDescending
            }.map(\.0)

        case .auto, .openrouter, .deepseek, .xai, .groq, .mistral, .ollama, .custom:
            let openRouterExcluded = [
                "embedding", "tts", "whisper", "dall-e", "lyria", "genie",
                "nano-banana", "imagen", "sora", "transcribe", "moderation"
            ]
            if let list = json["data"] as? [[String: Any]] {
                var rows: [(ModelInfo, Int)] = []
                var seen = Set<String>()
                for item in list {
                    guard let id = item["id"] as? String, !id.isEmpty else { continue }
                    if provider == .openrouter {
                        let lower = id.lowercased()
                        if lower.hasSuffix(":batch") || lower.hasSuffix(":tee") { continue }
                        if openRouterExcluded.contains(where: { lower.contains($0) }) { continue }
                    }
                    if seen.insert(id).inserted {
                        let name = item["name"] as? String
                        let created = item["created"] as? Int ?? 0
                        rows.append((ModelInfo(id: id, displayName: name), created))
                    }
                }
                if provider != .openrouter && rows.contains(where: { $0.1 > 0 }) {
                    return rows.sorted { $0.1 > $1.1 }.map(\.0)
                }
                return rows.map(\.0)
            }
            // Ollama /api/tags fallback format: { "models": [ { "name": "..." } ] }
            if let ollamaModels = json["models"] as? [[String: Any]] {
                var result: [ModelInfo] = []
                var seen = Set<String>()
                for item in ollamaModels {
                    guard let name = item["name"] as? String, !name.isEmpty else { continue }
                    if seen.insert(name).inserted {
                        result.append(ModelInfo(id: name, displayName: name))
                    }
                }
                return result
            }
            return []
        }
    }

    public static func fetchLiveModels(
        provider: AIProvider,
        apiKey: String,
        baseURL: String,
        session: URLSession = .shared
    ) async throws -> [ModelInfo] {
        do {
            let request = try makeModelsListRequest(provider: provider, apiKey: apiKey, baseURL: baseURL)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw AIServiceError.invalidResponse
            }
            guard (200...299).contains(http.statusCode) else {
                throw AIServiceError.http(
                    status: http.statusCode,
                    message: SSEParser.extractErrorMessage(from: data, statusCode: http.statusCode),
                    retryAfter: nil
                )
            }
            let parsed = try parseModelsResponse(data: data, provider: provider)
            if !parsed.isEmpty {
                return parsed
            }
        } catch {
            if provider != .ollama {
                throw error
            }
        }

        // Ollama /api/tags fallback
        if provider == .ollama {
            var cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if cleanBase.hasSuffix("/v1") {
                cleanBase = String(cleanBase.dropLast(3))
            }
            cleanBase = cleanBase.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let tagsEndpoint = "\(cleanBase)/api/tags"
            if let tagsURL = URL(string: tagsEndpoint), AIRequestBuilder.isAllowedServerURLString(tagsEndpoint) {
                var req = URLRequest(url: tagsURL)
                req.timeoutInterval = 10
                let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedKey.isEmpty {
                    req.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
                }
                let (data, response) = try await session.data(for: req)
                if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                    let parsed = try parseModelsResponse(data: data, provider: .ollama)
                    if !parsed.isEmpty {
                        return parsed
                    }
                }
            }
        }
        return []
    }

    /// Newest versioned Gemini first, then the moving aliases, then other families.
    private static func geminiPriorityRank(_ id: String) -> Int {
        let lower = id.lowercased()
        guard lower.hasPrefix("gemini-") else { return 0 }
        let version = lower.dropFirst("gemini-".count).prefix { $0.isNumber || $0 == "." }.split(separator: ".")
        guard let major = version.first.flatMap({ Int($0) }) else { return 1 }
        let minor = version.count > 1 ? Int(version[1]) ?? 0 : 0
        return major * 100 + minor
    }

    /// The model to send. A blank or retired pick becomes the catalogue default; any other pick is respected.
    public static func resolveModel(
        _ picked: String,
        for provider: AIProvider,
        live: [ModelInfo] = [],
        catalog: ModelCatalog = ModelCatalogStore.shared.current
    ) -> String {
        let id = picked.trimmingCharacters(in: .whitespacesAndNewlines)
        if !id.isEmpty && !catalog.isRetired(id, provider: provider) { return id }
        if provider.hasUserServer, let first = live.first { return first.id }
        return catalog.models(for: provider)?.default ?? provider.defaultModel
    }
}
