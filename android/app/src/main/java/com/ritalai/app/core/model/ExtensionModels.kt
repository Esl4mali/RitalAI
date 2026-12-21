package com.ritalai.app.core.model

data class HistoryItem(
    val id: String = java.util.UUID.randomUUID().toString(),
    val actionRaw: String,
    val inputText: String,
    val outputText: String,
    val engineLabel: String = "",
    val targetLanguageRaw: String? = null,
    val createdAtEpochMs: Long = System.currentTimeMillis(),
)

data class CustomGlossaryEntry(
    val id: String = java.util.UUID.randomUUID().toString(),
    val term: String,
    val definition: String,
    val category: String? = null,
    val example: String? = null,
)

data class ExternalExtension(
    val id: String = java.util.UUID.randomUUID().toString(),
    val name: String,
    val subtitle: String = "",
    val kind: Kind = Kind.URL_TEMPLATE,
    val endpoint: String,
    val jsonResponsePath: String? = null,
    val isEnabled: Boolean = true,
) {
    enum class Kind(val rawValue: String) {
        URL_TEMPLATE("urlTemplate"),
        JSON_API("jsonAPI");

        companion object {
            fun fromRaw(raw: String?): Kind = entries.firstOrNull { it.rawValue == raw } ?: URL_TEMPLATE
        }
    }

    companion object {
        val curatedDefaults: List<ExternalExtension> = listOf(
            ExternalExtension(
                id = "A0100000-0000-0000-0000-000000000001",
                name = "معجم المعاني",
                subtitle = "قاموس عربي / إنجليزي",
                kind = Kind.URL_TEMPLATE,
                endpoint = "https://www.almaany.com/ar/dict/ar-en/{text}/",
            ),
            ExternalExtension(
                id = "A0100000-0000-0000-0000-000000000002",
                name = "Reverso Context",
                subtitle = "أمثلة ترجمة في السياق",
                kind = Kind.URL_TEMPLATE,
                endpoint = "https://context.reverso.net/translation/english-arabic/{text}",
            ),
            ExternalExtension(
                id = "A0100000-0000-0000-0000-000000000003",
                name = "Perplexity AI",
                subtitle = "بحث ذكي فوري",
                kind = Kind.URL_TEMPLATE,
                endpoint = "https://www.perplexity.ai/search?q={text}",
            ),
        )
    }
}

data class DictionaryEntry(
    val partOfSpeech: String,
    val definitions: List<String>,
    val synonyms: List<String> = emptyList(),
    val examples: List<String> = emptyList(),
)

data class DictionaryResult(
    val word: String,
    val phonetic: String? = null,
    val audioURL: String? = null,
    val sourceName: String,
    val entries: List<DictionaryEntry> = emptyList(),
    val summaryText: String? = null,
    val externalURL: String? = null,
)

data class CurrencyConversionItem(
    val code: String,
    val formatted: String,
)

sealed interface SmartContextKind {
    data class HexColor(val hex: String, val r: Float, val g: Float, val b: Float, val hslText: String) : SmartContextKind
    data class Currency(val sourceFormatted: String, val conversions: List<CurrencyConversionItem>) : SmartContextKind
    data class UnitConversion(val sourceFormatted: String, val targetFormatted: String) : SmartContextKind
    data class MathResult(val expression: String, val result: String) : SmartContextKind
    data class FormattedJSON(val pretty: String) : SmartContextKind
}

data class SmartContextDetection(
    val title: String,
    val subtitle: String,
    val formattedResult: String,
    val kind: SmartContextKind,
)
