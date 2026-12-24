package com.ritalai.app.core.service

import java.io.IOException
import java.io.InterruptedIOException

/** User-facing error classes; the wording lives in L10n. */
enum class AIErrorKind {
    MISSING_KEY,
    BAD_KEY,
    RATE_LIMIT,
    NO_CREDIT,
    MODEL_UNAVAILABLE,
    TIMEOUT,
    OFFLINE,
    SERVER,
    FREE_EXHAUSTED,
    FREE_UNAVAILABLE,
    CONSENT_REQUIRED,
    IMAGE_UNSUPPORTED,
    UNKNOWN,
}

/** [message] is the raw technical text, meant for the "details" section only. */
class AIServiceException(
    message: String,
    val kind: AIErrorKind = AIErrorKind.UNKNOWN,
    /** HTTP status, or 0 when there was no HTTP error (network, timeout, error inside the stream). */
    val statusCode: Int = 0,
    val retryAfterSeconds: Long? = null,
) : Exception(message)

object AIErrorClassifier {
    private val TUNING_PARAMETERS = listOf(
        "reasoning_effort", "reasoning effort", "reasoningeffort", "temperature", "thinking",
    )
    private val MODEL_PROBLEMS = listOf(
        "model_not_found", "model_decommissioned", "not a valid model", "invalid model", "unknown model",
        "model not found", "no such model",
    )

    fun classifyHttp(status: Int, body: String, model: String = ""): AIErrorKind {
        val lower = body.lowercase()
        return when {
            status == 401 || status == 403 -> AIErrorKind.BAD_KEY
            status == 400 && ("api key not valid" in lower || "api_key_invalid" in lower) -> AIErrorKind.BAD_KEY
            status == 402 -> AIErrorKind.NO_CREDIT
            status == 429 && "insufficient_quota" in lower -> AIErrorKind.NO_CREDIT
            status == 429 -> AIErrorKind.RATE_LIMIT
            status == 404 -> AIErrorKind.MODEL_UNAVAILABLE
            status == 400 && !namesTuningParameter(body) && namesModel(lower, model) -> AIErrorKind.MODEL_UNAVAILABLE
            status == 408 || status == 504 -> AIErrorKind.TIMEOUT
            status >= 500 -> AIErrorKind.SERVER
            else -> AIErrorKind.UNKNOWN
        }
    }

    fun classifyNetwork(error: IOException): AIErrorKind =
        if (error is InterruptedIOException) AIErrorKind.TIMEOUT else AIErrorKind.OFFLINE

    /** True when a 400 complains about an optional speed parameter, so the request can be repeated without it. */
    fun namesTuningParameter(body: String): Boolean {
        val lower = body.lowercase()
        return TUNING_PARAMETERS.any { it in lower }
    }

    private fun namesModel(lowerBody: String, model: String): Boolean {
        val id = model.trim().lowercase()
        return MODEL_PROBLEMS.any { it in lowerBody } || (id.length > 3 && id in lowerBody)
    }
}
