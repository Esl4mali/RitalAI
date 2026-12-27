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

    /** A selection is only offered while it is recent, meaningful and its app is still in front. */
    fun usableSelection(
        text: String,
        selectedIn: String,
        foreground: String?,
        ageMs: Long,
        maxAgeMs: Long,
    ): String = if (
        ageMs in 0..maxAgeMs &&
        selectedIn.isNotEmpty() &&
        selectedIn == foreground &&
        isMeaningfulSelection(text)
    ) text else ""
}
