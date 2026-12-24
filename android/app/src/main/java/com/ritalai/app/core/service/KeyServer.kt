package com.ritalai.app.core.service

import com.ritalai.app.core.model.AIProvider
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** A Custom or Ollama key belongs to the server it was saved for and is never sent to another one. */
object KeyServer {
    /** Two spellings of the same server compare equal; a different scheme, host, port or path does not. */
    fun normalize(baseURL: String): String {
        val clean = baseURL.trim().trimEnd('/')
        return clean.toHttpUrlOrNull()?.toString()?.trimEnd('/') ?: clean
    }

    /** The [key] when it may be sent to [baseURL], otherwise blank. */
    fun usableKey(provider: AIProvider, key: String, savedFor: String, baseURL: String): String =
        if (!provider.usesCustomBaseURL || (savedFor.isNotEmpty() && savedFor == normalize(baseURL))) key else ""

    /** The server to record for a key from a version that didn't record one, or null when there is nothing to do. */
    fun serverForOlderKey(key: String, savedFor: String, configuredURL: String): String? =
        if (key.isBlank() || savedFor.isNotEmpty()) null else normalize(configuredURL)
}
