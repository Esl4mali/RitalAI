package com.ritalai.app.data

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import com.ritalai.app.core.model.AIProvider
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

    /** True when keys are persisted in the encrypted store; false means session-only memory. */
    val isPersistent: Boolean
        get() = prefs != null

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

    fun getApiKey(provider: AIProvider): String {
        val key = "$KEY_PREFIX${provider.rawValue}"
        val stored = prefs?.let { p -> runCatching { p.getString(key, "") }.getOrNull() }.orEmpty()
        return stored.ifEmpty { memoryFallback[key].orEmpty() }
    }

    fun setApiKey(provider: AIProvider, key: String) {
        val prefKey = "$KEY_PREFIX${provider.rawValue}"
        val trimmed = key.trim()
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

    companion object {
        private const val PREFS_NAME = "rital_secure_keys"
        private const val LEGACY_FALLBACK_PREFS_NAME = "rital_secure_keys_fallback"
        private const val KEY_PREFIX = "key_"
    }
}
