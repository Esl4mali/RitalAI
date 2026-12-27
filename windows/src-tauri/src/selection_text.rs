//! Decides whether a text selection is worth opening the popup for.
//!
//! Only real words or sentences qualify: a lone letter, a number, punctuation,
//! symbols or an emoji never open the popup on their own. Mirrors the macOS
//! `SelectionTextPolicy` and the Android `PopupEntry.isMeaningfulSelection`.

pub const MIN_CHARACTERS: usize = 2;
pub const MAX_CHARACTERS: usize = 4000;
pub const MIN_LETTERS: usize = 2;

pub fn is_meaningful_selection(raw: &str) -> bool {
    let trimmed = raw.trim();
    let count = trimmed.chars().count();
    if !(MIN_CHARACTERS..=MAX_CHARACTERS).contains(&count) {
        return false;
    }
    trimmed
        .chars()
        .filter(|c| c.is_alphabetic())
        .take(MIN_LETTERS)
        .count()
        >= MIN_LETTERS
}

#[cfg(test)]
mod tests {
    use super::is_meaningful_selection;

    #[test]
    fn accepts_words_and_sentences() {
        for text in [
            "hello",
            "AI",
            "  مرحبا  ",
            "في",
            "Hello world",
            "أرسلت لك الملف صباح اليوم",
            "H2O",
            "日本語",
        ] {
            assert!(is_meaningful_selection(text), "expected meaningful: {text:?}");
        }
    }

    #[test]
    fn rejects_lone_letters_numbers_and_symbols() {
        for text in [
            "", "   ", "a", "A", "أ", "7", "42", "3.14", "1,000", "-50%", "a1", "1080p",
            "...", "؟!", "😀😀",
        ] {
            assert!(!is_meaningful_selection(text), "expected rejected: {text:?}");
        }
    }

    #[test]
    fn enforces_length_bounds() {
        assert!(is_meaningful_selection(&"a".repeat(4000)));
        assert!(!is_meaningful_selection(&"a".repeat(4001)));
    }
}
