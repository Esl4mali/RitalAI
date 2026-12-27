package com.ritalai.app.core.service

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.job
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.io.IOException
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import kotlin.coroutines.cancellation.CancellationException

/** PKCE (RFC 7636) helpers for the OpenRouter sign-in, paste-code variant. */
object OpenRouterAuth {
    const val VERIFIER_TTL_MS = 10 * 60 * 1000L
    private const val AUTH_URL = "https://openrouter.ai/auth"
    private const val EXCHANGE_URL = "https://openrouter.ai/api/v1/auth/keys"
    private val encoder = Base64.getUrlEncoder().withoutPadding()

    fun newVerifier(random: SecureRandom = SecureRandom()): String {
        val bytes = ByteArray(48)
        random.nextBytes(bytes)
        return encoder.encodeToString(bytes)
    }

    fun challengeFor(verifier: String): String =
        encoder.encodeToString(MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray(Charsets.US_ASCII)))

    /** Without a callback_url the site shows a code for the user to paste. */
    fun authorizationUrl(verifier: String): String =
        "$AUTH_URL?code_challenge=${challengeFor(verifier)}&code_challenge_method=S256&key_label=RitalAI"

    /** Accepts the bare code, or a pasted address that contains `code=`. */
    fun cleanCode(input: String): String {
        val trimmed = input.trim()
        val fromUrl = Regex("[?&]code=([^&#\\s]+)").find(trimmed)?.groupValues?.get(1)
        return fromUrl ?: trimmed.filterNot { it.isWhitespace() }
    }

    fun exchangeBody(code: String, verifier: String): String = JSONObject()
        .put("code", code)
        .put("code_verifier", verifier)
        .put("code_challenge_method", "S256")
        .toString()

    fun parseKey(raw: String): String? = try {
        JSONObject(raw).optStringOrEmpty("key").trim().ifEmpty { null }
    } catch (_: Exception) {
        null
    }

    /** Never put the code, the verifier or the returned key into an exception or a log. */
    suspend fun exchange(client: OkHttpClient, code: String, verifier: String): String = withContext(Dispatchers.IO) {
        val request = Request.Builder()
            .url(EXCHANGE_URL)
            .post(exchangeBody(code, verifier).toRequestBody("application/json; charset=utf-8".toMediaType()))
            .build()
        val call = client.newCall(request)
        val handle = currentCoroutineContext().job.invokeOnCompletion { cause ->
            if (cause != null) call.cancel()
        }
        try {
            call.execute().use { response ->
                val raw = response.body?.string().orEmpty()
                if (!response.isSuccessful) {
                    val kind = when {
                        response.code == 429 -> AIErrorKind.RATE_LIMIT
                        response.code >= 500 -> AIErrorKind.SERVER
                        else -> AIErrorKind.BAD_KEY
                    }
                    throw AIServiceException("HTTP ${response.code}", kind, response.code)
                }
                parseKey(raw) ?: throw AIServiceException("Unexpected sign-in response.", AIErrorKind.SERVER)
            }
        } catch (e: IOException) {
            if (call.isCanceled()) throw CancellationException("OpenRouter exchange cancelled")
            throw AIServiceException(e.message ?: "Network error", AIErrorClassifier.classifyNetwork(e))
        } finally {
            handle.dispose()
        }
    }
}
