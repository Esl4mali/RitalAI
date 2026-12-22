package com.ritalai.app.core.service

import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.ModelInfo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.util.concurrent.TimeUnit

object ModelCatalogService {
    private val client = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .build()

    fun makeModelsListRequest(
        provider: AIProvider,
        apiKey: String,
        baseURL: String,
    ): Request {
        val trimmedKey = apiKey.trim()
        if (!provider.allowsUnauthenticatedModelList && trimmedKey.isEmpty()) {
            throw AIRequestException.MissingAPIKey(provider)
        }
        val normalizedBase = baseURL.trim().trimEnd('/')
        val endpoint = when (provider) {
            AIProvider.GEMINI -> "$normalizedBase/models?pageSize=100"
            AIProvider.ANTHROPIC -> "$normalizedBase/models?limit=100"
            else -> "$normalizedBase/models"
        }

        val builder = Request.Builder().url(endpoint).get()
        when (provider) {
            AIProvider.GEMINI -> builder.header("x-goog-api-key", trimmedKey)
            AIProvider.ANTHROPIC -> {
                builder.header("x-api-key", trimmedKey)
                builder.header("anthropic-version", "2023-06-01")
            }
            else -> {
                if (trimmedKey.isNotEmpty()) builder.header("Authorization", "Bearer $trimmedKey")
                if (provider == AIProvider.OPENROUTER) builder.header("X-Title", "RitalAI-Android")
            }
        }
        return builder.build()
    }

    fun parseModelsResponse(raw: String, provider: AIProvider): List<ModelInfo> {
        val json = try {
            JSONObject(raw)
        } catch (_: Exception) {
            return emptyList()
        }

        return when (provider) {
            AIProvider.GEMINI -> {
                val models = json.optJSONArray("models") ?: return emptyList()
                val excluded = listOf(
                    "embedding", "aqa", "imagen", "veo", "tts", "bison", "gecko",
                    "lyria", "genie", "nano-banana", "-image", "transcribe",
                    "robotics", "computer-use", "deep-research", "antigravity",
                    "decision", "live"
                )
                val seen = mutableSetOf<String>()
                val out = mutableListOf<ModelInfo>()
                for (i in 0 until models.length()) {
                    val item = models.optJSONObject(i) ?: continue
                    val rawName = item.optStringOrEmpty("name")
                    if (rawName.isEmpty()) continue
                    val id = rawName.removePrefix("models/")
                    val lower = id.lowercase()
                    if (excluded.any { lower.contains(it) }) continue
                    val methods = item.optJSONArray("supportedGenerationMethods")
                    if (methods != null) {
                        var hasGenerate = false
                        for (j in 0 until methods.length()) {
                            if (methods.optStringOrEmpty(j) == "generateContent") hasGenerate = true
                        }
                        if (!hasGenerate) continue
                    }
                    if (seen.add(id)) {
                        val display = item.optStringOrEmpty("displayName").ifBlank { id }
                        out.add(ModelInfo(id = id, displayName = display))
                    }
                }
                out.sortedWith(
                    compareByDescending<ModelInfo> { geminiPriorityRank(it.id) }
                        .thenByDescending { it.id }
                )
            }

            AIProvider.ANTHROPIC -> {
                val list = json.optJSONArray("data") ?: return emptyList()
                val seen = mutableSetOf<String>()
                buildList {
                    for (i in 0 until list.length()) {
                        val item = list.optJSONObject(i) ?: continue
                        val id = item.optStringOrEmpty("id")
                        if (id.isNotEmpty() && seen.add(id)) {
                            add(ModelInfo(id, item.optStringOrEmpty("display_name").ifBlank { id }))
                        }
                    }
                }
            }

            AIProvider.OPENAI -> {
                val list = json.optJSONArray("data") ?: return emptyList()
                val excluded = listOf(
                    "embedding", "tts", "whisper", "dall-e", "moderation",
                    "babbage", "davinci", "audio", "transcribe", "realtime", "sora", "image"
                )
                val seen = mutableSetOf<String>()
                val rows = mutableListOf<Pair<ModelInfo, Long>>()
                for (i in 0 until list.length()) {
                    val item = list.optJSONObject(i) ?: continue
                    val id = item.optStringOrEmpty("id")
                    if (id.isEmpty()) continue
                    val lower = id.lowercase()
                    val isChat = lower.startsWith("gpt-") || lower.startsWith("chatgpt-") ||
                        lower.startsWith("o1") || lower.startsWith("o3") || lower.startsWith("o4")
                    if (!isChat || excluded.any { lower.contains(it) }) continue
                    if (seen.add(id)) {
                        rows.add(ModelInfo(id, id) to item.optLong("created", 0L))
                    }
                }
                rows.sortedWith(compareByDescending<Pair<ModelInfo, Long>> { it.second }.thenByDescending { it.first.id })
                    .map { it.first }
            }

            else -> {
                val openRouterExcluded = listOf(
                    "embedding", "tts", "whisper", "dall-e", "lyria", "genie",
                    "nano-banana", "imagen", "sora", "transcribe", "moderation"
                )
                val list = json.optJSONArray("data")
                if (list != null) {
                    val seen = mutableSetOf<String>()
                    val rows = mutableListOf<Pair<ModelInfo, Long>>()
                    for (i in 0 until list.length()) {
                        val item = list.optJSONObject(i) ?: continue
                        val id = item.optStringOrEmpty("id")
                        if (id.isEmpty()) continue
                        if (provider == AIProvider.OPENROUTER) {
                            val lower = id.lowercase()
                            if (lower.endsWith(":batch") || lower.endsWith(":tee")) continue
                            if (openRouterExcluded.any { lower.contains(it) }) continue
                        }
                        if (seen.add(id)) {
                            val name = item.optStringOrEmpty("name").ifBlank { id }
                            rows.add(ModelInfo(id, name) to item.optLong("created", 0L))
                        }
                    }
                    return if (provider != AIProvider.OPENROUTER && rows.any { it.second > 0 }) {
                        rows.sortedByDescending { it.second }.map { it.first }
                    } else {
                        rows.map { it.first }
                    }
                }
                val ollamaModels = json.optJSONArray("models") ?: return emptyList()
                val seen = mutableSetOf<String>()
                buildList {
                    for (i in 0 until ollamaModels.length()) {
                        val name = ollamaModels.optJSONObject(i)?.optStringOrEmpty("name").orEmpty()
                        if (name.isNotEmpty() && seen.add(name)) add(ModelInfo(name, name))
                    }
                }
            }
        }
    }

    suspend fun fetchLiveModels(
        provider: AIProvider,
        apiKey: String,
        baseURL: String,
    ): List<ModelInfo> = withContext(Dispatchers.IO) {
        val req = makeModelsListRequest(provider, apiKey, baseURL)
        try {
            client.newCall(req).execute().use { resp ->
                val raw = resp.body?.string().orEmpty()
                if (!resp.isSuccessful) {
                    throw AIServiceException(SSEParser.extractErrorMessage(raw, resp.code))
                }
                val parsed = parseModelsResponse(raw, provider)
                if (parsed.isNotEmpty()) return@withContext parsed
            }
        } catch (e: Exception) {
            if (provider != AIProvider.OLLAMA) throw e
        }

        if (provider == AIProvider.OLLAMA) {
            val cleanBase = baseURL.trim().replace("/v1", "").trimEnd('/')
            val tagsReq = Request.Builder().url("$cleanBase/api/tags").get().build()
            client.newCall(tagsReq).execute().use { resp ->
                if (resp.isSuccessful) {
                    return@withContext parseModelsResponse(resp.body?.string().orEmpty(), AIProvider.OLLAMA)
                }
            }
        }
        emptyList()
    }

    fun selectBestFreeModel(provider: AIProvider, models: List<ModelInfo>): String {
        if (models.isEmpty()) return provider.bestFreeDefaultModel
        return when (provider) {
            AIProvider.OPENROUTER -> {
                val free = models.filter { it.id.lowercase().endsWith(":free") }
                if (free.isEmpty()) provider.bestFreeDefaultModel
                else free.maxByOrNull { openRouterFreeRank(it.id) }?.id ?: provider.bestFreeDefaultModel
            }
            AIProvider.GEMINI -> {
                models.filter { it.id.lowercase().contains("flash") }
                    .maxByOrNull { geminiPriorityRank(it.id) }?.id ?: models.first().id
            }
            AIProvider.GROQ -> listOf("llama-3.3-70b", "qwen", "llama-3.1-8b", "gpt-oss")
                .firstNotNullOfOrNull { tok -> models.firstOrNull { it.id.lowercase().contains(tok) }?.id }
                ?: models.first().id
            AIProvider.MISTRAL -> listOf("mistral-small", "ministral", "open-mistral")
                .firstNotNullOfOrNull { tok -> models.firstOrNull { it.id.lowercase().contains(tok) }?.id }
                ?: models.first().id
            AIProvider.DEEPSEEK -> listOf("deepseek-chat", "deepseek-flash")
                .firstNotNullOfOrNull { tok -> models.firstOrNull { it.id.lowercase().contains(tok) }?.id }
                ?: models.first().id
            AIProvider.OPENAI -> listOf("mini", "nano")
                .firstNotNullOfOrNull { tok -> models.firstOrNull { it.id.lowercase().contains(tok) }?.id }
                ?: models.first().id
            AIProvider.ANTHROPIC -> models.firstOrNull { it.id.lowercase().contains("haiku") }?.id ?: models.first().id
            AIProvider.XAI -> listOf("mini", "fast")
                .firstNotNullOfOrNull { tok -> models.firstOrNull { it.id.lowercase().contains(tok) }?.id }
                ?: models.first().id
            AIProvider.OLLAMA, AIProvider.CUSTOM -> models.first().id
        }
    }

    private fun geminiPriorityRank(id: String): Int {
        val l = id.lowercase()
        return when {
            l == "gemini-4-neon" -> 55
            l == "gemini-4-carbon" -> 54
            l == "gemini-4-hydrogen" -> 53
            l.startsWith("gemini-4-") -> 50
            l.startsWith("gemini-3.") || l.startsWith("gemini-3-") -> 40
            l == "gemini-flash-latest" || l == "gemini-pro-latest" -> 30
            l.startsWith("gemini-2.5-") -> 20
            else -> 10
        }
    }

    private fun openRouterFreeRank(id: String): Int {
        val l = id.lowercase()
        return when {
            l.contains("gemini") -> 500
            l.contains("deepseek") -> 450
            l.contains("llama-4") || l.contains("llama-3.3") -> 400
            l.contains("qwen") -> 350
            l.contains("mistral") -> 300
            else -> 100
        }
    }
}
