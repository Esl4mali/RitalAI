package com.ritalai.app.core.service

import com.ritalai.app.core.model.SSEStyle
import com.ritalai.app.core.rustcore.SseLine
import com.ritalai.app.core.rustcore.SseStyle
import com.ritalai.app.core.rustcore.classifyHttp
import com.ritalai.app.core.rustcore.parseSseLine

sealed interface SSEParseResult {
    data class Delta(val text: String) : SSEParseResult
    /** The model is thinking: nothing to show yet, but the connection is alive. */
    data object Reasoning : SSEParseResult
    data object Done : SSEParseResult
    data object Ignore : SSEParseResult
    data class Error(val message: String, val code: Int = 0) : SSEParseResult {
        /** The core's reading of the whole payload; not part of equality. */
        var kind: AIErrorKind = AIErrorKind.UNKNOWN
            internal set
    }
}

/** Parsing lives in the shared core; this maps its result to app types. */
object SSEParser {
    fun parseLine(rawLine: String, style: SSEStyle): SSEParseResult {
        val coreStyle = when (style) {
            SSEStyle.OPENAI_COMPATIBLE -> SseStyle.OPEN_AI
            SSEStyle.GEMINI -> SseStyle.GEMINI
            SSEStyle.ANTHROPIC -> SseStyle.ANTHROPIC
        }
        return when (val line = parseSseLine(rawLine, coreStyle)) {
            is SseLine.Delta -> SSEParseResult.Delta(line.text)
            SseLine.Reasoning -> SSEParseResult.Reasoning
            SseLine.Done -> SSEParseResult.Done
            SseLine.Ignore -> SSEParseResult.Ignore
            is SseLine.Error -> SSEParseResult.Error(line.message, line.code).also { it.kind = line.`class`.toKind() }
        }
    }

    fun extractErrorMessage(body: String, statusCode: Int): String = classifyHttp(statusCode, body, "").detail
}
