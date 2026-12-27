package com.ritalai.app.core.service

import android.os.Build
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.job
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.cancellation.CancellationException

object SemVerComparator {
    fun parse(raw: String): List<Int> {
        val cleaned = raw.trim()
            .removePrefix("v")
            .removePrefix("V")
            .substringBefore("-")
            .substringBefore("+")
        val parts = cleaned.split(".").map { it.toIntOrNull() ?: 0 }
        return parts.ifEmpty { listOf(0) }
    }

    fun isNewer(candidate: String, current: String): Boolean {
        val a = parse(candidate)
        val b = parse(current)
        val count = maxOf(a.size, b.size)
        for (i in 0 until count) {
            val av = a.getOrElse(i) { 0 }
            val bv = b.getOrElse(i) { 0 }
            if (av != bv) return av > bv
        }
        return false
    }
}

data class GitHubReleaseInfo(
    val tagName: String,
    val version: String,
    val title: String,
    val body: String,
    val htmlUrl: String,
    val apkDownloadUrl: String? = null,
    val apkFileName: String? = null,
    val apkSha256: String? = null,
)

class UpdateService(
    private val repository: String = "Esl4mali/RitalAI",
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .build(),
) {
    suspend fun fetchLatestRelease(): GitHubReleaseInfo = withContext(Dispatchers.IO) {
        val req = Request.Builder()
            .url("https://api.github.com/repos/$repository/releases/latest")
            .header("Accept", "application/vnd.github+json")
            .header("User-Agent", "RitalAI-Android")
            .get()
            .build()

        val call = client.newCall(req)
        val handle = currentCoroutineContext().job.invokeOnCompletion { cause ->
            if (cause != null) call.cancel()
        }
        try {
            call.execute().use { resp ->
                val raw = resp.body?.string().orEmpty()
                if (!resp.isSuccessful) throw Exception("GitHub returned HTTP ${resp.code}")
                val preferredAbis = runCatching { Build.SUPPORTED_ABIS?.toList().orEmpty() }
                    .getOrDefault(emptyList())
                parseReleaseJSON(raw, repository, preferredAbis)
            }
        } catch (e: IOException) {
            if (call.isCanceled()) throw CancellationException("Update check cancelled")
            throw e
        } finally {
            handle.dispose()
        }
    }

    companion object {
        private const val DIGEST_PREFIX = "sha256:"

        private fun parseSha256(asset: JSONObject): String? {
            val digest = asset.optStringOrEmpty("digest")
            if (!digest.startsWith(DIGEST_PREFIX, ignoreCase = true)) return null
            val candidate = digest.substring(DIGEST_PREFIX.length).trim().lowercase()
            return candidate.takeIf { value ->
                value.length == 64 && value.all { it in '0'..'9' || it in 'a'..'f' }
            }
        }

        fun parseReleaseJSON(
            raw: String,
            fallbackRepo: String = "Esl4mali/RitalAI",
            preferredAbis: List<String> = emptyList(),
        ): GitHubReleaseInfo {
            val obj = JSONObject(raw)
            val tag = obj.getString("tag_name")
            val version = tag.removePrefix("v").removePrefix("V")
            val title = obj.optStringOrEmpty("name", "RitalAI $tag").ifBlank { "RitalAI $tag" }
            val body = obj.optStringOrEmpty("body")
            val htmlUrl = obj.optStringOrEmpty("html_url", "https://github.com/$fallbackRepo/releases/latest")

            val apkAssets = mutableListOf<Triple<String, String, String?>>()
            obj.optJSONArray("assets")?.let { assets ->
                for (i in 0 until assets.length()) {
                    val asset = assets.optJSONObject(i) ?: continue
                    val name = asset.optStringOrEmpty("name")
                    val url = asset.optStringOrEmpty("browser_download_url")
                    if (name.lowercase().endsWith(".apk") && url.isNotEmpty()) {
                        // GitHub exposes "digest": "sha256:<hex>" for uploaded release assets.
                        apkAssets.add(Triple(name, url, parseSha256(asset)))
                    }
                }
            }

            val selected = preferredAbis.firstNotNullOfOrNull { abi ->
                val target = abi.lowercase()
                apkAssets.firstOrNull { (name, _, _) -> name.lowercase().contains(target) }
            } ?: apkAssets.firstOrNull()

            return GitHubReleaseInfo(
                tagName = tag,
                version = version,
                title = title,
                body = body,
                htmlUrl = htmlUrl,
                apkDownloadUrl = selected?.second,
                apkFileName = selected?.first,
                apkSha256 = selected?.third,
            )
        }
    }
}
