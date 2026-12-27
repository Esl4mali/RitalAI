package com.ritalai.app.system

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import com.ritalai.app.core.model.LanguageDetector
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.Locale
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

class ReadAloudManager(private val context: Context) {
    @Volatile
    private var tts: TextToSpeech? = null
    @Volatile
    private var isReady = false
    @Volatile
    private var pendingText: String? = null
    @Volatile
    private var pendingOwnerId: String? = null
    @Volatile
    private var currentOwnerId: String? = null

    private val sessionId = AtomicLong(0L)
    private val activeChunksRemaining = AtomicInteger(0)

    private val _isSpeaking = MutableStateFlow(false)
    val isSpeaking: StateFlow<Boolean> = _isSpeaking.asStateFlow()

    private val _activeOwnerId = MutableStateFlow<String?>(null)
    val activeOwnerId: StateFlow<String?> = _activeOwnerId.asStateFlow()

    private val idleHandler = Handler(Looper.getMainLooper())
    private val idleShutdown = Runnable { releaseIfIdle() }

    private fun scheduleIdleShutdown() {
        idleHandler.removeCallbacks(idleShutdown)
        idleHandler.postDelayed(idleShutdown, 60_000L)
    }

    @Synchronized
    private fun releaseIfIdle() {
        if (currentOwnerId == null && pendingText == null) shutdown()
    }

    @Synchronized
    fun speak(text: String, ownerId: String = "default") {
        val cleaned = text.trim()
        if (cleaned.isEmpty()) return
        idleHandler.removeCallbacks(idleShutdown)

        if (tts == null) {
            pendingText = cleaned
            pendingOwnerId = ownerId
            currentOwnerId = ownerId
            _activeOwnerId.value = ownerId
            tts = TextToSpeech(context.applicationContext) { status ->
                if (status == TextToSpeech.SUCCESS) {
                    isReady = true
                    tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        private fun matchesActiveSession(utteranceId: String?): Boolean {
                            val activePrefix = "rital_${sessionId.get()}_"
                            return utteranceId?.startsWith(activePrefix) == true
                        }

                        override fun onStart(utteranceId: String?) {
                            if (matchesActiveSession(utteranceId)) {
                                _isSpeaking.value = true
                            }
                        }

                        override fun onDone(utteranceId: String?) {
                            if (!matchesActiveSession(utteranceId)) return
                            if (activeChunksRemaining.decrementAndGet() <= 0) {
                                activeChunksRemaining.set(0)
                                currentOwnerId = null
                                _activeOwnerId.value = null
                                _isSpeaking.value = false
                                scheduleIdleShutdown()
                            }
                        }

                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {
                            if (!matchesActiveSession(utteranceId)) return
                            activeChunksRemaining.set(0)
                            currentOwnerId = null
                            _activeOwnerId.value = null
                            _isSpeaking.value = false
                            scheduleIdleShutdown()
                        }

                        override fun onError(utteranceId: String?, errorCode: Int) {
                            if (!matchesActiveSession(utteranceId)) return
                            activeChunksRemaining.set(0)
                            currentOwnerId = null
                            _activeOwnerId.value = null
                            _isSpeaking.value = false
                            scheduleIdleShutdown()
                        }
                    })
                    val textToSpeak = pendingText
                    val ownerToSpeak = pendingOwnerId ?: ownerId
                    pendingText = null
                    pendingOwnerId = null
                    if (textToSpeak != null) {
                        speakNow(textToSpeak, ownerToSpeak)
                    }
                } else {
                    // Reset failed engine so future speak attempts can retry cleanly.
                    pendingText = null
                    pendingOwnerId = null
                    currentOwnerId = null
                    _activeOwnerId.value = null
                    isReady = false
                    runCatching { tts?.shutdown() }
                    tts = null
                    _isSpeaking.value = false
                }
            }
            return
        }

        if (isReady) {
            speakNow(cleaned, ownerId)
        } else {
            pendingText = cleaned
            pendingOwnerId = ownerId
        }
    }

    private fun localeForIso(iso: String): Locale = when (iso.lowercase()) {
        "ar" -> Locale("ar")
        "fr" -> Locale.FRENCH
        "de" -> Locale.GERMAN
        "es" -> Locale("es")
        "tr" -> Locale("tr")
        "pt" -> Locale("pt")
        "it" -> Locale.ITALIAN
        "nl" -> Locale("nl")
        "id" -> Locale("id")
        "pl" -> Locale("pl")
        "sv" -> Locale("sv")
        "ja" -> Locale.JAPANESE
        "ko" -> Locale.KOREAN
        "zh-cn", "zh" -> Locale.SIMPLIFIED_CHINESE
        "ru" -> Locale("ru")
        "uk" -> Locale("uk")
        "he" -> Locale("he")
        "th" -> Locale("th")
        "hi" -> Locale("hi")
        "fa" -> Locale("fa")
        "ur" -> Locale("ur")
        else -> Locale.US
    }

    private fun speakNow(text: String, ownerId: String) {
        val engine = tts ?: return
        val detectedIso = LanguageDetector.detectSourceISO(text.take(512))
        val locale = localeForIso(detectedIso)
        engine.language = locale

        val chunks = chunkForTts(text, maxLen = 3500)
        if (chunks.isEmpty()) return
        val sid = sessionId.incrementAndGet()
        activeChunksRemaining.set(chunks.size)
        currentOwnerId = ownerId
        _activeOwnerId.value = ownerId
        _isSpeaking.value = true
        var startedAny = false
        chunks.forEachIndexed { idx, chunk ->
            val mode = if (idx == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD
            val res = engine.speak(chunk, mode, null, "rital_${sid}_$idx")
            if (res != TextToSpeech.ERROR) startedAny = true
        }
        if (!startedAny) {
            activeChunksRemaining.set(0)
            currentOwnerId = null
            _activeOwnerId.value = null
            _isSpeaking.value = false
            scheduleIdleShutdown()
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

    @Synchronized
    fun stop(ownerId: String? = null) {
        if (ownerId != null && currentOwnerId != null && ownerId != currentOwnerId) {
            return
        }
        sessionId.incrementAndGet()
        activeChunksRemaining.set(0)
        pendingText = null
        pendingOwnerId = null
        currentOwnerId = null
        _activeOwnerId.value = null
        tts?.stop()
        _isSpeaking.value = false
        if (tts != null) scheduleIdleShutdown()
    }

    @Synchronized
    fun shutdown() {
        idleHandler.removeCallbacks(idleShutdown)
        sessionId.incrementAndGet()
        activeChunksRemaining.set(0)
        pendingText = null
        pendingOwnerId = null
        currentOwnerId = null
        _activeOwnerId.value = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        isReady = false
        _isSpeaking.value = false
    }
}
