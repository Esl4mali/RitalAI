package com.ritalai.app.core.model

enum class AppLanguage(val rawValue: String, val displayName: String) {
    ARABIC("ar", "العربية"),
    ENGLISH("en", "English");

    companion object {
        fun fromRaw(raw: String?): AppLanguage = entries.firstOrNull { it.rawValue == raw } ?: ARABIC
    }
}

enum class TextDirection {
    RTL,
    LTR,
}

object LanguageDetector {
    private fun isArabicCodePoint(v: Int): Boolean =
        v in 0x0600..0x06FF ||
            v in 0x0750..0x077F ||
            v in 0x08A0..0x08FF ||
            v in 0xFB50..0xFDFF ||
            v in 0xFE70..0xFEFF

    private fun isLatinCodePoint(v: Int): Boolean =
        v in 0x0041..0x005A || v in 0x0061..0x007A

    fun containsMostlyArabic(text: String): Boolean {
        var arabicCount = 0
        var latinCount = 0
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            if (isArabicCodePoint(cp)) arabicCount++
            else if (isLatinCodePoint(cp)) latinCount++
            i += Character.charCount(cp)
        }
        return arabicCount > 0 && arabicCount >= latinCount
    }

    fun writingDirection(text: String, fallback: AppLanguage): TextDirection {
        var rtlCount = 0
        var ltrCount = 0
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            if (isArabicCodePoint(cp)) rtlCount++
            else if (isLatinCodePoint(cp)) ltrCount++
            i += Character.charCount(cp)
        }
        if (rtlCount == 0 && ltrCount == 0) {
            return if (fallback == AppLanguage.ARABIC) TextDirection.RTL else TextDirection.LTR
        }
        return if (rtlCount >= ltrCount) TextDirection.RTL else TextDirection.LTR
    }

    fun detectSourceISO(text: String): String {
        if (containsMostlyArabic(text)) return "ar"
        if (text.any { it.code in 0x0400..0x04FF }) return "ru"
        if (text.any { it.code in 0x4E00..0x9FFF }) return "zh-CN"
        if (text.any { it.code in 0x3040..0x30FF }) return "ja"
        if (text.any { it.code in 0xAC00..0xD7AF }) return "ko"
        if (text.any { it.code in 0x0900..0x097F }) return "hi"
        if (text.any { it.code in 0x0370..0x03FF }) return "el"
        return "en"
    }
}
