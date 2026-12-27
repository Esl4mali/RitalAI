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

    private fun hasAny(text: String, chars: String): Boolean =
        text.any { it in chars }

    private fun scriptOf(cp: Int): String? = when {
        !Character.isLetter(cp) -> null
        cp in 0x3040..0x30FF || cp in 0x31F0..0x31FF -> "kana"
        cp in 0x4E00..0x9FFF || cp in 0x3400..0x4DBF -> "han"
        cp in 0xAC00..0xD7AF -> "ko"
        cp in 0x0590..0x05FF -> "he"
        cp in 0x0E00..0x0E7F -> "th"
        cp in 0x0900..0x097F -> "hi"
        cp in 0x0370..0x03FF -> "el"
        cp in 0x0400..0x04FF -> "cyrillic"
        isArabicCodePoint(cp) -> "arabic"
        cp <= 0x024F || cp in 0x1E00..0x1EFF -> "latin"
        else -> null
    }

    /** The script with the most letters; CJK characters weigh more since each carries about a word. */
    private fun dominantScript(text: String): String? {
        val counts = mutableMapOf<String, Int>()
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            i += Character.charCount(cp)
            val script = scriptOf(cp) ?: continue
            // Kana and Han are counted together: Japanese mixes both.
            val key = if (script == "kana") "han" else script
            val weight = if (script == "kana" || script == "han" || script == "ko") 3 else 1
            counts[key] = (counts[key] ?: 0) + weight
            if (script == "kana") counts["hasKana"] = 1
        }
        val hasKana = counts.remove("hasKana") != null
        // On a tie the non-Latin script wins.
        val best = counts.entries.maxWithOrNull(
            compareBy<Map.Entry<String, Int>> { it.value }.thenBy { it.key != "latin" },
        )?.key
        return if (best == "han" && hasKana) "kana" else best
    }

    private fun countWords(text: String): List<String> =
        text.lowercase()
            .split(Regex("[^\\p{L}]+"))
            .filter { it.isNotEmpty() }

    private fun scoreStopwords(words: List<String>, stopwords: Set<String>): Int =
        words.count { it in stopwords }

    private val latinStopwords: Map<String, Set<String>> = mapOf(
        "fr" to setOf(
            "le", "la", "les", "des", "est", "et", "un", "une", "pour", "dans", "que", "qui",
            "sur", "avec", "pas", "plus", "vous", "nous", "sont", "mais", "comme", "tout", "cette",
            "aux", "par", "au", "du", "de", "ce", "il", "elle", "je", "tu", "ne", "se", "son", "sa",
        ),
        "es" to setOf(
            "el", "la", "los", "las", "de", "del", "que", "y", "en", "un", "una", "por", "para",
            "con", "no", "se", "su", "es", "son", "al", "lo", "como", "más", "pero", "sus", "le",
            "ya", "este", "esta", "entre", "cuando", "muy", "sin", "sobre", "también", "hola",
        ),
        "de" to setOf(
            "der", "die", "das", "und", "ist", "nicht", "ein", "eine", "mit", "für", "auf", "von",
            "zu", "den", "dem", "des", "im", "sich", "auch", "es", "werden", "aus", "er", "sie",
            "ich", "du", "wir", "ihr", "aber", "bei", "nach", "wie", "noch", "nur", "oder", "hallo",
        ),
        "tr" to setOf(
            "ve", "bir", "bu", "için", "ile", "de", "da", "ne", "çok", "daha", "gibi", "ama",
            "ben", "sen", "biz", "siz", "var", "yok", "olan", "olarak", "merhaba", "nasıl",
            "neden", "şey", "kadar", "sonra", "önce", "her", "şu", "ya", "ki", "mi", "mı",
        ),
        "pt" to setOf(
            "o", "a", "os", "as", "de", "do", "da", "dos", "das", "que", "e", "em", "um", "uma",
            "para", "com", "não", "por", "se", "na", "no", "nas", "nos", "como", "mais", "mas",
            "seu", "sua", "é", "são", "olá", "obrigado", "você", "eu", "ele", "ela",
        ),
        "it" to setOf(
            "il", "lo", "la", "i", "gli", "le", "di", "del", "della", "che", "e", "è", "un", "una",
            "per", "con", "non", "da", "in", "su", "sono", "come", "più", "ma", "anche", "questo",
            "questa", "ciao", "grazie", "io", "tu", "lui", "lei", "noi", "voi",
        ),
        "nl" to setOf(
            "de", "het", "een", "en", "van", "is", "dat", "op", "te", "voor", "met", "niet", "zijn",
            "er", "maar", "om", "ook", "als", "aan", "bij", "tot", "je", "ik", "hij", "zij", "wij",
            "jullie", "hallo", "dank", "goedemorgen", "wat", "hoe", "waarom",
        ),
        "id" to setOf(
            "yang", "dan", "di", "itu", "ini", "dengan", "untuk", "tidak", "dari", "dalam", "akan",
            "pada", "juga", "saya", "kamu", "anda", "adalah", "ke", "bisa", "ada", "atau", "tetapi",
            "apa", "bagaimana", "terima", "kasih", "selamat", "pagi", "siang", "malam",
        ),
        "pl" to setOf(
            "i", "w", "nie", "na", "z", "do", "że", "się", "jest", "to", "jak", "ale", "po", "co",
            "tak", "za", "od", "przez", "dla", "oraz", "czy", "ten", "ta", "te", "ja", "ty", "on",
            "ona", "my", "wy", "dzień", "dobry", "dziękuję", "cześć", "proszę",
        ),
        "sv" to setOf(
            "och", "i", "att", "det", "som", "en", "ett", "på", "är", "av", "för", "med", "till",
            "den", "inte", "om", "har", "de", "men", "var", "jag", "du", "han", "hon", "vi", "ni",
            "hej", "tack", "god", "morgon", "vad", "hur", "varför",
        ),
        "en" to setOf(
            "the", "and", "is", "are", "was", "were", "this", "that", "with", "for", "from",
            "have", "has", "not", "but", "you", "your", "they", "will", "would", "can", "what",
            "how", "when", "where", "which", "there", "their", "been", "about", "into", "than",
            "hello", "thanks", "thank", "good", "morning", "please", "yes", "no", "my", "name",
            "i", "am", "a", "an", "to", "of", "in", "it", "he", "we", "be",
        ),
    )

    private fun detectLatinLanguage(text: String): String {
        val lower = text.lowercase()
        val words = countWords(text)
        val scores = mutableMapOf<String, Int>()

        for ((lang, stops) in latinStopwords) {
            if (lang == "en") continue
            var score = scoreStopwords(words, stops)
            when (lang) {
                "fr" -> if (hasAny(lower, "àâçéèêëîïôùûüÿœæ")) score += 3
                "es" -> if (hasAny(lower, "ñ¿¡áéíóúü")) score += 3
                "de" -> if (hasAny(lower, "äöüß")) score += 3
                "tr" -> if (hasAny(lower, "ğışçöü")) score += 3
                "pt" -> if (hasAny(lower, "ãõçáéíóúâêôà")) score += 3
                "it" -> if (hasAny(lower, "àèéìòù")) score += 2
                "pl" -> if (hasAny(lower, "ąćęłńóśźż")) score += 4
                "sv" -> if (hasAny(lower, "åäö")) score += 2
                "nl" -> if (hasAny(lower, "ĳ")) score += 4
                "id" -> if (hasAny(lower, "é")) score += 0
            }
            if (score > 0) scores[lang] = score
        }
        val englishScore = scoreStopwords(words, latinStopwords["en"].orEmpty())
        scores["en"] = englishScore

        // Turkish dotless i / ş / ğ are highly distinctive even for a single word.
        if (hasAny(lower, "ığş")) scores["tr"] = (scores["tr"] ?: 0) + 4

        // Ties go to English.
        val best = scores.maxByOrNull { it.value }
        return if (best == null || best.value <= (scores["en"] ?: 0)) "en" else best.key
    }

    /**
     * Best-effort offline source-language detection for free engines.
     *
     * Picks the dominant Unicode script first (so Japanese kana / Persian / Urdu are not folded into
     * Arabic or Chinese), then lightweight stop-word/diacritic scoring for Latin languages.
     * Falls back to English only when no signal is found.
     */
    fun detectSourceISO(text: String): String {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return "en"

        when (dominantScript(trimmed)) {
            "kana" -> return "ja"
            "ko" -> return "ko"
            "han" -> return "zh-CN"
            "he" -> return "he"
            "th" -> return "th"
            "hi" -> return "hi"
            "el" -> return "el"
            "cyrillic" -> return if (hasAny(trimmed, "іїєґІЇЄҐ")) "uk" else "ru"
            "arabic" -> {
                // Persian uses پ چ ژ گ; Urdu uses ٹ ڈ ڑ ں ھ ہ ے ۓ.
                if (hasAny(trimmed, "ٹڈڑںھہےۓ")) return "ur"
                if (hasAny(trimmed, "پچژگ")) return "fa"
                return "ar"
            }
        }
        return detectLatinLanguage(trimmed)
    }
}
