package com.ritalai.app.system

import android.app.DownloadManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.SigningInfo
import android.net.Uri
import android.os.Environment
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.ritalai.app.R
import java.io.File
import java.security.MessageDigest

object ApkUpdater {
    private const val TAG = "ApkUpdater"
    private const val UPDATE_CHANNEL_ID = "rital_updates"
    private const val UPDATE_NOTIF_ID = 4201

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

    fun downloadAndInstall(
        context: Context,
        apkUrl: String,
        versionTag: String,
        expectedSha256: String? = null,
    ): Long {
        val uri = runCatching { Uri.parse(apkUrl.trim()) }.getOrNull() ?: return -1L
        // Updates must always travel over TLS from this repository's GitHub release downloads;
        // the manifest network security config also blocks cleartext traffic.
        val host = uri.host?.lowercase().orEmpty()
        val path = uri.path.orEmpty()
        if (uri.scheme?.lowercase() != "https" ||
            host != "github.com" ||
            !path.startsWith("/Esl4mali/RitalAI/releases/download/")
        ) {
            return -1L
        }

        val destDir = context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: return -1L
        val fileName = "RitalAI-${versionTag.replace(Regex("[^a-zA-Z0-9._-]"), "_")}.apk"
        val destFile = File(destDir, fileName)
        // Keep only the update being downloaded; stale APKs from older versions are not needed.
        runCatching {
            destDir.listFiles()
                ?.filter { it.isFile && it.name.startsWith("RitalAI-") && it.name.endsWith(".apk") }
                ?.forEach { it.delete() }
        }

        val request = DownloadManager.Request(uri)
            .setTitle("RitalAI $versionTag")
            .setDescription("Downloading update...")
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            .setDestinationInExternalFilesDir(context, Environment.DIRECTORY_DOWNLOADS, fileName)
            .setMimeType("application/vnd.android.package-archive")

        val dm = context.getSystemService(Context.DOWNLOAD_SERVICE) as? DownloadManager ?: return -1L
        val downloadId = runCatching { dm.enqueue(request) }.getOrDefault(-1L)
        if (downloadId < 0L) return -1L

        val appCtx = context.applicationContext
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context, intent: Intent) {
                val id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1L)
                if (id != downloadId) return
                runCatching { appCtx.unregisterReceiver(this) }
                val localFile = resolveDownloadedFile(dm, downloadId, destFile) ?: return
                if (!verifyDownloadedApk(appCtx, localFile, expectedSha256)) {
                    Log.w(TAG, "Rejected update APK: hash, upgrade version, package or signing certificate verification failed.")
                    runCatching { localFile.delete() }
                    postRejectedNotification(appCtx)
                    return
                }
                // Android 10+ blocks background BroadcastReceivers from launching activities (BAL),
                // so always surface a tap-to-install notification instead of calling startActivity.
                postInstallNotification(appCtx, localFile)
            }
        }
        ContextCompat.registerReceiver(
            appCtx,
            receiver,
            IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE),
            ContextCompat.RECEIVER_EXPORTED,
        )
        return downloadId
    }

    private fun resolveDownloadedFile(dm: DownloadManager, downloadId: Long, fallbackFile: File): File? {
        return runCatching {
            dm.query(DownloadManager.Query().setFilterById(downloadId)).use { cursor ->
                if (cursor != null && cursor.moveToFirst()) {
                    val statusIdx = cursor.getColumnIndex(DownloadManager.COLUMN_STATUS)
                    if (statusIdx < 0 || cursor.getInt(statusIdx) != DownloadManager.STATUS_SUCCESSFUL) {
                        return@use null
                    }
                    val uriIdx = cursor.getColumnIndex(DownloadManager.COLUMN_LOCAL_URI)
                    val localUri = if (uriIdx >= 0) cursor.getString(uriIdx) else null
                    val path = localUri?.let { Uri.parse(it).path }
                    if (!path.isNullOrBlank()) File(path) else fallbackFile
                } else null
            }
        }.getOrNull()
    }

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
            NotificationChannel(UPDATE_CHANNEL_ID, "Updates", NotificationManager.IMPORTANCE_HIGH)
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
            NotificationChannel(UPDATE_CHANNEL_ID, "Updates", NotificationManager.IMPORTANCE_HIGH)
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
