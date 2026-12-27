package com.ritalai.app.core.popup

enum class Relaunch { KEEP, CLOSE, RESTART }

/** What the popup does when it is opened, or opened again, and which text it may start with. */
object PopupEntry {
    /**
     * Once the popup has been out of sight, whatever it held belongs to an earlier moment, so it starts
     * afresh. A drop and a text sent from another app always do. A bubble tap on a visible popup closes it.
     */
    fun relaunch(wasVisible: Boolean, isDrop: Boolean, isBubbleTap: Boolean, hasText: Boolean): Relaunch = when {
        isDrop || !wasVisible -> Relaunch.RESTART
        isBubbleTap -> Relaunch.CLOSE
        hasText -> Relaunch.RESTART
        else -> Relaunch.KEEP
    }

    /**
     * Only real words or sentences are worth opening the popup for: a lone letter, a number,
     * punctuation, symbols or an emoji never qualify. Mirrors the macOS `SelectionTextPolicy`
     * and the Windows `selection_text::is_meaningful_selection`.
     */
    fun isMeaningfulSelection(text: String): Boolean {
        val trimmed = text.trim()
        if (trimmed.length !in 2..4000) return false
        var letters = 0
        var index = 0
        while (index < trimmed.length) {
            val codePoint = trimmed.codePointAt(index)
            if (Character.isLetter(codePoint) && ++letters >= 2) return true
            index += Character.charCount(codePoint)
        }
        return false
    }

    /** True if the selection is meaningful text, or (when enabled) matches a smart converter pattern. */
    fun shouldTriggerAutoPopup(text: String, smartConverterEnabled: Boolean): Boolean {
        if (isMeaningfulSelection(text)) return true
        return smartConverterEnabled &&
            com.ritalai.app.core.service.SmartContextDetector.detect(
                text = text,
                uiLanguage = com.ritalai.app.core.model.AppLanguage.ENGLISH,
            ) != null
    }

    /** A selection is only offered while it is recent, meaningful and its app is still in front. */
    fun usableSelection(
        text: String,
        selectedIn: String,
        foreground: String?,
        ageMs: Long,
        maxAgeMs: Long,
        smartConverterEnabled: Boolean = true,
    ): String = if (
        ageMs in 0..maxAgeMs &&
        selectedIn.isNotEmpty() &&
        selectedIn == foreground &&
        shouldTriggerAutoPopup(text, smartConverterEnabled)
    ) text else ""
}
