package com.ritalai.app.data

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.service.KeyServer
import com.ritalai.app.core.service.OpenRouterAuth
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.ConcurrentHashMap

/**
 * Stores API keys in EncryptedSharedPreferences backed by the Android Keystore.
 *
 * If the encrypted store cannot be opened we deliberately fall back to a session-only
 * in-memory map instead of:
 *  - deleting the existing encrypted preferences (which used to wipe all saved keys on a
 *    transient Keystore error), or
 *  - silently writing plaintext keys to disk.
 */
class SecureKeyStore(private val context: Context) {
    private val memoryFallback = ConcurrentHashMap<String, String>()

    @Volatile
    private var cachedPrefs: SharedPreferences? = null

    private val _storageDegraded = MutableStateFlow(false)
    val storageDegraded: StateFlow<Boolean> = _storageDegraded.asStateFlow()

    @Synchronized
    private fun getOrOpenPrefs(): SharedPreferences? {
        cachedPrefs?.let { existing ->
            if (runCatching { existing.all }.isSuccess) {
                _storageDegraded.value = false
                return existing
            }
            cachedPrefs = null
        }
        val opened = createEncryptedPrefs(context)
        if (opened == null) {
            _storageDegraded.value = true
            return null
        }
        migrateLegacyPlaintextPrefs(opened)
        cachedPrefs = opened
        _storageDegraded.value = false
        return opened
    }

    /** False during a Keystore failure, when a missing key proves nothing. */
    fun canReadKeys(): Boolean = getOrOpenPrefs()?.let { runCatching { it.all }.isSuccess } == true

    private fun createEncryptedPrefs(ctx: Context): SharedPreferences? = runCatching {
        val masterKey = MasterKey.Builder(ctx)
            .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
            .build()
        EncryptedSharedPreferences.create(
            ctx,
            PREFS_NAME,
            masterKey,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
    }.getOrNull()

    /**
     * Moves keys written by old versions into the encrypted store, then removes the plaintext copy.
     */
    private fun migrateLegacyPlaintextPrefs(encrypted: SharedPreferences) {
        val legacy = runCatching {
            context.getSharedPreferences(LEGACY_FALLBACK_PREFS_NAME, Context.MODE_PRIVATE)
        }.getOrNull() ?: return
        val entries = runCatching { legacy.all }.getOrNull().orEmpty()
        if (entries.isEmpty()) return
        val editor = encrypted.edit()
        for ((key, value) in entries) {
            if (key.startsWith(KEY_PREFIX) && value is String && value.isNotBlank()) {
                editor.putString(key, value)
            }
        }
        val committed = runCatching { editor.commit() }.getOrDefault(false)
        if (committed) {
            runCatching { legacy.edit().clear().commit() }
        }
    }

    /** The key to use with [baseURL]; blank when it was saved for another server. */
    fun getApiKey(provider: AIProvider, baseURL: String): String {
        val name = keyName(provider)
        val stored = getOrOpenPrefs()?.let { p ->
            runCatching { p.getString(name, "").orEmpty() to p.getString(serverName(provider), "").orEmpty() }.getOrNull()
        }
        // The key and its server always come from the same place.
        val (key, savedFor) = stored?.takeIf { it.first.isNotEmpty() }
            ?: (memoryFallback[name].orEmpty() to memoryFallback[serverName(provider)].orEmpty())
        return KeyServer.usableKey(provider, key, savedFor, baseURL)
    }

    private fun keyName(provider: AIProvider) = "$KEY_PREFIX${provider.rawValue}"
    private fun serverName(provider: AIProvider) = "$SERVER_PREFIX${provider.rawValue}"

    private fun getSecret(key: String): String {
        val stored = getOrOpenPrefs()?.let { p -> runCatching { p.getString(key, "") }.getOrNull() }.orEmpty()
        return stored.ifEmpty { memoryFallback[key].orEmpty() }
    }

    /** Saves the key together with the server it is meant for. */
    fun setApiKey(provider: AIProvider, key: String, baseURL: String) {
        val secrets = mutableMapOf(keyName(provider) to key)
        if (provider.usesCustomBaseURL) {
            secrets[serverName(provider)] = if (key.isBlank()) "" else KeyServer.normalize(baseURL)
        }
        putSecrets(secrets)
    }

    /**
     * Gives a key from an older version the server that was configured with it. False when the encrypted
     * store can't be used right now, so the caller has to try again at a later start.
     */
    fun bindOlderKey(provider: AIProvider, configuredURL: String): Boolean {
        val encrypted = getOrOpenPrefs() ?: return false
        return runCatching {
            val server = KeyServer.serverForOlderKey(
                key = encrypted.getString(keyName(provider), "").orEmpty(),
                savedFor = encrypted.getString(serverName(provider), "").orEmpty(),
                configuredURL = configuredURL,
            )
            server == null || encrypted.edit().putString(serverName(provider), server).commit()
        }.getOrDefault(false)
    }

    private fun putSecret(prefKey: String, value: String) = putSecrets(mapOf(prefKey to value))

    private fun putSecrets(secrets: Map<String, String>) {
        val trimmed = secrets.mapValues { it.value.trim() }
        val isStored = getOrOpenPrefs()?.let { encrypted ->
            runCatching {
                val editor = encrypted.edit()
                trimmed.forEach { (name, value) -> editor.putString(name, value) }
                editor.commit()
            }.getOrDefault(false)
        } == true
        if (isStored) {
            _storageDegraded.value = false
            trimmed.keys.forEach { memoryFallback.remove(it) }
        } else {
            _storageDegraded.value = true
            memoryFallback.putAll(trimmed)
        }
    }

    /** Whether a key exists at all, whichever server it is for. */
    fun hasApiKey(provider: AIProvider): Boolean =
        !provider.requiresAPIKey || getSecret(keyName(provider)).isNotBlank()

    /** Providers with a key for their current server. Reads the encrypted store, so call it off the main thread. */
    fun providersWithKeys(baseUrlFor: (AIProvider) -> String): Set<AIProvider> =
        AIProvider.entries.filterTo(mutableSetOf()) { getApiKey(it, baseUrlFor(it)).isNotBlank() }

    /** The one-time PKCE verifier has to survive the app being closed while the browser is in front. */
    fun savePendingSignIn(verifier: String, nowMs: Long = System.currentTimeMillis()) {
        putSecret(PENDING_SIGN_IN, "$nowMs:$verifier")
    }

    fun pendingSignInVerifier(nowMs: Long = System.currentTimeMillis()): String? {
        val stored = getSecret(PENDING_SIGN_IN)
        val startedAt = stored.substringBefore(':', "").toLongOrNull() ?: return null
        if (nowMs - startedAt !in 0..OpenRouterAuth.VERIFIER_TTL_MS) return null
        return stored.substringAfter(':').ifEmpty { null }
    }

    fun clearPendingSignIn() = putSecret(PENDING_SIGN_IN, "")

    companion object {
        private const val PREFS_NAME = "rital_secure_keys"
        private const val LEGACY_FALLBACK_PREFS_NAME = "rital_secure_keys_fallback"
        private const val KEY_PREFIX = "key_"
        private const val SERVER_PREFIX = "server_of_key_"
        private const val PENDING_SIGN_IN = "pending_openrouter_sign_in"
    }
}
