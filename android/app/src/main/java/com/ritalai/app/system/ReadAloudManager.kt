package com.ritalai.app.system

import android.content.Context
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import com.ritalai.app.core.model.LanguageDetector
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.Locale

class ReadAloudManager(private val context: Context) {
    private var tts: TextToSpeech? = null
    private var isReady = false
    private var pendingText: String? = null

    private val _isSpeaking = MutableStateFlow(false)
    val isSpeaking: StateFlow<Boolean> = _isSpeaking.asStateFlow()

    fun speak(text: String) {
        val cleaned = text.trim()
        if (cleaned.isEmpty()) return

        if (tts == null) {
            pendingText = cleaned
            tts = TextToSpeech(context.applicationContext) { status ->
                if (status == TextToSpeech.SUCCESS) {
                    isReady = true
                    tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(utteranceId: String?) { _isSpeaking.value = true }
                        override fun onDone(utteranceId: String?) { _isSpeaking.value = false }
                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) { _isSpeaking.value = false }
                    })
                    pendingText?.let {
                        pendingText = null
                        speakNow(it)
                    }
                }
            }
            return
        }

        if (isReady) {
            speakNow(cleaned)
        } else {
            pendingText = cleaned
        }
    }

    private fun speakNow(text: String) {
        val engine = tts ?: return
        val locale = if (LanguageDetector.containsMostlyArabic(text)) Locale("ar") else Locale.US
        engine.language = locale
        _isSpeaking.value = true
        engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "rital_${System.currentTimeMillis()}")
    }

    fun stop() {
        tts?.stop()
        _isSpeaking.value = false
    }

    fun shutdown() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        isReady = false
        _isSpeaking.value = false
    }
}
