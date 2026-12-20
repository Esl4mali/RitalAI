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

    public static let customizableServices: [WritingAction] = [
        .translate,
        .fixGrammar,
        .rewrite,
        .tone,
        .summarize,
        .smartReply,
        .explain,
        .expand,
        .paraphrase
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
    case italian
    case portuguese
    case russian
    case chinese
    case japanese
    case korean
    case hindi
    case urdu
    case persian
    case dutch
    case indonesian
    case polish
    case swedish
    case greek
    case ukrainian

    public var id: String { rawValue }

    public var flagEmoji: String {
        switch self {
        case .auto: return "✨"
        case .arabic: return "🇸🇦"
        case .english: return "🇬🇧"
        case .french: return "🇫🇷"
        case .spanish: return "🇪🇸"
        case .german: return "🇩🇪"
        case .turkish: return "🇹🇷"
        case .italian: return "🇮🇹"
        case .portuguese: return "🇵🇹"
        case .russian: return "🇷🇺"
        case .chinese: return "🇨🇳"
        case .japanese: return "🇯🇵"
        case .korean: return "🇰🇷"
        case .hindi: return "🇮🇳"
        case .urdu: return "🇵🇰"
        case .persian: return "🇮🇷"
        case .dutch: return "🇳🇱"
        case .indonesian: return "🇮🇩"
        case .polish: return "🇵🇱"
        case .swedish: return "🇸🇪"
        case .greek: return "🇬🇷"
        case .ukrainian: return "🇺🇦"
        }
    }

    public var arabicName: String {
        switch self {
        case .auto: return "تلقائي"
        case .arabic: return "العربية"
        case .english: return "الإنجليزية"
        case .french: return "الفرنسية"
        case .spanish: return "الإسبانية"
        case .german: return "الألمانية"
        case .turkish: return "التركية"
        case .italian: return "الإيطالية"
        case .portuguese: return "البرتغالية"
        case .russian: return "الروسية"
        case .chinese: return "الصينية"
        case .japanese: return "اليابانية"
        case .korean: return "الكورية"
        case .hindi: return "الهندية"
        case .urdu: return "الأردية"
        case .persian: return "الفارسية"
        case .dutch: return "الهولندية"
        case .indonesian: return "الإندونيسية"
        case .polish: return "البولندية"
        case .swedish: return "السويدية"
        case .greek: return "اليونانية"
        case .ukrainian: return "الأوكرانية"
        }
    }

    public var englishName: String {
        switch self {
        case .auto: return "Auto"
        case .arabic: return "Arabic"
        case .english: return "English"
        case .french: return "French"
        case .spanish: return "Spanish"
        case .german: return "German"
        case .turkish: return "Turkish"
        case .italian: return "Italian"
        case .portuguese: return "Portuguese"
        case .russian: return "Russian"
        case .chinese: return "Chinese (Simplified)"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        case .hindi: return "Hindi"
        case .urdu: return "Urdu"
        case .persian: return "Persian"
        case .dutch: return "Dutch"
        case .indonesian: return "Indonesian"
        case .polish: return "Polish"
        case .swedish: return "Swedish"
        case .greek: return "Greek"
        case .ukrainian: return "Ukrainian"
        }
    }

    public var nativeName: String {
        switch self {
        case .auto: return "AR ↔ EN"
        case .arabic: return "العربية"
        case .english: return "English"
        case .french: return "Français"
        case .spanish: return "Español"
        case .german: return "Deutsch"
        case .turkish: return "Türkçe"
        case .italian: return "Italiano"
        case .portuguese: return "Português"
        case .russian: return "Русский"
        case .chinese: return "简体中文"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .hindi: return "हिन्दी"
        case .urdu: return "اردو"
        case .persian: return "فارسی"
        case .dutch: return "Nederlands"
        case .indonesian: return "Bahasa Indonesia"
        case .polish: return "Polski"
        case .swedish: return "Svenska"
        case .greek: return "Ελληνικά"
        case .ukrainian: return "Українська"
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
        case .italian: return "it"
        case .portuguese: return "pt"
        case .russian: return "ru"
        case .chinese: return "zh"
        case .japanese: return "ja"
        case .korean: return "ko"
        case .hindi: return "hi"
        case .urdu: return "ur"
        case .persian: return "fa"
        case .dutch: return "nl"
        case .indonesian: return "id"
        case .polish: return "pl"
        case .swedish: return "sv"
        case .greek: return "el"
        case .ukrainian: return "uk"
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

    public static let defaultPinned: [TranslationLanguage] = [
        .auto, .arabic, .english, .french, .spanish, .german, .turkish
    ]

    public func matchesSearch(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        return arabicName.lowercased().contains(q)
            || englishName.lowercased().contains(q)
            || nativeName.lowercased().contains(q)
            || isoCode.lowercased().contains(q)
            || rawValue.lowercased().contains(q)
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
