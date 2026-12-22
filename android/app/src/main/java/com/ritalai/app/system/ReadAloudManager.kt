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
    private var activeChunksRemaining = 0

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
                        override fun onDone(utteranceId: String?) {
                            if (activeChunksRemaining > 0) activeChunksRemaining--
                            if (activeChunksRemaining <= 0) _isSpeaking.value = false
                        }
                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {
                            activeChunksRemaining = 0
                            _isSpeaking.value = false
                        }
                        override fun onError(utteranceId: String?, errorCode: Int) {
                            activeChunksRemaining = 0
                            _isSpeaking.value = false
                        }
                    })
                    pendingText?.let {
                        pendingText = null
                        speakNow(it)
                    }
                } else {
                    // Reset failed engine so future speak attempts can retry cleanly.
                    pendingText = null
                    isReady = false
                    runCatching { tts?.shutdown() }
                    tts = null
                    _isSpeaking.value = false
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

        val chunks = chunkForTts(text, maxLen = 3500)
        if (chunks.isEmpty()) return
        activeChunksRemaining = chunks.size
        _isSpeaking.value = true
        val ts = System.currentTimeMillis()
        var startedAny = false
        chunks.forEachIndexed { idx, chunk ->
            val mode = if (idx == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD
            val res = engine.speak(chunk, mode, null, "rital_${ts}_$idx")
            if (res != TextToSpeech.ERROR) startedAny = true
        }
        if (!startedAny) {
            activeChunksRemaining = 0
            _isSpeaking.value = false
        }
    }

    private fun chunkForTts(text: String, maxLen: Int): List<String> {
        if (text.length <= maxLen) return listOf(text)
        val out = mutableListOf<String>()
        var start = 0
        while (start < text.length) {
            var end = minOf(start + maxLen, text.length)
            if (end < text.length) {
                val space = text.lastIndexOf(' ', end)
                if (space > start + maxLen / 2) end = space
            }
            val part = text.substring(start, end).trim()
            if (part.isNotEmpty()) out.add(part)
            start = end
        }
        return out
    }

    fun stop() {
        activeChunksRemaining = 0
        pendingText = null
        tts?.stop()
        _isSpeaking.value = false
    }

    fun shutdown() {
        activeChunksRemaining = 0
        pendingText = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        isReady = false
        _isSpeaking.value = false
    }
}
