package com.ritalai.app.core.service

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.util.concurrent.TimeUnit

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

        client.newCall(req).execute().use { resp ->
            val raw = resp.body?.string().orEmpty()
            if (!resp.isSuccessful) throw Exception("GitHub returned HTTP ${resp.code}")
            parseReleaseJSON(raw, repository)
        }
    }

    companion object {
        fun parseReleaseJSON(raw: String, fallbackRepo: String = "Esl4mali/RitalAI"): GitHubReleaseInfo {
            val obj = JSONObject(raw)
            val tag = obj.getString("tag_name")
            val version = tag.removePrefix("v").removePrefix("V")
            val title = obj.optString("name", "RitalAI $tag").ifBlank { "RitalAI $tag" }
            val body = obj.optString("body", "")
            val htmlUrl = obj.optString("html_url", "https://github.com/$fallbackRepo/releases/latest")

            var apkUrl: String? = null
            var apkName: String? = null
            obj.optJSONArray("assets")?.let { assets ->
                for (i in 0 until assets.length()) {
                    val asset = assets.optJSONObject(i) ?: continue
                    val name = asset.optString("name", "")
                    if (name.lowercase().endsWith(".apk")) {
                        apkName = name
                        apkUrl = asset.optString("browser_download_url", "").ifEmpty { null }
                        break
                    }
                }
            }
            return GitHubReleaseInfo(tag, version, title, body, htmlUrl, apkUrl, apkName)
        }
    }
}
