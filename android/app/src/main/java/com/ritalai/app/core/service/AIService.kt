package com.ritalai.app.core.service

import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.AutoEntry
import com.ritalai.app.core.model.ChatMessage
import com.ritalai.app.core.model.ModelCatalog
import com.ritalai.app.core.model.ModelCatalogs
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.coroutines.cancellation.CancellationException

data class ConnectionTestResult(val model: String, val elapsedMs: Long)

/**
 * Streams answers from every provider. Each request belongs to the coroutine that collects it:
 * cancelling that coroutine closes its connection and never touches another screen's request.
 */
class AIService(
    private val client: OkHttpClient = defaultClient(),
    private val fallback: AutoFallback = AutoFallback(),
    private val catalog: () -> ModelCatalog = { ModelCatalogs.current },
) {
    /** A local server may stay silent while it loads the model; the guard in [runStream] limits the rest. */
    private val patientClient by lazy {
        client.newBuilder().readTimeout(LOCAL_FIRST_TOKEN_MS, TimeUnit.MILLISECONDS).build()
    }

    private class StreamSpec(
        val provider: AIProvider,
        val model: String,
        val apiKey: String,
        val baseURL: String,
        val systemPrompt: String,
        val messages: List<ChatMessage>,
        val isFastTask: Boolean,
        val reasoningEffort: String? = null,
    )

    fun stream(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
        systemPrompt: String,
        messages: List<ChatMessage>,
        isFastTask: Boolean = false,
        freeSourceConsent: Boolean = false,
        /** Pins the free source to one model; blank tries them in turn. */
        freeModel: String = "",
        onModelResolved: (String) -> Unit = {},
    ): Flow<String> = flow {
        if (provider == AIProvider.AUTO) {
            streamAuto(systemPrompt, messages, isFastTask, freeSourceConsent, freeModel, onModelResolved) { emit(it) }
        } else {
            onModelResolved(model)
            var shown = false
            val spec = StreamSpec(provider, model, apiKey, baseURL, systemPrompt, messages, isFastTask)
            openStream(spec, { firstTokenLimitMs(provider, baseURL) }) { text ->
                if (text != null) {
                    shown = true
                    emit(text)
                }
                true
            }
            if (!shown) throw AIServiceException("The model returned an empty response.")
        }
    }.flowOn(Dispatchers.IO)

    private suspend fun streamAuto(
        systemPrompt: String,
        messages: List<ChatMessage>,
        isFastTask: Boolean,
        freeSourceConsent: Boolean,
        freeModel: String,
        onModelResolved: (String) -> Unit,
        onDelta: suspend (String) -> Unit,
    ) {
        requireConsent(freeSourceConsent)
        if (messages.any { !it.imageBase64.isNullOrEmpty() }) {
            throw AIServiceException("The free source accepts text only.", AIErrorKind.IMAGE_UNSUPPORTED)
        }
        val failures = mutableListOf<AIServiceException>()
        val rejected = mutableListOf<AutoEntry>()
        val all = catalog().auto
        // A pinned model the catalogue no longer lists falls back to the whole list.
        val entries = all.filter { it.model == freeModel }.ifEmpty { all }
        for (entry in fallback.candidates(entries)) {
            var shown = false
            try {
                openStream(
                    entry.toSpec(systemPrompt, messages, isFastTask),
                    firstTokenMs = { AUTO_FIRST_TOKEN_MS },
                    requireVisibleContent = true,
                ) { text ->
                    if (text != null) {
                        if (!shown) {
                            shown = true
                            fallback.recordRejectedByEntry(rejected)
                            onModelResolved(entry.model)
                        }
                        onDelta(text)
                    }
                    true
                }
                if (shown) return
                fallback.recordFailure(entry, 0)
                failures += AIServiceException("The model returned an empty response.")
            } catch (e: AIServiceException) {
                if (shown) throw e
                failures += e
                if (e.statusCode == 400) rejected += entry
                if (!registerAutoFailure(entry, e)) break
            }
        }
        throw autoFailure(failures)
    }

    /** Returns true when the next entry should be tried. */
    private fun registerAutoFailure(entry: AutoEntry, error: AIServiceException): Boolean {
        fallback.recordFailure(entry, error.statusCode, error.retryAfterSeconds)
        return AutoFallback.shouldTryNext(error.statusCode)
    }

    private fun autoFailure(failures: List<AIServiceException>): AIServiceException = AIServiceException(
        message = failures.lastOrNull()?.message ?: "No free source can be tried right now.",
        kind = if (failures.isEmpty() && fallback.allSkippedForSession(catalog().auto)) {
            AIErrorKind.FREE_UNAVAILABLE
        } else {
            AutoFallback.summarize(failures.map { it.kind })
        },
    )

    private fun requireConsent(granted: Boolean) {
        if (!granted) throw AIServiceException("Free source not approved yet.", AIErrorKind.CONSENT_REQUIRED)
    }

    private fun AutoEntry.toSpec(systemPrompt: String, messages: List<ChatMessage>, isFastTask: Boolean) = StreamSpec(
        provider = AIProvider.AUTO,
        model = model,
        apiKey = "",
        baseURL = source.baseURL,
        systemPrompt = systemPrompt,
        messages = messages,
        isFastTask = isFastTask,
        reasoningEffort = reasoningEffort,
    )

    /**
     * Sends one tiny streaming request and stops at the first sign of life. The whole test, including the
     * retry with the provider's default model, is limited to [TEST_LIMIT_MS].
     */
    suspend fun testConnection(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
        freeSourceConsent: Boolean = false,
    ): ConnectionTestResult = withContext(Dispatchers.IO) {
        val startedAt = System.nanoTime()
        val elapsed = { (System.nanoTime() - startedAt) / 1_000_000L }
        val remaining = { (TEST_LIMIT_MS - elapsed()).coerceAtLeast(1L) }
        val messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = "Reply with OK."))

        if (provider == AIProvider.AUTO) {
            requireConsent(freeSourceConsent)
            val failures = mutableListOf<AIServiceException>()
            val rejected = mutableListOf<AutoEntry>()
            for (entry in fallback.candidates(catalog().auto)) {
                if (elapsed() >= TEST_LIMIT_MS) break
                try {
                    probe(entry.toSpec("", messages, isFastTask = true), remaining)
                    fallback.recordRejectedByEntry(rejected)
                    return@withContext ConnectionTestResult(entry.model, elapsed().coerceAtLeast(1L))
                } catch (e: AIServiceException) {
                    failures += e
                    if (e.statusCode == 400) rejected += entry
                    if (!registerAutoFailure(entry, e)) break
                }
            }
            throw autoFailure(failures)
        }

        val spec = StreamSpec(provider, model, apiKey, baseURL, "", messages, isFastTask = true)
        try {
            probe(spec, remaining)
            ConnectionTestResult(model, elapsed().coerceAtLeast(1L))
        } catch (e: AIServiceException) {
            val replacement = catalog().defaultModel(provider)
            if (e.kind != AIErrorKind.MODEL_UNAVAILABLE || replacement.isEmpty() || replacement == model) throw e
            probe(StreamSpec(provider, replacement, apiKey, baseURL, "", messages, isFastTask = true), remaining)
            ConnectionTestResult(replacement, elapsed().coerceAtLeast(1L))
        }
    }

    private suspend fun probe(spec: StreamSpec, limitMs: () -> Long) {
        var alive = false
        openStream(spec, limitMs) {
            alive = true
            false
        }
        if (!alive) throw AIServiceException("The model returned an empty response.")
    }

    /**
     * [onToken] gets the text, or null for a reasoning token, and returns false to stop early.
     * If the provider rejects an optional speed parameter, the request is repeated once without them.
     */
    private suspend fun openStream(
        spec: StreamSpec,
        firstTokenMs: () -> Long,
        requireVisibleContent: Boolean = false,
        onToken: suspend (String?) -> Boolean,
    ) {
        var sawToken = false
        val tracking: suspend (String?) -> Boolean = { text ->
            sawToken = true
            onToken(text)
        }
        try {
            runStream(spec, buildRequest(spec, omitTuning = false), firstTokenMs(), requireVisibleContent, tracking)
        } catch (e: AIServiceException) {
            val sentTuning = spec.isFastTask || spec.reasoningEffort != null
            val message = e.message.orEmpty()
            val rejectedTuning = e.statusCode == 400 && (
                AIErrorClassifier.namesTuningParameter(message) ||
                    (spec.provider == AIProvider.GEMINI && "invalid argument" in message.lowercase())
                )
            if (sawToken || !sentTuning || !rejectedTuning) throw e
            runStream(spec, buildRequest(spec, omitTuning = true), firstTokenMs(), requireVisibleContent, tracking)
        }
    }

    private fun buildRequest(spec: StreamSpec, omitTuning: Boolean): Request = try {
        AIRequestBuilder.makeStreamingRequest(
            provider = spec.provider,
            model = spec.model,
            apiKey = spec.apiKey,
            baseURL = spec.baseURL,
            systemPrompt = spec.systemPrompt,
            messages = spec.messages,
            stream = true,
            isFastTask = spec.isFastTask,
            reasoningEffort = spec.reasoningEffort,
            omitTuning = omitTuning,
        )
    } catch (e: AIRequestException.MissingAPIKey) {
        throw AIServiceException(e.message.orEmpty(), AIErrorKind.MISSING_KEY)
    } catch (e: AIRequestException) {
        throw AIServiceException(e.message.orEmpty())
    } catch (_: IllegalArgumentException) {
        // OkHttp puts the header value (the key) into this message, so it must not be passed on.
        throw AIServiceException("The key contains characters that are not allowed.", AIErrorKind.BAD_KEY)
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    private suspend fun runStream(
        spec: StreamSpec,
        request: Request,
        firstTokenMs: Long,
        requireVisibleContent: Boolean,
        onToken: suspend (String?) -> Boolean,
    ): Unit = coroutineScope {
        val call = (if (firstTokenMs > IDLE_MS) patientClient else client).newCall(request)
        val now = { System.nanoTime() / 1_000_000L }
        val startedAt = now()
        val lastLineAt = AtomicLong(startedAt)
        val gotToken = AtomicBoolean(false)
        val gotContent = AtomicBoolean(false)
        val timedOut = AtomicBoolean(false)
        // OkHttp blocks its thread, so a sibling coroutine enforces the time limits and closes the
        // connection as soon as the caller is cancelled. UNDISPATCHED guarantees the finally block is armed.
        val guard = launch(start = CoroutineStart.UNDISPATCHED) {
            try {
                while (true) {
                    val started = if (requireVisibleContent) gotContent.get() else gotToken.get()
                    val deadline = if (started) lastLineAt.get() + IDLE_MS else startedAt + firstTokenMs
                    val left = deadline - now()
                    if (left <= 0) {
                        timedOut.set(true)
                        break
                    }
                    delay(minOf(left, IDLE_MS))
                }
            } finally {
                call.cancel()
            }
        }
        try {
            call.execute().use { response ->
                if (!response.isSuccessful) {
                    val raw = response.body?.string().orEmpty()
                    throw AIServiceException(
                        message = SSEParser.extractErrorMessage(raw, response.code),
                        kind = AIErrorClassifier.classifyHttp(response.code, raw, spec.model),
                        statusCode = response.code,
                        retryAfterSeconds = parseRetryAfterSeconds(response.header("Retry-After")),
                    )
                }
                val source = response.body?.source() ?: throw AIServiceException("Empty response body.")
                while (true) {
                    currentCoroutineContext().ensureActive()
                    val line = source.readUtf8Line() ?: break
                    lastLineAt.set(now())
                    val keepGoing = when (val parsed = SSEParser.parseLine(line, spec.provider.sseStyle)) {
                        is SSEParseResult.Delta -> {
                            gotToken.set(true)
                            gotContent.set(true)
                            onToken(parsed.text)
                        }
                        SSEParseResult.Reasoning -> {
                            gotToken.set(true)
                            onToken(null)
                        }
                        SSEParseResult.Done -> false
                        SSEParseResult.Ignore -> true
                        is SSEParseResult.Error -> {
                            val errKind = if (parsed.code != 0) {
                                AIErrorClassifier.classifyHttp(parsed.code, parsed.message, spec.model)
                            } else {
                                AIErrorKind.UNKNOWN
                            }
                            throw AIServiceException(parsed.message, kind = errKind, statusCode = parsed.code)
                        }
                    }
                    if (!keepGoing) break
                }
            }
        } catch (e: IOException) {
            currentCoroutineContext().ensureActive()
            if (timedOut.get()) {
                throw AIServiceException("No answer in time.", AIErrorKind.TIMEOUT)
            }
            if (call.isCanceled()) throw CancellationException("Request cancelled")
            throw AIServiceException(e.message ?: "Network error", AIErrorClassifier.classifyNetwork(e))
        } finally {
            guard.cancel()
        }
    }

    companion object {
        const val FIRST_TOKEN_MS = 25_000L
        const val LOCAL_FIRST_TOKEN_MS = 120_000L
        const val AUTO_FIRST_TOKEN_MS = 7_000L
        const val TEST_LIMIT_MS = 8_000L
        private const val IDLE_MS = 30_000L

        /** Loading a model on the user's own machine is slow. */
        fun firstTokenLimitMs(provider: AIProvider, baseURL: String): Long {
            val host = baseURL.trim().toHttpUrlOrNull()?.host.orEmpty()
            val isLocal = provider == AIProvider.OLLAMA ||
                (provider == AIProvider.CUSTOM && AIRequestBuilder.isLocalDevelopmentHost(host))
            return if (isLocal) LOCAL_FIRST_TOKEN_MS else FIRST_TOKEN_MS
        }

        /** Parses numeric seconds or RFC-7231 HTTP-date `Retry-After` headers. */
        fun parseRetryAfterSeconds(
            header: String?,
            nowEpochSeconds: Long = System.currentTimeMillis() / 1000L,
        ): Long? {
            val trimmed = header?.trim().orEmpty()
            if (trimmed.isEmpty()) return null
            trimmed.toLongOrNull()?.let { seconds ->
                return if (seconds >= 0L) seconds else null
            }
            return runCatching {
                val target = ZonedDateTime.parse(trimmed, DateTimeFormatter.RFC_1123_DATE_TIME).toEpochSecond()
                (target - nowEpochSeconds).coerceAtLeast(0L)
            }.getOrNull()
        }

        /** Connect 8 s, then at most 30 s of silence; the first token has its own, shorter limit. */
        fun defaultClient(base: OkHttpClient = OkHttpClient()): OkHttpClient = base.newBuilder()
            .connectTimeout(8, TimeUnit.SECONDS)
            .readTimeout(IDLE_MS, TimeUnit.MILLISECONDS)
            .writeTimeout(30, TimeUnit.SECONDS)
            .retryOnConnectionFailure(true)
            .build()
    }
}
