package com.ritalai.app.data

import android.content.Context
import com.ritalai.app.core.model.HistoryItem
import com.ritalai.app.core.service.optStringOrEmpty
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

class HistoryStore(context: Context) {
    private val file = File(context.filesDir, "rital_history.json")
    private val maxItems = 200
    private val mutex = Mutex()

    private val _items = MutableStateFlow<List<HistoryItem>>(emptyList())
    val items: StateFlow<List<HistoryItem>> = _items.asStateFlow()

    init {
        // Load synchronously so an early add() can never overwrite persisted history with [].
        _items.value = loadSync()
    }

    private fun loadSync(): List<HistoryItem> {
        if (!file.exists()) return emptyList()
        return try {
            val arr = JSONArray(file.readText())
            buildList {
                for (i in 0 until arr.length()) {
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
            emptyList()
        }
    }

    private suspend fun persist(list: List<HistoryItem>) = withContext(Dispatchers.IO) {
        val arr = JSONArray()
        for (item in list) {
            arr.put(
                JSONObject()
                    .put("id", item.id)
                    .put("actionRaw", item.actionRaw)
                    .put("inputText", item.inputText)
                    .put("outputText", item.outputText)
                    .put("engineLabel", item.engineLabel)
                    .put("targetLanguageRaw", item.targetLanguageRaw ?: "")
                    .put("createdAtEpochMs", item.createdAtEpochMs)
            )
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
            val updated = (listOf(item) + _items.value.filterNot {
                it.inputText == item.inputText && it.outputText == item.outputText && it.actionRaw == item.actionRaw
            }).take(maxItems)
            _items.value = updated
            persist(updated)
        }
    }

    suspend fun delete(id: String) {
        mutex.withLock {
            val updated = _items.value.filterNot { it.id == id }
            _items.value = updated
            persist(updated)
        }
    }

    suspend fun clear() {
        mutex.withLock {
            _items.value = emptyList()
            withContext(Dispatchers.IO) {
                if (file.exists()) file.delete()
            }
        }
    }
}
