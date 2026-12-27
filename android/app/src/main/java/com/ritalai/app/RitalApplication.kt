package com.ritalai.app

import android.app.Application
import com.ritalai.app.core.service.AIService
import com.ritalai.app.core.service.DictionaryAndReferenceService
import com.ritalai.app.core.service.FreeTranslationService
import com.ritalai.app.core.service.ModelCatalogService
import com.ritalai.app.core.service.UpdateService
import com.ritalai.app.data.CatalogStore
import com.ritalai.app.data.GlossaryAndExtensionStore
import com.ritalai.app.data.HistoryStore
import com.ritalai.app.data.SecureKeyStore
import com.ritalai.app.data.SettingsStore
import com.ritalai.app.system.MlKitTranslationService
import com.ritalai.app.system.ReadAloudManager
import kotlinx.coroutines.flow.MutableStateFlow
import okhttp3.OkHttpClient
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

data class ProcessTextHandoff(
    val openQuick: Boolean = false,
    val openProviders: Boolean = false,
    val prefillText: String? = null,
    val createdAtMs: Long = System.currentTimeMillis(),
)

class RitalApplication : Application() {
    lateinit var sharedHttpClient: OkHttpClient
        private set
    lateinit var settingsStore: SettingsStore
        private set
    lateinit var secureKeyStore: SecureKeyStore
        private set
    lateinit var historyStore: HistoryStore
        private set
    lateinit var glossaryStore: GlossaryAndExtensionStore
        private set
    lateinit var catalogStore: CatalogStore
        private set
    lateinit var aiService: AIService
        private set
    lateinit var freeTranslationService: FreeTranslationService
        private set
    lateinit var mlKitTranslationService: MlKitTranslationService
        private set
    lateinit var dictionaryService: DictionaryAndReferenceService
        private set
    lateinit var updateService: UpdateService
        private set
    lateinit var readAloudManager: ReadAloudManager
        private set

    /** Counts finished sign-ins, so a request waiting in another screen of the app can continue. */
    val completedSignIns = MutableStateFlow(0)

    private val handoffTokens = ConcurrentHashMap<String, ProcessTextHandoff>()

    fun createHandoffToken(
        openQuick: Boolean = false,
        openProviders: Boolean = false,
        prefillText: String? = null,
    ): String {
        val now = System.currentTimeMillis()
        handoffTokens.entries.removeIf { now - it.value.createdAtMs > HANDOFF_TTL_MS }
        while (handoffTokens.size >= MAX_HANDOFF_TOKENS) {
            val oldestKey = handoffTokens.entries.minByOrNull { it.value.createdAtMs }?.key ?: break
            handoffTokens.remove(oldestKey)
        }
        val token = UUID.randomUUID().toString()
        handoffTokens[token] = ProcessTextHandoff(openQuick, openProviders, prefillText, now)
        return token
    }

    fun consumeHandoffToken(token: String?): ProcessTextHandoff? {
        if (token.isNullOrBlank()) return null
        val entry = handoffTokens.remove(token) ?: return null
        if (System.currentTimeMillis() - entry.createdAtMs > HANDOFF_TTL_MS) return null
        return entry
    }

    override fun onCreate() {
        super.onCreate()
        sharedHttpClient = OkHttpClient.Builder()
            .connectTimeout(12, TimeUnit.SECONDS)
            .readTimeout(20, TimeUnit.SECONDS)
            .writeTimeout(20, TimeUnit.SECONDS)
            .retryOnConnectionFailure(true)
            .build()
        ModelCatalogService.configureClient(sharedHttpClient)
        // Before the settings store: its first read may need to check for saved keys.
        secureKeyStore = SecureKeyStore(this)
        settingsStore = SettingsStore(this)
        historyStore = HistoryStore(this)
        glossaryStore = GlossaryAndExtensionStore(this)
        aiService = AIService(AIService.defaultClient(sharedHttpClient))
        catalogStore = CatalogStore(this, sharedHttpClient).also { it.loadAsync() }
        freeTranslationService = FreeTranslationService(
            sharedHttpClient.newBuilder()
                .readTimeout(15, TimeUnit.SECONDS)
                .build()
        )
        mlKitTranslationService = MlKitTranslationService()
        dictionaryService = DictionaryAndReferenceService(
            sharedHttpClient.newBuilder()
                .connectTimeout(8, TimeUnit.SECONDS)
                .readTimeout(12, TimeUnit.SECONDS)
                .build()
        )
        updateService = UpdateService(
            client = sharedHttpClient.newBuilder()
                .readTimeout(15, TimeUnit.SECONDS)
                .build()
        )
        readAloudManager = ReadAloudManager(this)
    }

    override fun onTerminate() {
        readAloudManager.shutdown()
        super.onTerminate()
    }

    companion object {
        const val EXTRA_HANDOFF_TOKEN = "extra_handoff_token"
        private const val HANDOFF_TTL_MS = 60_000L
        private const val MAX_HANDOFF_TOKENS = 16
    }
}
