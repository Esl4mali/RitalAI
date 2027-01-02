package com.ritalai.app.core.service

import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.model.WritingTone
import com.ritalai.app.core.rustcore.PromptRequest
import com.ritalai.app.core.rustcore.buildPrompt

data class BuiltPrompt(
    val systemPrompt: String,
    val userPrompt: String,
)

/** The wording lives in the shared core (`crates/ritalai-core`). */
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
        val built = buildPrompt(
            PromptRequest(
                action = action.rawValue,
                text = inputText,
                tone = tone?.rawValue,
                targetLanguage = targetLanguage.takeIf { it != TranslationLanguage.AUTO }?.englishName,
                uiLanguage = uiLanguage.rawValue,
                question = userQuestion,
                hasImage = hasImage,
                custom = customInstruction,
                platform = "Android",
            ),
        )
        return BuiltPrompt(systemPrompt = built.system, userPrompt = built.user)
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
