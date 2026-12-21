import Foundation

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
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let custom = customInstruction?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            let finalSystem: String
            if action == .translate {
                let resolvedTarget = (targetLanguage == .auto)
                    ? (LanguageDetector.containsMostlyArabic(trimmed) ? "English" : "Arabic")
                    : targetLanguage.englishName
                finalSystem = custom.contains("{language}")
                    ? custom.replacingOccurrences(of: "{language}", with: resolvedTarget)
                    : "\(custom)\nTarget language: \(resolvedTarget)."
            } else {
                finalSystem = custom
            }
            return BuiltPrompt(systemPrompt: finalSystem, userPrompt: trimmed)
        }
        let responseLangNote = uiLanguage == .arabic
            ? "Respond in clear, natural Arabic unless the user's question or text clearly asks for another language."
            : "Respond in clear, natural English unless the user's question or text clearly asks for another language."

        switch action {
        case .fixGrammar:
            return BuiltPrompt(
                systemPrompt: """
                You are an expert editor. Fix all spelling, grammar, punctuation, and typographical errors in the user's text while preserving the exact original language, meaning, and formatting.
                Output ONLY the corrected text. Do not add quotes, explanations, or preambles.
                """,
                userPrompt: trimmed
            )

        case .rewrite:
            return BuiltPrompt(
                systemPrompt: """
                You are an expert writer. Rewrite the user's text to improve clarity, flow, and readability while keeping the same language and core meaning.
                Output ONLY the rewritten text. Do not add quotes, explanations, or preambles.
                """,
                userPrompt: trimmed
            )

        case .tone:
            let selectedTone = tone ?? .professional
            return BuiltPrompt(
                systemPrompt: """
                You are an expert copywriter. Rewrite the user's text in a \(selectedTone.rawValue) tone, keeping the exact same language as the input text and preserving the key message.
                Output ONLY the rewritten text. Do not add quotes, explanations, or preambles.
                """,
                userPrompt: trimmed
            )

        case .smartReply:
            return BuiltPrompt(
                systemPrompt: """
                You are a helpful communication assistant. Draft a thoughtful, natural, ready-to-send reply to the provided message, matching the language and appropriate formality of the original message.
                Output ONLY the reply text without commentary.
                """,
                userPrompt: trimmed
            )

        case .summarize:
            return BuiltPrompt(
                systemPrompt: """
                You are a precise summarizer. Summarize the key points concisely using clean bullet points in the same language as the input text.
                """,
                userPrompt: trimmed
            )

        case .explain:
            return BuiltPrompt(
                systemPrompt: """
                You are a clear, insightful explainer. Explain the user's text simply and concisely in clear points so anyone can immediately understand its meaning and context. \(responseLangNote)
                """,
                userPrompt: trimmed
            )

        case .expand:
            return BuiltPrompt(
                systemPrompt: """
                You are an articulate writer. Expand and enrich the user's brief text with clear supporting details and smooth transitions, keeping the exact same language as the input.
                Output ONLY the expanded text. Do not add quotes or meta-commentary.
                """,
                userPrompt: trimmed
            )

        case .paraphrase:
            return BuiltPrompt(
                systemPrompt: """
                You are a skilled editor. Paraphrase the user's text using fresh wording and sentence structures while keeping the exact same meaning and language.
                Output ONLY the paraphrased text. Do not add quotes or explanations.
                """,
                userPrompt: trimmed
            )

        case .translate:
            let resolvedTarget: String
            if targetLanguage == .auto {
                resolvedTarget = LanguageDetector.containsMostlyArabic(trimmed) ? "English" : "Arabic"
            } else {
                resolvedTarget = targetLanguage.englishName
            }
            return BuiltPrompt(
                systemPrompt: "Translate into \(resolvedTarget). Output ONLY the translation.",
                userPrompt: trimmed
            )

        case .askAI:
            let q = (userQuestion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let combined: String
            if !trimmed.isEmpty && !q.isEmpty {
                combined = "Context:\n\(trimmed)\n\nRequest:\n\(q)"
            } else if !q.isEmpty {
                combined = q
            } else {
                combined = trimmed
            }
            return BuiltPrompt(
                systemPrompt: "You are RitalAI, a sharp, helpful macOS desktop AI assistant. \(responseLangNote)",
                userPrompt: combined
            )

        case .visionSearch:
            let q = (userQuestion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let defaultQuestion = uiLanguage == .arabic
                ? "حلّل ما يظهر في هذه اللقطة من الشاشة: اقرأ النص إن وُجد، واشرح المحتوى أو أجب عمّا فيها بوضوح."
                : "Analyze what is shown in this screen region: extract any key text and clearly explain, identify, or answer what is shown."
            let promptText: String
            if !q.isEmpty && !trimmed.isEmpty {
                promptText = "\(q)\n\nAdditional context:\n\(trimmed)"
            } else if !q.isEmpty {
                promptText = q
            } else if !trimmed.isEmpty && !hasImage {
                promptText = trimmed
            } else {
                promptText = defaultQuestion
            }
            return BuiltPrompt(
                systemPrompt: """
                You are RitalAI Visual Assistant (Circle to Search on macOS). You inspect captured screen regions accurately—reading Arabic and English text, identifying UI elements, translating, solving problems, or explaining code/diagrams. \(responseLangNote)
                """,
                userPrompt: promptText
            )
        }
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
