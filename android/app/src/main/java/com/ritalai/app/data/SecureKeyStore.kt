package com.ritalai.app.data

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import com.ritalai.app.core.model.AIProvider

class SecureKeyStore(private val context: Context) {
    private val prefs: SharedPreferences by lazy {
        createEncryptedPrefs(context) ?: run {
            // Clear corrupted keyset once and retry before falling back
            runCatching { context.deleteSharedPreferences(PREFS_NAME) }
            createEncryptedPrefs(context)
                ?: context.getSharedPreferences(FALLBACK_PREFS_NAME, Context.MODE_PRIVATE)
        }
    }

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

    fun getApiKey(provider: AIProvider): String =
        prefs.getString("key_${provider.rawValue}", "").orEmpty()

    fun setApiKey(provider: AIProvider, key: String) {
        prefs.edit().putString("key_${provider.rawValue}", key.trim()).apply()
    }

    fun hasApiKey(provider: AIProvider): Boolean =
        !provider.requiresAPIKey || getApiKey(provider).isNotBlank()

    companion object {
        private const val PREFS_NAME = "rital_secure_keys"
        private const val FALLBACK_PREFS_NAME = "rital_secure_keys_fallback"
    }
}
