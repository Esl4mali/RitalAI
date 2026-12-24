import Testing
@testable import RitalAICore

@Suite("L10n")
struct L10nTests {
    @Test func languageDetection() {
        #expect(LanguageDetector.containsMostlyArabic("مرحباً بكم في تطبيق أورا"))
        #expect(!LanguageDetector.containsMostlyArabic("Hello world from macOS"))
        #expect(!LanguageDetector.containsMostlyArabic("12345 !@#"))

        #expect(LanguageDetector.writingDirection(for: "السلام عليكم", fallback: .english) == .rtl)
        #expect(LanguageDetector.writingDirection(for: "Hello SwiftUI", fallback: .arabic) == .ltr)
        #expect(LanguageDetector.writingDirection(for: "مرحبا world اهلا", fallback: .english) == .rtl)
        #expect(LanguageDetector.writingDirection(for: "12345", fallback: .arabic) == .rtl)
        #expect(LanguageDetector.writingDirection(for: "12345", fallback: .english) == .ltr)
    }

    @Test func allActionsAndTonesHaveNonEmptyLocalizedStrings() {
        for lang in AppLanguage.allCases {
            let l10n = L10n(lang)
            for action in WritingAction.allCases {
                #expect(!l10n.title(for: action).isEmpty)
            }
            for tone in WritingTone.allCases {
                #expect(!l10n.title(for: tone).isEmpty)
            }
            for target in TranslationLanguage.allCases {
                #expect(!l10n.title(for: target).isEmpty)
            }
            for mode in AppearanceMode.allCases {
                #expect(!l10n.title(for: mode).isEmpty)
            }
            for style in GlassStyle.allCases {
                #expect(!l10n.title(for: style).isEmpty)
            }
            for kind in AIErrorKind.allCases {
                #expect(!l10n.message(for: kind).isEmpty)
            }
            for provider in AIProvider.allCases {
                #expect(!l10n.shortName(for: provider).isEmpty)
            }
            for theme in AccentTheme.allCases {
                #expect(!l10n.title(for: theme).isEmpty)
            }
        }
    }
}
