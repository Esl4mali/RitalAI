package com.ritalai.app.data

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.service.OpenRouterAuth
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

    private val prefs: SharedPreferences? by lazy {
        createEncryptedPrefs(context)?.also { encrypted ->
            migrateLegacyPlaintextPrefs(encrypted)
        }
    }

    /** False during a Keystore failure, when a missing key proves nothing. */
    fun canReadKeys(): Boolean = prefs?.let { runCatching { it.all }.isSuccess } == true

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
        editor.apply()
        runCatching { legacy.edit().clear().apply() }
    }

    fun getApiKey(provider: AIProvider): String = getSecret("$KEY_PREFIX${provider.rawValue}")

    private fun getSecret(key: String): String {
        val stored = prefs?.let { p -> runCatching { p.getString(key, "") }.getOrNull() }.orEmpty()
        return stored.ifEmpty { memoryFallback[key].orEmpty() }
    }

    fun setApiKey(provider: AIProvider, key: String) = putSecret("$KEY_PREFIX${provider.rawValue}", key)

    private fun putSecret(prefKey: String, value: String) {
        val trimmed = value.trim()
        val encrypted = prefs
        if (encrypted != null) {
            runCatching { encrypted.edit().putString(prefKey, trimmed).apply() }
                .onFailure { memoryFallback[prefKey] = trimmed }
        } else {
            memoryFallback[prefKey] = trimmed
        }
    }

    fun hasApiKey(provider: AIProvider): Boolean =
        !provider.requiresAPIKey || getApiKey(provider).isNotBlank()

    /** Providers that have a stored key. Reads the encrypted store, so call it off the main thread. */
    fun providersWithKeys(): Set<AIProvider> = AIProvider.entries.filterTo(mutableSetOf()) { getApiKey(it).isNotBlank() }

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
        private const val PENDING_SIGN_IN = "pending_openrouter_sign_in"
    }
}
