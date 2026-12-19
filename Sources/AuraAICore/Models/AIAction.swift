import Foundation

public enum WritingAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case fixGrammar
    case rewrite
    case tone
    case smartReply
    case summarize
    case explain
    case expand
    case paraphrase
    case translate
    case askAI
    case visionSearch

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .fixGrammar: return "text.badge.checkmark"
        case .rewrite: return "wand.and.stars"
        case .tone: return "slider.horizontal.3"
        case .smartReply: return "arrowshape.turn.up.left.2"
        case .summarize: return "list.bullet.rectangle.portrait"
        case .explain: return "lightbulb.max"
        case .expand: return "arrow.up.left.and.arrow.down.right"
        case .paraphrase: return "arrow.left.arrow.right.square"
        case .translate: return "character.bubble"
        case .askAI: return "sparkles"
        case .visionSearch: return "viewfinder"
        }
    }

    /// Whether the output is intended to directly replace selected text cleanly without preamble.
    public var isDirectTextReplacement: Bool {
        switch self {
        case .fixGrammar, .rewrite, .tone, .paraphrase, .translate, .expand:
            return true
        case .smartReply, .summarize, .explain, .askAI, .visionSearch:
            return false
        }
    }

    public static let dockActions: [WritingAction] = [
        .translate,
        .fixGrammar,
        .rewrite,
        .summarize,
        .explain
    ]
}

public enum SmartActionSuggester {
    /// Suggests the most contextually useful quick action for a dropped snippet.
    public static func suggestedAction(for text: String, uiLanguage: AppLanguage) -> WritingAction? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else {
            return nil
        }

        let wordCount = trimmed.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        let isArabicText = LanguageDetector.containsMostlyArabic(trimmed)
        let isForeign: Bool
        switch uiLanguage {
        case .arabic:
            isForeign = !isArabicText
        case .english:
            if isArabicText {
                isForeign = true
            } else {
                let iso = LanguageDetector.detectSourceISO(for: trimmed)
                isForeign = !iso.isEmpty && iso != "en"
            }
        }

        if trimmed.count >= 420 || wordCount >= 75 {
            return .summarize
        }
        if !isForeign && (trimmed.count >= 240 || wordCount >= 42) {
            return .summarize
        }
        if isForeign {
            return .translate
        }
        return nil
    }
}

public enum WritingTone: String, CaseIterable, Codable, Identifiable, Sendable {
    case formal
    case professional
    case friendly
    case casual
    case engaging
    case confident
    case concise
    case humorous
    case compassionate
    case romantic
    case sarcastic

    public var id: String { rawValue }
}

public enum TranslationEngine: String, CaseIterable, Codable, Identifiable, Sendable {
    case googleDirect
    case appleOnDevice
    case myMemory
    case libreTranslate
    case aiModel

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .googleDirect: return "bolt.fill"
        case .appleOnDevice: return "apple.logo"
        case .myMemory: return "globe.badge.chevron.backward"
        case .libreTranslate: return "server.rack"
        case .aiModel: return "sparkles"
        }
    }

    public var isFreeService: Bool {
        self != .aiModel
    }
}

public enum TranslationLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case auto
    case arabic
    case english
    case french
    case spanish
    case german
    case turkish
    case japanese
    case chinese

    public var id: String { rawValue }

    public var englishName: String {
        switch self {
        case .auto: return "Auto"
        case .arabic: return "Arabic"
        case .english: return "English"
        case .french: return "French"
        case .spanish: return "Spanish"
        case .german: return "German"
        case .turkish: return "Turkish"
        case .japanese: return "Japanese"
        case .chinese: return "Chinese (Simplified)"
        }
    }

    public var isoCode: String {
        switch self {
        case .auto, .english: return "en"
        case .arabic: return "ar"
        case .french: return "fr"
        case .spanish: return "es"
        case .german: return "de"
        case .turkish: return "tr"
        case .japanese: return "ja"
        case .chinese: return "zh"
        }
    }

    public var googleCode: String {
        self == .chinese ? "zh-CN" : isoCode
    }

    public var myMemoryCode: String {
        self == .chinese ? "zh-CN" : isoCode
    }

    public var appleCode: String {
        self == .chinese ? "zh-Hans" : isoCode
    }

    public func resolvedTarget(for inputText: String) -> TranslationLanguage {
        guard self == .auto else { return self }
        return LanguageDetector.containsMostlyArabic(inputText) ? .english : .arabic
    }
}

public struct CustomPrompt: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var symbolName: String
    public var instruction: String

    public init(id: UUID = UUID(), title: String, symbolName: String = "sparkle", instruction: String) {
        self.id = id
        self.title = title
        self.symbolName = symbolName
        self.instruction = instruction
    }
}

public struct ChatMessage: Identifiable, Codable, Equatable, Sendable {
    public enum Role: String, Codable, Sendable {
        case user
        case assistant
    }

    public var id: UUID
    public var role: Role
    public var text: String
    public var imageBase64: String?
    public var imageMimeType: String?

    public init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        imageBase64: String? = nil,
        imageMimeType: String? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.imageBase64 = imageBase64
        self.imageMimeType = imageMimeType
    }
}
