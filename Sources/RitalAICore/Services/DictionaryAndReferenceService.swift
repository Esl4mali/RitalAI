import Foundation

public enum GlossaryParserError: Error, LocalizedError {
    case unsupportedFormat
    case emptyContent

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat: return "Unsupported file format. Use JSON, CSV, or TSV."
        case .emptyContent: return "File contains no valid glossary entries."
        }
    }
}

public enum GlossaryParser {
    public static func parse(data: Data, fileExtension: String) throws -> [CustomGlossaryEntry] {
        let ext = fileExtension.lowercased()
        if ext == "json" {
            if let decoded = try? JSONDecoder().decode([CustomGlossaryEntry].self, from: data), !decoded.isEmpty {
                return decoded.filter { !$0.term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            }
            struct SimplifiedEntry: Decodable {
                let term: String
                let definition: String
                let category: String?
                let example: String?
            }
            if let simple = try? JSONDecoder().decode([SimplifiedEntry].self, from: data), !simple.isEmpty {
                return simple
                    .map { CustomGlossaryEntry(term: $0.term, definition: $0.definition, category: $0.category, example: $0.example) }
                    .filter { !$0.term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            }
            throw GlossaryParserError.emptyContent
        }

        if ext == "csv" || ext == "tsv" {
            guard let text = String(data: data, encoding: .utf8) else {
                throw GlossaryParserError.emptyContent
            }
            let delimiter: Character = ext == "tsv" ? "\t" : ","
            let lines = text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            var entries: [CustomGlossaryEntry] = []
            for (idx, line) in lines.enumerated() {
                let cols = splitDelimited(line, delimiter: delimiter)
                guard cols.count >= 2 else { continue }
                let term = cols[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let def = cols[1].trimmingCharacters(in: .whitespacesAndNewlines)
                if idx == 0 && term.lowercased() == "term" && def.lowercased().hasPrefix("def") {
                    continue
                }
                guard !term.isEmpty, !def.isEmpty else { continue }
                let category = cols.count >= 3 ? cols[2].trimmingCharacters(in: .whitespacesAndNewlines) : nil
                let example = cols.count >= 4 ? cols[3].trimmingCharacters(in: .whitespacesAndNewlines) : nil
                entries.append(CustomGlossaryEntry(
                    term: term,
                    definition: def,
                    category: (category?.isEmpty == false) ? category : nil,
                    example: (example?.isEmpty == false) ? example : nil
                ))
            }
            if entries.isEmpty { throw GlossaryParserError.emptyContent }
            return entries
        }

        throw GlossaryParserError.unsupportedFormat
    }

    private static func splitDelimited(_ line: String, delimiter: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == delimiter && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        result.append(current)
        return result
    }

    public static func lookup(term: String, in entries: [CustomGlossaryEntry]) -> DictionaryResult? {
        let query = term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return nil }

        if let exact = entries.first(where: { $0.term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == query }) {
            return DictionaryResult(
                word: exact.term,
                phonetic: exact.category,
                sourceName: "Custom Glossary",
                entries: [
                    DictionaryEntry(
                        partOfSpeech: exact.category ?? "Term",
                        definitions: [exact.definition],
                        examples: exact.example.map { [$0] } ?? []
                    )
                ]
            )
        }

        if query.count >= 3,
           let partial = entries.first(where: {
               $0.term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix(query)
           }) {
            return DictionaryResult(
                word: partial.term,
                phonetic: partial.category,
                sourceName: "Custom Glossary",
                entries: [
                    DictionaryEntry(
                        partOfSpeech: partial.category ?? "Term",
                        definitions: [partial.definition],
                        examples: partial.example.map { [$0] } ?? []
                    )
                ]
            )
        }
        return nil
    }
}

public final class DictionaryAndReferenceService: Sendable {
    private final class RedirectBlockerDelegate: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            // Never follow HTTP redirects (prevents SSRF to loopback/metadata endpoints).
            completionHandler(nil)
        }
    }

    let session: URLSession
    private let extensionSession: URLSession
    private let redirectDelegate: RedirectBlockerDelegate?

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
            self.extensionSession = session
            self.redirectDelegate = nil
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 8
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)

            let extConfig = URLSessionConfiguration.default
            extConfig.timeoutIntervalForRequest = 8
            extConfig.waitsForConnectivity = false
            let delegate = RedirectBlockerDelegate()
            self.redirectDelegate = delegate
            self.extensionSession = URLSession(configuration: extConfig, delegate: delegate, delegateQueue: nil)
        }
    }

    public func lookupDictionary(
        term: String,
        customGlossaries: [CustomGlossaryEntry],
        localSystemLookup: (@Sendable (String) -> String?)?,
        uiLanguage: AppLanguage
    ) async -> DictionaryResult? {
        let cleaned = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        // 1. Custom Glossaries (highest priority)
        if let glossaryHit = GlossaryParser.lookup(term: cleaned, in: customGlossaries) {
            return glossaryHit
        }

        // 2. Offline macOS System Dictionary (DCSCopyTextDefinition)
        if let localDef = localSystemLookup?(cleaned)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !localDef.isEmpty {
            let formattedLines = localDef.count > 900 ? String(localDef.prefix(900)) + "…" : localDef
            return DictionaryResult(
                word: cleaned,
                sourceName: "Apple Dictionary",
                summaryText: formattedLines
            )
        }

        // 3. Free Dictionary API for single/short Latin terms
        let isArabic = LanguageDetector.containsMostlyArabic(cleaned)
        if !isArabic && cleaned.split(separator: " ").count <= 3 {
            if let apiHit = await fetchFreeDictionaryAPI(word: cleaned) {
                return apiHit
            }
        }

        // 4. Wikipedia instant summary fallback (works for both Arabic & English terms!)
        return await lookupWikipedia(term: cleaned, preferredLanguage: uiLanguage)
    }

    private func fetchFreeDictionaryAPI(word: String) async -> DictionaryResult? {
        guard let encoded = word.lowercased().addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.dictionaryapi.dev/api/v2/entries/en/\(encoded)") else {
            return nil
        }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let first = arr.first else {
                return nil
            }

            let headword = (first["word"] as? String) ?? word
            var phonetic = first["phonetic"] as? String
            var audioURL: String?
            if let phonetics = first["phonetics"] as? [[String: Any]] {
                for item in phonetics {
                    if phonetic == nil || phonetic?.isEmpty == true {
                        phonetic = item["text"] as? String
                    }
                    if audioURL == nil, let aud = item["audio"] as? String, !aud.isEmpty {
                        audioURL = aud
                    }
                }
            }

            var entries: [DictionaryEntry] = []
            if let meanings = first["meanings"] as? [[String: Any]] {
                for m in meanings.prefix(3) {
                    let pos = (m["partOfSpeech"] as? String) ?? ""
                    let rawDefs = (m["definitions"] as? [[String: Any]]) ?? []
                    let defs = rawDefs.prefix(2).compactMap { $0["definition"] as? String }
                    let examples = rawDefs.prefix(2).compactMap { $0["example"] as? String }
                    let syns = ((m["synonyms"] as? [String]) ?? []).prefix(5).map { $0 }
                    if !defs.isEmpty {
                        entries.append(DictionaryEntry(
                            partOfSpeech: pos,
                            definitions: defs,
                            synonyms: syns,
                            examples: examples
                        ))
                    }
                }
            }

            guard !entries.isEmpty else { return nil }
            let sourceURL = (first["sourceUrls"] as? [String])?.first
            return DictionaryResult(
                word: headword,
                phonetic: phonetic,
                audioURL: audioURL,
                sourceName: "Free Dictionary",
                entries: entries,
                externalURL: sourceURL
            )
        } catch {
            return nil
        }
    }

    public func lookupWikipedia(term: String, preferredLanguage: AppLanguage) async -> DictionaryResult? {
        let cleaned = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let primaryLang = LanguageDetector.containsMostlyArabic(cleaned) ? "ar" : "en"
        let fallbackLang = primaryLang == "ar" ? "en" : "ar"

        if let hit = await fetchWikipediaSummary(term: cleaned, langCode: primaryLang) {
            return hit
        }
        return await fetchWikipediaSummary(term: cleaned, langCode: fallbackLang)
    }

    private func fetchWikipediaSummary(term: String, langCode: String) async -> DictionaryResult? {
        let slug = term.replacingOccurrences(of: " ", with: "_")
        guard let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://\(langCode).wikipedia.org/api/rest_v1/page/summary/\(encoded)") else {
            return nil
        }

        var req = URLRequest(url: url)
        req.setValue("RitalAI-macOS/1.0", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let extract = obj["extract"] as? String, !extract.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            let title = (obj["title"] as? String) ?? term
            let desc = obj["description"] as? String
            let contentURLs = obj["content_urls"] as? [String: Any]
            let desktop = contentURLs?["desktop"] as? [String: Any]
            let pageURL = desktop?["page"] as? String

            return DictionaryResult(
                word: title,
                phonetic: desc,
                sourceName: "Wikipedia (\(langCode.uppercased()))",
                summaryText: extract,
                externalURL: pageURL
            )
        } catch {
            return nil
        }
    }

    public func executeJSONAPIExtension(_ ext: ExternalExtension, text: String) async throws -> String {
        let maxResponseBytes = 512 * 1024
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var req: URLRequest

        if ext.endpoint.contains("{text}") {
            let queryValueAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
            let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? trimmed
            let urlString = ext.endpoint.replacingOccurrences(of: "{text}", with: encoded)
            guard AIRequestBuilder.isAllowedServerURLString(urlString),
                  let url = URL(string: urlString) else {
                throw URLError(.badURL)
            }
            req = URLRequest(url: url)
            req.httpMethod = "GET"
        } else {
            guard AIRequestBuilder.isAllowedServerURLString(ext.endpoint),
                  let url = URL(string: ext.endpoint) else {
                throw URLError(.badURL)
            }
            req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: ["text": trimmed])
        }
        req.timeoutInterval = 12

        let (bytes, response) = try await extensionSession.bytes(for: req)
        if let finalURL = response.url, !AIRequestBuilder.isAllowedServerURL(finalURL) {
            bytes.task.cancel()
            throw URLError(.badURL)
        }
        guard let http = response as? HTTPURLResponse else {
            bytes.task.cancel()
            throw URLError(.badServerResponse)
        }
        if http.expectedContentLength > Int64(maxResponseBytes) {
            bytes.task.cancel()
            throw NSError(domain: "RitalAI.Extension", code: -2, userInfo: [NSLocalizedDescriptionKey: "Extension response exceeded 512 KB limit."])
        }

        var data = Data()
        for try await byte in bytes {
            if data.count >= maxResponseBytes {
                bytes.task.cancel()
                throw NSError(domain: "RitalAI.Extension", code: -2, userInfo: [NSLocalizedDescriptionKey: "Extension response exceeded 512 KB limit."])
            }
            data.append(byte)
        }

        if !(200...299).contains(http.statusCode) {
            throw NSError(domain: "RitalAI.Extension", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
        }

        if let path = ext.jsonResponsePath?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty,
           let jsonObj = try? JSONSerialization.jsonObject(with: data),
           let extracted = extractJSONPath(path, from: jsonObj) {
            return extracted
        }

        if let jsonObj = try? JSONSerialization.jsonObject(with: data),
           let prettyData = try? JSONSerialization.data(withJSONObject: jsonObj, options: [.prettyPrinted, .sortedKeys]),
           let pretty = String(data: prettyData, encoding: .utf8) {
            return pretty
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func extractJSONPath(_ path: String, from object: Any) -> String? {
        let components = path.split(separator: ".").map(String.init)
        var current: Any? = object
        for key in components {
            if let dict = current as? [String: Any] {
                current = dict[key]
            } else if let arr = current as? [Any], let idx = Int(key), arr.indices.contains(idx) {
                current = arr[idx]
            } else {
                return nil
            }
        }
        if let str = current as? String { return str }
        if let num = current as? NSNumber { return num.stringValue }
        if let curr = current,
           let data = try? JSONSerialization.data(withJSONObject: curr, options: [.prettyPrinted]),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return nil
    }
}
