import RitalAICore
import Foundation

#if canImport(Translation)
import Translation
#endif

public enum AppleTranslateAttempt: Sendable {
    case translated(String)
    case installed(sourceCode: String, targetCode: String)
    case needsDownload(sourceCode: String, targetCode: String)
    case unsupported(String)
}

@MainActor
public enum AppleTranslationService {
    public static func translateIfInstalled(
        text: String,
        target: TranslationLanguage,
        l10n: L10n
    ) async -> AppleTranslateAttempt {
        #if canImport(Translation)
        if #available(macOS 15.0, *) {
            let resolvedTarget = target.resolvedTarget(for: text)
            let targetAppleCode: String = {
                switch resolvedTarget.appleCode.lowercased() {
                case "zh-cn", "zh-hans": return "zh-Hans"
                case "zh-tw", "zh-hant": return "zh-Hant"
                default: return resolvedTarget.appleCode
                }
            }()
            var sourceISO = LanguageDetector.detectSourceISO(for: text)
            switch sourceISO.lowercased() {
            case "zh-cn", "zh-hans": sourceISO = "zh-Hans"
            case "zh-tw", "zh-hant": sourceISO = "zh-Hant"
            default: break
            }
            if sourceISO.lowercased() == targetAppleCode.lowercased() {
                let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    return .translated(clean)
                }
            }

            let srcLang = Locale.Language(identifier: sourceISO)
            let dstLang = Locale.Language(identifier: targetAppleCode)

            let availability = LanguageAvailability()
            let status = await availability.status(from: srcLang, to: dstLang)

            switch status {
            case .installed:
                #if compiler(>=6.2)
                if #available(macOS 26.0, *) {
                    do {
                        let session: TranslationSession
                        if #available(macOS 26.4, *) {
                            session = TranslationSession(installedSource: srcLang, target: dstLang, preferredStrategy: .lowLatency)
                        } else {
                            session = TranslationSession(installedSource: srcLang, target: dstLang)
                        }
                        let response = try await session.translate(text)
                        let clean = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty {
                            return .translated(clean)
                        }
                    } catch {
                        return .unsupported(error.localizedDescription)
                    }
                }
                #endif
                return .installed(sourceCode: sourceISO, targetCode: targetAppleCode)

            case .supported:
                return .needsDownload(sourceCode: sourceISO, targetCode: targetAppleCode)

            case .unsupported:
                let msg = l10n.lang == .arabic
                    ? "هذا الزوج اللغوي غير مدعوم في ترجمة Apple المحلية."
                    : "This language pair is not supported by Apple On-Device Translation."
                return .unsupported(msg)

            @unknown default:
                return .unsupported(l10n.appleTranslateRequiresMacOS15)
            }
        }
        #endif
        return .unsupported(l10n.appleTranslateRequiresMacOS15)
    }
}
