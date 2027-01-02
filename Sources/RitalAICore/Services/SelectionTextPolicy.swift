import Foundation
import RitalAIRustCore

/// Decides whether selected text is worth opening the popup for.
///
/// Only real words or sentences qualify: a lone letter, a number, punctuation,
/// symbols or an emoji never open the popup on their own.
public enum SelectionTextPolicy {
    public static let minimumCharacters = 2
    public static let maximumCharacters = 4000
    public static let minimumLetters = 2

    public static func isMeaningful(_ raw: String) -> Bool {
        // The core counts code points; a lone letter with a vowel mark is still one character here.
        raw.trimmingCharacters(in: .whitespacesAndNewlines).count >= minimumCharacters
            && RitalAIRustCore.isMeaningfulSelection(raw: raw)
    }

    /// Returns true for normal meaningful text, or for Smart Converter patterns when enabled.
    public static func shouldTriggerAutoPopup(_ raw: String, smartConverterEnabled: Bool) -> Bool {
        if isMeaningful(raw) {
            return true
        }
        guard smartConverterEnabled else {
            return false
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maximumCharacters else {
            return false
        }
        return SmartContextDetector.detect(in: trimmed, uiLanguage: .english) != nil
    }
}
