package com.ritalai.app.core.service

import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.CustomGlossaryEntry
import com.ritalai.app.core.model.DictionaryEntry
import com.ritalai.app.core.model.DictionaryResult
import com.ritalai.app.core.model.ExternalExtension
import com.ritalai.app.core.model.LanguageDetector
import com.ritalai.app.data.GlossaryAndExtensionStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.job
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.URLEncoder
import java.util.concurrent.TimeUnit
import kotlin.coroutines.cancellation.CancellationException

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

    fun cacheKey(text: String, engine: String, target: String, libreBaseURL: String? = null): String {
        val base = "$engine|$target|${text.trim()}"
        return if (libreBaseURL.isNullOrBlank()) base else "$base|$libreBaseURL"
    }
}

class GlossaryParserException(message: String) : Exception(message)

object GlossaryParser {
    fun parse(content: String, extension: String): List<CustomGlossaryEntry> {
        val ext = extension.trim().lowercase().removePrefix(".")
        val trimmed = content.trim()
        if (trimmed.isEmpty()) throw GlossaryParserException("File contains no valid glossary entries.")

        return when (ext) {
            "json" -> parseJson(trimmed)
            "csv" -> parseDelimited(trimmed, ',')
            "tsv" -> parseDelimited(trimmed, '\t')
            else -> throw GlossaryParserException("Unsupported format. Use JSON, CSV, or TSV.")
        }
    }

    private fun parseJson(text: String): List<CustomGlossaryEntry> {
        val arr = try {
            JSONArray(text)
        } catch (_: Exception) {
            throw GlossaryParserException("Invalid JSON glossary array.")
        }
        val out = mutableListOf<CustomGlossaryEntry>()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val term = obj.optStringOrEmpty("term").trim()
            val def = obj.optStringOrEmpty("definition").trim()
            if (term.isEmpty() || def.isEmpty()) continue
            val cat = obj.optStringOrEmpty("category").trim().ifEmpty { null }
            val ex = obj.optStringOrEmpty("example").trim().ifEmpty { null }
            val id = obj.optStringOrEmpty("id").trim().ifEmpty { java.util.UUID.randomUUID().toString() }
            out.add(CustomGlossaryEntry(id = id, term = term, definition = def, category = cat, example = ex))
        }
        if (out.isEmpty()) throw GlossaryParserException("File contains no valid glossary entries.")
        return out
    }

    private fun parseDelimited(text: String, delimiter: Char): List<CustomGlossaryEntry> {
        val records = parseRecords(text, delimiter)
        val out = mutableListOf<CustomGlossaryEntry>()
        records.forEachIndexed { idx, cols ->
            if (cols.size < 2) return@forEachIndexed
            val term = cols[0].trim()
            val def = cols[1].trim()
            if (idx == 0 && term.equals("term", ignoreCase = true) && def.lowercase().startsWith("def")) {
                return@forEachIndexed
            }
            if (term.isEmpty() || def.isEmpty()) return@forEachIndexed
            val cat = cols.getOrNull(2)?.trim()?.ifEmpty { null }
            val ex = cols.getOrNull(3)?.trim()?.ifEmpty { null }
            out.add(CustomGlossaryEntry(term = term, definition = def, category = cat, example = ex))
        }
        if (out.isEmpty()) throw GlossaryParserException("File contains no valid glossary entries.")
        return out
    }

    /** RFC-4180 record parser supporting quoted fields with embedded newlines and doubled quotes. */
    private fun parseRecords(text: String, delimiter: Char): List<List<String>> {
        val records = mutableListOf<List<String>>()
        var row = mutableListOf<String>()
        val field = StringBuilder()
        var inQuotes = false
        var i = 0

        fun finishField() {
            row.add(field.toString())
            field.setLength(0)
        }

        fun finishRow() {
            finishField()
            if (row.any { it.isNotBlank() }) {
                records.add(row)
            }
            row = mutableListOf()
        }

        while (i < text.length) {
            val ch = text[i]
            if (inQuotes) {
                if (ch == '"') {
                    if (i + 1 < text.length && text[i + 1] == '"') {
                        field.append('"')
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                    }
                } else if (ch == '\r') {
                    if (i + 1 < text.length && text[i + 1] == '\n') {
                        field.append('\n')
                        i += 2
                        continue
                    }
                    field.append('\n')
                } else {
                    field.append(ch)
                }
            } else {
                when (ch) {
                    '"' -> if (field.isEmpty()) inQuotes = true else field.append(ch)
                    delimiter -> finishField()
                    '\r' -> {
                        finishRow()
                        if (i + 1 < text.length && text[i + 1] == '\n') i++
                    }
                    '\n' -> finishRow()
                    else -> field.append(ch)
                }
            }
            i++
        }
        if (field.isNotEmpty() || row.isNotEmpty()) {
            finishRow()
        }
        return records
    }

    fun splitDelimited(line: String, delimiter: Char): List<String> {
        val result = mutableListOf<String>()
        val current = StringBuilder()
        var inQuotes = false
        var i = 0
        while (i < line.length) {
            val ch = line[i]
            if (ch == '"') {
                if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
                    current.append('"')
                    i++
                } else {
                    inQuotes = !inQuotes
                }
            } else if (ch == delimiter && !inQuotes) {
                result.add(current.toString())
                current.setLength(0)
            } else {
                current.append(ch)
            }
            i++
        }
        result.add(current.toString())
        return result
    }

    fun exportCsv(entries: List<CustomGlossaryEntry>): String {
        val sb = StringBuilder("term,definition,category,example\n")
        for (e in entries) {
            sb.append(csvEscape(e.term)).append(',')
                .append(csvEscape(e.definition)).append(',')
                .append(csvEscape(e.category.orEmpty())).append(',')
                .append(csvEscape(e.example.orEmpty())).append('\n')
        }
        return sb.toString()
    }

    fun exportJson(entries: List<CustomGlossaryEntry>): String {
        val arr = JSONArray()
        for (e in entries) {
            arr.put(
                JSONObject()
                    .put("id", e.id)
                    .put("term", e.term)
                    .put("definition", e.definition)
                    .put("category", e.category ?: "")
                    .put("example", e.example ?: "")
            )
        }
        return arr.toString(2)
    }

    private fun csvEscape(value: String): String =
        if (value.contains(',') || value.contains('"') || value.contains('\n') || value.contains('\r')) {
            "\"${value.replace("\"", "\"\"")}\""
        } else value

    fun lookup(term: String, entries: List<CustomGlossaryEntry>): DictionaryResult? {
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
}

class DictionaryAndReferenceService(
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(8, TimeUnit.SECONDS)
        .readTimeout(12, TimeUnit.SECONDS)
        .build(),
) {
    private val jsonType = "application/json; charset=utf-8".toMediaType()

    suspend fun lookupDictionary(
        term: String,
        customGlossaries: List<CustomGlossaryEntry>,
        uiLanguage: AppLanguage,
    ): DictionaryResult? = withContext(Dispatchers.IO) {
        val cleaned = term.trim()
        if (cleaned.isEmpty()) return@withContext null

        GlossaryParser.lookup(cleaned, customGlossaries)?.let { return@withContext it }

        if (!LanguageDetector.containsMostlyArabic(cleaned) && cleaned.split(" ").size <= 3) {
            fetchFreeDictionaryAPI(cleaned)?.let { return@withContext it }
        }
        lookupWikipedia(cleaned, uiLanguage)
    }

    fun lookupGlossary(term: String, entries: List<CustomGlossaryEntry>): DictionaryResult? =
        GlossaryParser.lookup(term, entries)

    private suspend fun <T> executeCancellable(request: Request, handler: (Response) -> T): T {
        val call = client.newCall(request)
        val handle = currentCoroutineContext().job.invokeOnCompletion { cause ->
            if (cause != null) call.cancel()
        }
        try {
            return call.execute().use(handler)
        } catch (e: IOException) {
            if (call.isCanceled()) throw CancellationException("Reference request cancelled")
            throw e
        } finally {
            handle.dispose()
        }
    }

    private suspend fun fetchFreeDictionaryAPI(word: String): DictionaryResult? {
        val encoded = URLEncoder.encode(word.lowercase(), "UTF-8").replace("+", "%20")
        val req = Request.Builder()
            .url("https://api.dictionaryapi.dev/api/v2/entries/en/$encoded")
            .get()
            .build()
        return try {
            executeCancellable(req) { resp ->
                if (!resp.isSuccessful) return@executeCancellable null
                val arr = JSONArray(resp.body?.string().orEmpty())
                val first = arr.optJSONObject(0) ?: return@executeCancellable null
                val headword = first.optStringOrEmpty("word", word)
                var phonetic = first.optStringOrEmpty("phonetic").ifEmpty { null }
                var audioUrl: String? = null
                first.optJSONArray("phonetics")?.let { ph ->
                    for (i in 0 until ph.length()) {
                        val item = ph.optJSONObject(i) ?: continue
                        if (phonetic == null) phonetic = item.optStringOrEmpty("text").ifEmpty { null }
                        if (audioUrl == null) audioUrl = item.optStringOrEmpty("audio").ifEmpty { null }
                    }
                }
                val entries = mutableListOf<DictionaryEntry>()
                first.optJSONArray("meanings")?.let { meanings ->
                    for (i in 0 until minOf(meanings.length(), 3)) {
                        val m = meanings.optJSONObject(i) ?: continue
                        val pos = m.optStringOrEmpty("partOfSpeech")
                        val defsArr = m.optJSONArray("definitions") ?: continue
                        val defs = mutableListOf<String>()
                        val examples = mutableListOf<String>()
                        for (j in 0 until minOf(defsArr.length(), 2)) {
                            val d = defsArr.optJSONObject(j) ?: continue
                            d.optStringOrEmpty("definition").takeIf { it.isNotEmpty() }?.let { defs.add(it) }
                            d.optStringOrEmpty("example").takeIf { it.isNotEmpty() }?.let { examples.add(it) }
                        }
                        val syns = mutableListOf<String>()
                        m.optJSONArray("synonyms")?.let { sArr ->
                            for (j in 0 until minOf(sArr.length(), 5)) {
                                sArr.optStringOrEmpty(j).takeIf { it.isNotEmpty() }?.let { syns.add(it) }
                            }
                        }
                        if (defs.isNotEmpty()) entries.add(DictionaryEntry(pos, defs, syns, examples))
                    }
                }
                if (entries.isEmpty()) return@executeCancellable null
                val sourceUrl = first.optJSONArray("sourceUrls")?.optStringOrEmpty(0)?.ifEmpty { null }
                DictionaryResult(headword, phonetic, audioUrl, "Free Dictionary", entries, null, sourceUrl)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }

    suspend fun lookupWikipedia(term: String, preferredLanguage: AppLanguage): DictionaryResult? =
        withContext(Dispatchers.IO) {
            val cleaned = term.trim()
            if (cleaned.isEmpty()) return@withContext null
            val primary = if (LanguageDetector.containsMostlyArabic(cleaned)) "ar" else "en"
            val fallback = if (primary == "ar") "en" else "ar"
            fetchWikipediaSummary(cleaned, primary) ?: fetchWikipediaSummary(cleaned, fallback)
        }

    private suspend fun fetchWikipediaSummary(term: String, langCode: String): DictionaryResult? {
        val slug = URLEncoder.encode(term.replace(" ", "_"), "UTF-8").replace("+", "%20")
        val req = Request.Builder()
            .url("https://$langCode.wikipedia.org/api/rest_v1/page/summary/$slug")
            .header("User-Agent", "RitalAI-Android/1.0")
            .get()
            .build()
        return try {
            executeCancellable(req) { resp ->
                if (!resp.isSuccessful) return@executeCancellable null
                val obj = JSONObject(resp.body?.string().orEmpty())
                val extract = obj.optStringOrEmpty("extract").trim()
                if (extract.isEmpty()) return@executeCancellable null
                val title = obj.optStringOrEmpty("title", term)
                val desc = obj.optStringOrEmpty("description").ifEmpty { null }
                val pageUrl = obj.optJSONObject("content_urls")
                    ?.optJSONObject("desktop")
                    ?.optStringOrEmpty("page")
                    ?.ifEmpty { null }
                DictionaryResult(
                    word = title,
                    phonetic = desc,
                    sourceName = "Wikipedia (${langCode.uppercase()})",
                    summaryText = extract,
                    externalURL = pageUrl,
                )
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }

    suspend fun executeJSONAPIExtension(ext: ExternalExtension, text: String): String =
        withContext(Dispatchers.IO) {
            if (!GlossaryAndExtensionStore.isSafeExtensionEndpoint(ext.endpoint)) {
                throw IllegalArgumentException("Blocked unsafe extension endpoint")
            }
            val trimmed = text.trim()
            val req = if (ext.endpoint.contains("{text}")) {
                val url = formatExtensionUrl(ext, trimmed)
                if (!GlossaryAndExtensionStore.isSafeExtensionEndpoint(url)) {
                    throw IllegalArgumentException("Blocked unsafe extension endpoint")
                }
                Request.Builder().url(url).get().build()
            } else {
                val payload = JSONObject().put("text", trimmed).toString()
                Request.Builder()
                    .url(ext.endpoint)
                    .header("Content-Type", "application/json")
                    .post(payload.toRequestBody(jsonType))
                    .build()
            }

            executeCancellable(req) { resp ->
                if (!resp.isSuccessful) {
                    throw RuntimeException("HTTP ${resp.code}")
                }
                val source = resp.body?.source() ?: throw RuntimeException("Empty response")
                if (source.request(MAX_EXTENSION_RESPONSE_BYTES + 1L)) {
                    throw RuntimeException("Extension response exceeded 512 KB limit")
                }
                val raw = source.readUtf8()
                val path = ext.jsonResponsePath?.trim().orEmpty()
                if (path.isNotEmpty()) {
                    extractJSONPath(path, raw)?.let { return@executeCancellable it }
                }
                try {
                    if (raw.trimStart().startsWith("[")) JSONArray(raw).toString(2)
                    else JSONObject(raw).toString(2)
                } catch (_: Exception) {
                    raw
                }
            }
        }

    companion object {
        private const val MAX_EXTENSION_RESPONSE_BYTES = 512L * 1024L

        fun extractJSONPath(path: String, rawJson: String): String? {
            val trimmed = rawJson.trim()
            var current: Any? = try {
                when {
                    trimmed.startsWith("[") -> JSONArray(trimmed)
                    trimmed.startsWith("{") -> JSONObject(trimmed)
                    else -> return null
                }
            } catch (_: Exception) {
                return null
            }

            val parts = path.split(".").map { it.trim() }.filter { it.isNotEmpty() }
            for (part in parts) {
                current = when (current) {
                    is JSONObject -> if (current.has(part)) current.opt(part) else return null
                    is JSONArray -> {
                        val idx = part.toIntOrNull() ?: return null
                        if (idx in 0 until current.length()) current.opt(idx) else return null
                    }
                    else -> return null
                }
            }
            return when (current) {
                null, JSONObject.NULL -> null
                is String -> current
                is JSONObject -> current.toString(2)
                is JSONArray -> current.toString(2)
                else -> current.toString()
            }
        }

        fun formatExtensionUrl(ext: ExternalExtension, text: String): String {
            val encoded = URLEncoder.encode(text.trim(), "UTF-8").replace("+", "%20")
            return ext.endpoint.replace("{text}", encoded)
        }
    }
}
