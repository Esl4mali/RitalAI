package com.ritalai.app.core.service

import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.ChatMessage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import okhttp3.OkHttpClient
import java.io.IOException
import java.util.concurrent.TimeUnit

class AIServiceException(message: String) : Exception(message)

class AIService(
    private val client: OkHttpClient = defaultClient(),
) {
    fun stream(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
        systemPrompt: String,
        messages: List<ChatMessage>,
        isFastTask: Boolean = false,
    ): Flow<String> = flow {
        try {
            streamOnce(provider, model, apiKey, baseURL, systemPrompt, messages, isFastTask, omitThinkingConfig = false) {
                emit(it)
            }
        } catch (e: AIServiceException) {
            val msg = e.message.orEmpty().lowercase()
            val retryGeminiWithoutThinking = provider == AIProvider.GEMINI &&
                isFastTask &&
                (msg.contains("thinking") || msg.contains("invalid argument"))
            if (retryGeminiWithoutThinking) {
                streamOnce(provider, model, apiKey, baseURL, systemPrompt, messages, isFastTask, omitThinkingConfig = true) {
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
        call.execute().use { response ->
            val body = response.body ?: throw AIServiceException("Empty response body.")
            if (!response.isSuccessful) {
                val errBody = body.string()
                throw AIServiceException(SSEParser.extractErrorMessage(errBody, response.code))
            }

            body.source().use { source ->
                while (!source.exhausted()) {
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
