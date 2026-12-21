package com.ritalai.app.core.service

import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.CustomGlossaryEntry
import com.ritalai.app.core.model.DictionaryEntry
import com.ritalai.app.core.model.DictionaryResult
import com.ritalai.app.core.model.LanguageDetector
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import java.util.concurrent.TimeUnit

object TranslationCache {
    private const val MAX_ENTRIES = 128
    private val map = object : LinkedHashMap<String, String>(32, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, String>?): Boolean =
            size > MAX_ENTRIES
    }

    @Synchronized
    fun get(key: String): String? = map[key]

    @Synchronized
    fun put(key: String, value: String) {
        if (value.isNotBlank()) map[key] = value
    }

    @Synchronized
    fun clear() = map.clear()

    fun cacheKey(text: String, engine: String, target: String): String =
        "$engine|$target|${text.trim()}"
}

class DictionaryAndReferenceService(
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(8, TimeUnit.SECONDS)
        .readTimeout(10, TimeUnit.SECONDS)
        .build(),
) {
    suspend fun lookupDictionary(
        term: String,
        customGlossaries: List<CustomGlossaryEntry>,
        uiLanguage: AppLanguage,
    ): DictionaryResult? = withContext(Dispatchers.IO) {
        val cleaned = term.trim()
        if (cleaned.isEmpty()) return@withContext null

        lookupGlossary(cleaned, customGlossaries)?.let { return@withContext it }

        if (!LanguageDetector.containsMostlyArabic(cleaned) && cleaned.split(" ").size <= 3) {
            fetchFreeDictionaryAPI(cleaned)?.let { return@withContext it }
        }
        lookupWikipedia(cleaned, uiLanguage)
    }

    fun lookupGlossary(term: String, entries: List<CustomGlossaryEntry>): DictionaryResult? {
        val query = term.trim().lowercase()
        if (query.isEmpty()) return null
        val exact = entries.firstOrNull { it.term.trim().lowercase() == query }
            ?: if (query.length >= 3) entries.firstOrNull { it.term.trim().lowercase().startsWith(query) } else null
        return exact?.let {
            DictionaryResult(
                word = it.term,
                phonetic = it.category,
                sourceName = "Custom Glossary",
                entries = listOf(
                    DictionaryEntry(
                        partOfSpeech = it.category ?: "Term",
                        definitions = listOf(it.definition),
                        examples = it.example?.let { ex -> listOf(ex) } ?: emptyList(),
                    )
                ),
            )
        }
    }

    private fun fetchFreeDictionaryAPI(word: String): DictionaryResult? {
        val encoded = URLEncoder.encode(word.lowercase(), "UTF-8").replace("+", "%20")
        val req = Request.Builder()
            .url("https://api.dictionaryapi.dev/api/v2/entries/en/$encoded")
            .get()
            .build()
        return try {
            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return null
                val arr = JSONArray(resp.body?.string().orEmpty())
                val first = arr.optJSONObject(0) ?: return null
                val headword = first.optString("word", word)
                var phonetic = first.optString("phonetic", "").ifEmpty { null }
                var audioUrl: String? = null
                first.optJSONArray("phonetics")?.let { ph ->
                    for (i in 0 until ph.length()) {
                        val item = ph.optJSONObject(i) ?: continue
                        if (phonetic == null) phonetic = item.optString("text", "").ifEmpty { null }
                        if (audioUrl == null) audioUrl = item.optString("audio", "").ifEmpty { null }
                    }
                }
                val entries = mutableListOf<DictionaryEntry>()
                first.optJSONArray("meanings")?.let { meanings ->
                    for (i in 0 until minOf(meanings.length(), 3)) {
                        val m = meanings.optJSONObject(i) ?: continue
                        val pos = m.optString("partOfSpeech", "")
                        val defsArr = m.optJSONArray("definitions") ?: continue
                        val defs = mutableListOf<String>()
                        val examples = mutableListOf<String>()
                        for (j in 0 until minOf(defsArr.length(), 2)) {
                            val d = defsArr.optJSONObject(j) ?: continue
                            d.optString("definition", "").takeIf { it.isNotEmpty() }?.let { defs.add(it) }
                            d.optString("example", "").takeIf { it.isNotEmpty() }?.let { examples.add(it) }
                        }
                        val syns = mutableListOf<String>()
                        m.optJSONArray("synonyms")?.let { sArr ->
                            for (j in 0 until minOf(sArr.length(), 5)) {
                                sArr.optString(j).takeIf { it.isNotEmpty() }?.let { syns.add(it) }
                            }
                        }
                        if (defs.isNotEmpty()) entries.add(DictionaryEntry(pos, defs, syns, examples))
                    }
                }
                if (entries.isEmpty()) return null
                val sourceUrl = first.optJSONArray("sourceUrls")?.optString(0)?.ifEmpty { null }
                DictionaryResult(headword, phonetic, audioUrl, "Free Dictionary", entries, null, sourceUrl)
            }
        } catch (_: Exception) {
            null
        }
    }

    suspend fun lookupWikipedia(term: String, preferredLanguage: AppLanguage): DictionaryResult? =
        withContext(Dispatchers.IO) {
            val cleaned = term.trim()
            if (cleaned.isEmpty()) return@withContext null
            val primary = if (LanguageDetector.containsMostlyArabic(cleaned)) "ar" else if (preferredLanguage == AppLanguage.ARABIC) "en" else "en"
            val fallback = if (primary == "ar") "en" else "ar"
            fetchWikipediaSummary(cleaned, primary) ?: fetchWikipediaSummary(cleaned, fallback)
        }

    private fun fetchWikipediaSummary(term: String, langCode: String): DictionaryResult? {
        val slug = URLEncoder.encode(term.replace(" ", "_"), "UTF-8").replace("+", "%20")
        val req = Request.Builder()
            .url("https://$langCode.wikipedia.org/api/rest_v1/page/summary/$slug")
            .header("User-Agent", "RitalAI-Android/1.0")
            .get()
            .build()
        return try {
            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return null
                val obj = JSONObject(resp.body?.string().orEmpty())
                val extract = obj.optString("extract", "").trim()
                if (extract.isEmpty()) return null
                val title = obj.optString("title", term)
                val desc = obj.optString("description", "").ifEmpty { null }
                val pageUrl = obj.optJSONObject("content_urls")
                    ?.optJSONObject("desktop")
                    ?.optString("page", "")
                    ?.ifEmpty { null }
                DictionaryResult(
                    word = title,
                    phonetic = desc,
                    sourceName = "Wikipedia (${langCode.uppercase()})",
                    summaryText = extract,
                    externalURL = pageUrl,
                )
            }
        } catch (_: Exception) {
            null
        }
    }
}
