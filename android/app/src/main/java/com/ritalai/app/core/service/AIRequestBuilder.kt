package com.ritalai.app.core.service

import com.ritalai.app.core.rustcore.isAllowedServerUrl as coreAllowsServerUrl
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.ChatMessage
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject

sealed class AIRequestException(message: String) : Exception(message) {
    class InvalidURL(url: String) : AIRequestException("Invalid API URL: $url")
    class MissingAPIKey(val provider: AIProvider) : AIRequestException("Missing API key for ${provider.displayName}")
}

/** Families that differ in which optional parameters they accept. */
internal enum class OpenAIFamily {
    GPT_5_PLUS,
    GPT_OSS,
    O_SERIES,
    OTHER;

    companion object {
        private val GPT_VERSION = Regex("^gpt-(\\d+)")
        private val O_MODEL = Regex("^o\\d")

        /** Works with bare ids and with `vendor/model` ids from aggregators. */
        fun of(model: String): OpenAIFamily {
            val id = model.trim().lowercase().substringAfterLast('/')
            val major = GPT_VERSION.find(id)?.groupValues?.get(1)?.toIntOrNull()
            return when {
                id.startsWith("gpt-oss") -> GPT_OSS
                major != null && major >= 5 -> GPT_5_PLUS
                O_MODEL.containsMatchIn(id) -> O_SERIES
                else -> OTHER
            }
        }
    }
}

object AIRequestBuilder {
    private val jsonMediaType = "application/json; charset=utf-8".toMediaType()

    /** Plain HTTP is only tolerated for loopback/emulator endpoints (Ollama, local LibreTranslate). */
    fun isLocalDevelopmentHost(host: String): Boolean {
        val h = host.lowercase().trim('[', ']')
        return h == "localhost" || h == "127.0.0.1" || h == "::1" || h == "10.0.2.2"
    }

    /**
     * HTTPS, or plain HTTP to a local development host, and accepted by the rules shared with the
     * other platforms. The emulator alias is Android-only, so the shared rules do not know it.
     */
    fun isAllowedServerUrl(raw: String): Boolean {
        val url = raw.toHttpUrlOrNull() ?: return false
        if (url.scheme != "https" && !isLocalDevelopmentHost(url.host)) return false
        return (url.scheme == "http" && url.host == "10.0.2.2") || coreAllowsServerUrl(raw)
    }

    fun makeStreamingRequest(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
        systemPrompt: String,
        messages: List<ChatMessage>,
        stream: Boolean = true,
        isFastTask: Boolean = false,
        /** Explicit effort from the shared catalogue; otherwise fast tasks pick one themselves. */
        reasoningEffort: String? = null,
        /** Second attempt after a provider rejected one of the optional speed parameters. */
        omitTuning: Boolean = false,
    ): Request {
        val trimmedKey = apiKey.trim()
        if (provider.requiresAPIKey && trimmedKey.isEmpty()) {
            throw AIRequestException.MissingAPIKey(provider)
        }
        val normalizedBase = baseURL.trim().trimEnd('/')
        val parsedBase = normalizedBase.toHttpUrlOrNull()
            ?: throw AIRequestException.InvalidURL(normalizedBase)
        if (!isAllowedServerUrl(normalizedBase)) {
            throw AIRequestException.InvalidURL("$normalizedBase (HTTPS is required for remote hosts)")
        }

        return when (provider) {
            AIProvider.GEMINI -> buildGeminiRequest(
                baseURL = normalizedBase,
                model = model,
                apiKey = trimmedKey,
                systemPrompt = systemPrompt,
                messages = messages,
                stream = stream,
                isFastTask = isFastTask,
                omitTuning = omitTuning,
            )

            AIProvider.ANTHROPIC -> buildAnthropicRequest(
                baseURL = normalizedBase,
                model = model,
                apiKey = trimmedKey,
                systemPrompt = systemPrompt,
                messages = messages,
                stream = stream,
            )

            else -> buildOpenAICompatibleRequest(
                provider = provider,
                baseURL = normalizedBase,
                model = model,
                apiKey = trimmedKey,
                systemPrompt = systemPrompt,
                messages = messages,
                stream = stream,
                isFastTask = isFastTask,
                reasoningEffort = reasoningEffort,
                omitTuning = omitTuning,
            )
        }
    }

    private fun buildGeminiRequest(
        baseURL: String,
        model: String,
        apiKey: String,
        systemPrompt: String,
        messages: List<ChatMessage>,
        stream: Boolean,
        isFastTask: Boolean,
        omitTuning: Boolean,
    ): Request {
        val cleanModel = model.removePrefix("models/")
        val endpoint = if (stream) {
            "$baseURL/models/$cleanModel:streamGenerateContent?alt=sse"
        } else {
            "$baseURL/models/$cleanModel:generateContent"
        }

        val contents = JSONArray()
        for (msg in messages) {
            val parts = JSONArray()
            if (!msg.imageBase64.isNullOrEmpty()) {
                parts.put(
                    JSONObject().put(
                        "inline_data",
                        JSONObject()
                            .put("mime_type", msg.imageMimeType ?: "image/jpeg")
                            .put("data", msg.imageBase64),
                    )
                )
            }
            if (msg.text.isNotEmpty()) {
                parts.put(JSONObject().put("text", msg.text))
            }
            contents.put(
                JSONObject()
                    .put("role", if (msg.role == ChatMessage.Role.ASSISTANT) "model" else "user")
                    .put("parts", parts)
            )
        }

        val body = JSONObject().put("contents", contents)
        if (systemPrompt.isNotBlank()) {
            body.put(
                "system_instruction",
                JSONObject().put("parts", JSONArray().put(JSONObject().put("text", systemPrompt)))
            )
        }
        if (isFastTask && !omitTuning) {
            val genConfig = JSONObject().put("temperature", 0.1)
            val lower = cleanModel.lowercase()
            if (!lower.startsWith("gemma")) {
                when {
                    lower.startsWith("gemini-2.5-flash") -> {
                        genConfig.put(
                            "thinkingConfig",
                            JSONObject()
                                .put("thinkingBudget", 0)
                                .put("includeThoughts", false)
                        )
                    }

                    lower.startsWith("gemini-3") || lower.startsWith("gemini-4") || lower.contains("-latest") -> {
                        genConfig.put(
                            "thinkingConfig",
                            JSONObject()
                                .put("thinkingLevel", "MINIMAL")
                                .put("includeThoughts", false)
                        )
                    }
                }
            }
            body.put("generationConfig", genConfig)
        }

        return Request.Builder()
            .url(endpoint)
            .header("Content-Type", "application/json")
            .header("x-goog-api-key", apiKey)
            .post(body.toString().toRequestBody(jsonMediaType))
            .build()
    }

    private fun buildOpenAICompatibleRequest(
        provider: AIProvider,
        baseURL: String,
        model: String,
        apiKey: String,
        systemPrompt: String,
        messages: List<ChatMessage>,
        stream: Boolean,
        isFastTask: Boolean,
        reasoningEffort: String?,
        omitTuning: Boolean,
    ): Request {
        val endpoint = "$baseURL/chat/completions"
        val payloadMessages = JSONArray()
        if (systemPrompt.isNotBlank()) {
            payloadMessages.put(
                JSONObject()
                    .put("role", "system")
                    .put("content", systemPrompt)
            )
        }

        for (msg in messages) {
            val role = msg.role.wireValue
            if (!msg.imageBase64.isNullOrEmpty()) {
                val mime = msg.imageMimeType ?: "image/jpeg"
                val contentParts = JSONArray()
                if (msg.text.isNotEmpty()) {
                    contentParts.put(JSONObject().put("type", "text").put("text", msg.text))
                }
                contentParts.put(
                    JSONObject()
                        .put("type", "image_url")
                        .put("image_url", JSONObject().put("url", "data:$mime;base64,${msg.imageBase64}"))
                )
                payloadMessages.put(JSONObject().put("role", role).put("content", contentParts))
            } else {
                payloadMessages.put(JSONObject().put("role", role).put("content", msg.text))
            }
        }

        val body = JSONObject()
            .put("model", model)
            .put("messages", payloadMessages)
            .put("stream", stream)

        if (!omitTuning) {
            val family = OpenAIFamily.of(model)
            val name = model.lowercase().substringAfterLast("/")
            val effort = reasoningEffort
                ?: when {
                    isFastTask && (family == OpenAIFamily.GPT_5_PLUS || family == OpenAIFamily.GPT_OSS) -> "low"
                    isFastTask && provider == AIProvider.OPENROUTER && "nemotron" in name -> "none"
                    else -> null
                }
            if (effort != null) body.put("reasoning_effort", effort)
            if (isFastTask && family != OpenAIFamily.GPT_5_PLUS && family != OpenAIFamily.O_SERIES) {
                body.put("temperature", 0.1)
            }
        }

        val builder = Request.Builder()
            .url(endpoint)
            .header("Content-Type", "application/json")
            .post(body.toString().toRequestBody(jsonMediaType))

        if (apiKey.isNotEmpty()) {
            builder.header("Authorization", "Bearer $apiKey")
        }
        if (provider == AIProvider.OPENROUTER) {
            builder.header("X-Title", "RitalAI-Android")
        }
        return builder.build()
    }

    private fun buildAnthropicRequest(
        baseURL: String,
        model: String,
        apiKey: String,
        systemPrompt: String,
        messages: List<ChatMessage>,
        stream: Boolean,
    ): Request {
        val endpoint = "$baseURL/messages"
        val payloadMessages = JSONArray()
        for (msg in messages) {
            val role = msg.role.wireValue
            if (!msg.imageBase64.isNullOrEmpty()) {
                val contentBlocks = JSONArray().put(
                    JSONObject()
                        .put("type", "image")
                        .put(
                            "source",
                            JSONObject()
                                .put("type", "base64")
                                .put("media_type", msg.imageMimeType ?: "image/jpeg")
                                .put("data", msg.imageBase64)
                        )
                )
                if (msg.text.isNotEmpty()) {
                    contentBlocks.put(JSONObject().put("type", "text").put("text", msg.text))
                }
                payloadMessages.put(JSONObject().put("role", role).put("content", contentBlocks))
            } else {
                payloadMessages.put(JSONObject().put("role", role).put("content", msg.text))
            }
        }

        val body = JSONObject()
            .put("model", model)
            .put("max_tokens", 4096)
            .put("messages", payloadMessages)
            .put("stream", stream)

        if (systemPrompt.isNotBlank()) {
            body.put("system", systemPrompt)
        }

        return Request.Builder()
            .url(endpoint)
            .header("Content-Type", "application/json")
            .header("x-api-key", apiKey)
            .header("anthropic-version", "2023-06-01")
            .post(body.toString().toRequestBody(jsonMediaType))
            .build()
    }
}
