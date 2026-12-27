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
}
