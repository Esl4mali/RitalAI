import Foundation
import RitalAIRustCore

public struct BuiltPrompt: Equatable, Sendable {
    public let systemPrompt: String
    public let userPrompt: String

    public init(systemPrompt: String, userPrompt: String) {
        self.systemPrompt = systemPrompt
        self.userPrompt = userPrompt
    }
}

public enum PromptBuilder {
    public static func build(
        action: WritingAction,
        inputText: String,
        tone: WritingTone? = nil,
        targetLanguage: TranslationLanguage = .auto,
        uiLanguage: AppLanguage = .arabic,
        userQuestion: String? = nil,
        hasImage: Bool = false,
        customInstruction: String? = nil
    ) -> BuiltPrompt {
        let built = RitalAIRustCore.buildPrompt(request: RitalAIRustCore.PromptRequest(
            action: action.rawValue,
            text: inputText,
            tone: tone?.rawValue,
            targetLanguage: targetLanguage == .auto ? nil : targetLanguage.englishName,
            uiLanguage: uiLanguage == .arabic ? "ar" : "en",
            question: userQuestion,
            hasImage: hasImage,
            custom: customInstruction,
            platform: "macOS desktop"
        ))
        return BuiltPrompt(systemPrompt: built.system, userPrompt: built.user)
    }

    public static func buildCustom(
        instruction: String,
        inputText: String
    ) -> BuiltPrompt {
        let trimmedInput = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        return BuiltPrompt(
            systemPrompt: instruction.trimmingCharacters(in: .whitespacesAndNewlines),
            userPrompt: trimmedInput.isEmpty ? instruction : trimmedInput
        )
    }
}
