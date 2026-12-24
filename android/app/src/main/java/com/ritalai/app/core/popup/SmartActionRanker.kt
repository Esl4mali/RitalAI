package com.ritalai.app.core.popup

import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.LanguageDetector
import com.ritalai.app.core.model.WritingAction

sealed interface SmartAction {
    /** Stable id, also used as the key for the local use counts. */
    val id: String

    data class Write(val action: WritingAction) : SmartAction {
        override val id: String get() = action.rawValue
    }

    /** Offline conversion of a colour, unit, currency, sum or JSON. */
    data object Convert : SmartAction {
        override val id: String get() = "convert"
    }
}

data class RankContext(
    val text: String,
    val uiLanguage: AppLanguage,
    /** The user's order, already without disabled tools. */
    val enabled: List<WritingAction>,
    val isEditable: Boolean = false,
    val hasConversion: Boolean = false,
    val useCounts: Map<String, Int> = emptyMap(),
)

/** Orders the popup's actions. The first three are the ones shown before "More". */
object SmartActionRanker {
    const val VISIBLE_COUNT = 3
    private const val LONG_TEXT_CHARS = 160
    private const val MAX_USAGE_BONUS = 3
    private const val USES_PER_BONUS = 4

    fun rank(context: RankContext): List<SmartAction> {
        val foreign = isForeign(context.text, context.uiLanguage)
        val long = context.text.trim().length >= LONG_TEXT_CHARS

        // Decided by the text alone; habits can never move these.
        val strong: List<WritingAction> = when {
            context.hasConversion -> emptyList()
            foreign && context.isEditable ->
                listOf(WritingAction.TRANSLATE, WritingAction.FIX_GRAMMAR, WritingAction.REWRITE)
            foreign -> listOf(WritingAction.TRANSLATE)
            context.isEditable ->
                listOf(WritingAction.FIX_GRAMMAR, WritingAction.REWRITE, WritingAction.TRANSLATE)
            long -> listOf(WritingAction.SUMMARIZE)
            else -> emptyList()
        }.filter { it in context.enabled }

        // Correcting text the user can't edit is rarely useful, so reading tools follow a strong signal.
        val readOnlySignal = !context.isEditable && (context.hasConversion || foreign || long)
        val hints = if (readOnlySignal) {
            listOf(WritingAction.TRANSLATE, WritingAction.SUMMARIZE, WritingAction.EXPLAIN)
        } else {
            emptyList()
        }

        val rest = (hints.filter { it in context.enabled } + context.enabled).distinct().filterNot { it in strong }
        val ordered = rest.withIndex()
            .sortedBy { (index, action) -> index - usageBonus(context.useCounts[action.rawValue] ?: 0) }
            .map { it.value }

        return buildList {
            if (context.hasConversion) add(SmartAction.Convert)
            (strong + ordered).forEach { add(SmartAction.Write(it)) }
        }
    }

    /** Frequent tools climb a few places at most. */
    private fun usageBonus(count: Int): Int = (count / USES_PER_BONUS).coerceIn(0, MAX_USAGE_BONUS)

    fun isForeign(text: String, uiLanguage: AppLanguage): Boolean {
        if (text.none { it.isLetter() }) return false
        val detected = LanguageDetector.detectSourceISO(text)
        return when (uiLanguage) {
            // One foreign word inside an Arabic sentence doesn't make the sentence foreign.
            AppLanguage.ARABIC -> detected == "fa" || detected == "ur" || !LanguageDetector.containsMostlyArabic(text)
            AppLanguage.ENGLISH -> detected != "en"
        }
    }
}

/** Counts only: no text, no time, nothing that leaves the device. */
object ActionUsage {
    private const val MAX_COUNT = 40

    fun record(counts: Map<String, Int>, id: String): Map<String, Int> {
        val next = counts + (id to (counts[id] ?: 0) + 1)
        // Halving keeps old habits from outweighing new ones for ever.
        return if (next.getValue(id) <= MAX_COUNT) next else next.mapValues { it.value / 2 }.filterValues { it > 0 }
    }
}
