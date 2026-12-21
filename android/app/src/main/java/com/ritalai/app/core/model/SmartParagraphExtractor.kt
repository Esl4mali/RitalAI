package com.ritalai.app.core.model

import kotlin.math.ceil

/**
 * Pure Kotlin helpers for smart drag-and-drop paragraph extraction and edge-dock math.
 */
object SmartParagraphExtractor {
    fun isPointInEdgeDockZone(x: Float, screenWidth: Float, edgeMarginPx: Float): Boolean {
        if (screenWidth <= 0f) return true
        val clampedMargin = edgeMarginPx.coerceAtLeast(0f).coerceAtMost(screenWidth * 0.25f)
        return x <= clampedMargin || x >= screenWidth - clampedMargin
    }

    fun normalizeText(raw: String?): String {
        if (raw.isNullOrBlank()) return ""
        return raw
            .replace("\r\n", "\n")
            .replace('\r', '\n')
            .replace(Regex("[ \t]+\\n"), "\n")
            .replace(Regex("\\n{3,}"), "\n\n")
            .trim()
    }

    fun isMeaningfulText(raw: String?): Boolean {
        val cleaned = normalizeText(raw)
        if (cleaned.length < 2) return false
        return cleaned.any { it.isLetterOrDigit() }
    }

    /**
     * Extracts the most relevant paragraph from [fullText] given a normalized vertical drop
     * position [relativeY] in `0f..1f` inside the node's screen bounds.
     */
    fun extractParagraph(fullText: String, relativeY: Float = 0.5f, maxChars: Int = 2500): String {
        val normalized = normalizeText(fullText)
        if (normalized.isEmpty()) return ""

        val paragraphs = normalized
            .split(Regex("\\n\\s*\\n+"))
            .map { it.trim() }
            .filter { it.isNotEmpty() }

        if (paragraphs.isEmpty()) return ""
        if (paragraphs.size == 1) {
            return clampLength(paragraphs[0], maxChars)
        }

        // Estimate rendered visual height of each paragraph by line breaks + soft wraps.
        val weights = paragraphs.map { p ->
            val lines = p.split('\n').sumOf { line ->
                maxOf(1, ceil(line.length / 46.0).toInt())
            }
            lines.toDouble()
        }
        val total = weights.sum().coerceAtLeast(1.0)
        val target = relativeY.coerceIn(0f, 1f).toDouble() * total

        var cumulative = 0.0
        for (i in paragraphs.indices) {
            cumulative += weights[i]
            if (target <= cumulative || i == paragraphs.lastIndex) {
                return clampLength(paragraphs[i], maxChars)
            }
        }
        return clampLength(paragraphs.first(), maxChars)
    }

    private fun clampLength(text: String, maxChars: Int): String {
        if (text.length <= maxChars) return text
        val slice = text.substring(0, maxChars)
        val breakIdx = slice.lastIndexOfAny(charArrayOf('.', '!', '?', '؟', '\n', ' '))
        return if (breakIdx > maxChars / 2) slice.substring(0, breakIdx).trim() else slice.trim()
    }
}
