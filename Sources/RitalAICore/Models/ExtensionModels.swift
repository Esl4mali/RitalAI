import Foundation

public enum TextScope: String, CaseIterable, Codable, Identifiable, Sendable {
    case word
    case sentence
    case paragraph

    public var id: String { rawValue }
}

public struct CapturedTextScopes: Equatable, Sendable {
    public let word: String?
    public let sentence: String?
    public let paragraph: String?
    public var activeScope: TextScope

    public init(
        word: String? = nil,
        sentence: String? = nil,
        paragraph: String? = nil,
        activeScope: TextScope = .sentence
    ) {
        self.word = word?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.sentence = sentence?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.paragraph = paragraph?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.activeScope = activeScope
    }

    public func text(for scope: TextScope) -> String? {
        switch scope {
        case .word:
            return word ?? sentence ?? paragraph
        case .sentence:
            return sentence ?? paragraph ?? word
        case .paragraph:
            return paragraph ?? sentence ?? word
        }
    }

    public var activeText: String {
        text(for: activeScope) ?? ""
    }

    public var availableScopes: [TextScope] {
        var result: [TextScope] = []
        var seen: Set<String> = []
        for scope in [TextScope.word, .sentence, .paragraph] {
            let raw: String?
            switch scope {
            case .word: raw = word
            case .sentence: raw = sentence
            case .paragraph: raw = paragraph
            }
            guard let value = raw, !value.isEmpty else { continue }
            if seen.insert(value).inserted {
                result.append(scope)
            }
        }
        return result
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

public enum TextScopeExtractor {
    private static let sentenceTerminators = CharacterSet(charactersIn: ".!?؟\n;؛")

    public static func extract(
        from fullText: String,
        utf16Index: Int,
        preferredScope: TextScope = .sentence
    ) -> (scopes: CapturedTextScopes, wordRange: NSRange?, sentenceRange: NSRange?, paragraphRange: NSRange?) {
        let ns = fullText as NSString
        guard ns.length > 0 else {
            return (CapturedTextScopes(activeScope: preferredScope), nil, nil, nil)
        }

        let safeIdx = min(max(0, utf16Index), ns.length - 1)
        let rawPara = ns.paragraphRange(for: NSRange(location: safeIdx, length: 0))
        let cappedParaLen = min(rawPara.length, 1200)
        let paragraphRange = NSRange(location: rawPara.location, length: max(0, cappedParaLen))
        let paragraphText = ns.substring(with: paragraphRange).trimmingCharacters(in: .whitespacesAndNewlines)

        let wordRange = findWordRange(in: ns, near: safeIdx, within: paragraphRange)
        let wordText = wordRange.map { ns.substring(with: $0).trimmingCharacters(in: .whitespacesAndNewlines) }

        let sentenceRange = findSentenceRange(in: ns, near: safeIdx, within: paragraphRange)
        let sentenceText = sentenceRange.map { ns.substring(with: $0).trimmingCharacters(in: .whitespacesAndNewlines) }

        let scopes = CapturedTextScopes(
            word: wordText,
            sentence: sentenceText,
            paragraph: paragraphText,
            activeScope: preferredScope
        )
        return (scopes, wordRange, sentenceRange, paragraphRange)
    }

    private static func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
        CharacterSet.alphanumerics.contains(scalar)
            || CharacterSet.nonBaseCharacters.contains(scalar)
            || scalar == "'"
            || scalar == "\u{2019}"
            || scalar == "-"
    }

    private static func findWordRange(in ns: NSString, near index: Int, within bounds: NSRange) -> NSRange? {
        guard bounds.length > 0 else { return nil }
        let upper = bounds.location + bounds.length
        var anchor = min(max(bounds.location, index), upper - 1)

        func scalarAt(_ pos: Int) -> Unicode.Scalar? {
            let unit = ns.character(at: pos)
            return Unicode.Scalar(unit)
        }

        // If cursor sits on whitespace/punctuation, check right neighbor then left neighbor
        if let sc = scalarAt(anchor), !isWordScalar(sc) {
            if anchor + 1 < upper, let right = scalarAt(anchor + 1), isWordScalar(right) {
                anchor += 1
            } else if anchor > bounds.location, let left = scalarAt(anchor - 1), isWordScalar(left) {
                anchor -= 1
            } else {
                return nil
            }
        }

        var start = anchor
        while start > bounds.location, let sc = scalarAt(start - 1), isWordScalar(sc) {
            start -= 1
        }
        var end = anchor + 1
        while end < upper, let sc = scalarAt(end), isWordScalar(sc) {
            end += 1
        }

        // Trim leading/trailing hyphens or apostrophes
        while start < end, let sc = scalarAt(start), sc == "-" || sc == "'" || sc == "\u{2019}" {
            start += 1
        }
        while end > start, let sc = scalarAt(end - 1), sc == "-" || sc == "'" || sc == "\u{2019}" {
            end -= 1
        }

        guard end > start else { return nil }
        return NSRange(location: start, length: end - start)
    }

    private static func findSentenceRange(in ns: NSString, near index: Int, within bounds: NSRange) -> NSRange? {
        guard bounds.length > 0 else { return nil }
        let upper = bounds.location + bounds.length
        let clamped = min(max(bounds.location, index), upper - 1)

        func isTerminator(_ pos: Int) -> Bool {
            guard let sc = Unicode.Scalar(ns.character(at: pos)) else { return false }
            return sentenceTerminators.contains(sc)
        }

        var start = clamped
        while start > bounds.location {
            if isTerminator(start - 1) { break }
            start -= 1
        }
        var end = clamped
        while end < upper {
            if isTerminator(end) {
                end += 1
                break
            }
            end += 1
        }

        // Trim surrounding whitespace inside the NSRange
        while start < end, let sc = Unicode.Scalar(ns.character(at: start)), CharacterSet.whitespacesAndNewlines.contains(sc) {
            start += 1
        }
        while end > start, let sc = Unicode.Scalar(ns.character(at: end - 1)), CharacterSet.whitespacesAndNewlines.contains(sc) {
            end -= 1
        }

        guard end > start else { return bounds }
        return NSRange(location: start, length: end - start)
    }
}

public enum BuiltInExtensionID: String, CaseIterable, Codable, Identifiable, Sendable {
    case dictionary
    case wikipedia
    case readAloud
    case smartConverter
    case webSearch

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .dictionary: return "book.closed"
        case .wikipedia: return "books.vertical"
        case .readAloud: return "speaker.wave.2"
        case .smartConverter: return "wand.and.rays"
        case .webSearch: return "magnifyingglass"
        }
    }
}

public struct CustomGlossaryEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var term: String
    public var definition: String
    public var category: String?
    public var example: String?

    public init(
        id: UUID = UUID(),
        term: String,
        definition: String,
        category: String? = nil,
        example: String? = nil
    ) {
        self.id = id
        self.term = term
        self.definition = definition
        self.category = category
        self.example = example
    }
}

public struct ExternalExtension: Identifiable, Codable, Equatable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Identifiable, Sendable {
        case urlTemplate
        case jsonAPI
        case appleShortcut

        public var id: String { rawValue }
    }

    public var id: UUID
    public var name: String
    public var subtitle: String
    public var symbolName: String
    public var kind: Kind
    public var endpoint: String
    public var jsonResponsePath: String?
    public var isEnabled: Bool
    public var showInDock: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        subtitle: String = "",
        symbolName: String = "puzzlepiece.extension",
        kind: Kind = .urlTemplate,
        endpoint: String,
        jsonResponsePath: String? = nil,
        isEnabled: Bool = true,
        showInDock: Bool = false
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.kind = kind
        self.endpoint = endpoint
        self.jsonResponsePath = jsonResponsePath
        self.isEnabled = isEnabled
        self.showInDock = showInDock
    }

    public static let curatedDefaults: [ExternalExtension] = [
        ExternalExtension(
            id: UUID(uuidString: "A0100000-0000-0000-0000-000000000001")!,
            name: "معجم المعاني",
            subtitle: "قاموس عربي / إنجليزي",
            symbolName: "character.book.closed",
            kind: .urlTemplate,
            endpoint: "https://www.almaany.com/ar/dict/ar-en/{text}/",
            isEnabled: true,
            showInDock: false
        ),
        ExternalExtension(
            id: UUID(uuidString: "A0100000-0000-0000-0000-000000000002")!,
            name: "Reverso Context",
            subtitle: "أمثلة ترجمة في السياق",
            symbolName: "text.magnifyingglass",
            kind: .urlTemplate,
            endpoint: "https://context.reverso.net/translation/english-arabic/{text}",
            isEnabled: true,
            showInDock: false
        ),
        ExternalExtension(
            id: UUID(uuidString: "A0100000-0000-0000-0000-000000000003")!,
            name: "Perplexity AI",
            subtitle: "بحث ذكي فوري",
            symbolName: "sparkle.magnifyingglass",
            kind: .urlTemplate,
            endpoint: "https://www.perplexity.ai/search?q={text}",
            isEnabled: true,
            showInDock: false
        )
    ]
}

public struct DictionaryEntry: Equatable, Sendable {
    public let partOfSpeech: String
    public let definitions: [String]
    public let synonyms: [String]
    public let examples: [String]

    public init(
        partOfSpeech: String,
        definitions: [String],
        synonyms: [String] = [],
        examples: [String] = []
    ) {
        self.partOfSpeech = partOfSpeech
        self.definitions = definitions
        self.synonyms = synonyms
        self.examples = examples
    }
}

public struct DictionaryResult: Equatable, Sendable {
    public let word: String
    public let phonetic: String?
    public let audioURL: String?
    public let sourceName: String
    public let entries: [DictionaryEntry]
    public let summaryText: String?
    public let externalURL: String?

    public init(
        word: String,
        phonetic: String? = nil,
        audioURL: String? = nil,
        sourceName: String,
        entries: [DictionaryEntry] = [],
        summaryText: String? = nil,
        externalURL: String? = nil
    ) {
        self.word = word
        self.phonetic = phonetic
        self.audioURL = audioURL
        self.sourceName = sourceName
        self.entries = entries
        self.summaryText = summaryText
        self.externalURL = externalURL
    }
}

public struct CurrencyConversionItem: Equatable, Sendable {
    public let code: String
    public let formatted: String

    public init(code: String, formatted: String) {
        self.code = code
        self.formatted = formatted
    }
}

public struct SmartContextDetection: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case hexColor(hex: String, r: Double, g: Double, b: Double, hslText: String)
        case currency(sourceFormatted: String, conversions: [CurrencyConversionItem])
        case unitConversion(sourceFormatted: String, targetFormatted: String)
        case mathResult(expression: String, result: String)
        case formattedJSON(pretty: String)
    }

    public let title: String
    public let subtitle: String
    public let formattedResult: String
    public let symbolName: String
    public let kind: Kind

    public init(
        title: String,
        subtitle: String,
        formattedResult: String,
        symbolName: String,
        kind: Kind
    ) {
        self.title = title
        self.subtitle = subtitle
        self.formattedResult = formattedResult
        self.symbolName = symbolName
        self.kind = kind
    }
}
