package com.ritalai.app.data

import android.content.Context
import com.ritalai.app.core.model.CustomGlossaryEntry
import com.ritalai.app.core.model.ExternalExtension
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

class GlossaryAndExtensionStore(context: Context) {
    private val glossaryFile = File(context.filesDir, "custom_glossary.json")
    private val extensionFile = File(context.filesDir, "external_extensions.json")
    private val mutex = Mutex()

    private val _glossaries = MutableStateFlow<List<CustomGlossaryEntry>>(emptyList())
    val glossaries: StateFlow<List<CustomGlossaryEntry>> = _glossaries.asStateFlow()

    private val _extensions = MutableStateFlow<List<ExternalExtension>>(ExternalExtension.curatedDefaults)
    val extensions: StateFlow<List<ExternalExtension>> = _extensions.asStateFlow()

    init {
        // Load before any mutation can run, otherwise an early write would clobber stored data.
        _glossaries.value = loadGlossaries()
        _extensions.value = loadExtensions()
    }

    private fun loadGlossaries(): List<CustomGlossaryEntry> {
        return try {
            if (!glossaryFile.exists()) return emptyList()
            val arr = JSONArray(glossaryFile.readText())
            buildList {
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val term = o.optStringOrEmpty("term").trim()
                    val def = o.optStringOrEmpty("definition").trim()
                    if (term.isEmpty() || def.isEmpty()) continue
                    add(
                        CustomGlossaryEntry(
                            id = o.optStringOrEmpty("id").ifEmpty { java.util.UUID.randomUUID().toString() },
                            term = term,
                            definition = def,
                            category = o.optStringOrEmpty("category").ifEmpty { null },
                            example = o.optStringOrEmpty("example").ifEmpty { null },
                        )
                    )
                }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun loadExtensions(): List<ExternalExtension> {
        return try {
            if (!extensionFile.exists()) return ExternalExtension.curatedDefaults
            val arr = JSONArray(extensionFile.readText())
            val parsed = buildList {
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val name = o.optStringOrEmpty("name").trim()
                    val endpoint = o.optStringOrEmpty("endpoint").trim()
                    if (name.isEmpty() || endpoint.isEmpty()) continue
                    add(
                        ExternalExtension(
                            id = o.optStringOrEmpty("id").ifEmpty { java.util.UUID.randomUUID().toString() },
                            name = name,
                            subtitle = o.optStringOrEmpty("subtitle"),
                            kind = ExternalExtension.Kind.fromRaw(o.optStringOrEmpty("kind")),
                            endpoint = endpoint,
                            jsonResponsePath = o.optStringOrEmpty("jsonResponsePath").ifEmpty { null },
                            isEnabled = o.optBoolean("isEnabled", true),
                        )
                    )
                }
            }
            parsed.ifEmpty { ExternalExtension.curatedDefaults }
        } catch (_: Exception) {
            ExternalExtension.curatedDefaults
        }
    }

    suspend fun addGlossaryEntry(entry: CustomGlossaryEntry) {
        mutex.withLock {
            val next = listOf(entry) + _glossaries.value.filterNot { it.term.equals(entry.term, ignoreCase = true) }
            _glossaries.value = next
            saveGlossaries(next)
        }
    }

    suspend fun importGlossaryEntries(entries: List<CustomGlossaryEntry>) {
        mutex.withLock {
            val byTerm = LinkedHashMap<String, CustomGlossaryEntry>()
            for (existing in _glossaries.value) byTerm[existing.term.lowercase()] = existing
            for (incoming in entries) byTerm[incoming.term.lowercase()] = incoming
            val next = byTerm.values.toList()
            _glossaries.value = next
            saveGlossaries(next)
        }
    }

    suspend fun deleteGlossaryEntry(id: String) {
        mutex.withLock {
            val next = _glossaries.value.filterNot { it.id == id }
            _glossaries.value = next
            saveGlossaries(next)
        }
    }

    suspend fun clearGlossaries() {
        mutex.withLock {
            _glossaries.value = emptyList()
            saveGlossaries(emptyList())
        }
    }

    suspend fun addExtension(ext: ExternalExtension) {
        mutex.withLock {
            val next = _extensions.value.filterNot { it.id == ext.id } + ext
            _extensions.value = next
            saveExtensions(next)
        }
    }

    suspend fun toggleExtension(id: String, enabled: Boolean) {
        mutex.withLock {
            val next = _extensions.value.map { if (it.id == id) it.copy(isEnabled = enabled) else it }
            _extensions.value = next
            saveExtensions(next)
        }
    }

    suspend fun deleteExtension(id: String) {
        mutex.withLock {
            val next = _extensions.value.filterNot { it.id == id }
            _extensions.value = next
            saveExtensions(next)
        }
    }

    suspend fun resetExtensions() {
        mutex.withLock {
            _extensions.value = ExternalExtension.curatedDefaults
            saveExtensions(ExternalExtension.curatedDefaults)
        }
    }

    fun parseExtensionFile(rawJson: String): ExternalExtension? = try {
        val o = JSONObject(rawJson.trim())
        val name = o.optStringOrEmpty("name").trim()
        val endpoint = o.optStringOrEmpty("endpoint").trim()
        if (name.isEmpty() || endpoint.isEmpty()) null
        else ExternalExtension(
            id = o.optStringOrEmpty("id").ifEmpty { java.util.UUID.randomUUID().toString() },
            name = name,
            subtitle = o.optStringOrEmpty("subtitle"),
            kind = ExternalExtension.Kind.fromRaw(o.optStringOrEmpty("kind")),
            endpoint = endpoint,
            jsonResponsePath = o.optStringOrEmpty("jsonResponsePath").ifEmpty { null },
            isEnabled = o.optBoolean("isEnabled", true),
        )
    } catch (_: Exception) {
        null
    }

    private suspend fun saveGlossaries(list: List<CustomGlossaryEntry>) = withContext(Dispatchers.IO) {
        val arr = JSONArray()
        for (e in list) {
            arr.put(
                JSONObject()
                    .put("id", e.id)
                    .put("term", e.term)
                    .put("definition", e.definition)
                    .put("category", e.category ?: "")
                    .put("example", e.example ?: "")
            )
        }
        writeAtomically(glossaryFile, arr.toString())
    }

    private suspend fun saveExtensions(list: List<ExternalExtension>) = withContext(Dispatchers.IO) {
        val arr = JSONArray()
        for (ext in list) {
            arr.put(
                JSONObject()
                    .put("id", ext.id)
                    .put("name", ext.name)
                    .put("subtitle", ext.subtitle)
                    .put("kind", ext.kind.rawValue)
                    .put("endpoint", ext.endpoint)
                    .put("jsonResponsePath", ext.jsonResponsePath ?: "")
                    .put("isEnabled", ext.isEnabled)
            )
        }
        writeAtomically(extensionFile, arr.toString())
    }

    private fun writeAtomically(target: File, content: String) {
        val tmp = File(target.parentFile, "${target.name}.tmp")
        tmp.writeText(content)
        if (!tmp.renameTo(target)) {
            target.writeText(content)
            tmp.delete()
        }
    }
}
