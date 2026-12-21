package com.ritalai.app.data

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import com.ritalai.app.core.model.AIProvider

class SecureKeyStore(context: Context) {
    private val prefs: SharedPreferences = try {
        val masterKey = MasterKey.Builder(context)
            .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
            .build()
        EncryptedSharedPreferences.create(
            context,
            "rital_secure_keys",
            masterKey,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
    } catch (_: Exception) {
        // Fallback only if Keystore is unavailable on a broken ROM
        context.getSharedPreferences("rital_secure_keys_fallback", Context.MODE_PRIVATE)
    }

    fun getApiKey(provider: AIProvider): String =
        prefs.getString("key_${provider.rawValue}", "").orEmpty()

    fun setApiKey(provider: AIProvider, key: String) {
        prefs.edit().putString("key_${provider.rawValue}", key.trim()).apply()
    }

    fun hasApiKey(provider: AIProvider): Boolean =
        !provider.requiresAPIKey || getApiKey(provider).isNotBlank()
}
