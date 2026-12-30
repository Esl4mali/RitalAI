package com.ritalai.app.ui.components

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.service.GitHubReleaseInfo
import com.ritalai.app.system.ApkUpdateState
import com.ritalai.app.system.ApkUpdater
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.theme.LocalRitalColors

/**
 * Starts the in-app update, asking for what Android needs first.
 * Returns the line to show the user when it could not start, or null.
 */
fun startApkUpdate(
    context: Context,
    release: GitHubReleaseInfo,
    l10n: L10n,
    askNotifications: (String) -> Unit,
): String? {
    val apkUrl = release.apkDownloadUrl
    if (apkUrl == null) {
        SystemHelpers.openUrl(context, release.htmlUrl)
        return null
    }
    if (!ApkUpdater.canInstallPackages(context)) {
        ApkUpdater.openInstallPermissionSettings(context)
        return l10n.installPermissionNote
    }
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
        ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
    ) {
        runCatching { askNotifications(Manifest.permission.POST_NOTIFICATIONS) }
    }
    val started = ApkUpdater.downloadAndInstall(context, apkUrl, release.tagName, release.apkSha256) >= 0L
    return if (started) null else l10n.updateDownloadFailed
}

/** A new version, offered on the home page. Never required: "Not now" puts it away for a while. */
@Composable
fun UpdateCard(release: GitHubReleaseInfo, l10n: L10n, onLater: () -> Unit) {
    val colors = LocalRitalColors.current
    val context = LocalContext.current
    val savedState by ApkUpdater.state.collectAsStateWithLifecycle()
    // A file of an older version may still be waiting; this card offers the new one.
    val apkState = if (savedState == ApkUpdateState.Ready && !ApkUpdater.isPending(context, release.tagName)) ApkUpdateState.Idle else savedState
    var note by remember { mutableStateOf<String?>(null) }
    val notificationPermission = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { /* optional: the update works without it */ }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (ApkUpdater.canInstallPackages(context)) note = null
    }
    val shape = RoundedCornerShape(16.dp)

    Column(Modifier.fillMaxWidth().border(1.dp, colors.accent, shape).padding(horizontal = 14.dp, vertical = 8.dp)) {
        Text("${l10n.updateAvailable}: ${release.tagName}", color = colors.textPrimary, fontSize = 14.sp, fontWeight = FontWeight.Bold)
        val status = note ?: when (apkState) {
            ApkUpdateState.Idle -> null
            ApkUpdateState.Downloading -> l10n.downloading
            ApkUpdateState.Ready -> l10n.updateReady
            ApkUpdateState.Failed -> l10n.updateDownloadFailed
            ApkUpdateState.Rejected -> l10n.updateRejected
        }
        status?.let { Text(it, color = colors.textSecondary, fontSize = 12.sp) }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (apkState != ApkUpdateState.Downloading) {
                Button(
                    onClick = {
                        if (apkState == ApkUpdateState.Ready) {
                            if (ApkUpdater.canInstallPackages(context)) {
                                ApkUpdater.install(context)
                            } else {
                                ApkUpdater.openInstallPermissionSettings(context)
                            }
                        } else {
                            note = startApkUpdate(context, release, l10n) { notificationPermission.launch(it) }
                        }
                    },
                    colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
                ) { Text(if (apkState == ApkUpdateState.Ready) l10n.installNow else l10n.updateNow) }
            }
            TextButton(onClick = onLater) { Text(l10n.notNow, color = colors.textSecondary) }
        }
    }
}
