package com.ritalai.app

import android.app.Application
import com.ritalai.app.core.service.AIService
import com.ritalai.app.core.service.DictionaryAndReferenceService
import com.ritalai.app.core.service.FreeTranslationService
import com.ritalai.app.core.service.UpdateService
import com.ritalai.app.data.GlossaryAndExtensionStore
import com.ritalai.app.data.HistoryStore
import com.ritalai.app.data.SecureKeyStore
import com.ritalai.app.data.SettingsStore
import com.ritalai.app.system.MlKitTranslationService
import com.ritalai.app.system.ReadAloudManager

class RitalApplication : Application() {
    lateinit var settingsStore: SettingsStore
        private set
    lateinit var secureKeyStore: SecureKeyStore
        private set
    lateinit var historyStore: HistoryStore
        private set
    lateinit var glossaryStore: GlossaryAndExtensionStore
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

    override fun onCreate() {
        super.onCreate()
        settingsStore = SettingsStore(this)
        secureKeyStore = SecureKeyStore(this)
        historyStore = HistoryStore(this)
        glossaryStore = GlossaryAndExtensionStore(this)
        aiService = AIService()
        freeTranslationService = FreeTranslationService()
        mlKitTranslationService = MlKitTranslationService()
        dictionaryService = DictionaryAndReferenceService()
        updateService = UpdateService()
        readAloudManager = ReadAloudManager(this)
    }

    override fun onTerminate() {
        readAloudManager.shutdown()
        super.onTerminate()
    }
}
