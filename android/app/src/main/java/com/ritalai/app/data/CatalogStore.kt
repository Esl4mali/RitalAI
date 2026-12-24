package com.ritalai.app.data

import android.content.Context
import com.ritalai.app.core.model.ModelCatalog
import com.ritalai.app.core.model.ModelCatalogs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** Loads the bundled model catalogue and refreshes it from the repository, never blocking a request. */
class CatalogStore(private val context: Context, client: OkHttpClient) {
    private val http = client.newBuilder().callTimeout(5, TimeUnit.SECONDS).build()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val refreshing = AtomicBoolean(false)
    private val cacheFile get() = File(context.filesDir, "model_catalog.json")
    private val prefs by lazy { context.getSharedPreferences("rital_catalog", Context.MODE_PRIVATE) }

    /** Small local files only, so it is safe to call while the app starts. */
    fun loadLocal() {
        runCatching { context.assets.open("models.json").bufferedReader().use { it.readText() } }
            .getOrNull()
            ?.let(ModelCatalog::parse)
            ?.let(ModelCatalogs::installBundled)
        runCatching { cacheFile.takeIf { it.exists() }?.readText() }
            .getOrNull()
            ?.let(ModelCatalog::parse)
            ?.let(ModelCatalogs::installRefreshed)
    }

    fun refreshIfStale() {
        if (!refreshing.compareAndSet(false, true)) return
        scope.launch {
            try {
                val age = System.currentTimeMillis() - prefs.getLong(KEY_LAST_ATTEMPT, 0L)
                if (age in 0 until REFRESH_INTERVAL_MS) return@launch
                prefs.edit().putLong(KEY_LAST_ATTEMPT, System.currentTimeMillis()).apply()
                val raw = download() ?: return@launch
                val parsed = ModelCatalog.parse(raw) ?: return@launch
                val temp = File(context.filesDir, "model_catalog.json.tmp")
                temp.writeText(raw)
                if (temp.renameTo(cacheFile)) ModelCatalogs.installRefreshed(parsed)
            } catch (_: Exception) {
                // Keep the last good copy.
            } finally {
                refreshing.set(false)
            }
        }
    }

    private fun download(): String? {
        val request = Request.Builder().url(CATALOG_URL).build()
        return http.newCall(request).execute().use { response ->
            if (!response.isSuccessful) return@use null
            val source = response.body?.source() ?: return@use null
            // request() is true only when more than the cap is available.
            if (source.request(MAX_BYTES + 1L)) null else source.readUtf8()
        }
    }

    private companion object {
        const val CATALOG_URL = "https://raw.githubusercontent.com/Esl4mali/RitalAI/main/catalog/models.json"
        const val MAX_BYTES = 256L * 1024L
        const val REFRESH_INTERVAL_MS = 24L * 60 * 60 * 1000
        const val KEY_LAST_ATTEMPT = "last_attempt"
    }
}
