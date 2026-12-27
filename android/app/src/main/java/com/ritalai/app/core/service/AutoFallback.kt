package com.ritalai.app.core.service

import com.ritalai.app.core.model.AutoEntry
import java.util.concurrent.ConcurrentHashMap

/**
 * Remembers which free entries are worth trying. Holds no request state, so one instance is shared
 * by every screen and a limit hit in the popup is also respected in the main app.
 */
class AutoFallback(private val nowMs: () -> Long = { System.nanoTime() / 1_000_000L }) {
    private val coolingUntil = ConcurrentHashMap<String, Long>()
    private val demotedUntil = ConcurrentHashMap<String, Long>()
    private val skippedForSession = ConcurrentHashMap<String, Boolean>()

    fun candidates(entries: List<AutoEntry>): List<AutoEntry> {
        val now = nowMs()
        val eligible = entries.filter { entry ->
            !skippedForSession.containsKey(entry.key) && now >= (coolingUntil[entry.key] ?: Long.MIN_VALUE)
        }
        val (healthy, demoted) = eligible.partition { now >= (demotedUntil[it.key] ?: Long.MIN_VALUE) }
        return healthy + demoted
    }

    fun recordFailure(entry: AutoEntry, statusCode: Int, retryAfterSeconds: Long? = null) {
        when (statusCode) {
            429 -> {
                val seconds = (retryAfterSeconds ?: DEFAULT_COOLDOWN_S).coerceIn(1L, MAX_COOLDOWN_S)
                coolingUntil[entry.key] = nowMs() + seconds * 1000L
            }
            // A 400 can be the text's fault, so it only counts once another entry took the same request.
            401, 402, 403, 404 -> skippedForSession[entry.key] = true
            0, 408 -> demotedUntil[entry.key] = nowMs() + TRANSIENT_DEMOTE_S * 1000L
            else -> if (statusCode >= 500) demotedUntil[entry.key] = nowMs() + TRANSIENT_DEMOTE_S * 1000L
        }
    }

    /** Another entry accepted the request these entries answered with 400, so the fault is theirs. */
    fun recordRejectedByEntry(entries: List<AutoEntry>) {
        entries.forEach { skippedForSession[it.key] = true }
    }

    fun allSkippedForSession(entries: List<AutoEntry>): Boolean =
        entries.isNotEmpty() && entries.all { skippedForSession.containsKey(it.key) }

    companion object {
        const val DEFAULT_COOLDOWN_S = 60L
        const val TRANSIENT_DEMOTE_S = 90L
        const val MAX_COOLDOWN_S = 24L * 60 * 60

        /** Status 0 stands for a network error, a timeout or an error sent inside the stream. */
        fun shouldTryNext(statusCode: Int): Boolean =
            statusCode == 0 || statusCode in setOf(400, 401, 402, 403, 404, 408, 429) || statusCode >= 500

        /** Being offline or timing out everywhere isn't a used-up free limit, so say what really happened. */
        fun summarize(failures: List<AIErrorKind>): AIErrorKind = when {
            failures.isEmpty() -> AIErrorKind.FREE_EXHAUSTED
            // No key is involved here, so a refusal is about the source and never about the user's key.
            failures.any { it == AIErrorKind.BAD_KEY || it == AIErrorKind.NO_CREDIT } -> AIErrorKind.FREE_UNAVAILABLE
            failures.all { it == AIErrorKind.MODEL_UNAVAILABLE } -> AIErrorKind.FREE_UNAVAILABLE
            // Rejected requests and empty answers have nothing to do with a limit.
            failures.all { it == AIErrorKind.UNKNOWN } -> AIErrorKind.UNKNOWN
            failures.all { it == AIErrorKind.OFFLINE } -> AIErrorKind.OFFLINE
            failures.all { it == AIErrorKind.TIMEOUT || it == AIErrorKind.OFFLINE } -> AIErrorKind.TIMEOUT
            else -> AIErrorKind.FREE_EXHAUSTED
        }
    }
}
