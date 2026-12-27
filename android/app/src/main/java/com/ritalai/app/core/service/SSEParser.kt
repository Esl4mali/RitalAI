package com.ritalai.app.core.service

import com.ritalai.app.core.model.SSEStyle
import org.json.JSONObject

sealed interface SSEParseResult {
    data class Delta(val text: String) : SSEParseResult
    /** The model is thinking: nothing to show yet, but the connection is alive. */
    data object Reasoning : SSEParseResult
    data object Done : SSEParseResult
    data object Ignore : SSEParseResult
    data class Error(val message: String, val code: Int = 0) : SSEParseResult
}

object SSEParser {
    private val GEMINI_BLOCKED_FINISH_REASONS = setOf(
        "SAFETY",
        "RECITATION",
        "BLOCKLIST",
        "PROHIBITED_CONTENT",
        "SPII",
        "IMAGE_SAFETY",
    )

    fun parseLine(rawLine: String, style: SSEStyle): SSEParseResult {
        val line = rawLine.trim()
        if (line.isEmpty() || line.startsWith("event:") || line.startsWith(":")) {
            return SSEParseResult.Ignore
        }
        if (!line.startsWith("data:")) {
            return SSEParseResult.Ignore
        }

        val payload = line.removePrefix("data:").trim()
        if (payload.isEmpty()) return SSEParseResult.Ignore
        if (payload == "[DONE]") return SSEParseResult.Done

        val json = try {
            JSONObject(payload)
        } catch (_: Exception) {
            return SSEParseResult.Ignore
        }

        json.optJSONObject("error")?.let { errObj ->
            val msg = errObj.optStringOrEmpty("message")
            if (msg.isNotEmpty()) {
                val rawCode = errObj.opt("code")
                val code = when (rawCode) {
                    is Number -> rawCode.toInt()
                    is String -> rawCode.trim().toIntOrNull() ?: 0
                    else -> 0
                }
                return SSEParseResult.Error(msg, code)
            }
        }

        return when (style) {
            SSEStyle.OPENAI_COMPATIBLE -> {
                val choices = json.optJSONArray("choices") ?: return SSEParseResult.Ignore
                val first = choices.optJSONObject(0) ?: return SSEParseResult.Ignore
                val delta = first.optJSONObject("delta") ?: return SSEParseResult.Ignore
                val content = delta.optStringOrEmpty("content")
                when {
                    content.isNotEmpty() -> SSEParseResult.Delta(content)
                    delta.optStringOrEmpty("reasoning").isNotEmpty() ||
                        delta.optStringOrEmpty("reasoning_content").isNotEmpty() -> SSEParseResult.Reasoning
                    else -> SSEParseResult.Ignore
                }
            }

            SSEStyle.GEMINI -> {
                val blockedFeedback = json.optJSONObject("promptFeedback")?.optStringOrEmpty("blockReason").orEmpty()
                if (blockedFeedback.isNotEmpty() && blockedFeedback != "BLOCK_REASON_UNSPECIFIED") {
                    return SSEParseResult.Error("Gemini blocked the request: $blockedFeedback")
                }
                val candidates = json.optJSONArray("candidates") ?: return SSEParseResult.Ignore
                val first = candidates.optJSONObject(0) ?: return SSEParseResult.Ignore
                val finishReason = first.optStringOrEmpty("finishReason").orEmpty()
                if (finishReason in GEMINI_BLOCKED_FINISH_REASONS) {
                    return SSEParseResult.Error("Gemini stopped generating: $finishReason")
                }
                val content = first.optJSONObject("content")
                if (content == null) {
                    return when {
                        finishReason == "MAX_TOKENS" -> SSEParseResult.Done
                        finishReason.isNotEmpty() && finishReason != "STOP" ->
                            SSEParseResult.Error("Gemini stopped generating: $finishReason")
                        else -> SSEParseResult.Ignore
                    }
                }
                val parts = content.optJSONArray("parts") ?: return SSEParseResult.Ignore
                val sb = StringBuilder()
                var sawThought = false
                for (i in 0 until parts.length()) {
                    val part = parts.optJSONObject(i) ?: continue
                    if (part.optBoolean("thought", false)) {
                        sawThought = true
                        continue
                    }
                    val text = part.optStringOrEmpty("text")
                    if (text.isNotEmpty()) sb.append(text)
                }
                when {
                    sb.isNotEmpty() -> SSEParseResult.Delta(sb.toString())
                    finishReason == "MAX_TOKENS" -> SSEParseResult.Done
                    finishReason.isNotEmpty() && finishReason != "STOP" ->
                        SSEParseResult.Error("Gemini stopped generating: $finishReason")
                    sawThought -> SSEParseResult.Reasoning
                    else -> SSEParseResult.Ignore
                }
            }

            SSEStyle.ANTHROPIC -> {
                val eventType = json.optStringOrEmpty("type")
                if (eventType == "message_stop") return SSEParseResult.Done
                if (eventType == "content_block_delta") {
                    val delta = json.optJSONObject("delta") ?: return SSEParseResult.Ignore
                    val text = delta.optStringOrEmpty("text")
                    return when {
                        text.isNotEmpty() -> SSEParseResult.Delta(text)
                        delta.optStringOrEmpty("thinking").isNotEmpty() -> SSEParseResult.Reasoning
                        else -> SSEParseResult.Ignore
                    }
                }
                SSEParseResult.Ignore
            }
        }
    }

    fun extractErrorMessage(body: String, statusCode: Int): String {
        try {
            val json = JSONObject(body)
            json.optJSONObject("error")?.optStringOrEmpty("message")?.takeIf { it.isNotEmpty() }?.let {
                return "HTTP $statusCode: $it"
            }
            json.optStringOrEmpty("message").takeIf { it.isNotEmpty() }?.let {
                return "HTTP $statusCode: $it"
            }
        } catch (_: Exception) {
        }
        val trimmed = body.trim()
        return if (trimmed.isEmpty()) "HTTP $statusCode" else "HTTP $statusCode: ${trimmed.take(240)}"
    }
}
