package com.ritalai.app.core.model

/**
 * Computes a smart, context-aware ordering of translation languages for the Translate row.
 *
 * Priority order:
 * 1. Smart opposite of detected input text language (Arabic text -> English first; non-Arabic -> Arabic first).
 *    When input is empty, defaults to UI language's primary pair.
 * 2. Currently selected target language (if explicit, not AUTO).
 * 3. Recently used languages (most recent first).
 * 4. User-pinned languages (excluding AUTO).
 * 5. Remaining languages in catalog order.
 */
object SmartLanguageOrder {
    fun orderedForStrip(
        inputText: String,
        selectedTarget: TranslationLanguage,
        uiLanguage: AppLanguage,
        recent: List<TranslationLanguage>,
        pinned: List<TranslationLanguage>,
    ): List<TranslationLanguage> {
        val result = LinkedHashSet<TranslationLanguage>()
        val trimmed = inputText.trim()

        // 1. Smart opposite pair first based on actual text or UI language
        if (trimmed.isNotEmpty()) {
            val isArabic = LanguageDetector.containsMostlyArabic(trimmed)
            if (isArabic) {
                result.add(TranslationLanguage.ENGLISH)
                result.add(TranslationLanguage.ARABIC)
            } else {
                result.add(TranslationLanguage.ARABIC)
                result.add(TranslationLanguage.ENGLISH)
            }
        } else {
            if (uiLanguage == AppLanguage.ARABIC) {
                result.add(TranslationLanguage.ARABIC)
                result.add(TranslationLanguage.ENGLISH)
            } else {
                result.add(TranslationLanguage.ENGLISH)
                result.add(TranslationLanguage.ARABIC)
            }
        }

        // 2. Currently selected explicit target language
        if (selectedTarget != TranslationLanguage.AUTO) {
            result.add(selectedTarget)
        }

        // 3. Recently used explicit languages
        for (lang in recent) {
            if (lang != TranslationLanguage.AUTO) result.add(lang)
        }

        // 4. Pinned explicit languages
        for (lang in pinned) {
            if (lang != TranslationLanguage.AUTO) result.add(lang)
        }

        // 5. All remaining explicit languages
        for (lang in TranslationLanguage.entries) {
            if (lang != TranslationLanguage.AUTO) result.add(lang)
        }

        return result.toList()
    }

    /**
     * Targets for the popup row: the default language the user chose, then the smart order.
     * The language the text is already in goes last, because translating into it does nothing.
     */
    fun targetsFor(
        inputText: String,
        defaultTarget: TranslationLanguage,
        uiLanguage: AppLanguage,
        recent: List<TranslationLanguage>,
        pinned: List<TranslationLanguage>,
    ): List<TranslationLanguage> {
        val ordered = orderedForStrip(inputText, defaultTarget, uiLanguage, recent, pinned)
        val preferred = listOf(defaultTarget).filter { it != TranslationLanguage.AUTO }
        val source = if (inputText.any { it.isLetter() }) {
            LanguageDetector.detectSourceISO(inputText).substringBefore('-')
        } else {
            null
        }
        val (sameAsSource, others) = (preferred + ordered).distinct().partition { it.isoCode == source }
        return others + sameAsSource
    }

    fun recordRecent(
        currentRecent: List<TranslationLanguage>,
        used: TranslationLanguage,
        maxItems: Int = 6,
    ): List<TranslationLanguage> {
        if (used == TranslationLanguage.AUTO) return currentRecent
        return (listOf(used) + currentRecent.filter { it != used && it != TranslationLanguage.AUTO })
            .take(maxItems)
    }
}
