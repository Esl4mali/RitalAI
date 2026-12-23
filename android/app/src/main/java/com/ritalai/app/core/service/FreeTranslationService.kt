package com.ritalai.app.core.service

import com.ritalai.app.core.model.LanguageDetector
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.TranslationLanguage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.job
import kotlinx.coroutines.withContext
import okhttp3.FormBody
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.cancellation.CancellationException

sealed class FreeTranslationException(message: String) : Exception(message) {
    data object EmptyInput : FreeTranslationException("No text to translate.")
    data object InvalidURL : FreeTranslationException("Invalid translation server URL.")
    data object RateLimited : FreeTranslationException("Rate limited (HTTP 429).")
    data class HttpError(val code: Int, val detail: String = "") :
        FreeTranslationException(if (detail.isEmpty()) "HTTP $code" else "HTTP $code: $detail")
    data object InvalidResponse : FreeTranslationException("Invalid translation response.")
}

data class TranslationTextChunk(val text: String, val separatorAfter: String)

class FreeTranslationService(
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .build(),
) {
    private val jsonType = "application/json; charset=utf-8".toMediaType()
    private val userAgent = "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36"

    suspend fun translate(
        text: String,
        engine: TranslationEngine,
        target: TranslationLanguage,
        libreBaseURL: String,
    ): String = withContext(Dispatchers.IO) {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) throw FreeTranslationException.EmptyInput

        val resolvedTarget = target.resolvedTarget(trimmed)
        val detectedSource = LanguageDetector.detectSourceISO(trimmed)
        if (engine != TranslationEngine.AI_MODEL && sameLanguage(detectedSource, resolvedTarget.isoCode)) {
            return@withContext trimmed
        }

        when (engine) {
            TranslationEngine.GOOGLE_DIRECT,
            TranslationEngine.MLKIT_ON_DEVICE -> translateWithGoogle(trimmed, target)
            TranslationEngine.MY_MEMORY -> translateWithMyMemory(trimmed, target)
            TranslationEngine.LIBRE_TRANSLATE -> translateWithLibreTranslate(trimmed, target, libreBaseURL)
            TranslationEngine.AI_MODEL -> throw FreeTranslationException.InvalidResponse
        }
    }

    suspend fun translateWithGoogle(text: String, target: TranslationLanguage): String = withContext(Dispatchers.IO) {
        val resolved = target.resolvedTarget(text)
        if (sameLanguage(LanguageDetector.detectSourceISO(text), resolved.isoCode)) {
            return@withContext text.trim()
        }
        try {
            postGoogleClients5(text, resolved.googleCode)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            postGoogleGTX(text, resolved.googleCode)
        }
    }

    private suspend fun postGoogleClients5(text: String, targetCode: String): String {
        val url = "https://clients5.google.com/translate_a/t".toHttpUrlOrNull()
            ?.newBuilder()
            ?.addQueryParameter("client", "dict-chrome-ex")
            ?.addQueryParameter("sl", "auto")
            ?.addQueryParameter("tl", targetCode)
            ?.build() ?: throw FreeTranslationException.InvalidURL

        val req = Request.Builder()
            .url(url)
            .header("User-Agent", userAgent)
            .post(FormBody.Builder().add("q", text).build())
            .build()

        return executeCancellable(req) { resp ->
            if (resp.code == 429) throw FreeTranslationException.RateLimited
            if (!resp.isSuccessful) throw FreeTranslationException.HttpError(resp.code)
            val raw = resp.body?.string().orEmpty()
            parseGoogleClients5Response(raw)
        }
    }

    private suspend fun postGoogleGTX(text: String, targetCode: String): String {
        val url = "https://translate.googleapis.com/translate_a/single".toHttpUrlOrNull()
            ?.newBuilder()
            ?.addQueryParameter("client", "gtx")
            ?.addQueryParameter("sl", "auto")
            ?.addQueryParameter("tl", targetCode)
            ?.addQueryParameter("dt", "t")
            ?.build() ?: throw FreeTranslationException.InvalidURL

        val req = Request.Builder()
            .url(url)
            .header("User-Agent", userAgent)
            .post(FormBody.Builder().add("q", text).build())
            .build()

        return executeCancellable(req) { resp ->
            if (resp.code == 429) throw FreeTranslationException.RateLimited
            if (!resp.isSuccessful) throw FreeTranslationException.HttpError(resp.code)
            val raw = resp.body?.string().orEmpty()
            parseGoogleGTXResponse(raw)
        }
    }

    suspend fun translateWithMyMemory(text: String, target: TranslationLanguage): String = withContext(Dispatchers.IO) {
        val resolved = target.resolvedTarget(text)
        val dst = resolved.myMemoryCode
        val detected = LanguageDetector.detectSourceISO(text)
        if (sameLanguage(detected, dst)) {
            return@withContext text.trim()
        }
        val src = detected

        val chunks = chunkTextByBytes(text, maxBytes = 450)
        if (chunks.isEmpty()) throw FreeTranslationException.EmptyInput
        val out = StringBuilder()

        for (chunk in chunks) {
            currentCoroutineContext().ensureActive()
            val url = "https://api.mymemory.translated.net/get".toHttpUrlOrNull()
                ?.newBuilder()
                ?.addQueryParameter("q", chunk.text)
                ?.addQueryParameter("langpair", "$src|$dst")
                ?.build() ?: throw FreeTranslationException.InvalidURL

            val req = Request.Builder().url(url).get().build()
            val part = executeCancellable(req) { resp ->
                if (resp.code == 429) throw FreeTranslationException.RateLimited
                if (!resp.isSuccessful) throw FreeTranslationException.HttpError(resp.code)
                val raw = resp.body?.string().orEmpty()
                parseMyMemoryResponse(raw)
            }
            out.append(part)
            out.append(chunk.separatorAfter)
        }
        out.toString().trim()
    }

    suspend fun translateWithLibreTranslate(
        text: String,
        target: TranslationLanguage,
        baseURL: String,
    ): String = withContext(Dispatchers.IO) {
        val resolved = target.resolvedTarget(text)
        if (sameLanguage(LanguageDetector.detectSourceISO(text), resolved.isoCode)) {
            return@withContext text.trim()
        }
        val normalized = baseURL.trim().trimEnd('/')
        if (normalized.isEmpty()) throw FreeTranslationException.InvalidURL
        val url = "$normalized/translate".toHttpUrlOrNull() ?: throw FreeTranslationException.InvalidURL
        if (url.scheme != "https" && !AIRequestBuilder.isLocalDevelopmentHost(url.host)) {
            throw FreeTranslationException.InvalidURL
        }

        val payload = JSONObject()
            .put("q", text)
            .put("source", "auto")
            .put("target", resolved.isoCode)
            .put("format", "text")

        val req = Request.Builder()
            .url(url)
            .header("Content-Type", "application/json")
            .post(payload.toString().toRequestBody(jsonType))
            .build()

        executeCancellable(req) { resp ->
            if (resp.code == 429) throw FreeTranslationException.RateLimited
            val raw = resp.body?.string().orEmpty()
            if (!resp.isSuccessful) {
                val detail = try {
                    JSONObject(raw).optStringOrEmpty("error")
                } catch (_: Exception) {
                    ""
                }
                val friendlyDetail = if (resp.code == 400 &&
                    (detail.contains("api key", ignoreCase = true) || detail.contains("portal.libretranslate.com", ignoreCase = true))
                ) {
                    "$detail — استخدم خادم LibreTranslate ذاتي الاستضافة أو محرك Google Direct / Use a self-hosted LibreTranslate URL or Google Direct."
                } else detail
                throw FreeTranslationException.HttpError(resp.code, friendlyDetail)
            }
            parseLibreTranslateResponse(raw)
        }
    }

    /**
     * Executes a blocking OkHttp call while wiring coroutine cancellation to [okhttp3.Call.cancel].
     * Without this, cancelling the job left the socket/request running until timeout.
     */
    private suspend fun executeCancellable(request: Request, handler: (Response) -> String): String {
        val call = client.newCall(request)
        val handle = currentCoroutineContext().job.invokeOnCompletion { cause ->
            if (cause != null) call.cancel()
        }
        try {
            return call.execute().use { resp -> handler(resp) }
        } catch (e: IOException) {
            if (call.isCanceled()) throw CancellationException("Translation cancelled")
            throw e
        } finally {
            handle.dispose()
        }
    }

    companion object {
        private fun normalizeLanguageCode(code: String): String {
            val lower = code.trim().lowercase()
            return if (lower.startsWith("zh")) "zh" else lower
        }

        fun sameLanguage(source: String, target: String): Boolean =
            normalizeLanguageCode(source) == normalizeLanguageCode(target)

        private fun utf8Size(value: String): Int = value.toByteArray(Charsets.UTF_8).size

        private fun splitWordByBytes(word: String, maxBytes: Int): List<String> {
            val out = mutableListOf<String>()
            val sb = StringBuilder()
            var bytes = 0
            var i = 0
            while (i < word.length) {
                val cp = word.codePointAt(i)
                val piece = String(Character.toChars(cp))
                val len = utf8Size(piece)
                if (bytes + len > maxBytes && sb.isNotEmpty()) {
                    out.add(sb.toString())
                    sb.setLength(0)
                    bytes = 0
                }
                sb.append(piece)
                bytes += len
                i += Character.charCount(cp)
            }
            if (sb.isNotEmpty()) out.add(sb.toString())
            return out
        }

        /**
         * Splits text into chunks whose UTF-8 byte length never exceeds [maxBytes] (MyMemory's
         * documented request limit is 500 bytes, not characters — Arabic/CJK use 2–3 bytes per
         * character). Each chunk carries the separator that followed it so paragraphs survive
         * reassembly without injecting newlines inside a split sentence.
         */
        fun chunkTextByBytes(text: String, maxBytes: Int = 450): List<TranslationTextChunk> {
            val trimmed = text.trim()
            if (trimmed.isEmpty()) return emptyList()
            val paragraphs = trimmed.split("\n")
            val chunks = mutableListOf<TranslationTextChunk>()

            for ((pIndex, rawParagraph) in paragraphs.withIndex()) {
                val isLastParagraph = pIndex == paragraphs.lastIndex
                val words = rawParagraph.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
                if (words.isEmpty()) {
                    if (chunks.isNotEmpty()) {
                        val last = chunks.removeAt(chunks.lastIndex)
                        chunks.add(last.copy(separatorAfter = last.separatorAfter + "\n"))
                    }
                    continue
                }

                val paragraphChunks = mutableListOf<String>()
                val current = StringBuilder()
                fun flush() {
                    if (current.isNotEmpty()) {
                        paragraphChunks.add(current.toString())
                        current.setLength(0)
                    }
                }
                for (word in words) {
                    val candidate = if (current.isEmpty()) word else "$current $word"
                    if (utf8Size(candidate) <= maxBytes) {
                        current.setLength(0)
                        current.append(candidate)
                    } else {
                        flush()
                        if (utf8Size(word) <= maxBytes) {
                            current.append(word)
                        } else {
                            paragraphChunks.addAll(splitWordByBytes(word, maxBytes))
                        }
                    }
                }
                flush()

                for ((cIndex, chunkText) in paragraphChunks.withIndex()) {
                    val separator = when {
                        cIndex < paragraphChunks.lastIndex -> " "
                        !isLastParagraph -> "\n"
                        else -> ""
                    }
                    chunks.add(TranslationTextChunk(chunkText, separator))
                }
            }

            if (chunks.isNotEmpty()) {
                val last = chunks.removeAt(chunks.lastIndex)
                chunks.add(last.copy(separatorAfter = ""))
            }
            return chunks
        }

        fun parseGoogleClients5Response(raw: String): String {
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                throw FreeTranslationException.InvalidResponse
            }
            val sb = StringBuilder()
            val hasNestedArray = (0 until arr.length()).any { arr.opt(it) is JSONArray }
            if (hasNestedArray) {
                for (i in 0 until arr.length()) {
                    val item = arr.opt(i)
                    if (item is JSONArray) {
                        val first = item.optStringOrEmpty(0)
                        if (first.isNotEmpty()) sb.append(first)
                    }
                }
            } else if (arr.length() == 2 && arr.opt(0) is String && arr.opt(1) is String) {
                val second = arr.optStringOrEmpty(1)
                if (second.length in 2..5 && second.all { it.isLetter() || it == '-' }) {
                    sb.append(arr.optStringOrEmpty(0))
                } else {
                    for (i in 0 until arr.length()) sb.append(arr.optStringOrEmpty(i))
                }
            } else {
                for (i in 0 until arr.length()) {
                    val item = arr.opt(i)
                    if (item is String && !arr.isNull(i)) sb.append(item)
                }
            }
            val result = sb.toString().trim()
            if (result.isEmpty()) throw FreeTranslationException.InvalidResponse
            return result
        }

        fun parseGoogleGTXResponse(raw: String): String {
            val root = try {
                JSONArray(raw)
            } catch (_: Exception) {
                throw FreeTranslationException.InvalidResponse
            }
            val outer = root.optJSONArray(0) ?: throw FreeTranslationException.InvalidResponse
            val sb = StringBuilder()
            for (i in 0 until outer.length()) {
                val row = outer.optJSONArray(i) ?: continue
                val segment = row.optStringOrEmpty(0)
                if (segment.isNotEmpty()) sb.append(segment)
            }
            val result = sb.toString().trim()
            if (result.isEmpty()) throw FreeTranslationException.InvalidResponse
            return result
        }

        fun parseMyMemoryResponse(raw: String): String {
            val json = try {
                JSONObject(raw)
            } catch (_: Exception) {
                throw FreeTranslationException.InvalidResponse
            }
            val rawStatus = json.opt("responseStatus")
            val status = when (rawStatus) {
                is Number -> rawStatus.toInt()
                is String -> rawStatus.trim().toIntOrNull() ?: 200
                else -> 200
            }
            if (status != 200) {
                throw FreeTranslationException.HttpError(status, json.optStringOrEmpty("responseDetails"))
            }
            val translated = json.optJSONObject("responseData")?.optStringOrEmpty("translatedText")
                ?: throw FreeTranslationException.InvalidResponse
            val decoded = decodeBasicHTMLEntities(translated).trim()
            if (decoded.isEmpty()) throw FreeTranslationException.InvalidResponse
            return decoded
        }

        fun parseLibreTranslateResponse(raw: String): String {
            val json = try {
                JSONObject(raw)
            } catch (_: Exception) {
                throw FreeTranslationException.InvalidResponse
            }
            val err = json.optStringOrEmpty("error")
            if (err.isNotEmpty()) {
                val friendlyErr = if (err.contains("api key", ignoreCase = true) || err.contains("portal.libretranslate.com", ignoreCase = true)) {
                    "$err — استخدم خادم LibreTranslate ذاتي الاستضافة أو محرك Google Direct."
                } else err
                throw FreeTranslationException.HttpError(400, friendlyErr)
            }
            val translated = json.optStringOrEmpty("translatedText").trim()
            if (translated.isEmpty()) throw FreeTranslationException.InvalidResponse
            return translated
        }

        fun chunkText(text: String, maxLength: Int = 450): List<String> {
            val trimmed = text.trim()
            if (trimmed.isEmpty()) return emptyList()
            if (trimmed.length <= maxLength) return listOf(trimmed)

            val chunks = mutableListOf<String>()
            var current = ""
            for (paragraph in trimmed.split("\n")) {
                val candidate = if (current.isEmpty()) paragraph else "$current\n$paragraph"
                if (candidate.length <= maxLength) {
                    current = candidate
                    continue
                }
                if (current.isNotEmpty()) {
                    chunks.add(current)
                    current = ""
                }
                if (paragraph.length <= maxLength) {
                    current = paragraph
                } else {
                    for (word in paragraph.split(" ")) {
                        val next = if (current.isEmpty()) word else "$current $word"
                        if (next.length <= maxLength) {
                            current = next
                        } else {
                            if (current.isNotEmpty()) chunks.add(current)
                            if (word.length > maxLength) {
                                var start = 0
                                while (start < word.length) {
                                    val end = minOf(start + maxLength, word.length)
                                    chunks.add(word.substring(start, end))
                                    start = end
                                }
                                current = ""
                            } else {
                                current = word
                            }
                        }
                    }
                }
            }
            if (current.isNotEmpty()) chunks.add(current)
            return chunks
        }

        private fun decodeBasicHTMLEntities(text: String): String = text
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&#x27;", "'")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&amp;", "&")
    }
}
