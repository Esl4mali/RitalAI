import Testing
@testable import RitalAICore

@Suite("SelectionTextPolicy")
struct SelectionTextPolicyTests {
    @Test func acceptsWordsAndSentences() {
        #expect(SelectionTextPolicy.isMeaningful("hello"))
        #expect(SelectionTextPolicy.isMeaningful("AI"))
        #expect(SelectionTextPolicy.isMeaningful("  مرحبا  "))
        #expect(SelectionTextPolicy.isMeaningful("في"))
        #expect(SelectionTextPolicy.isMeaningful("Hello world"))
        #expect(SelectionTextPolicy.isMeaningful("أرسلت لك الملف صباح اليوم"))
        #expect(SelectionTextPolicy.isMeaningful("H2O"))
        #expect(SelectionTextPolicy.isMeaningful("日本語"))
    }

    @Test func rejectsLoneLettersNumbersAndSymbols() {
        #expect(!SelectionTextPolicy.isMeaningful(""))
        #expect(!SelectionTextPolicy.isMeaningful("   "))
        #expect(!SelectionTextPolicy.isMeaningful("a"))
        #expect(!SelectionTextPolicy.isMeaningful("A"))
        #expect(!SelectionTextPolicy.isMeaningful("أ"))
        #expect(!SelectionTextPolicy.isMeaningful("7"))
        #expect(!SelectionTextPolicy.isMeaningful("42"))
        #expect(!SelectionTextPolicy.isMeaningful("3.14"))
        #expect(!SelectionTextPolicy.isMeaningful("1,000"))
        #expect(!SelectionTextPolicy.isMeaningful("-50%"))
        #expect(!SelectionTextPolicy.isMeaningful("a1"))
        #expect(!SelectionTextPolicy.isMeaningful("1080p"))
        #expect(!SelectionTextPolicy.isMeaningful("..."))
        #expect(!SelectionTextPolicy.isMeaningful("؟!"))
        #expect(!SelectionTextPolicy.isMeaningful("😀😀"))
    }

    @Test func rejectsOverlongText() {
        #expect(SelectionTextPolicy.isMeaningful(String(repeating: "a", count: 4000)))
        #expect(!SelectionTextPolicy.isMeaningful(String(repeating: "a", count: 4001)))
    }

    @Test func shouldTriggerAutoPopupAllowsSmartConverterWhenEnabled() {
        #expect(SelectionTextPolicy.shouldTriggerAutoPopup("$250", smartConverterEnabled: true))
        #expect(SelectionTextPolicy.shouldTriggerAutoPopup("€99", smartConverterEnabled: true))
        #expect(SelectionTextPolicy.shouldTriggerAutoPopup("37°C", smartConverterEnabled: true))
        #expect(SelectionTextPolicy.shouldTriggerAutoPopup("#14B8A6", smartConverterEnabled: true))
        #expect(SelectionTextPolicy.shouldTriggerAutoPopup("#123456", smartConverterEnabled: true))
        #expect(SelectionTextPolicy.shouldTriggerAutoPopup("25 * 4", smartConverterEnabled: true))
        #expect(SelectionTextPolicy.shouldTriggerAutoPopup("{\"a\":1}", smartConverterEnabled: true))
        #expect(SelectionTextPolicy.shouldTriggerAutoPopup("hello", smartConverterEnabled: false))

        // Disabled smart converter falls back strictly to isMeaningful
        #expect(!SelectionTextPolicy.shouldTriggerAutoPopup("$250", smartConverterEnabled: false))
        #expect(!SelectionTextPolicy.shouldTriggerAutoPopup("37°C", smartConverterEnabled: false))
        #expect(!SelectionTextPolicy.shouldTriggerAutoPopup("#123456", smartConverterEnabled: false))
        #expect(!SelectionTextPolicy.shouldTriggerAutoPopup("25 * 4", smartConverterEnabled: false))

        // Bare numbers, dates, ratios, phones remain rejected even when enabled
        #expect(!SelectionTextPolicy.shouldTriggerAutoPopup("42", smartConverterEnabled: true))
        #expect(!SelectionTextPolicy.shouldTriggerAutoPopup("1,000", smartConverterEnabled: true))
        #expect(!SelectionTextPolicy.shouldTriggerAutoPopup("2026-12-26", smartConverterEnabled: true))
        #expect(!SelectionTextPolicy.shouldTriggerAutoPopup("2026/12/26", smartConverterEnabled: true))
        #expect(!SelectionTextPolicy.shouldTriggerAutoPopup("24/7", smartConverterEnabled: true))
        #expect(!SelectionTextPolicy.shouldTriggerAutoPopup("+1-555-123-4567", smartConverterEnabled: true))
        #expect(!SelectionTextPolicy.shouldTriggerAutoPopup("a", smartConverterEnabled: true))
    }
}
