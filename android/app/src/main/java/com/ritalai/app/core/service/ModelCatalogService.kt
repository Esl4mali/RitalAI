package com.ritalai.app.core.service

import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.ModelCatalogs
import com.ritalai.app.core.model.ModelInfo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.job
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.cancellation.CancellationException

object ModelCatalogService {
    @Volatile
    private var client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(8, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .build()

    fun configureClient(shared: OkHttpClient) {
        client = shared.newBuilder()
            .connectTimeout(8, TimeUnit.SECONDS)
            .readTimeout(15, TimeUnit.SECONDS)
            .build()
    }

    fun ollamaTagsUrl(baseURL: String): String {
        val cleanBase = baseURL.trim().trimEnd('/').removeSuffix("/v1").trimEnd('/')
        return "$cleanBase/api/tags"
    }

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

    /** [preferred] ids (the shared catalogue's suggestions) come first, in their own order. */
    fun parseModelsResponse(
        raw: String,
        provider: AIProvider,
        preferred: List<String> = ModelCatalogs.current.suggestedModels(provider),
    ): List<ModelInfo> {
        val parsed = parseRaw(raw, provider)
        val rank = preferred.withIndex().associate { (index, id) -> id to index }
        return parsed.sortedBy { rank[it.id] ?: Int.MAX_VALUE }
    }

    private fun parseRaw(raw: String, provider: AIProvider): List<ModelInfo> {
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
                out.sortedByDescending { it.id }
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

    private suspend fun <T> executeCancellable(request: Request, handler: (Response) -> T): T {
        val call = client.newCall(request)
        val handle = currentCoroutineContext().job.invokeOnCompletion { cause ->
            if (cause != null) call.cancel()
        }
        try {
            return call.execute().use(handler)
        } catch (e: IOException) {
            if (call.isCanceled()) throw CancellationException("Model catalog fetch cancelled")
            throw e
        } finally {
            handle.dispose()
        }
    }

    suspend fun fetchLiveModels(
        provider: AIProvider,
        apiKey: String,
        baseURL: String,
    ): List<ModelInfo> = withContext(Dispatchers.IO) {
        val req = makeModelsListRequest(provider, apiKey, baseURL)
        try {
            val parsed = executeCancellable(req) { resp ->
                val raw = resp.body?.string().orEmpty()
                if (!resp.isSuccessful) {
                    throw AIServiceException(
                        SSEParser.extractErrorMessage(raw, resp.code),
                        AIErrorClassifier.classifyHttp(resp.code, raw),
                        resp.code,
                    )
                }
                parseModelsResponse(raw, provider)
            }
            if (parsed.isNotEmpty()) return@withContext parsed
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (provider != AIProvider.OLLAMA) throw e
        }

        if (provider == AIProvider.OLLAMA) {
            val tagsBuilder = Request.Builder().url(ollamaTagsUrl(baseURL)).get()
            val trimmedKey = apiKey.trim()
            if (trimmedKey.isNotEmpty()) {
                tagsBuilder.header("Authorization", "Bearer $trimmedKey")
            }
            return@withContext executeCancellable(tagsBuilder.build()) { resp ->
                if (resp.isSuccessful) {
                    parseModelsResponse(resp.body?.string().orEmpty(), AIProvider.OLLAMA)
                } else {
                    emptyList()
                }
            }
        }
        emptyList()
    }
}
