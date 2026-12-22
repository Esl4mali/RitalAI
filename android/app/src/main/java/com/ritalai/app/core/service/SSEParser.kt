package com.ritalai.app.core.service

import com.ritalai.app.core.model.SSEStyle
import org.json.JSONObject

sealed interface SSEParseResult {
    data class Delta(val text: String) : SSEParseResult
    data object Done : SSEParseResult
    data object Ignore : SSEParseResult
    data class Error(val message: String) : SSEParseResult
}

object SSEParser {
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

        json.optJSONObject("error")?.optStringOrEmpty("message")?.takeIf { it.isNotEmpty() }?.let {
            return SSEParseResult.Error(it)
        }

        return when (style) {
            SSEStyle.OPENAI_COMPATIBLE -> {
                val choices = json.optJSONArray("choices") ?: return SSEParseResult.Ignore
                val first = choices.optJSONObject(0) ?: return SSEParseResult.Ignore
                val delta = first.optJSONObject("delta") ?: return SSEParseResult.Ignore
                val content = delta.optStringOrEmpty("content")
                if (content.isNotEmpty()) SSEParseResult.Delta(content) else SSEParseResult.Ignore
            }

            SSEStyle.GEMINI -> {
                val candidates = json.optJSONArray("candidates") ?: return SSEParseResult.Ignore
                val first = candidates.optJSONObject(0) ?: return SSEParseResult.Ignore
                val content = first.optJSONObject("content") ?: return SSEParseResult.Ignore
                val parts = content.optJSONArray("parts") ?: return SSEParseResult.Ignore
                val sb = StringBuilder()
                for (i in 0 until parts.length()) {
                    val part = parts.optJSONObject(i) ?: continue
                    if (part.optBoolean("thought", false)) continue
                    val text = part.optStringOrEmpty("text")
                    if (text.isNotEmpty()) sb.append(text)
                }
                if (sb.isNotEmpty()) SSEParseResult.Delta(sb.toString()) else SSEParseResult.Ignore
            }

            SSEStyle.ANTHROPIC -> {
                val eventType = json.optStringOrEmpty("type")
                if (eventType == "message_stop") return SSEParseResult.Done
                if (eventType == "content_block_delta") {
                    val text = json.optJSONObject("delta")?.optStringOrEmpty("text").orEmpty()
                    return if (text.isNotEmpty()) SSEParseResult.Delta(text) else SSEParseResult.Ignore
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
