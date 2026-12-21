import RitalAICore
import Foundation

#if canImport(Translation)
import Translation
#endif

public enum AppleTranslateAttempt: Sendable {
    case translated(String)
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
            var sourceISO = LanguageDetector.detectSourceISO(for: text)
            if sourceISO == resolvedTarget.appleCode {
                sourceISO = (resolvedTarget == .arabic) ? "en" : "ar"
            }

            let srcLang = Locale.Language(identifier: sourceISO)
            let dstLang = Locale.Language(identifier: resolvedTarget.appleCode)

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
                return .needsDownload(sourceCode: sourceISO, targetCode: resolvedTarget.appleCode)

            case .supported:
                return .needsDownload(sourceCode: sourceISO, targetCode: resolvedTarget.appleCode)

            case .unsupported:
                return .unsupported(l10n.appleTranslateRequiresMacOS15)

            @unknown default:
                return .unsupported(l10n.appleTranslateRequiresMacOS15)
            }
        }
        #endif
        return .unsupported(l10n.appleTranslateRequiresMacOS15)
    }
}
