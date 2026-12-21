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
        case .openai, .openrouter, .deepseek, .xai, .groq, .mistral, .ollama, .custom:
            endpoint = "\(normalizedBase)/models"
        }

        guard let url = URL(string: endpoint) else {
            throw AIRequestBuilder.BuilderError.invalidURL(endpoint)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20

        switch provider {
        case .gemini:
            request.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")
        case .anthropic:
            request.setValue(trimmedKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .openai, .openrouter, .deepseek, .xai, .groq, .mistral, .ollama, .custom:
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
                let isChatFamily = lower.hasPrefix("gpt-") || lower.hasPrefix("chatgpt-")
                    || lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4")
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

        case .openrouter, .deepseek, .xai, .groq, .mistral, .ollama, .custom:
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
                throw AIServiceError.apiError(SSEParser.extractErrorMessage(from: data, statusCode: http.statusCode))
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
            if let tagsURL = URL(string: "\(cleanBase)/api/tags") {
                var req = URLRequest(url: tagsURL)
                req.timeoutInterval = 10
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

    private static func geminiPriorityRank(_ id: String) -> Int {
        let lower = id.lowercased()
        if lower == "gemini-4-neon" { return 55 }
        if lower == "gemini-4-carbon" { return 54 }
        if lower == "gemini-4-hydrogen" { return 53 }
        if lower.hasPrefix("gemini-4-") { return 50 }
        if lower.hasPrefix("gemini-3.") || lower.hasPrefix("gemini-3-") { return 40 }
        if lower == "gemini-flash-latest" || lower == "gemini-pro-latest" || lower.hasPrefix("gemini-omni-") { return 30 }
        if lower.hasPrefix("gemini-2.5-") { return 20 }
        return 10
    }

    /// Selects the strongest free-tier / fast-economical model available for `provider`.
    public static func selectBestFreeModel(for provider: AIProvider, from models: [ModelInfo]) -> String {
        guard !models.isEmpty else {
            return provider.bestFreeDefaultModel
        }

        switch provider {
        case .openrouter:
            let freeModels = models.filter { $0.id.lowercased().hasSuffix(":free") }
            guard !freeModels.isEmpty else {
                return provider.bestFreeDefaultModel
            }
            let ranked = freeModels.sorted { a, b in
                openRouterFreeRank(a.id) > openRouterFreeRank(b.id)
            }
            return ranked.first?.id ?? provider.bestFreeDefaultModel

        case .gemini:
            let flash = models.filter {
                let l = $0.id.lowercased()
                return l.contains("flash")
            }
            if !flash.isEmpty {
                let sorted = flash.sorted { geminiPriorityRank($0.id) > geminiPriorityRank($1.id) }
                return sorted.first!.id
            }
            return models.first!.id

        case .groq:
            for token in ["llama-3.3-70b", "qwen", "llama-3.1-8b", "gpt-oss"] {
                if let hit = models.first(where: { $0.id.lowercased().contains(token) }) {
                    return hit.id
                }
            }
            return models.first!.id

        case .mistral:
            for token in ["mistral-small", "ministral", "open-mistral"] {
                if let hit = models.first(where: { $0.id.lowercased().contains(token) }) {
                    return hit.id
                }
            }
            return models.first!.id

        case .deepseek:
            for token in ["deepseek-chat", "deepseek-flash"] {
                if let hit = models.first(where: { $0.id.lowercased().contains(token) }) {
                    return hit.id
                }
            }
            return models.first!.id

        case .openai:
            for token in ["mini", "nano"] {
                if let hit = models.first(where: { $0.id.lowercased().contains(token) }) {
                    return hit.id
                }
            }
            return models.first!.id

        case .anthropic:
            if let hit = models.first(where: { $0.id.lowercased().contains("haiku") }) {
                return hit.id
            }
            return models.first!.id

        case .xai:
            for token in ["mini", "fast"] {
                if let hit = models.first(where: { $0.id.lowercased().contains(token) }) {
                    return hit.id
                }
            }
            return models.first!.id

        case .ollama, .custom:
            return models.first?.id ?? provider.bestFreeDefaultModel
        }
    }

    private static func openRouterFreeRank(_ id: String) -> Int {
        let lower = id.lowercased()
        if lower.contains("gemini") { return 500 }
        if lower.contains("deepseek") { return 450 }
        if lower.contains("llama-4") || lower.contains("llama-3.3") { return 400 }
        if lower.contains("qwen") { return 350 }
        if lower.contains("mistral") { return 300 }
        return 100
    }
}
