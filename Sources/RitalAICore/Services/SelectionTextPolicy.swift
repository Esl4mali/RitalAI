import Foundation

/// Decides whether selected text is worth opening the popup for.
///
/// Only real words or sentences qualify: a lone letter, a number, punctuation,
/// symbols or an emoji never open the popup on their own.
public enum SelectionTextPolicy {
    public static let minimumCharacters = 2
    public static let maximumCharacters = 4000
    public static let minimumLetters = 2

    public static func isMeaningful(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let count = trimmed.count
        guard count >= minimumCharacters, count <= maximumCharacters else { return false }

        var letters = 0
        for scalar in trimmed.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
                letters += 1
                if letters >= minimumLetters { return true }
            default:
                continue
            }
        }
        return false
    }
}
