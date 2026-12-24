package com.ritalai.app.core.service

import com.ritalai.app.core.model.AutoEntry
import java.util.concurrent.ConcurrentHashMap

/**
 * Remembers which free entries are worth trying. Holds no request state, so one instance is shared
 * by every screen and a limit hit in the popup is also respected in the main app.
 */
class AutoFallback(private val nowMs: () -> Long = { System.nanoTime() / 1_000_000L }) {
    private val coolingUntil = ConcurrentHashMap<String, Long>()
    private val skippedForSession = ConcurrentHashMap<String, Boolean>()

    fun candidates(entries: List<AutoEntry>): List<AutoEntry> {
        val now = nowMs()
        return entries.filter { entry ->
            !skippedForSession.containsKey(entry.key) && now >= (coolingUntil[entry.key] ?: Long.MIN_VALUE)
        }
    }

    fun recordFailure(entry: AutoEntry, statusCode: Int, retryAfterSeconds: Long? = null) {
        when (statusCode) {
            429 -> {
                val seconds = (retryAfterSeconds ?: DEFAULT_COOLDOWN_S).coerceIn(1L, MAX_COOLDOWN_S)
                coolingUntil[entry.key] = nowMs() + seconds * 1000L
            }
            400, 404 -> skippedForSession[entry.key] = true
        }
    }

    companion object {
        const val DEFAULT_COOLDOWN_S = 60L
        const val MAX_COOLDOWN_S = 24L * 60 * 60

        /** Status 0 stands for a network error, a timeout or an error sent inside the stream. */
        fun shouldTryNext(statusCode: Int): Boolean =
            statusCode == 0 || statusCode in setOf(400, 404, 408, 429) || statusCode >= 500

        /** Being offline or timing out everywhere isn't a used-up free limit, so say what really happened. */
        fun summarize(failures: List<AIErrorKind>): AIErrorKind = when {
            failures.isEmpty() -> AIErrorKind.FREE_EXHAUSTED
            failures.all { it == AIErrorKind.OFFLINE } -> AIErrorKind.OFFLINE
            failures.all { it == AIErrorKind.TIMEOUT || it == AIErrorKind.OFFLINE } -> AIErrorKind.TIMEOUT
            else -> AIErrorKind.FREE_EXHAUSTED
        }
    }
}
