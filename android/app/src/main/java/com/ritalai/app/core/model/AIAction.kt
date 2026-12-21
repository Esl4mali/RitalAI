package com.ritalai.app.core.model

enum class WritingAction(val rawValue: String, val isDirectTextReplacement: Boolean) {
    FIX_GRAMMAR("fixGrammar", true),
    REWRITE("rewrite", true),
    TONE("tone", true),
    SMART_REPLY("smartReply", false),
    SUMMARIZE("summarize", false),
    EXPLAIN("explain", false),
    EXPAND("expand", true),
    PARAPHRASE("paraphrase", true),
    TRANSLATE("translate", true),
    ASK_AI("askAI", false),
    VISION_SEARCH("visionSearch", false);

    companion object {
        val dockActions: List<WritingAction> = listOf(
            TRANSLATE, FIX_GRAMMAR, REWRITE, SUMMARIZE, EXPLAIN
        )

        val customizableServices: List<WritingAction> = listOf(
            TRANSLATE, FIX_GRAMMAR, REWRITE, TONE, SUMMARIZE, SMART_REPLY, EXPLAIN, EXPAND, PARAPHRASE
        )

        fun fromRaw(raw: String?): WritingAction? = entries.firstOrNull { it.rawValue == raw }
    }
}

enum class WritingTone(val rawValue: String) {
    FORMAL("formal"),
    PROFESSIONAL("professional"),
    FRIENDLY("friendly"),
    CASUAL("casual"),
    ENGAGING("engaging"),
    CONFIDENT("confident"),
    CONCISE("concise"),
    HUMOROUS("humorous"),
    COMPASSIONATE("compassionate"),
    ROMANTIC("romantic"),
    SARCASTIC("sarcastic");

    companion object {
        fun fromRaw(raw: String?): WritingTone = entries.firstOrNull { it.rawValue == raw } ?: PROFESSIONAL
    }
}

enum class TranslationEngine(val rawValue: String, val isFreeService: Boolean) {
    GOOGLE_DIRECT("googleDirect", true),
    MLKIT_ON_DEVICE("mlkitOnDevice", true),
    MY_MEMORY("myMemory", true),
    LIBRE_TRANSLATE("libreTranslate", true),
    AI_MODEL("aiModel", false);

    companion object {
        fun fromRaw(raw: String?): TranslationEngine =
            entries.firstOrNull { it.rawValue == raw } ?: GOOGLE_DIRECT
    }
}

enum class TranslationLanguage(
    val rawValue: String,
    val flagEmoji: String,
    val arabicName: String,
    val englishName: String,
    val nativeName: String,
    val isoCode: String,
    val googleCode: String = isoCode,
    val myMemoryCode: String = isoCode,
) {
    AUTO("auto", "✨", "تلقائي", "Auto", "AR ↔ EN", "en"),
    ARABIC("arabic", "🇸🇦", "العربية", "Arabic", "العربية", "ar"),
    ENGLISH("english", "🇬🇧", "الإنجليزية", "English", "English", "en"),
    FRENCH("french", "🇫🇷", "الفرنسية", "French", "Français", "fr"),
    SPANISH("spanish", "🇪🇸", "الإسبانية", "Spanish", "Español", "es"),
    GERMAN("german", "🇩🇪", "الألمانية", "German", "Deutsch", "de"),
    TURKISH("turkish", "🇹🇷", "التركية", "Turkish", "Türkçe", "tr"),
    ITALIAN("italian", "🇮🇹", "الإيطالية", "Italian", "Italiano", "it"),
    PORTUGUESE("portuguese", "🇵🇹", "البرتغالية", "Portuguese", "Português", "pt"),
    RUSSIAN("russian", "🇷🇺", "الروسية", "Russian", "Русский", "ru"),
    CHINESE("chinese", "🇨🇳", "الصينية", "Chinese (Simplified)", "简体中文", "zh", "zh-CN", "zh-CN"),
    JAPANESE("japanese", "🇯🇵", "اليابانية", "Japanese", "日本語", "ja"),
    KOREAN("korean", "🇰🇷", "الكورية", "Korean", "한국어", "ko"),
    HINDI("hindi", "🇮🇳", "الهندية", "Hindi", "हिन्दी", "hi"),
    URDU("urdu", "🇵🇰", "الأردية", "Urdu", "اردو", "ur"),
    PERSIAN("persian", "🇮🇷", "الفارسية", "Persian", "فارسی", "fa"),
    DUTCH("dutch", "🇳🇱", "الهولندية", "Dutch", "Nederlands", "nl"),
    INDONESIAN("indonesian", "🇮🇩", "الإندونيسية", "Indonesian", "Bahasa Indonesia", "id"),
    POLISH("polish", "🇵🇱", "البولندية", "Polish", "Polski", "pl"),
    SWEDISH("swedish", "🇸🇪", "السويدية", "Swedish", "Svenska", "sv"),
    GREEK("greek", "🇬🇷", "اليونانية", "Greek", "Ελληνικά", "el"),
    UKRAINIAN("ukrainian", "🇺🇦", "الأوكرانية", "Ukrainian", "Українська", "uk");

    fun matchesSearch(query: String): Boolean {
        val q = query.trim().lowercase()
        if (q.isEmpty()) return true
        return arabicName.lowercase().contains(q) ||
            englishName.lowercase().contains(q) ||
            nativeName.lowercase().contains(q) ||
            isoCode.lowercase().contains(q) ||
            rawValue.lowercase().contains(q)
    }

    fun resolvedTarget(inputText: String): TranslationLanguage {
        if (this != AUTO) return this
        return if (LanguageDetector.containsMostlyArabic(inputText)) ENGLISH else ARABIC
    }

    companion object {
        val defaultPinned: List<TranslationLanguage> = listOf(
            AUTO, ARABIC, ENGLISH, FRENCH, SPANISH, GERMAN, TURKISH
        )

        fun fromRaw(raw: String?): TranslationLanguage =
            entries.firstOrNull { it.rawValue == raw } ?: AUTO
    }
}

data class CustomPrompt(
    val id: String = java.util.UUID.randomUUID().toString(),
    val title: String,
    val instruction: String,
)

data class ChatMessage(
    val id: String = java.util.UUID.randomUUID().toString(),
    val role: Role,
    val text: String,
    val imageBase64: String? = null,
    val imageMimeType: String? = null,
) {
    enum class Role(val wireValue: String) {
        USER("user"),
        ASSISTANT("assistant"),
    }
}
