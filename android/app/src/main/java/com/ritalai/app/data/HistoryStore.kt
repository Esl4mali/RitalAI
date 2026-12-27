package com.ritalai.app.data

import android.content.Context
import com.ritalai.app.core.model.HistoryItem
import com.ritalai.app.core.service.optStringOrEmpty
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

class HistoryStore(context: Context) {
    private val file = File(context.filesDir, "rital_history.json")
    private val maxItems = 200
    private val maxFileBytes = 4L * 1024L * 1024L
    private val maxFieldChars = 100_000 // keeps even one escaped item under maxFileBytes
    private val mutex = Mutex()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    @Volatile
    private var loaded = false

    private val _items = MutableStateFlow<List<HistoryItem>>(emptyList())
    val items: StateFlow<List<HistoryItem>> = _items.asStateFlow()

    init {
        scope.launch {
            mutex.withLock { ensureLoadedLocked() }
        }
    }

    private suspend fun ensureLoadedLocked() {
        if (loaded) return
        _items.value = withContext(Dispatchers.IO) { loadSync() }
        loaded = true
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

    private fun loadSync(): List<HistoryItem> {
        if (!file.exists()) return emptyList()
        if (file.length() > maxFileBytes) {
            backupCorrupt(file)
            return emptyList()
        }
        return try {
            val arr = JSONArray(file.readText())
            buildList {
                val limit = minOf(arr.length(), maxItems)
                for (i in 0 until limit) {
                    val o = arr.optJSONObject(i) ?: continue
                    add(
                        HistoryItem(
                            id = o.optStringOrEmpty("id"),
                            actionRaw = o.optStringOrEmpty("actionRaw"),
                            inputText = o.optStringOrEmpty("inputText"),
                            outputText = o.optStringOrEmpty("outputText"),
                            engineLabel = o.optStringOrEmpty("engineLabel"),
                            targetLanguageRaw = o.optStringOrEmpty("targetLanguageRaw").ifEmpty { null },
                            createdAtEpochMs = o.optLong("createdAtEpochMs", 0L),
                        )
                    )
                }
            }
        } catch (_: Exception) {
            backupCorrupt(file)
            emptyList()
        }
    }

    private suspend fun persist(list: List<HistoryItem>) = withContext(Dispatchers.IO) {
        val arr = JSONArray()
        var bytes = 2L // "[]"
        for (item in list) {
            val o = JSONObject()
                    .put("id", item.id)
                    .put("actionRaw", item.actionRaw)
                    .put("inputText", item.inputText.take(maxFieldChars))
                    .put("outputText", item.outputText.take(maxFieldChars))
                    .put("engineLabel", item.engineLabel)
                    .put("targetLanguageRaw", item.targetLanguageRaw ?: "")
                    .put("createdAtEpochMs", item.createdAtEpochMs)
            bytes += o.toString().toByteArray().size + 1
            if (bytes > maxFileBytes) break // newest first, so the oldest are dropped
            arr.put(o)
        }
        val tmp = File(file.parentFile, "${file.name}.tmp")
        tmp.writeText(arr.toString())
        if (!tmp.renameTo(file)) {
            file.writeText(arr.toString())
            tmp.delete()
        }
    }

    suspend fun add(item: HistoryItem) {
        if (item.inputText.isBlank() || item.outputText.isBlank()) return
        mutex.withLock {
            ensureLoadedLocked()
            val updated = (listOf(item) + _items.value.filterNot {
                it.inputText == item.inputText && it.outputText == item.outputText && it.actionRaw == item.actionRaw
            }).take(maxItems)
            _items.value = updated
            persist(updated)
        }
    }

    suspend fun delete(id: String) {
        mutex.withLock {
            ensureLoadedLocked()
            val updated = _items.value.filterNot { it.id == id }
            _items.value = updated
            persist(updated)
        }
    }

    suspend fun clear() {
        mutex.withLock {
            loaded = true
            _items.value = emptyList()
            withContext(Dispatchers.IO) {
                if (file.exists()) file.delete()
            }
        }
    }
}
