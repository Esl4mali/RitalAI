package com.ritalai.app.core.service

import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.ChatMessage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.job
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.OkHttpClient
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import kotlin.coroutines.cancellation.CancellationException

class AIServiceException(message: String) : Exception(message)

class AIService(
    private val client: OkHttpClient = defaultClient(),
) {
    private val activeCall = AtomicReference<Call?>(null)

    fun cancelCurrent() {
        activeCall.getAndSet(null)?.cancel()
    }

    fun stream(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
        systemPrompt: String,
        messages: List<ChatMessage>,
        isFastTask: Boolean = false,
    ): Flow<String> = flow {
        var emittedAny = false
        try {
            streamOnce(provider, model, apiKey, baseURL, systemPrompt, messages, isFastTask, omitThinkingConfig = false) {
                emittedAny = true
                emit(it)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: AIServiceException) {
            val msg = e.message.orEmpty().lowercase()
            val retryGeminiWithoutThinking = provider == AIProvider.GEMINI &&
                isFastTask &&
                !emittedAny &&
                (msg.contains("thinking") || msg.contains("invalid argument"))
            if (retryGeminiWithoutThinking) {
                streamOnce(provider, model, apiKey, baseURL, systemPrompt, messages, isFastTask, omitThinkingConfig = true) {
                    emittedAny = true
                    emit(it)
                }
            } else {
                throw e
            }
        }
    }.flowOn(Dispatchers.IO)

    private suspend fun streamOnce(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
        systemPrompt: String,
        messages: List<ChatMessage>,
        isFastTask: Boolean,
        omitThinkingConfig: Boolean,
        onDelta: suspend (String) -> Unit,
    ) {
        val request = AIRequestBuilder.makeStreamingRequest(
            provider = provider,
            model = model,
            apiKey = apiKey,
            baseURL = baseURL,
            systemPrompt = systemPrompt,
            messages = messages,
            stream = true,
            isFastTask = isFastTask,
            omitThinkingConfig = omitThinkingConfig,
        )

        val call = client.newCall(request)
        activeCall.set(call)
        val completionHandle = currentCoroutineContext().job.invokeOnCompletion { cause ->
            if (cause != null) call.cancel()
        }
        try {
            call.execute().use { response ->
                val body = response.body ?: throw AIServiceException("Empty response body.")
                if (!response.isSuccessful) {
                    val errBody = body.string()
                    throw AIServiceException(SSEParser.extractErrorMessage(errBody, response.code))
                }

                body.source().use { source ->
                    while (!source.exhausted()) {
                        currentCoroutineContext().ensureActive()
                        val line = source.readUtf8Line() ?: break
                        when (val parsed = SSEParser.parseLine(line, provider.sseStyle)) {
                            is SSEParseResult.Delta -> onDelta(parsed.text)
                            is SSEParseResult.Done -> return
                            is SSEParseResult.Error -> throw AIServiceException(parsed.message)
                            is SSEParseResult.Ignore -> Unit
                        }
                    }
                }
            }
        } catch (e: IOException) {
            if (call.isCanceled()) throw CancellationException("Request cancelled")
            throw e
        } finally {
            completionHandle.dispose()
            activeCall.compareAndSet(call, null)
            call.cancel()
        }
    }

    /**
     * Tests connectivity & latency for a provider/model pair (mirrors macOS AIService.testConnection).
     */
    suspend fun testConnection(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
    ): String = withContext(Dispatchers.IO) {
        val request = try {
            AIRequestBuilder.makeStreamingRequest(
                provider = provider,
                model = model,
                apiKey = apiKey,
                baseURL = baseURL,
                systemPrompt = "Reply with OK.",
                messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = "Ping")),
                stream = false,
                isFastTask = false,
            )
        } catch (e: IllegalArgumentException) {
            throw AIServiceException(e.message ?: "Invalid server URL.")
        }

        val startNanos = System.nanoTime()
        val call = client.newCall(request)
        activeCall.set(call)
        val completionHandle = currentCoroutineContext().job.invokeOnCompletion { cause ->
            if (cause != null) call.cancel()
        }
        try {
            call.execute().use { response ->
                val raw = response.body?.string().orEmpty()
                val elapsedMs = maxOf(1L, (System.nanoTime() - startNanos) / 1_000_000L)
                if (!response.isSuccessful) {
                    throw AIServiceException(SSEParser.extractErrorMessage(raw, response.code))
                }
                val obj = try {
                    JSONObject(raw.trim())
                } catch (_: Exception) {
                    throw AIServiceException("Unexpected non-JSON response from server.")
                }
                val errMsg = obj.optJSONObject("error")?.optStringOrEmpty("message").orEmpty()
                if (errMsg.isNotBlank()) throw AIServiceException(errMsg)
                "$model • ${elapsedMs} ms"
            }
        } finally {
            completionHandle.dispose()
            activeCall.compareAndSet(call, null)
        }
    }

    companion object {
        fun defaultClient(): OkHttpClient = OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(120, TimeUnit.SECONDS)
            .writeTimeout(30, TimeUnit.SECONDS)
            .retryOnConnectionFailure(true)
            .build()
    }
}
