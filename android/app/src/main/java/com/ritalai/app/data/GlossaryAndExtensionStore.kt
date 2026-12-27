package com.ritalai.app.data

import android.content.Context
import com.ritalai.app.core.model.CustomGlossaryEntry
import com.ritalai.app.core.model.ExternalExtension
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
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.InetAddress
import java.util.UUID

class GlossaryAndExtensionStore(context: Context) {
    private val glossaryFile = File(context.filesDir, "custom_glossary.json")
    private val extensionFile = File(context.filesDir, "external_extensions.json")
    private val mutex = Mutex()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    @Volatile
    private var loaded = false

    private val _glossaries = MutableStateFlow<List<CustomGlossaryEntry>>(emptyList())
    val glossaries: StateFlow<List<CustomGlossaryEntry>> = _glossaries.asStateFlow()

    private val _extensions = MutableStateFlow<List<ExternalExtension>>(ExternalExtension.curatedDefaults)
    val extensions: StateFlow<List<ExternalExtension>> = _extensions.asStateFlow()

    init {
        scope.launch {
            mutex.withLock { ensureLoadedLocked() }
        }
    }

    private suspend fun ensureLoadedLocked() {
        if (loaded) return
        val (loadedGlossaries, loadedExtensions) = withContext(Dispatchers.IO) {
            loadGlossaries() to loadExtensions()
        }
        _glossaries.value = loadedGlossaries
        _extensions.value = loadedExtensions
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

    private fun loadGlossaries(): List<CustomGlossaryEntry> {
        if (!glossaryFile.exists()) return emptyList()
        if (glossaryFile.length() > MAX_FILE_BYTES) {
            backupCorrupt(glossaryFile)
            return emptyList()
        }
        return try {
            val arr = JSONArray(glossaryFile.readText())
            buildList {
                val limit = minOf(arr.length(), MAX_GLOSSARY_ITEMS)
                for (i in 0 until limit) {
                    val o = arr.optJSONObject(i) ?: continue
                    val term = o.optStringOrEmpty("term").trim()
                    val def = o.optStringOrEmpty("definition").trim()
                    if (term.isEmpty() || def.isEmpty()) continue
                    add(
                        CustomGlossaryEntry(
                            id = o.optStringOrEmpty("id").ifEmpty { UUID.randomUUID().toString() },
                            term = term,
                            definition = def,
                            category = o.optStringOrEmpty("category").ifEmpty { null },
                            example = o.optStringOrEmpty("example").ifEmpty { null },
                        )
                    )
                }
            }
        } catch (_: Exception) {
            backupCorrupt(glossaryFile)
            emptyList()
        }
    }

    private fun loadExtensions(): List<ExternalExtension> {
        if (!extensionFile.exists()) return ExternalExtension.curatedDefaults
        if (extensionFile.length() > MAX_FILE_BYTES) {
            backupCorrupt(extensionFile)
            return ExternalExtension.curatedDefaults
        }
        return try {
            val arr = JSONArray(extensionFile.readText())
            val parsed = buildList {
                val limit = minOf(arr.length(), MAX_EXTENSION_ITEMS)
                for (i in 0 until limit) {
                    val o = arr.optJSONObject(i) ?: continue
                    val name = o.optStringOrEmpty("name").trim()
                    val endpoint = o.optStringOrEmpty("endpoint").trim()
                    if (name.isEmpty() || endpoint.isEmpty() || !isSafeExtensionEndpoint(endpoint)) continue
                    add(
                        ExternalExtension(
                            id = o.optStringOrEmpty("id").ifEmpty { UUID.randomUUID().toString() },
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
            backupCorrupt(extensionFile)
            ExternalExtension.curatedDefaults
        }
    }

    suspend fun addGlossaryEntry(entry: CustomGlossaryEntry) {
        mutex.withLock {
            ensureLoadedLocked()
            val next = (listOf(entry) + _glossaries.value.filterNot { it.term.equals(entry.term, ignoreCase = true) })
                .take(MAX_GLOSSARY_ITEMS)
            _glossaries.value = next
            saveGlossaries(next)
        }
    }

    suspend fun importGlossaryEntries(entries: List<CustomGlossaryEntry>) {
        mutex.withLock {
            ensureLoadedLocked()
            val byTerm = LinkedHashMap<String, CustomGlossaryEntry>()
            for (existing in _glossaries.value) byTerm[existing.term.lowercase()] = existing
            for (incoming in entries) byTerm[incoming.term.lowercase()] = incoming
            val next = byTerm.values.toList().take(MAX_GLOSSARY_ITEMS)
            _glossaries.value = next
            saveGlossaries(next)
        }
    }

    suspend fun deleteGlossaryEntry(id: String) {
        mutex.withLock {
            ensureLoadedLocked()
            val next = _glossaries.value.filterNot { it.id == id }
            _glossaries.value = next
            saveGlossaries(next)
        }
    }

    suspend fun clearGlossaries() {
        mutex.withLock {
            loaded = true
            _glossaries.value = emptyList()
            saveGlossaries(emptyList())
        }
    }

    suspend fun addExtension(ext: ExternalExtension) {
        if (!isSafeExtensionEndpoint(ext.endpoint)) return
        mutex.withLock {
            ensureLoadedLocked()
            val next = (_extensions.value.filterNot { it.id == ext.id } + ext).take(MAX_EXTENSION_ITEMS)
            _extensions.value = next
            saveExtensions(next)
        }
    }

    suspend fun toggleExtension(id: String, enabled: Boolean) {
        mutex.withLock {
            ensureLoadedLocked()
            val next = _extensions.value.map { if (it.id == id) it.copy(isEnabled = enabled) else it }
            _extensions.value = next
            saveExtensions(next)
        }
    }

    suspend fun deleteExtension(id: String) {
        mutex.withLock {
            ensureLoadedLocked()
            val next = _extensions.value.filterNot { it.id == id }
            _extensions.value = next
            saveExtensions(next)
        }
    }

    suspend fun resetExtensions() {
        mutex.withLock {
            loaded = true
            _extensions.value = ExternalExtension.curatedDefaults
            saveExtensions(ExternalExtension.curatedDefaults)
        }
    }

    fun parseExtensionFile(rawJson: String): ExternalExtension? = Companion.parseExtensionFile(rawJson)

    fun parseExtensionFiles(rawJson: String): List<ExternalExtension> = Companion.parseExtensionFiles(rawJson)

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

    companion object {
        private const val MAX_FILE_BYTES = 4L * 1024L * 1024L
        private const val MAX_GLOSSARY_ITEMS = 5000
        private const val MAX_EXTENSION_ITEMS = 100

        fun parseExtensionFile(rawJson: String): ExternalExtension? =
            parseExtensionFiles(rawJson).firstOrNull()

        /** Parses either a single extension JSON object or a macOS `.auraext` JSON array, minting fresh UUIDs. */
        fun parseExtensionFiles(rawJson: String): List<ExternalExtension> {
            val trimmed = rawJson.trim()
            if (trimmed.isEmpty()) return emptyList()
            return try {
                if (trimmed.startsWith("[")) {
                    val arr = JSONArray(trimmed)
                    buildList {
                        val limit = minOf(arr.length(), MAX_EXTENSION_ITEMS)
                        for (i in 0 until limit) {
                            arr.optJSONObject(i)?.let(::parseSingleObject)?.let(::add)
                        }
                    }
                } else {
                    listOfNotNull(parseSingleObject(JSONObject(trimmed)))
                }
            } catch (_: Exception) {
                emptyList()
            }
        }

        private fun parseSingleObject(o: JSONObject): ExternalExtension? {
            val name = o.optStringOrEmpty("name").trim()
            val endpoint = o.optStringOrEmpty("endpoint").trim()
            if (name.isEmpty() || endpoint.isEmpty() || !isSafeExtensionEndpoint(endpoint)) return null
            // Always mint a fresh UUID so imported extensions can never overwrite built-in entries.
            return ExternalExtension(
                id = UUID.randomUUID().toString(),
                name = name,
                subtitle = o.optStringOrEmpty("subtitle"),
                kind = ExternalExtension.Kind.fromRaw(o.optStringOrEmpty("kind")),
                endpoint = endpoint,
                jsonResponsePath = o.optStringOrEmpty("jsonResponsePath").ifEmpty { null },
                isEnabled = o.optBoolean("isEnabled", true),
            )
        }

        /** Requires HTTPS and rejects loopback, link-local, private-network SSRF and URL parser-confusion tricks. */
        fun isSafeExtensionEndpoint(rawEndpoint: String): Boolean {
            val trimmed = rawEndpoint.trim()
            if (trimmed.isEmpty() || trimmed.contains('\\') || trimmed.any { it.isWhitespace() || it.isISOControl() }) {
                return false
            }
            val probe = trimmed.replace("{text}", "sample")
            val authorityPart = probe.substringAfter("://", "").substringBefore('/')
            if ('@' in authorityPart) return false
            val url = probe.toHttpUrlOrNull() ?: return false
            if (url.scheme != "https") return false
            if (url.username.isNotEmpty() || url.password.isNotEmpty()) return false
            val host = url.host.lowercase().trim('[', ']')
            if (host.isEmpty() ||
                host == "localhost" ||
                host.endsWith(".localhost") ||
                host.endsWith(".local") ||
                host.endsWith(".internal") ||
                host == "10.0.2.2" ||
                host == "169.254.169.254" ||
                host == "0.0.0.0" ||
                host == "::1" ||
                host == "127.0.0.1"
            ) {
                return false
            }
            if (isNumericIpHost(host)) {
                val addr = runCatching { InetAddress.getByName(host) }.getOrNull() ?: return false
                if (addr.isAnyLocalAddress ||
                    addr.isLoopbackAddress ||
                    addr.isLinkLocalAddress ||
                    addr.isSiteLocalAddress ||
                    addr.isMulticastAddress
                ) {
                    return false
                }
                val bytes = addr.address
                if (bytes.size == 4) {
                    val b0 = bytes[0].toInt() and 0xFF
                    val b1 = bytes[1].toInt() and 0xFF
                    // Reject CGNAT 100.64.0.0/10 and 0.0.0.0/8.
                    if (b0 == 0 || (b0 == 100 && b1 in 64..127)) return false
                }
            }
            return true
        }

        private fun isNumericIpHost(host: String): Boolean =
            host.contains(':') || host.all { it.isDigit() || it == '.' }
    }
}
