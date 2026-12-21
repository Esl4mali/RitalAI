package com.ritalai.app.core.service

import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.LanguageDetector
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.model.WritingTone

data class BuiltPrompt(
    val systemPrompt: String,
    val userPrompt: String,
)

object PromptBuilder {
    fun build(
        action: WritingAction,
        inputText: String,
        tone: WritingTone? = null,
        targetLanguage: TranslationLanguage = TranslationLanguage.AUTO,
        uiLanguage: AppLanguage = AppLanguage.ARABIC,
        userQuestion: String? = null,
        hasImage: Boolean = false,
        customInstruction: String? = null,
    ): BuiltPrompt {
        val trimmed = inputText.trim()
        val custom = customInstruction?.trim()
        if (!custom.isNullOrEmpty()) {
            val finalSystem = if (action == WritingAction.TRANSLATE) {
                val resolvedTarget = if (targetLanguage == TranslationLanguage.AUTO) {
                    if (LanguageDetector.containsMostlyArabic(trimmed)) "English" else "Arabic"
                } else {
                    targetLanguage.englishName
                }
                if (custom.contains("{language}")) {
                    custom.replace("{language}", resolvedTarget)
                } else {
                    "$custom\nTarget language: $resolvedTarget."
                }
            } else {
                custom
            }
            return BuiltPrompt(systemPrompt = finalSystem, userPrompt = trimmed)
        }

        val responseLangNote = if (uiLanguage == AppLanguage.ARABIC) {
            "Respond in clear, natural Arabic unless the user's question or text clearly asks for another language."
        } else {
            "Respond in clear, natural English unless the user's question or text clearly asks for another language."
        }

        return when (action) {
            WritingAction.FIX_GRAMMAR -> BuiltPrompt(
                systemPrompt = "You are an expert editor. Fix all spelling, grammar, punctuation, and typographical errors in the user's text while preserving the exact original language, meaning, and formatting.\nOutput ONLY the corrected text. Do not add quotes, explanations, or preambles.",
                userPrompt = trimmed,
            )

            WritingAction.REWRITE -> BuiltPrompt(
                systemPrompt = "You are an expert writer. Rewrite the user's text to improve clarity, flow, and readability while keeping the same language and core meaning.\nOutput ONLY the rewritten text. Do not add quotes, explanations, or preambles.",
                userPrompt = trimmed,
            )

            WritingAction.TONE -> {
                val selectedTone = tone ?: WritingTone.PROFESSIONAL
                BuiltPrompt(
                    systemPrompt = "You are an expert copywriter. Rewrite the user's text in a ${selectedTone.rawValue} tone, keeping the exact same language as the input text and preserving the key message.\nOutput ONLY the rewritten text. Do not add quotes, explanations, or preambles.",
                    userPrompt = trimmed,
                )
            }

            WritingAction.SMART_REPLY -> BuiltPrompt(
                systemPrompt = "You are a helpful communication assistant. Draft a thoughtful, natural, ready-to-send reply to the provided message, matching the language and appropriate formality of the original message.\nOutput ONLY the reply text without commentary.",
                userPrompt = trimmed,
            )

            WritingAction.SUMMARIZE -> BuiltPrompt(
                systemPrompt = "You are a precise summarizer. Summarize the key points concisely using clean bullet points in the same language as the input text.",
                userPrompt = trimmed,
            )

            WritingAction.EXPLAIN -> BuiltPrompt(
                systemPrompt = "You are a clear, insightful explainer. Explain the user's text simply and concisely in clear points so anyone can immediately understand its meaning and context. $responseLangNote",
                userPrompt = trimmed,
            )

            WritingAction.EXPAND -> BuiltPrompt(
                systemPrompt = "You are an articulate writer. Expand and enrich the user's brief text with clear supporting details and smooth transitions, keeping the exact same language as the input.\nOutput ONLY the expanded text. Do not add quotes or meta-commentary.",
                userPrompt = trimmed,
            )

            WritingAction.PARAPHRASE -> BuiltPrompt(
                systemPrompt = "You are a skilled editor. Paraphrase the user's text using fresh wording and sentence structures while keeping the exact same meaning and language.\nOutput ONLY the paraphrased text. Do not add quotes or explanations.",
                userPrompt = trimmed,
            )

            WritingAction.TRANSLATE -> {
                val resolvedTarget = if (targetLanguage == TranslationLanguage.AUTO) {
                    if (LanguageDetector.containsMostlyArabic(trimmed)) "English" else "Arabic"
                } else {
                    targetLanguage.englishName
                }
                BuiltPrompt(
                    systemPrompt = "Translate into $resolvedTarget. Output ONLY the translation.",
                    userPrompt = trimmed,
                )
            }

            WritingAction.ASK_AI -> {
                val q = userQuestion?.trim().orEmpty()
                val combined = when {
                    trimmed.isNotEmpty() && q.isNotEmpty() -> "Context:\n$trimmed\n\nRequest:\n$q"
                    q.isNotEmpty() -> q
                    else -> trimmed
                }
                BuiltPrompt(
                    systemPrompt = "You are RitalAI, a sharp, helpful Android AI assistant. $responseLangNote",
                    userPrompt = combined,
                )
            }

            WritingAction.VISION_SEARCH -> {
                val q = userQuestion?.trim().orEmpty()
                val defaultQuestion = if (uiLanguage == AppLanguage.ARABIC) {
                    "حلّل ما يظهر في هذه الصورة: اقرأ النص إن وُجد، واشرح المحتوى أو أجب عمّا فيها بوضوح."
                } else {
                    "Analyze what is shown in this image: extract any key text and clearly explain, identify, or answer what is shown."
                }
                val promptText = when {
                    q.isNotEmpty() && trimmed.isNotEmpty() -> "$q\n\nAdditional context:\n$trimmed"
                    q.isNotEmpty() -> q
                    trimmed.isNotEmpty() && !hasImage -> trimmed
                    else -> defaultQuestion
                }
                BuiltPrompt(
                    systemPrompt = "You are RitalAI Visual Assistant. You inspect captured screen regions accurately—reading Arabic and English text, identifying UI elements, translating, solving problems, or explaining code/diagrams. $responseLangNote",
                    userPrompt = promptText,
                )
            }
        }
    }

    fun buildCustom(instruction: String, inputText: String): BuiltPrompt {
        val trimmedInput = inputText.trim()
        val trimmedInstruction = instruction.trim()
        return BuiltPrompt(
            systemPrompt = trimmedInstruction,
            userPrompt = if (trimmedInput.isEmpty()) trimmedInstruction else trimmedInput,
        )
    }
}
