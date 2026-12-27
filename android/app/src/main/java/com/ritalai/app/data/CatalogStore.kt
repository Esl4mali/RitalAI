package com.ritalai.app.data

import android.content.Context
import com.ritalai.app.core.model.ModelCatalog
import com.ritalai.app.core.model.ModelCatalogs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.cancellation.CancellationException

/** Loads the bundled model catalogue and refreshes it from the repository, never blocking a request. */
class CatalogStore(private val context: Context, client: OkHttpClient) {
    private val http = client.newBuilder().callTimeout(5, TimeUnit.SECONDS).build()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val mutex = Mutex()
    private val refreshing = AtomicBoolean(false)
    private val cacheFile get() = File(context.filesDir, "model_catalog.json")
    private val prefs by lazy { context.getSharedPreferences("rital_catalog", Context.MODE_PRIVATE) }

    @Volatile
    private var localLoaded = false

    fun loadAsync() {
        scope.launch {
            mutex.withLock { ensureLocalLoadedLocked() }
        }
    }

    private fun backupCorrupt(target: File) {
        val backup = File(target.parentFile, "${target.name}.corrupt")
        runCatching {
            if (backup.exists()) backup.delete()
            if (!target.renameTo(backup)) {
                target.copyTo(backup, overwrite = true)
                target.delete()
            }
        }
    }

    private fun ensureLocalLoadedLocked() {
        if (localLoaded) return
        runCatching { context.assets.open("models.json").bufferedReader().use { it.readText() } }
            .getOrNull()
            ?.let(ModelCatalog::parse)
            ?.let(ModelCatalogs::installBundled)
        if (cacheFile.exists()) {
            val cached = runCatching {
                if (cacheFile.length() > MAX_BYTES) null else cacheFile.readText()
            }.getOrNull()?.let(ModelCatalog::parse)
            if (cached != null) {
                ModelCatalogs.installRefreshed(cached)
            } else {
                backupCorrupt(cacheFile)
            }
        }
        localLoaded = true
    }

    fun refreshIfStale() {
        if (!refreshing.compareAndSet(false, true)) return
        scope.launch {
            try {
                mutex.withLock { ensureLocalLoadedLocked() }
                val age = System.currentTimeMillis() - prefs.getLong(KEY_LAST_ATTEMPT, 0L)
                if (age in 0 until REFRESH_INTERVAL_MS) return@launch
                val raw = download() ?: return@launch
                val parsed = ModelCatalog.parse(raw) ?: return@launch
                // Only record successful refresh time and only write disk if the copy isn't a downgrade.
                prefs.edit().putLong(KEY_LAST_ATTEMPT, System.currentTimeMillis()).apply()
                if (!ModelCatalogs.canInstallRefreshed(parsed)) return@launch
                mutex.withLock {
                    if (ModelCatalogs.installRefreshed(parsed)) {
                        val temp = File(context.filesDir, "model_catalog.json.tmp")
                        temp.writeText(raw)
                        if (!temp.renameTo(cacheFile)) {
                            cacheFile.writeText(raw)
                            temp.delete()
                        }
                    }
                }
            } catch (e: CancellationException) {
                throw e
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
