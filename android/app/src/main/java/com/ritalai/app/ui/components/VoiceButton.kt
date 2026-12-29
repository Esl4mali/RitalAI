package com.ritalai.app.ui.components

import android.content.Intent
import android.speech.RecognizerIntent
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Mic
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AppLanguage

/** What was [spoken], added after what is already typed. */
fun appendSpoken(typed: String, spoken: String) = if (typed.isBlank()) spoken else "${typed.trimEnd()} $spoken"

/**
 * Speak instead of typing. The phone's own speech screen does the listening,
 * so the app asks for no microphone permission.
 */
@Composable
fun VoiceButton(l10n: L10n, tint: Color, modifier: Modifier = Modifier, onText: (String) -> Unit) {
    val context = LocalContext.current
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        result.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()?.let(onText)
    }
    val label = l10n.text("اتكلم", "Speak")
    IconButton(
        onClick = {
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, if (l10n.lang == AppLanguage.ARABIC) "ar" else "en")
            runCatching { launcher.launch(intent) }.onFailure {
                val message = l10n.text("الإدخال الصوتي مش متاح على الموبايل ده", "Voice input is not available on this phone")
                Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
            }
        },
        modifier = modifier,
    ) {
        Icon(Icons.Outlined.Mic, contentDescription = label, tint = tint, )
    }
}
