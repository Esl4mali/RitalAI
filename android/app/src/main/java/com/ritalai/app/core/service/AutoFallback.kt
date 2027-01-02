package com.ritalai.app.core.service

import com.ritalai.app.core.model.AutoEntry
import com.ritalai.app.core.rustcore.FreeHealth
import com.ritalai.app.core.rustcore.shouldTryNext as coreShouldTryNext
import com.ritalai.app.core.rustcore.summarizeFailures

/**
 * Remembers which free entries are worth trying; the rules live in the shared core. Holds no request
 * state, so one instance is shared by every screen and a limit hit in the popup is also respected in
 * the main app.
 */
class AutoFallback(private val nowMs: () -> Long = { System.nanoTime() / 1_000_000L }) {
    private val health = FreeHealth()

    fun candidates(entries: List<AutoEntry>): List<AutoEntry> =
        health.order(entries.map { it.key }, now()).map { entries[it.toInt()] }

    fun recordFailure(entry: AutoEntry, statusCode: Int, retryAfterSeconds: Long? = null) =
        health.record(entry.key, statusCode, retryAfterSeconds, now())

    /** Another entry accepted the request these entries answered with 400, so the fault is theirs. */
    fun recordRejectedByEntry(entries: List<AutoEntry>) = health.skip(entries.map { it.key })

    fun allSkippedForSession(entries: List<AutoEntry>): Boolean = health.allSkipped(entries.map { it.key })

    private fun now() = nowMs().toULong()

    companion object {
        const val TRANSIENT_DEMOTE_S = 90L

        /** Status 0 stands for a network error, a timeout or an error sent inside the stream. */
        fun shouldTryNext(statusCode: Int): Boolean = coreShouldTryNext(statusCode)

        fun summarize(failures: List<AIErrorKind>): AIErrorKind =
            summarizeFailures(failures.map { it.toCore() }).toKind()
    }
}
