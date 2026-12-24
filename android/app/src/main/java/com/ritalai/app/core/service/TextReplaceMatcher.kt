package com.ritalai.app.core.service

object TextReplaceMatcher {
    /**
     * Replaces the first occurrence of [original] in [existing]. Captured paragraphs are trimmed and may have
     * their line breaks collapsed, so if there is no exact match any run of whitespace matches any other.
     * Returns null when the text is no longer there, so the caller never overwrites unrelated content.
     */
    fun replace(existing: String, original: String, replacement: String): String? {
        val needle = original.trim()
        if (needle.isEmpty() || existing.isEmpty()) return null
        val exact = existing.indexOf(needle)
        if (exact >= 0) return existing.replaceRange(exact, exact + needle.length, replacement)

        val pattern = needle.split(Regex("\\s+")).joinToString("\\s+") { Regex.escape(it) }
        val match = Regex(pattern).find(existing) ?: return null
        return existing.replaceRange(match.range, replacement)
    }
}
