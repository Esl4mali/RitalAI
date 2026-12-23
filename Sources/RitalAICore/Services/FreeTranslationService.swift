import Foundation

public enum FreeTranslationError: Error, LocalizedError, Equatable {
    case emptyInput
    case invalidURL
    case rateLimited
    case httpError(Int, String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "No text to translate."
        case .invalidURL:
            return "Invalid translation server URL."
        case .rateLimited:
            return "Rate limited (HTTP 429)."
        case .httpError(let code, let detail):
            return detail.isEmpty ? "HTTP \(code)" : "HTTP \(code): \(detail)"
        case .invalidResponse:
            return "Invalid translation response."
        }
    }
}

public struct TranslationTextChunk: Equatable, Sendable {
    public let text: String
    public let separatorAfter: String

    public init(text: String, separatorAfter: String) {
        self.text = text
        self.separatorAfter = separatorAfter
    }
}

public final class FreeTranslationService: Sendable {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.networkServiceType = .responsiveData
            config.waitsForConnectivity = false
            config.timeoutIntervalForRequest = 12
            config.httpMaximumConnectionsPerHost = 6
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: config)
        }
    }

    public func translate(
        text: String,
        engine: TranslationEngine,
        target: TranslationLanguage,
        libreBaseURL: String
    ) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw FreeTranslationError.emptyInput
        }

        switch engine {
        case .googleDirect:
            return try await translateWithGoogle(text: trimmed, target: target)
        case .myMemory:
            return try await translateWithMyMemory(text: trimmed, target: target)
        case .libreTranslate:
            return try await translateWithLibreTranslate(text: trimmed, target: target, baseURL: libreBaseURL)
        case .appleOnDevice, .aiModel:
            throw FreeTranslationError.invalidResponse
        }
    }

    // MARK: - Google Direct (clients5 primary + gtx fallback)
    public func translateWithGoogle(text: String, target: TranslationLanguage) async throws -> String {
        let resolved = target.resolvedTarget(for: text)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if Self.sameLanguage(LanguageDetector.detectSourceISO(for: trimmed), resolved.isoCode) {
            return trimmed
        }

        do {
            return try await postGoogleClients5(text: text, targetCode: resolved.googleCode)
        } catch is CancellationError {
            throw CancellationError()
        } catch let err as FreeTranslationError where err == .rateLimited {
            // Fallback to gtx if clients5 is rate-limited
            return try await postGoogleGTX(text: text, targetCode: resolved.googleCode)
        } catch {
            return try await postGoogleGTX(text: text, targetCode: resolved.googleCode)
        }
    }

    private func postGoogleClients5(text: String, targetCode: String) async throws -> String {
        var components = URLComponents(string: "https://clients5.google.com/translate_a/t")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "dict-chrome-ex"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetCode)
        ]
        guard let url = components.url else { throw FreeTranslationError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)", forHTTPHeaderField: "User-Agent")
        req.httpBody = formEncodedBody(key: "q", value: text)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw FreeTranslationError.invalidResponse
        }
        if http.statusCode == 429 {
            throw FreeTranslationError.rateLimited
        }
        guard (200...299).contains(http.statusCode) else {
            throw FreeTranslationError.httpError(http.statusCode, "")
        }
        return try Self.parseGoogleClients5Response(data)
    }

    private func postGoogleGTX(text: String, targetCode: String) async throws -> String {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetCode),
            URLQueryItem(name: "dt", value: "t")
        ]
        guard let url = components.url else { throw FreeTranslationError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)", forHTTPHeaderField: "User-Agent")
        req.httpBody = formEncodedBody(key: "q", value: text)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw FreeTranslationError.invalidResponse
        }
        if http.statusCode == 429 {
            throw FreeTranslationError.rateLimited
        }
        guard (200...299).contains(http.statusCode) else {
            throw FreeTranslationError.httpError(http.statusCode, "")
        }
        return try Self.parseGoogleGTXResponse(data)
    }

    // MARK: - MyMemory
    public func translateWithMyMemory(text: String, target: TranslationLanguage) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = target.resolvedTarget(for: trimmed)
        let src = LanguageDetector.detectSourceISO(for: trimmed)
        let dst = resolved.myMemoryCode
        // Already in the requested language: return unchanged instead of forcing a fake source.
        if Self.sameLanguage(src, dst) {
            return trimmed
        }

        // MyMemory's limit is 500 bytes (not characters); Arabic/CJK can use 2-3 bytes per char.
        let chunks = Self.chunkTextByBytes(trimmed, maxBytes: 450)
        var out = ""

        for chunk in chunks {
            try Task.checkCancellation()
            var components = URLComponents(string: "https://api.mymemory.translated.net/get")!
            components.queryItems = [
                URLQueryItem(name: "q", value: chunk.text),
                URLQueryItem(name: "langpair", value: "\(src)|\(dst)")
            ]
            guard let url = components.url else { throw FreeTranslationError.invalidURL }

            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse else {
                throw FreeTranslationError.invalidResponse
            }
            if http.statusCode == 429 {
                throw FreeTranslationError.rateLimited
            }
            guard (200...299).contains(http.statusCode) else {
                throw FreeTranslationError.httpError(http.statusCode, "")
            }
            let part = try Self.parseMyMemoryResponse(data)
            out += part
            out += chunk.separatorAfter
        }

        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - LibreTranslate
    public func translateWithLibreTranslate(
        text: String,
        target: TranslationLanguage,
        baseURL: String
    ) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = target.resolvedTarget(for: trimmed)
        if Self.sameLanguage(LanguageDetector.detectSourceISO(for: trimmed), resolved.isoCode) {
            return trimmed
        }
        let normalized = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !normalized.isEmpty,
              let url = URL(string: "\(normalized)/translate"),
              Self.isAllowedServerURL(url) else {
            throw FreeTranslationError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload: [String: Any] = [
            "q": text,
            "source": "auto",
            "target": resolved.isoCode,
            "format": "text"
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw FreeTranslationError.invalidResponse
        }
        if http.statusCode == 429 {
            throw FreeTranslationError.rateLimited
        }
        guard (200...299).contains(http.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String ?? ""
            let lower = detail.lowercased()
            let friendly = (http.statusCode == 400 && (lower.contains("api key") || lower.contains("portal.libretranslate.com")))
                ? "\(detail) — استخدم خادم LibreTranslate ذاتي الاستضافة أو محرك Google Direct."
                : detail
            throw FreeTranslationError.httpError(http.statusCode, friendly)
        }
        return try Self.parseLibreTranslateResponse(data)
    }

    // MARK: - Pure Parsers & Helpers
    public static func parseGoogleClients5Response(_ data: Data) throws -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            throw FreeTranslationError.invalidResponse
        }
        if let nested = json as? [[Any]] {
            let parts = nested.compactMap { $0.first as? String }
            let joined = parts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { return joined }
        }
        if let flat = json as? [String] {
            if flat.count == 2 && flat[1].count >= 2 && flat[1].count <= 5 && flat[1].allSatisfy({ $0.isLetter || $0 == "-" }) {
                let first = flat[0].trimmingCharacters(in: .whitespacesAndNewlines)
                if !first.isEmpty { return first }
            }
            let joined = flat.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { return joined }
        }
        throw FreeTranslationError.invalidResponse
    }

    public static func parseGoogleGTXResponse(_ data: Data) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let outer = root.first as? [[Any]] else {
            throw FreeTranslationError.invalidResponse
        }
        let joined = outer.compactMap { $0.first as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !joined.isEmpty else {
            throw FreeTranslationError.invalidResponse
        }
        return joined
    }

    public static func parseMyMemoryResponse(_ data: Data) throws -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FreeTranslationError.invalidResponse
        }
        if let statusInt = json["responseStatus"] as? Int, statusInt != 200 {
            let details = json["responseDetails"] as? String ?? ""
            throw FreeTranslationError.httpError(statusInt, details)
        } else if let statusNum = json["responseStatus"] as? Double, Int(statusNum) != 200 {
            let details = json["responseDetails"] as? String ?? ""
            throw FreeTranslationError.httpError(Int(statusNum), details)
        } else if let statusStr = json["responseStatus"] as? String, let parsed = Int(statusStr.trimmingCharacters(in: .whitespaces)), parsed != 200 {
            let details = json["responseDetails"] as? String ?? ""
            throw FreeTranslationError.httpError(parsed, details)
        }
        guard let responseData = json["responseData"] as? [String: Any],
              let rawText = responseData["translatedText"] as? String else {
            throw FreeTranslationError.invalidResponse
        }
        let decoded = decodeBasicHTMLEntities(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decoded.isEmpty else {
            throw FreeTranslationError.invalidResponse
        }
        return decoded
    }

    public static func parseLibreTranslateResponse(_ data: Data) throws -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FreeTranslationError.invalidResponse
        }
        if let err = json["error"] as? String, !err.isEmpty {
            throw FreeTranslationError.httpError(400, err)
        }
        guard let translated = json["translatedText"] as? String else {
            throw FreeTranslationError.invalidResponse
        }
        let trimmed = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw FreeTranslationError.invalidResponse
        }
        return trimmed
    }

    public static func sameLanguage(_ source: String, _ target: String) -> Bool {
        func normalize(_ code: String) -> String {
            let lower = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lower.hasPrefix("zh") ? "zh" : lower
        }
        return normalize(source) == normalize(target)
    }

    /// Remote LibreTranslate servers must use HTTPS; plain HTTP is only tolerated for loopback.
    public static func isAllowedServerURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        if scheme == "https" { return true }
        guard scheme == "http", let host = url.host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1"
    }

    private static func splitWordByBytes(_ word: String, maxBytes: Int) -> [String] {
        var out: [String] = []
        var current = ""
        var bytes = 0
        for scalar in word.unicodeScalars {
            let piece = String(scalar)
            let len = piece.utf8.count
            if bytes + len > maxBytes && !current.isEmpty {
                out.append(current)
                current = ""
                bytes = 0
            }
            current += piece
            bytes += len
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// Splits text into chunks whose UTF-8 byte size never exceeds `maxBytes`, preserving the
    /// separators that followed each chunk so paragraph layout survives reassembly.
    public static func chunkTextByBytes(_ text: String, maxBytes: Int = 450) -> [TranslationTextChunk] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let paragraphs = trimmed.components(separatedBy: "\n")
        var chunks: [TranslationTextChunk] = []

        for (pIndex, rawParagraph) in paragraphs.enumerated() {
            let isLastParagraph = pIndex == paragraphs.count - 1
            let words = rawParagraph.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            if words.isEmpty {
                if !chunks.isEmpty {
                    let last = chunks.removeLast()
                    chunks.append(TranslationTextChunk(text: last.text, separatorAfter: last.separatorAfter + "\n"))
                }
                continue
            }

            var paragraphChunks: [String] = []
            var current = ""
            for word in words {
                let candidate = current.isEmpty ? word : "\(current) \(word)"
                if candidate.utf8.count <= maxBytes {
                    current = candidate
                } else {
                    if !current.isEmpty {
                        paragraphChunks.append(current)
                        current = ""
                    }
                    if word.utf8.count <= maxBytes {
                        current = word
                    } else {
                        paragraphChunks.append(contentsOf: splitWordByBytes(word, maxBytes: maxBytes))
                    }
                }
            }
            if !current.isEmpty { paragraphChunks.append(current) }

            for (cIndex, chunkText) in paragraphChunks.enumerated() {
                let separator: String
                if cIndex < paragraphChunks.count - 1 {
                    separator = " "
                } else if !isLastParagraph {
                    separator = "\n"
                } else {
                    separator = ""
                }
                chunks.append(TranslationTextChunk(text: chunkText, separatorAfter: separator))
            }
        }

        if !chunks.isEmpty {
            let last = chunks.removeLast()
            chunks.append(TranslationTextChunk(text: last.text, separatorAfter: ""))
        }
        return chunks
    }

    public static func chunkText(_ text: String, maxLength: Int = 450) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else {
            return trimmed.isEmpty ? [] : [trimmed]
        }

        var chunks: [String] = []
        var current = ""

        for paragraph in trimmed.components(separatedBy: "\n") {
            let candidate = current.isEmpty ? paragraph : "\(current)\n\(paragraph)"
            if candidate.count <= maxLength {
                current = candidate
                continue
            }
            if !current.isEmpty {
                chunks.append(current)
                current = ""
            }
            if paragraph.count <= maxLength {
                current = paragraph
            } else {
                // Split long paragraph by words
                for word in paragraph.split(separator: " ", omittingEmptySubsequences: false) {
                    let wordStr = String(word)
                    let next = current.isEmpty ? wordStr : "\(current) \(wordStr)"
                    if next.count <= maxLength {
                        current = next
                    } else {
                        if !current.isEmpty { chunks.append(current) }
                        if wordStr.count > maxLength {
                            var start = wordStr.startIndex
                            while start < wordStr.endIndex {
                                let end = wordStr.index(start, offsetBy: maxLength, limitedBy: wordStr.endIndex) ?? wordStr.endIndex
                                chunks.append(String(wordStr[start..<end]))
                                start = end
                            }
                            current = ""
                        } else {
                            current = wordStr
                        }
                    }
                }
            }
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks
    }

    private static func decodeBasicHTMLEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private func formEncodedBody(key: String, value: String) -> Data? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._*"))
        let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
        let encodedVal = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
        return "\(encodedKey)=\(encodedVal)".data(using: .utf8)
    }
}
