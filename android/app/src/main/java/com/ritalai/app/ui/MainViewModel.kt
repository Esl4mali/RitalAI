package com.ritalai.app.ui

import android.app.Application
import android.net.Uri
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.ritalai.app.BuildConfig
import com.ritalai.app.RitalApplication
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.ChatMessage
import com.ritalai.app.core.model.CustomGlossaryEntry
import com.ritalai.app.core.model.CustomPrompt
import com.ritalai.app.core.model.DictionaryResult
import com.ritalai.app.core.model.ExternalExtension
import com.ritalai.app.core.model.HistoryItem
import com.ritalai.app.core.model.ModelInfo
import com.ritalai.app.core.model.SavedModelProfile
import com.ritalai.app.core.model.SmartContextDetection
import com.ritalai.app.core.model.SmartLanguageOrder
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.model.WritingTone
import com.ritalai.app.core.service.DictionaryAndReferenceService
import com.ritalai.app.core.service.GitHubReleaseInfo
import com.ritalai.app.core.service.GlossaryParser
import com.ritalai.app.core.service.ModelCatalogService
import com.ritalai.app.core.service.PromptBuilder
import com.ritalai.app.core.service.SemVerComparator
import com.ritalai.app.core.service.SmartContextDetector
import com.ritalai.app.core.service.TranslationCache
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.EncodedImage
import com.ritalai.app.system.FloatingBubbleService
import com.ritalai.app.system.OcrService
import com.ritalai.app.system.SystemHelpers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlin.coroutines.cancellation.CancellationException

sealed interface LastExecutedTask {
    data class Action(val action: WritingAction, val tone: WritingTone?, val question: String?) : LastExecutedTask
    data object Dictionary : LastExecutedTask
    data object Wikipedia : LastExecutedTask
    data class CustomPromptTask(val prompt: CustomPrompt) : LastExecutedTask
    data class ExtensionTask(val extension: ExternalExtension) : LastExecutedTask
}

data class WorkbenchUiState(
    val inputText: String = "",
    val outputText: String = "",
    val errorMessage: String? = null,
    val infoMessage: String? = null,
    val isLoading: Boolean = false,
    val activeAction: WritingAction? = null,
    val activeTone: WritingTone? = null,
    val activeEngine: TranslationEngine = TranslationEngine.GOOGLE_DIRECT,
    val targetLanguage: TranslationLanguage = TranslationLanguage.AUTO,
    val showLanguageStrip: Boolean = false,
    val dictionaryResult: DictionaryResult? = null,
    val smartContext: SmartContextDetection? = null,
    val conversation: List<ChatMessage> = emptyList(),
    val pendingImageBase64: String? = null,
    val pendingImageMimeType: String? = null,
    val isFetchingModels: Boolean = false,
    val modelsStatus: String? = null,
    val isTestingModel: Boolean = false,
    val testModelMessage: String? = null,
    val testModelIsError: Boolean = false,
    val lastTestedSuccess: Boolean = false,
    val lastTestedResolvedModel: String = "",
    val lastTestedProvider: AIProvider? = null,
    val isCheckingUpdate: Boolean = false,
    val latestRelease: GitHubReleaseInfo? = null,
    val updateStatus: String? = null,
    val downloadedMlKitCodes: Set<String> = emptySet(),
    val downloadingMlKitCode: String? = null,
    val glossaryStatus: String? = null,
)

class MainViewModel(application: Application) : AndroidViewModel(application) {
    private val app = application as RitalApplication

    val settings: StateFlow<RitalSettings> = app.settingsStore.settings
        .stateIn(viewModelScope, SharingStarted.Eagerly, RitalSettings())

    private val _settingsReady = MutableStateFlow(false)
    val settingsReady: StateFlow<Boolean> = _settingsReady.asStateFlow()

    val history: StateFlow<List<HistoryItem>> = app.historyStore.items
    val glossaries: StateFlow<List<CustomGlossaryEntry>> = app.glossaryStore.glossaries
    val extensions: StateFlow<List<ExternalExtension>> = app.glossaryStore.extensions
    val isSpeaking: StateFlow<Boolean> = app.readAloudManager.isSpeaking

    private val _ui = MutableStateFlow(WorkbenchUiState())
    val ui: StateFlow<WorkbenchUiState> = _ui.asStateFlow()

    private var activeJob: Job? = null
    private var fetchModelsJob: Job? = null
    private var testModelJob: Job? = null
    private var lastTask: LastExecutedTask? = null

    init {
        viewModelScope.launch {
            val first = app.settingsStore.settings.first()
            _settingsReady.value = true
            _ui.update { cur ->
                if (cur.outputText.isEmpty() && !cur.isLoading) {
                    cur.copy(activeEngine = first.translationEngine, targetLanguage = first.defaultTranslateTarget)
                } else cur
            }
            if (first.autoCheckUpdates) {
                checkForUpdates(BuildConfig.VERSION_NAME)
            }
        }
        viewModelScope.launch {
            settings.collect { s ->
                _ui.update { cur ->
                    if (cur.outputText.isEmpty() && !cur.isLoading) {
                        cur.copy(activeEngine = s.translationEngine, targetLanguage = s.defaultTranslateTarget)
                    } else cur
                }
            }
        }
        refreshMlKitModels()
    }

    fun setInputText(text: String) {
        val detected = SmartContextDetector.detect(text, settings.value.uiLanguage)
        _ui.update { it.copy(inputText = text, smartContext = detected, errorMessage = null) }
    }

    fun setLanguageStripVisible(visible: Boolean) {
        _ui.update { it.copy(showLanguageStrip = visible) }
    }

    fun clearPendingImage() {
        _ui.update { it.copy(pendingImageBase64 = null, pendingImageMimeType = null) }
    }

    fun clearWorkspace() {
        cancelActive()
        _ui.update {
            WorkbenchUiState(
                activeEngine = settings.value.translationEngine,
                targetLanguage = settings.value.defaultTranslateTarget,
                downloadedMlKitCodes = it.downloadedMlKitCodes,
            )
        }
    }

    fun cancelActive() {
        activeJob?.cancel()
        activeJob = null
        app.aiService.cancelCurrent()
        _ui.update { it.copy(isLoading = false) }
    }

    fun retryLast() {
        when (val task = lastTask) {
            is LastExecutedTask.Dictionary -> lookupDictionary()
            is LastExecutedTask.Wikipedia -> lookupWikipedia()
            is LastExecutedTask.CustomPromptTask -> runCustomPrompt(task.prompt)
            is LastExecutedTask.ExtensionTask -> runExtension(task.extension)
            is LastExecutedTask.Action -> runAction(task.action, tone = task.tone, question = task.question)
            null -> runAction(_ui.value.activeAction ?: WritingAction.TRANSLATE, tone = _ui.value.activeTone)
        }
    }

    fun runAction(
        action: WritingAction,
        tone: WritingTone? = null,
        engineOverride: TranslationEngine? = null,
        languageOverride: TranslationLanguage? = null,
        question: String? = null,
    ) {
        val s = settings.value
        val text = _ui.value.inputText.trim()
        val promptQuestion = question?.trim()
        val attachedImg = _ui.value.pendingImageBase64

        if (action == WritingAction.TRANSLATE) {
            _ui.update { it.copy(showLanguageStrip = true, activeAction = WritingAction.TRANSLATE) }
        } else {
            _ui.update { it.copy(showLanguageStrip = false) }
        }

        if (text.isEmpty() && promptQuestion.isNullOrEmpty() && attachedImg.isNullOrEmpty()) return

        lastTask = LastExecutedTask.Action(action, tone, promptQuestion)
        val engine = engineOverride ?: _ui.value.activeEngine
        val target = languageOverride ?: _ui.value.targetLanguage

        cancelActive()
        _ui.update {
            it.copy(
                isLoading = true,
                outputText = "",
                errorMessage = null,
                conversation = if (action == WritingAction.TRANSLATE && engine != TranslationEngine.AI_MODEL) emptyList() else it.conversation,
                infoMessage = if (action == WritingAction.TRANSLATE && engine == TranslationEngine.MLKIT_ON_DEVICE) {
                    if (s.uiLanguage.rawValue == "ar") "ترجمة محلية ML Kit (دون إنترنت)" else "Offline ML Kit Translation"
                } else null,
                dictionaryResult = null,
                activeAction = action,
                activeTone = tone,
                activeEngine = engine,
                targetLanguage = target,
            )
        }

        if (action == WritingAction.TRANSLATE && engine == TranslationEngine.MLKIT_ON_DEVICE) {
            runMlKitTranslation(text, target)
            return
        }

        if (action == WritingAction.TRANSLATE && engine.isFreeService) {
            runFreeTranslation(text, engine, target, s)
            return
        }

        val customInstruction = s.customServicePrompts[action.rawValue]
        val built = PromptBuilder.build(
            action = action,
            inputText = text,
            tone = tone,
            targetLanguage = target,
            uiLanguage = s.uiLanguage,
            userQuestion = promptQuestion,
            customInstruction = customInstruction,
        )
        val userMsg = ChatMessage(
            role = ChatMessage.Role.USER,
            text = built.userPrompt,
            imageBase64 = if (action == WritingAction.VISION_SEARCH || !attachedImg.isNullOrEmpty()) attachedImg else null,
            imageMimeType = if (!attachedImg.isNullOrEmpty()) {
                _ui.value.pendingImageMimeType ?: "image/jpeg"
            } else {
                null
            },
        )
        streamAI(
            actionLabel = action.rawValue,
            inputForHistory = text.ifEmpty { promptQuestion ?: "Image" },
            systemPrompt = built.systemPrompt,
            messages = listOf(userMsg),
            isFastTask = action == WritingAction.TRANSLATE || action == WritingAction.FIX_GRAMMAR,
            targetRaw = if (action == WritingAction.TRANSLATE) target.rawValue else null,
        )
    }

    fun runCustomPrompt(prompt: CustomPrompt) {
        lastTask = LastExecutedTask.CustomPromptTask(prompt)
        val text = _ui.value.inputText.trim()
        val built = PromptBuilder.buildCustom(prompt.instruction, text)
        cancelActive()
        _ui.update {
            it.copy(
                isLoading = true,
                outputText = "",
                errorMessage = null,
                dictionaryResult = null,
                activeAction = WritingAction.ASK_AI,
                showLanguageStrip = false,
            )
        }
        streamAI(
            actionLabel = prompt.title,
            inputForHistory = text.ifEmpty { prompt.title },
            systemPrompt = built.systemPrompt,
            messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = built.userPrompt)),
            isFastTask = false,
            targetRaw = null,
        )
    }

    fun sendFollowUp(followUp: String) {
        val q = followUp.trim()
        if (q.isEmpty()) return
        val s = settings.value
        val cur = _ui.value
        val msgs = buildList {
            if (cur.conversation.isNotEmpty()) {
                addAll(cur.conversation)
            } else {
                if (cur.inputText.isNotBlank()) add(ChatMessage(role = ChatMessage.Role.USER, text = cur.inputText))
                if (cur.outputText.isNotBlank()) add(ChatMessage(role = ChatMessage.Role.ASSISTANT, text = cur.outputText))
            }
            add(ChatMessage(role = ChatMessage.Role.USER, text = q))
        }
        cancelActive()
        _ui.update { it.copy(isLoading = true, outputText = "", errorMessage = null, dictionaryResult = null) }
        val langNote = if (s.uiLanguage.rawValue == "ar") "Respond in clear Arabic unless requested otherwise." else "Respond in clear English unless requested otherwise."
        streamAI(
            actionLabel = WritingAction.ASK_AI.rawValue,
            inputForHistory = q,
            systemPrompt = "You are RitalAI, a helpful Android AI assistant refining the previous response. $langNote",
            messages = msgs,
            isFastTask = false,
            targetRaw = null,
        )
    }

    fun switchTranslationEngine(engine: TranslationEngine) {
        _ui.update { it.copy(activeEngine = engine) }
        viewModelScope.launch {
            app.settingsStore.update { it.copy(translationEngine = engine) }
        }
        if (_ui.value.inputText.isNotBlank()) {
            runAction(WritingAction.TRANSLATE, engineOverride = engine)
        }
    }

    fun switchTargetLanguage(language: TranslationLanguage) {
        _ui.update { it.copy(targetLanguage = language) }
        viewModelScope.launch {
            app.settingsStore.update { cur ->
                cur.copy(
                    defaultTranslateTarget = language,
                    recentTranslationLanguages = SmartLanguageOrder.recordRecent(cur.recentTranslationLanguages, language),
                )
            }
        }
        if (_ui.value.inputText.isNotBlank()) {
            runAction(WritingAction.TRANSLATE, languageOverride = language)
        }
    }

    // OCR & Vision AI
    fun processImageForOcr(uri: Uri) {
        cancelActive()
        _ui.update { it.copy(isLoading = true, errorMessage = null, infoMessage = null) }
        activeJob = viewModelScope.launch {
            val isAr = settings.value.uiLanguage.rawValue == "ar"
            var encoded: EncodedImage? = null
            try {
                encoded = OcrService.encodeUriToResizedBase64(app, uri)
                val text = OcrService.recognizeTextFromUri(app, uri)
                _ui.update {
                    it.copy(
                        isLoading = false,
                        pendingImageBase64 = encoded?.base64,
                        pendingImageMimeType = encoded?.mimeType ?: it.pendingImageMimeType,
                        inputText = if (text.isNotBlank()) text else it.inputText,
                        smartContext = if (text.isNotBlank()) SmartContextDetector.detect(text, settings.value.uiLanguage) else it.smartContext,
                        infoMessage = if (text.isBlank()) {
                            if (isAr) "تم إرفاق الصورة — OCR المحلي للنص اللاتيني؛ اضغط «تحليل بالذكاء» للنص العربي"
                            else "Image attached — local OCR is Latin-only; tap Analyze with AI for other scripts"
                        } else null,
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // Preserve already-encoded image so Vision AI still works even if local OCR fails.
                _ui.update {
                    it.copy(
                        isLoading = false,
                        pendingImageBase64 = encoded?.base64 ?: it.pendingImageBase64,
                        pendingImageMimeType = encoded?.mimeType ?: it.pendingImageMimeType,
                        errorMessage = if (encoded != null) null else (e.message ?: "OCR failed"),
                        infoMessage = if (encoded != null) {
                            if (isAr) "تم إرفاق الصورة — اضغط «تحليل بالذكاء» لقراءتها" else "Image attached — tap Analyze with AI to read it"
                        } else null,
                    )
                }
            }
        }
    }

    fun analyzePendingImage() {
        if (_ui.value.pendingImageBase64.isNullOrEmpty()) return
        // PromptBuilder.build already reads inputText, so do not duplicate it inside question.
        runAction(WritingAction.VISION_SEARCH, question = null)
    }

    // Reference & Extensions
    fun lookupDictionary() {
        val text = _ui.value.inputText.trim()
        if (text.isEmpty()) return
        lastTask = LastExecutedTask.Dictionary
        cancelActive()
        _ui.update { it.copy(isLoading = true, errorMessage = null, dictionaryResult = null, outputText = "", conversation = emptyList(), showLanguageStrip = false) }
        activeJob = viewModelScope.launch {
            val result = app.dictionaryService.lookupDictionary(text, glossaries.value, settings.value.uiLanguage)
            if (result != null) {
                _ui.update { it.copy(isLoading = false, dictionaryResult = result, outputText = formatDictionary(result)) }
            } else {
                _ui.update {
                    it.copy(
                        isLoading = false,
                        errorMessage = if (settings.value.uiLanguage.rawValue == "ar") "لم يُعثر على تعريف" else "No definition found",
                    )
                }
            }
        }
    }

    fun lookupWikipedia() {
        val text = _ui.value.inputText.trim()
        if (text.isEmpty()) return
        lastTask = LastExecutedTask.Wikipedia
        cancelActive()
        _ui.update { it.copy(isLoading = true, errorMessage = null, dictionaryResult = null, outputText = "", conversation = emptyList(), showLanguageStrip = false) }
        activeJob = viewModelScope.launch {
            val result = app.dictionaryService.lookupWikipedia(text, settings.value.uiLanguage)
            if (result != null) {
                _ui.update { it.copy(isLoading = false, dictionaryResult = result, outputText = result.summaryText.orEmpty()) }
            } else {
                _ui.update {
                    it.copy(
                        isLoading = false,
                        errorMessage = if (settings.value.uiLanguage.rawValue == "ar") "لا توجد مقالة مطابقة في ويكيبيديا" else "No matching Wikipedia article",
                    )
                }
            }
        }
    }

    fun runExtension(ext: ExternalExtension) {
        val text = _ui.value.inputText.trim()
        if (text.isEmpty()) return
        if (ext.kind == ExternalExtension.Kind.URL_TEMPLATE) {
            SystemHelpers.openUrl(app, DictionaryAndReferenceService.formatExtensionUrl(ext, text))
            return
        }
        lastTask = LastExecutedTask.ExtensionTask(ext)
        cancelActive()
        _ui.update { it.copy(isLoading = true, outputText = "", errorMessage = null, dictionaryResult = null, conversation = emptyList()) }
        activeJob = viewModelScope.launch {
            try {
                val out = app.dictionaryService.executeJSONAPIExtension(ext, text)
                _ui.update { it.copy(isLoading = false, outputText = out, infoMessage = ext.name) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _ui.update { it.copy(isLoading = false, errorMessage = e.message ?: "Extension error") }
            }
        }
    }

    // Glossary & Extensions management
    fun addGlossaryEntry(term: String, definition: String, category: String? = null) {
        if (term.isBlank() || definition.isBlank()) return
        viewModelScope.launch {
            app.glossaryStore.addGlossaryEntry(
                CustomGlossaryEntry(term = term.trim(), definition = definition.trim(), category = category?.trim()?.ifEmpty { null })
            )
        }
    }

    fun importGlossaryFromContent(content: String, extension: String) {
        viewModelScope.launch {
            try {
                val parsed = GlossaryParser.parse(content, extension)
                app.glossaryStore.importGlossaryEntries(parsed)
                _ui.update { it.copy(glossaryStatus = "+${parsed.size}") }
            } catch (e: Exception) {
                _ui.update { it.copy(glossaryStatus = e.message) }
            }
        }
    }

    fun exportGlossaryCsv(): String = GlossaryParser.exportCsv(glossaries.value)
    fun deleteGlossaryEntry(id: String) = viewModelScope.launch { app.glossaryStore.deleteGlossaryEntry(id) }
    fun clearGlossaries() = viewModelScope.launch { app.glossaryStore.clearGlossaries() }

    fun addExtension(name: String, endpoint: String, subtitle: String = "") {
        if (name.isBlank() || endpoint.isBlank()) return
        viewModelScope.launch {
            app.glossaryStore.addExtension(ExternalExtension(name = name.trim(), subtitle = subtitle.trim(), endpoint = endpoint.trim()))
        }
    }

    fun importExtensionJson(raw: String) {
        val ext = app.glossaryStore.parseExtensionFile(raw) ?: return
        viewModelScope.launch { app.glossaryStore.addExtension(ext) }
    }

    fun toggleExtension(id: String, enabled: Boolean) = viewModelScope.launch { app.glossaryStore.toggleExtension(id, enabled) }
    fun deleteExtension(id: String) = viewModelScope.launch { app.glossaryStore.deleteExtension(id) }
    fun resetExtensions() = viewModelScope.launch { app.glossaryStore.resetExtensions() }

    // ML Kit Offline Models
    fun refreshMlKitModels() {
        viewModelScope.launch {
            runCatching { app.mlKitTranslationService.getDownloadedLanguageCodes() }
                .onSuccess { codes -> _ui.update { it.copy(downloadedMlKitCodes = codes) } }
        }
    }

    fun downloadMlKitModel(lang: TranslationLanguage) {
        _ui.update { it.copy(downloadingMlKitCode = lang.isoCode) }
        viewModelScope.launch {
            runCatching { app.mlKitTranslationService.downloadModel(lang) }
                .onFailure { e -> _ui.update { it.copy(errorMessage = e.message) } }
            refreshMlKitModels()
            _ui.update { it.copy(downloadingMlKitCode = null) }
        }
    }

    fun deleteMlKitModel(lang: TranslationLanguage) {
        viewModelScope.launch {
            runCatching { app.mlKitTranslationService.deleteModel(lang) }
            refreshMlKitModels()
        }
    }

    private fun runMlKitTranslation(text: String, target: TranslationLanguage) {
        activeJob = viewModelScope.launch {
            try {
                val translated = app.mlKitTranslationService.translate(text, target)
                _ui.update { it.copy(isLoading = false, outputText = translated) }
                refreshMlKitModels()
                app.historyStore.add(
                    HistoryItem(
                        actionRaw = WritingAction.TRANSLATE.rawValue,
                        inputText = text,
                        outputText = translated,
                        engineLabel = TranslationEngine.MLKIT_ON_DEVICE.rawValue,
                        targetLanguageRaw = target.rawValue,
                    )
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _ui.update { it.copy(isLoading = false, errorMessage = e.message ?: "ML Kit translation failed") }
            }
        }
    }

    private fun runFreeTranslation(
        text: String,
        engine: TranslationEngine,
        target: TranslationLanguage,
        s: RitalSettings,
    ) {
        activeJob = viewModelScope.launch {
            try {
                val libreBaseURL = if (engine == TranslationEngine.LIBRE_TRANSLATE) {
                    s.libreTranslateURL.trim().trimEnd('/')
                } else {
                    null
                }
                val key = TranslationCache.cacheKey(text, engine.rawValue, target.rawValue, libreBaseURL)
                val cached = TranslationCache.get(key)
                val translated = cached ?: app.freeTranslationService.translate(
                    text = text,
                    engine = engine,
                    target = target,
                    libreBaseURL = s.libreTranslateURL,
                ).also { TranslationCache.put(key, it) }

                _ui.update { it.copy(isLoading = false, outputText = translated) }
                app.historyStore.add(
                    HistoryItem(
                        actionRaw = WritingAction.TRANSLATE.rawValue,
                        inputText = text,
                        outputText = translated,
                        engineLabel = engine.rawValue,
                        targetLanguageRaw = target.rawValue,
                    )
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _ui.update { it.copy(isLoading = false, errorMessage = e.message ?: "Translation failed") }
            }
        }
    }

    private fun streamAI(
        actionLabel: String,
        inputForHistory: String,
        systemPrompt: String,
        messages: List<ChatMessage>,
        isFastTask: Boolean,
        targetRaw: String?,
    ) {
        val s = settings.value
        val provider = s.selectedProvider
        val model = s.activeModelFor(provider)
        val apiKey = app.secureKeyStore.getApiKey(provider)
        val baseURL = s.baseUrlFor(provider)

        activeJob = viewModelScope.launch {
            val sb = StringBuilder()
            try {
                app.aiService.stream(
                    provider = provider,
                    model = model,
                    apiKey = apiKey,
                    baseURL = baseURL,
                    systemPrompt = systemPrompt,
                    messages = messages,
                    isFastTask = isFastTask,
                ).collect { delta ->
                    sb.append(delta)
                    _ui.update { it.copy(outputText = sb.toString()) }
                }
                val finalOut = sb.toString().trim()
                val newConv = messages + ChatMessage(role = ChatMessage.Role.ASSISTANT, text = finalOut)
                _ui.update { it.copy(isLoading = false, outputText = finalOut, conversation = newConv) }
                if (finalOut.isNotEmpty()) {
                    app.historyStore.add(
                        HistoryItem(
                            actionRaw = actionLabel,
                            inputText = inputForHistory,
                            outputText = finalOut,
                            engineLabel = "${provider.rawValue}:$model",
                            targetLanguageRaw = targetRaw,
                        )
                    )
                }
            } catch (e: Exception) {
                if (e is kotlinx.coroutines.CancellationException) throw e
                _ui.update { it.copy(isLoading = false, errorMessage = e.message ?: "Request failed") }
            }
        }
    }

    private fun formatDictionary(res: DictionaryResult): String {
        val sb = StringBuilder()
        sb.append(res.word)
        if (!res.phonetic.isNullOrBlank()) sb.append("  •  ${res.phonetic}")
        sb.append("\n")
        if (!res.summaryText.isNullOrBlank()) {
            sb.append(res.summaryText)
        } else {
            for (e in res.entries) {
                if (e.partOfSpeech.isNotBlank()) sb.append("\n[${e.partOfSpeech}]\n")
                for (d in e.definitions) sb.append("• $d\n")
                if (e.examples.isNotEmpty()) sb.append("  \"${e.examples.first()}\"\n")
            }
        }
        return sb.toString().trim()
    }

    // TTS
    fun toggleSpeak(text: String) {
        if (isSpeaking.value) app.readAloudManager.stop() else app.readAloudManager.speak(text)
    }

    // API Keys
    fun getApiKey(provider: AIProvider): String = app.secureKeyStore.getApiKey(provider)
    fun hasApiKey(provider: AIProvider): Boolean = app.secureKeyStore.hasApiKey(provider)
    fun setApiKey(provider: AIProvider, key: String) {
        app.secureKeyStore.setApiKey(provider, key)
    }

    // Settings mutations
    fun updateSettings(block: (RitalSettings) -> RitalSettings) {
        viewModelScope.launch { app.settingsStore.update(block) }
    }

    fun setFloatingBubbleEnabled(enabled: Boolean) {
        viewModelScope.launch {
            app.settingsStore.update { it.copy(showFloatingBubble = enabled) }
            if (enabled) FloatingBubbleService.start(app) else FloatingBubbleService.stop(app)
        }
    }

    fun fetchModels(provider: AIProvider) {
        val s = settings.value
        val key = app.secureKeyStore.getApiKey(provider)
        val base = s.baseUrlFor(provider)
        fetchModelsJob?.cancel()
        _ui.update { it.copy(isFetchingModels = true, modelsStatus = null) }
        fetchModelsJob = viewModelScope.launch {
            try {
                val list: List<ModelInfo> = ModelCatalogService.fetchLiveModels(provider, key, base)
                if (list.isNotEmpty()) {
                    app.settingsStore.update { cur ->
                        val nextCache = cur.cachedModelsByProvider.toMutableMap()
                        nextCache[provider.rawValue] = list
                        cur.copy(cachedModelsByProvider = nextCache)
                    }
                    if (settings.value.selectedProvider == provider) {
                        _ui.update { it.copy(isFetchingModels = false, modelsStatus = "${list.size} models") }
                    } else {
                        _ui.update { it.copy(isFetchingModels = false) }
                    }
                } else {
                    _ui.update { it.copy(isFetchingModels = false, modelsStatus = "No models returned") }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (settings.value.selectedProvider == provider) {
                    _ui.update { it.copy(isFetchingModels = false, modelsStatus = e.message) }
                } else {
                    _ui.update { it.copy(isFetchingModels = false) }
                }
            }
        }
    }

    fun applyAutoFreeModel(provider: AIProvider) {
        clearModelTestState()
        updateSettings { cur ->
            cur.copy(
                selectedProvider = provider,
                activeSavedModelId = null,
                modelByProvider = cur.modelByProvider + (provider.rawValue to ""),
            )
        }
    }

    fun clearModelTestState() {
        testModelJob?.cancel()
        testModelJob = null
        _ui.update {
            it.copy(
                isTestingModel = false,
                testModelMessage = null,
                testModelIsError = false,
                lastTestedSuccess = false,
                lastTestedResolvedModel = "",
                lastTestedProvider = null,
            )
        }
    }

    fun testModelConnection(
        provider: AIProvider,
        rawModelInput: String,
        apiKeyDraft: String,
        baseURLDraft: String,
    ) {
        val s = settings.value
        val effectiveKey = apiKeyDraft.trim().ifEmpty { app.secureKeyStore.getApiKey(provider) }
        val effectiveBase = baseURLDraft.trim().ifEmpty { s.baseUrlFor(provider) }

        testModelJob?.cancel()
        _ui.update {
            it.copy(
                isTestingModel = true,
                testModelMessage = null,
                testModelIsError = false,
                lastTestedSuccess = false,
                lastTestedResolvedModel = "",
                lastTestedProvider = null,
            )
        }

        testModelJob = viewModelScope.launch {
            try {
                var targetModel = rawModelInput.trim()
                if (targetModel.isEmpty()) {
                    val live = runCatching {
                        ModelCatalogService.fetchLiveModels(provider, effectiveKey, effectiveBase)
                    }.getOrNull().orEmpty()
                    if (live.isNotEmpty()) {
                        app.settingsStore.update { cur ->
                            cur.copy(cachedModelsByProvider = cur.cachedModelsByProvider + (provider.rawValue to live))
                        }
                        targetModel = ModelCatalogService.selectBestFreeModel(provider, live)
                    } else {
                        targetModel = ModelCatalogService.selectBestFreeModel(provider, s.modelsFor(provider))
                    }
                }

                val summary = app.aiService.testConnection(
                    provider = provider,
                    model = targetModel,
                    apiKey = effectiveKey,
                    baseURL = effectiveBase,
                )
                if (settings.value.selectedProvider != provider) return@launch
                _ui.update {
                    it.copy(
                        isTestingModel = false,
                        testModelMessage = summary,
                        testModelIsError = false,
                        lastTestedSuccess = true,
                        lastTestedResolvedModel = targetModel,
                        lastTestedProvider = provider,
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (settings.value.selectedProvider != provider) return@launch
                _ui.update {
                    it.copy(
                        isTestingModel = false,
                        testModelMessage = e.message ?: "Connection failed",
                        testModelIsError = true,
                        lastTestedSuccess = false,
                        lastTestedResolvedModel = "",
                        lastTestedProvider = null,
                    )
                }
            }
        }
    }

    fun updateSavedProfile(profile: SavedModelProfile) {
        updateSettings { cur ->
            val updated = cur.savedModels.map { if (it.id == profile.id) profile else it }
            val next = cur.copy(savedModels = updated)
            if (cur.activeSavedModelId == profile.id) {
                next.copy(
                    modelByProvider = cur.modelByProvider + (profile.provider.rawValue to profile.modelId),
                    customBaseURL = if (profile.provider == AIProvider.CUSTOM && !profile.baseURL.isNullOrBlank()) profile.baseURL else cur.customBaseURL,
                    ollamaBaseURL = if (profile.provider == AIProvider.OLLAMA && !profile.baseURL.isNullOrBlank()) profile.baseURL else cur.ollamaBaseURL,
                )
            } else next
        }
    }

    fun activateSavedProfile(profile: SavedModelProfile) {
        updateSettings { cur ->
            var next = cur.copy(
                selectedProvider = profile.provider,
                activeSavedModelId = profile.id,
                modelByProvider = cur.modelByProvider + (profile.provider.rawValue to profile.modelId),
            )
            if (!profile.baseURL.isNullOrBlank()) {
                next = when (profile.provider) {
                    AIProvider.CUSTOM -> next.copy(customBaseURL = profile.baseURL)
                    AIProvider.OLLAMA -> next.copy(ollamaBaseURL = profile.baseURL)
                    else -> next
                }
            }
            next
        }
    }

    fun checkForUpdates(currentVersion: String) {
        _ui.update { it.copy(isCheckingUpdate = true, updateStatus = null) }
        viewModelScope.launch {
            try {
                val release = app.updateService.fetchLatestRelease()
                val newer = SemVerComparator.isNewer(release.version, currentVersion)
                _ui.update {
                    it.copy(
                        isCheckingUpdate = false,
                        latestRelease = if (newer) release else null,
                        updateStatus = if (newer) "v${release.version}" else "latest",
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _ui.update { it.copy(isCheckingUpdate = false, updateStatus = e.message) }
            }
        }
    }

    fun deleteHistory(id: String) = viewModelScope.launch { app.historyStore.delete(id) }
    fun clearHistory() = viewModelScope.launch { app.historyStore.clear() }
}
