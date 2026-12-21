package com.ritalai.app.ui

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.ritalai.app.RitalApplication
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.ChatMessage
import com.ritalai.app.core.model.CustomPrompt
import com.ritalai.app.core.model.DictionaryResult
import com.ritalai.app.core.model.HistoryItem
import com.ritalai.app.core.model.ModelInfo
import com.ritalai.app.core.model.SavedModelProfile
import com.ritalai.app.core.model.SmartContextDetection
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.model.WritingTone
import com.ritalai.app.core.service.GitHubReleaseInfo
import com.ritalai.app.core.service.ModelCatalogService
import com.ritalai.app.core.service.PromptBuilder
import com.ritalai.app.core.service.SmartContextDetector
import com.ritalai.app.core.service.TranslationCache
import com.ritalai.app.data.RitalSettings
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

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
    val dictionaryResult: DictionaryResult? = null,
    val smartContext: SmartContextDetection? = null,
    val conversation: List<ChatMessage> = emptyList(),
    val isFetchingModels: Boolean = false,
    val modelsStatus: String? = null,
    val isCheckingUpdate: Boolean = false,
    val latestRelease: GitHubReleaseInfo? = null,
    val updateStatus: String? = null,
)

class MainViewModel(application: Application) : AndroidViewModel(application) {
    private val app = application as RitalApplication

    val settings: StateFlow<RitalSettings> = app.settingsStore.settings
        .stateIn(viewModelScope, SharingStarted.Eagerly, RitalSettings())

    val history: StateFlow<List<HistoryItem>> = app.historyStore.items
    val isSpeaking: StateFlow<Boolean> = app.readAloudManager.isSpeaking

    private val _ui = MutableStateFlow(WorkbenchUiState())
    val ui: StateFlow<WorkbenchUiState> = _ui.asStateFlow()

    private var activeJob: Job? = null

    init {
        viewModelScope.launch {
            settings.collect { s ->
                _ui.update { cur ->
                    if (cur.outputText.isEmpty() && !cur.isLoading) {
                        cur.copy(activeEngine = s.translationEngine, targetLanguage = s.defaultTranslateTarget)
                    } else cur
                }
            }
        }
    }

    fun setInputText(text: String) {
        val detected = SmartContextDetector.detect(text, settings.value.uiLanguage)
        _ui.update { it.copy(inputText = text, smartContext = detected, errorMessage = null) }
    }

    fun clearWorkspace() {
        cancelActive()
        _ui.update {
            WorkbenchUiState(
                activeEngine = settings.value.translationEngine,
                targetLanguage = settings.value.defaultTranslateTarget,
            )
        }
    }

    fun cancelActive() {
        activeJob?.cancel()
        activeJob = null
        _ui.update { it.copy(isLoading = false) }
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
        if (text.isEmpty() && promptQuestion.isNullOrEmpty()) return

        val engine = engineOverride ?: _ui.value.activeEngine
        val target = languageOverride ?: _ui.value.targetLanguage

        cancelActive()
        _ui.update {
            it.copy(
                isLoading = true,
                outputText = "",
                errorMessage = null,
                infoMessage = if (action == WritingAction.TRANSLATE && engine == TranslationEngine.MLKIT_ON_DEVICE) {
                    if (s.uiLanguage.rawValue == "ar") "يُستخدم Google مؤقتاً حتى المرحلة الثانية (ML Kit)" else "Using Google temporarily until Phase 2 (ML Kit)"
                } else null,
                dictionaryResult = null,
                activeAction = action,
                activeTone = tone,
                activeEngine = engine,
                targetLanguage = target,
            )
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
        streamAI(
            actionLabel = action.rawValue,
            inputForHistory = if (text.isNotEmpty()) text else promptQuestion.orEmpty(),
            systemPrompt = built.systemPrompt,
            messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = built.userPrompt)),
            isFastTask = action == WritingAction.TRANSLATE || action == WritingAction.FIX_GRAMMAR,
            targetRaw = if (action == WritingAction.TRANSLATE) target.rawValue else null,
        )
    }

    fun runCustomPrompt(prompt: CustomPrompt) {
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
            app.settingsStore.update { it.copy(defaultTranslateTarget = language) }
        }
        if (_ui.value.inputText.isNotBlank() && (_ui.value.activeAction == WritingAction.TRANSLATE || _ui.value.outputText.isNotBlank())) {
            runAction(WritingAction.TRANSLATE, languageOverride = language)
        }
    }

    fun lookupDictionary() {
        val text = _ui.value.inputText.trim()
        if (text.isEmpty()) return
        cancelActive()
        _ui.update { it.copy(isLoading = true, errorMessage = null, dictionaryResult = null, outputText = "") }
        activeJob = viewModelScope.launch {
            val result = app.dictionaryService.lookupDictionary(text, emptyList(), settings.value.uiLanguage)
            if (result != null) {
                val formatted = formatDictionary(result)
                _ui.update { it.copy(isLoading = false, dictionaryResult = result, outputText = formatted) }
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
        cancelActive()
        _ui.update { it.copy(isLoading = true, errorMessage = null, dictionaryResult = null, outputText = "") }
        activeJob = viewModelScope.launch {
            val result = app.dictionaryService.lookupWikipedia(text, settings.value.uiLanguage)
            if (result != null) {
                _ui.update {
                    it.copy(
                        isLoading = false,
                        dictionaryResult = result,
                        outputText = result.summaryText.orEmpty(),
                    )
                }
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

    private fun runFreeTranslation(
        text: String,
        engine: TranslationEngine,
        target: TranslationLanguage,
        s: RitalSettings,
    ) {
        activeJob = viewModelScope.launch {
            try {
                val key = TranslationCache.cacheKey(text, engine.rawValue, target.rawValue)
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

    fun fetchModels(provider: AIProvider) {
        val s = settings.value
        val key = app.secureKeyStore.getApiKey(provider)
        val base = s.baseUrlFor(provider)
        _ui.update { it.copy(isFetchingModels = true, modelsStatus = null) }
        viewModelScope.launch {
            try {
                val list: List<ModelInfo> = ModelCatalogService.fetchLiveModels(provider, key, base)
                if (list.isNotEmpty()) {
                    app.settingsStore.update { cur ->
                        val nextCache = cur.cachedModelsByProvider.toMutableMap()
                        nextCache[provider.rawValue] = list
                        cur.copy(cachedModelsByProvider = nextCache)
                    }
                    _ui.update { it.copy(isFetchingModels = false, modelsStatus = "${list.size} models") }
                } else {
                    _ui.update { it.copy(isFetchingModels = false, modelsStatus = "No models returned") }
                }
            } catch (e: Exception) {
                _ui.update { it.copy(isFetchingModels = false, modelsStatus = e.message) }
            }
        }
    }

    fun applyAutoFreeModel(provider: AIProvider) {
        val s = settings.value
        val best = ModelCatalogService.selectBestFreeModel(provider, s.modelsFor(provider))
        updateSettings { cur ->
            cur.copy(
                selectedProvider = provider,
                modelByProvider = cur.modelByProvider + (provider.rawValue to best),
            )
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
                val newer = com.ritalai.app.core.service.SemVerComparator.isNewer(release.version, currentVersion)
                _ui.update {
                    it.copy(
                        isCheckingUpdate = false,
                        latestRelease = if (newer) release else null,
                        updateStatus = if (newer) "v${release.version}" else "latest",
                    )
                }
            } catch (e: Exception) {
                _ui.update { it.copy(isCheckingUpdate = false, updateStatus = e.message) }
            }
        }
    }

    fun deleteHistory(id: String) = viewModelScope.launch { app.historyStore.delete(id) }
    fun clearHistory() = viewModelScope.launch { app.historyStore.clear() }
}
