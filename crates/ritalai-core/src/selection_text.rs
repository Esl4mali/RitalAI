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

/// Decides whether auto-popup should open for a selection.
/// Meaningful words/sentences always qualify; Smart Converter payloads (currency, hex colors,
/// units, temperatures, arithmetic, JSON) also qualify when `smart_converter_enabled` is true.
pub fn should_trigger_auto_popup(raw: &str, smart_converter_enabled: bool) -> bool {
    if is_meaningful_selection(raw) {
        return true;
    }
    smart_converter_enabled && crate::smart_context::detect_smart_context(raw, "en").is_some()
}

#[cfg(test)]
mod tests {
    use super::{is_meaningful_selection, should_trigger_auto_popup};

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

    #[test]
    fn smart_converter_gates_non_word_selections() {
        for smart in ["$100", "#123456", "100F", "(12 + 8) * 3", "37C"] {
            assert!(should_trigger_auto_popup(smart, true), "expected trigger when enabled: {smart:?}");
            assert!(!should_trigger_auto_popup(smart, false), "expected skip when disabled: {smart:?}");
        }
        for rejected in ["", "a", "42", "2026-12-26", "-42", "24/7", "010-1234-5678"] {
            assert!(!should_trigger_auto_popup(rejected, true), "expected reject: {rejected:?}");
        }
        for always_meaningful in ["hello", "#22D3EE", "10km", r#"{"ok":true}"#] {
            assert!(should_trigger_auto_popup(always_meaningful, false));
            assert!(should_trigger_auto_popup(always_meaningful, true));
        }
    }
}
