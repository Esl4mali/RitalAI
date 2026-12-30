package com.ritalai.app.system

import android.app.DownloadManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.SigningInfo
import android.net.Uri
import android.os.Environment
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import com.ritalai.app.BuildConfig
import com.ritalai.app.R
import com.ritalai.app.core.service.SemVerComparator
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.io.File
import java.security.MessageDigest
import kotlin.coroutines.cancellation.CancellationException

sealed interface ApkUpdateState {
    data object Idle : ApkUpdateState
    data object Downloading : ApkUpdateState
    data object Ready : ApkUpdateState
    data object Failed : ApkUpdateState
    data object Rejected : ApkUpdateState
}

/** Woken by the system when a download of this app ends; the details come from our own saved state. */
class UpdateDownloadReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != DownloadManager.ACTION_DOWNLOAD_COMPLETE) return
        val pending = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                withTimeout(8_000L) {
                    ApkUpdater.checkPending(context.applicationContext, notify = true)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // Checked again when the app is opened.
            } finally {
                pending.finish()
            }
        }
    }
}

object ApkUpdater {
    private const val TAG = "ApkUpdater"
    private const val UPDATE_CHANNEL_ID = "rital_updates"
    private const val UPDATE_NOTIF_ID = 4201
    private const val KEY_DOWNLOAD_ID = "download_id"
    private const val KEY_TAG = "tag"
    private const val KEY_SHA256 = "sha256"
    private const val KEY_FILE = "file"

    private val checkMutex = Mutex()
    private val _state = MutableStateFlow<ApkUpdateState>(ApkUpdateState.Idle)
    val state: StateFlow<ApkUpdateState> = _state.asStateFlow()

    private fun prefs(context: Context) = context.getSharedPreferences("rital_pending_update", Context.MODE_PRIVATE)

    /** False when the file waiting to be installed is of another version than [tag]. */
    fun isPending(context: Context, tag: String): Boolean = prefs(context).getString(KEY_TAG, null) == tag

    fun canInstallPackages(context: Context): Boolean = context.packageManager.canRequestPackageInstalls()

    fun openInstallPermissionSettings(context: Context) {
        runCatching {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${context.packageName}"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        }
    }

    private fun privateUpdatesDir(context: Context): File =
        File(context.filesDir, "updates").apply { mkdirs() }

    private fun isInsidePrivateUpdatesDir(context: Context, file: File): Boolean {
        val updatesRoot = runCatching { privateUpdatesDir(context).canonicalFile }.getOrNull() ?: return false
        val target = runCatching { file.canonicalFile }.getOrNull() ?: return false
        return target.parentFile == updatesRoot
    }

    private fun validateReleaseApkUrl(apkUrl: String): Uri? {
        val trimmed = apkUrl.trim()
        if (trimmed.contains("..") || trimmed.contains("%2e", ignoreCase = true) || trimmed.contains('\\')) {
            return null
        }
        val parsed = trimmed.toHttpUrlOrNull() ?: return null
        if (parsed.scheme != "https" ||
            !parsed.host.equals("github.com", ignoreCase = true) ||
            parsed.username.isNotEmpty() ||
            parsed.password.isNotEmpty()
        ) {
            return null
        }
        val segments = parsed.pathSegments
        if (segments.size < 6 ||
            segments[0] != "Esl4mali" ||
            segments[1] != "RitalAI" ||
            segments[2] != "releases" ||
            segments[3] != "download" ||
            segments.any { it.isEmpty() || it == "." || it == ".." }
        ) {
            return null
        }
        return Uri.parse(parsed.toString())
    }

    fun downloadAndInstall(
        context: Context,
        apkUrl: String,
        versionTag: String,
        expectedSha256: String? = null,
    ): Long {
        val uri = validateReleaseApkUrl(apkUrl) ?: return -1L

        val destDir = context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: return -1L
        val fileName = "RitalAI-${versionTag.replace(Regex("[^a-zA-Z0-9._-]"), "_")}.apk"
        val destFile = File(destDir, fileName)
        // Clear stale external and private APKs so an older Ready state can never survive a new release download.
        runCatching {
            destDir.listFiles()
                ?.filter { it.isFile && it.name.startsWith("RitalAI-") && it.name.endsWith(".apk") }
                ?.forEach { it.delete() }
            privateUpdatesDir(context).listFiles()
                ?.filter { it.isFile && it.name.endsWith(".apk") }
                ?.forEach { it.delete() }
        }

        val request = DownloadManager.Request(uri)
            .setTitle("RitalAI $versionTag")
            .setDescription(context.getString(R.string.update_downloading))
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            .setDestinationInExternalFilesDir(context, Environment.DIRECTORY_DOWNLOADS, fileName)
            .setMimeType("application/vnd.android.package-archive")

        val dm = context.getSystemService(Context.DOWNLOAD_SERVICE) as? DownloadManager ?: return -1L
        val downloadId = runCatching { dm.enqueue(request) }.getOrDefault(-1L)
        if (downloadId < 0L) return -1L

        // Saved, because the app may be closed long before the download ends.
        prefs(context).edit()
            .putLong(KEY_DOWNLOAD_ID, downloadId)
            .putString(KEY_TAG, versionTag)
            .putString(KEY_SHA256, expectedSha256)
            .putString(KEY_FILE, destFile.absolutePath)
            .apply()
        _state.value = ApkUpdateState.Downloading
        return downloadId
    }

    /** Works out where a started update stands. Hashes the file, so it always runs off the main thread. */
    suspend fun checkPending(context: Context, notify: Boolean = false) {
        withContext(Dispatchers.IO) {
            checkMutex.withLock { checkPendingLocked(context, notify) }
        }
    }

    private fun checkPendingLocked(context: Context, notify: Boolean) {
        val saved = prefs(context)
        val downloadId = saved.getLong(KEY_DOWNLOAD_ID, -1L)
        val savedTag = saved.getString(KEY_TAG, null).orEmpty()
        val expectedSha256 = saved.getString(KEY_SHA256, null)
        val file = saved.getString(KEY_FILE, null)?.let { File(it) }
        if (downloadId < 0L || file == null) return
        if (!SemVerComparator.isNewer(savedTag, BuildConfig.VERSION_NAME)) {
            // Already installed.
            finish(context, file, ApkUpdateState.Idle)
            return
        }
        if (_state.value == ApkUpdateState.Ready && file.exists() && isInsidePrivateUpdatesDir(context, file)) {
            if (verifyDownloadedApk(context, file, expectedSha256)) return
            finish(context, file, ApkUpdateState.Rejected)
            return
        }

        when (downloadStatus(context, downloadId)) {
            DownloadManager.STATUS_SUCCESSFUL -> {
                if (isInsidePrivateUpdatesDir(context, file)) {
                    if (verifyDownloadedApk(context, file, expectedSha256)) {
                        _state.value = ApkUpdateState.Ready
                        if (notify) postInstallNotification(context, file)
                    } else {
                        finish(context, file, ApkUpdateState.Rejected)
                        if (notify) postRejectedNotification(context)
                    }
                    return
                }

                // Verify external download, copy into private filesDir/updates/, delete external immediately,
                // then re-verify the private copy to close the shared-storage TOCTOU window.
                val externalOk = verifyDownloadedApk(context, file, expectedSha256)
                val privateFile = File(privateUpdatesDir(context), file.name)
                val tempPrivate = File(privateUpdatesDir(context), "${file.name}.tmp")
                val copied = if (externalOk) {
                    runCatching {
                        file.inputStream().use { input ->
                            tempPrivate.outputStream().use { output -> input.copyTo(output) }
                        }
                        if (privateFile.exists()) privateFile.delete()
                        tempPrivate.renameTo(privateFile)
                    }.getOrDefault(false)
                } else {
                    false
                }
                runCatching { tempPrivate.delete() }
                runCatching { file.delete() }

                if (copied && verifyDownloadedApk(context, privateFile, expectedSha256)) {
                    saved.edit().putString(KEY_FILE, privateFile.absolutePath).apply()
                    _state.value = ApkUpdateState.Ready
                    if (notify) postInstallNotification(context, privateFile)
                } else {
                    runCatching { privateFile.delete() }
                    Log.w(TAG, "Rejected update APK: hash, upgrade version, package or signing certificate verification failed.")
                    finish(context, privateFile, ApkUpdateState.Rejected)
                    if (notify) postRejectedNotification(context)
                }
            }
            null, DownloadManager.STATUS_FAILED -> finish(context, file, ApkUpdateState.Failed)
            else -> _state.value = ApkUpdateState.Downloading
        }
    }

    private fun finish(context: Context, file: File, next: ApkUpdateState) {
        runCatching { file.delete() }
        prefs(context).edit().clear().apply()
        _state.value = next
    }

    /** Opens the system installer for a verified private download. Must be called from a visible screen. */
    fun install(context: Context): Boolean {
        val saved = prefs(context)
        val file = saved.getString(KEY_FILE, null)?.let(::File) ?: return false
        val expectedSha256 = saved.getString(KEY_SHA256, null)
        if (_state.value != ApkUpdateState.Ready) return false
        if (!isInsidePrivateUpdatesDir(context, file) || !verifyDownloadedApk(context, file, expectedSha256)) {
            finish(context, file, ApkUpdateState.Rejected)
            return false
        }
        val intent = buildInstallIntent(context, file) ?: return false
        return runCatching { context.startActivity(intent) }.isSuccess
    }

    /** Null when the download no longer exists, for example because the user removed it. */
    private fun downloadStatus(context: Context, downloadId: Long): Int? = runCatching {
        val dm = context.getSystemService(Context.DOWNLOAD_SERVICE) as? DownloadManager
        dm?.query(DownloadManager.Query().setFilterById(downloadId))?.use { cursor ->
            val statusIdx = cursor.getColumnIndex(DownloadManager.COLUMN_STATUS)
            if (statusIdx >= 0 && cursor.moveToFirst()) cursor.getInt(statusIdx) else null
        }
    }.getOrNull()

    private fun verifyDownloadedApk(context: Context, apkFile: File, expectedSha256: String?): Boolean {
        if (!apkFile.exists() || apkFile.length() <= 0L) return false
        if (!expectedSha256.isNullOrBlank()) {
            val actual = sha256OfFile(apkFile) ?: return false
            if (!actual.equals(expectedSha256.trim(), ignoreCase = true)) return false
        }
        // Even when the release API does not expose a digest, only install an APK of this app
        // with a higher versionCode signed by the exact same certificate as the installed app,
        // so the system installer updates it in place and keeps all user data.
        return isInstallableUpgrade(context, apkFile)
    }

    private fun sha256OfFile(file: File): String? = runCatching {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(8192)
            while (true) {
                val read = input.read(buffer)
                if (read <= 0) break
                digest.update(buffer, 0, read)
            }
        }
        digest.digest().joinToString("") { "%02x".format(it) }
    }.getOrNull()

    @Suppress("DEPRECATION")
    private fun isInstallableUpgrade(context: Context, apkFile: File): Boolean {
        val pm = context.packageManager
        return runCatching {
            val archive = pm.getPackageArchiveInfo(
                apkFile.absolutePath,
                PackageManager.GET_SIGNING_CERTIFICATES,
            ) ?: return false
            if (archive.packageName != context.packageName) return false
            val current = pm.getPackageInfo(
                context.packageName,
                PackageManager.GET_SIGNING_CERTIFICATES,
            )
            if (archive.longVersionCode <= current.longVersionCode) return false
            val currentDigests = signingDigests(current.signingInfo)
            val archiveDigests = signingDigests(archive.signingInfo)
            currentDigests.isNotEmpty() && currentDigests == archiveDigests
        }.getOrDefault(false)
    }

    private fun signingDigests(info: SigningInfo?): Set<String> {
        if (info == null) return emptySet()
        val signers = if (info.hasMultipleSigners()) {
            info.apkContentsSigners
        } else {
            info.signingCertificateHistory
        }
        return signers?.map { signature ->
            MessageDigest.getInstance("SHA-256")
                .digest(signature.toByteArray())
                .joinToString("") { "%02x".format(it) }
        }?.toSet().orEmpty()
    }

    private fun buildInstallIntent(context: Context, apkFile: File): Intent? {
        if (!apkFile.exists() || apkFile.length() == 0L) return null
        val uri = runCatching {
            FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", apkFile)
        }.getOrNull() ?: return null
        return Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
    }

    /**
     * Android 10–16 blocks background BroadcastReceivers from launching activities (BAL).
     * Always post a tap-to-install notification so the user can install with one tap reliably.
     */
    private fun postInstallNotification(context: Context, apkFile: File) {
        val intent = buildInstallIntent(context, apkFile) ?: return
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        nm.createNotificationChannel(
            NotificationChannel(UPDATE_CHANNEL_ID, context.getString(R.string.update_channel_name), NotificationManager.IMPORTANCE_HIGH)
        )
        val pi = PendingIntent.getActivity(
            context,
            UPDATE_NOTIF_ID,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(context, UPDATE_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_tile_rital)
            .setContentTitle(context.getString(R.string.update_ready_title))
            .setContentText(context.getString(R.string.update_ready_text))
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setContentIntent(pi)
            .build()
        runCatching { nm.notify(UPDATE_NOTIF_ID, notification) }
    }

    private fun postRejectedNotification(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        nm.createNotificationChannel(
            NotificationChannel(UPDATE_CHANNEL_ID, context.getString(R.string.update_channel_name), NotificationManager.IMPORTANCE_HIGH)
        )
        val message = context.getString(R.string.update_rejected_text)
        val notification = NotificationCompat.Builder(context, UPDATE_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_tile_rital)
            .setContentTitle(context.getString(R.string.update_rejected_title))
            .setContentText(message)
            .setStyle(NotificationCompat.BigTextStyle().bigText(message))
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .build()
        runCatching { nm.notify(UPDATE_NOTIF_ID + 1, notification) }
    }
}
