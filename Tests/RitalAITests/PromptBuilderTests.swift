import Testing
@testable import RitalAICore

@Suite("PromptBuilder")
struct PromptBuilderTests {
    @Test func directReplacementPromptsEnforceCleanOutput() {
        let fix = PromptBuilder.build(action: .fixGrammar, inputText: "helo wrld")
        #expect(fix.systemPrompt.contains("ONLY"))
        #expect(fix.userPrompt == "helo wrld")

        let tone = PromptBuilder.build(action: .tone, inputText: "Hey there", tone: .formal)
        #expect(tone.systemPrompt.contains("formal"))
        #expect(tone.systemPrompt.contains("ONLY"))
    }

    @Test func autoTranslateSwapsArabicAndEnglish() {
        let arToEn = PromptBuilder.build(action: .translate, inputText: "السلام عليكم", targetLanguage: .auto)
        #expect(arToEn.systemPrompt.contains("English"))

        let enToAr = PromptBuilder.build(action: .translate, inputText: "Good morning", targetLanguage: .auto)
        #expect(enToAr.systemPrompt.contains("Arabic"))
    }

    @Test func visionSearchIncludesDefaultQuestionWhenEmpty() {
        let prompt = PromptBuilder.build(action: .visionSearch, inputText: "", uiLanguage: .arabic, hasImage: true)
        #expect(!prompt.userPrompt.isEmpty)
        #expect(prompt.systemPrompt.contains("Arabic"))
    }
}
