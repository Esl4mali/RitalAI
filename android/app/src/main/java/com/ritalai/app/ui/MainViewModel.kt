package com.ritalai.app.ui

import android.app.Application
import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.ritalai.app.BuildConfig
import com.ritalai.app.RitalApplication
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.ChatMessage
import com.ritalai.app.core.model.CustomGlossaryEntry
import com.ritalai.app.core.model.CustomPrompt
import com.ritalai.app.core.model.DictionaryResult
import com.ritalai.app.core.model.ExternalExtension
import com.ritalai.app.core.model.FreeLlmApiPreset
import com.ritalai.app.core.model.HistoryItem
import com.ritalai.app.core.model.ModelCatalogs
import com.ritalai.app.core.model.ModelInfo
import com.ritalai.app.core.model.OfflineTranslationException
import com.ritalai.app.core.model.SavedModelProfile
import com.ritalai.app.core.model.SmartContextDetection
import com.ritalai.app.core.model.SmartLanguageOrder
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.model.WritingTone
import com.ritalai.app.core.popup.ActionUsage
import com.ritalai.app.core.popup.PopupPanel
import com.ritalai.app.core.popup.PopupResult
import com.ritalai.app.core.popup.PopupState
import com.ritalai.app.core.popup.SmartAction
import com.ritalai.app.core.service.AIErrorClassifier
import com.ritalai.app.core.service.AIErrorKind
import com.ritalai.app.core.service.AIServiceException
import com.ritalai.app.core.service.DictionaryAndReferenceService
import com.ritalai.app.core.service.FreeTranslationException
import com.ritalai.app.core.service.GitHubReleaseInfo
import com.ritalai.app.core.service.GlossaryParser
import com.ritalai.app.core.service.ModelCatalogService
import com.ritalai.app.core.service.OpenRouterAuth
import com.ritalai.app.core.service.PromptBuilder
import com.ritalai.app.core.service.SemVerComparator
import com.ritalai.app.core.service.SmartContextDetector
import com.ritalai.app.core.service.TranslationCache
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.EncodedImage
import com.ritalai.app.system.FloatingBubbleService
import com.ritalai.app.system.OcrService
import com.ritalai.app.system.SystemHelpers
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException
import kotlin.coroutines.cancellation.CancellationException

sealed interface LastExecutedTask {
    data class Action(val action: WritingAction, val tone: WritingTone?, val question: String?) : LastExecutedTask
    data class FollowUp(val question: String, val messages: List<ChatMessage>) : LastExecutedTask
    data object Dictionary : LastExecutedTask
    data object Wikipedia : LastExecutedTask
    data class CustomPromptTask(val prompt: CustomPrompt) : LastExecutedTask
    data class ExtensionTask(val extension: ExternalExtension) : LastExecutedTask
}

data class WorkbenchUiState(
    val inputText: String = "",
    val outputText: String = "",
    val errorMessage: String? = null,
    /** Class and technical details of the last AI error; read it through [shownAiError]. */
    val aiError: AiErrorInfo? = null,
    /** The first AI action with the free source waits here until the user chooses. */
    val awaitingFreeConsent: Boolean = false,
    val infoMessage: String? = null,
    val isLoading: Boolean = false,
    val activeAction: WritingAction? = null,
    val activeTone: WritingTone? = null,
    val activeEngine: TranslationEngine = TranslationEngine.GOOGLE_DIRECT,
    val targetLanguage: TranslationLanguage = TranslationLanguage.AUTO,
    val dictionaryResult: DictionaryResult? = null,
    val smartContext: SmartContextDetection? = null,
    val conversation: List<ChatMessage> = emptyList(),
    val pendingImageBase64: String? = null,
    val pendingImageMimeType: String? = null,
    val isFetchingModels: Boolean = false,
    val modelsStatus: String? = null,
    val connectionTest: ConnectionTestState? = null,
    val isCheckingUpdate: Boolean = false,
    val latestRelease: GitHubReleaseInfo? = null,
    val updateStatus: String? = null,
    val downloadedMlKitCodes: Set<String> = emptySet(),
    val downloadingMlKitCode: String? = null,
    val glossaryStatus: String? = null,
) {
    /** Null once another message (or none) has replaced the AI error. */
    val shownAiError: AiErrorInfo?
        get() = aiError?.takeIf { it.message == errorMessage }
}

data class AiErrorInfo(val kind: AIErrorKind, val message: String, val details: String?)

/** Which settings card started the test, so only that card shows the result. */
enum class TestOrigin { AUTOMATIC, PASTED_KEY, ADVANCED }

data class ConnectionTestState(
    val origin: TestOrigin,
    val provider: AIProvider,
    val isRunning: Boolean = true,
    val model: String = "",
    val elapsedMs: Long = 0L,
    /** The chosen model that wasn't available, when the provider's default answered instead. */
    val unavailableModel: String? = null,
    val errorKind: AIErrorKind? = null,
    val details: String? = null,
) {
    val isSuccess: Boolean get() = !isRunning && errorKind == null
}

enum class SignInStep { IDLE, WAITING_CODE, EXCHANGING }

data class SignInState(val step: SignInStep = SignInStep.IDLE, val errorKind: AIErrorKind? = null)

private data class AiRequest(
    val actionLabel: String,
    val inputForHistory: String,
    val systemPrompt: String,
    val messages: List<ChatMessage>,
    val isFastTask: Boolean,
    val targetRaw: String?,
)

class MainViewModel(application: Application) : AndroidViewModel(application) {
    private val app = application as RitalApplication

    private val _settings = MutableStateFlow(RitalSettings())
    val settings: StateFlow<RitalSettings> = _settings.asStateFlow()

    private val l10n: L10n get() = L10n(settings.value.uiLanguage)

    private val _settingsReady = MutableStateFlow(false)
    /** True once [settings] holds the saved values rather than the defaults. */
    val settingsReady: StateFlow<Boolean> = _settingsReady.asStateFlow()

    val history: StateFlow<List<HistoryItem>> = app.historyStore.items
    val glossaries: StateFlow<List<CustomGlossaryEntry>> = app.glossaryStore.glossaries
    val extensions: StateFlow<List<ExternalExtension>> = app.glossaryStore.extensions
    val isSpeaking: StateFlow<Boolean> = app.readAloudManager.isSpeaking

    private val _ui = MutableStateFlow(WorkbenchUiState())
    val ui: StateFlow<WorkbenchUiState> = _ui.asStateFlow()

    private val _popup = MutableStateFlow(PopupState())
    val popup: StateFlow<PopupState> = _popup.asStateFlow()

    private var activeJob: Job? = null
    private var fetchModelsJob: Job? = null
    private var testModelJob: Job? = null
    private var signInJob: Job? = null
    private var lastTask: LastExecutedTask? = null
    private var pendingAiRequest: AiRequest? = null
    private var accountStateJob: Job? = null
    private var startedSpeech = false

    /** The popup launch that was already handled, so a rotation doesn't start it again. */
    var handledPayloadId by mutableLongStateOf(0L)

    /** Null until the encrypted store has been read once. */
    private val _providersWithKeys = MutableStateFlow<Set<AIProvider>?>(null)
    val providersWithKeys: StateFlow<Set<AIProvider>?> = _providersWithKeys.asStateFlow()

    private val _signIn = MutableStateFlow(SignInState())
    val signIn: StateFlow<SignInState> = _signIn.asStateFlow()

    init {
        viewModelScope.launch {
            app.settingsStore.settings.collect { s ->
                val old = _settings.value.takeIf { _settingsReady.value }
                _settings.value = s
                // Only when the setting itself changes, so other changes don't undo a choice made in the row.
                if (s.translationEngine != old?.translationEngine) {
                    _ui.update { it.copy(activeEngine = s.translationEngine) }
                }
                if (s.defaultTranslateTarget != old?.defaultTranslateTarget) {
                    _ui.update { it.copy(targetLanguage = s.defaultTranslateTarget) }
                }
                _settingsReady.value = true
                // A key counts only for the server it was saved for.
                if (old != null && (s.customBaseURL != old.customBaseURL || s.ollamaBaseURL != old.ollamaBaseURL)) {
                    refreshAccountState()
                }
                // Selecting another provider is not an answer to the question, so it doesn't send anything.
                if (s.freeSourceConsent) resumePendingRequest()
            }
        }
        viewModelScope.launch {
            app.completedSignIns.drop(1).collect { resumePendingRequest() }
        }
        refreshMlKitModels()
        refreshAccountState()
        app.catalogStore.refreshIfStale()
    }

    /** Picks up keys and a pending sign-in that another screen of the app may have changed. */
    fun refreshAccountState() {
        accountStateJob?.cancel()
        accountStateJob = viewModelScope.launch {
            val s = app.settingsStore.settings.first()
            val (keys, signInPending) = withContext(Dispatchers.IO) {
                app.secureKeyStore.providersWithKeys(s::baseUrlFor) to (app.secureKeyStore.pendingSignInVerifier() != null)
            }
            _providersWithKeys.value = keys
            _signIn.update { cur ->
                when {
                    signInPending && cur.step == SignInStep.IDLE -> SignInState(SignInStep.WAITING_CODE)
                    !signInPending && cur.step == SignInStep.WAITING_CODE -> SignInState()
                    else -> cur
                }
            }
        }
    }

    fun setInputText(text: String) {
        val detected = SmartContextDetector.detect(text, settings.value.uiLanguage)
        val current = _ui.value
        // The waiting request holds the old text, which must not be sent any more.
        if (current.awaitingFreeConsent && text != current.inputText) dismissResult()
        // An error or a conversion describes the old text, so it goes away with it. A cut-off answer stays,
        // together with the error that marks it as incomplete.
        val isCutOff = current.outputText.isNotEmpty() && _popup.value.result == PopupResult.TEXT
        if ((current.errorMessage != null && !isCutOff) || _popup.value.result == PopupResult.CONVERSION) {
            _popup.update { it.copy(result = PopupResult.NONE) }
        }
        if (text.isBlank()) {
            _popup.update { it.copy(panel = PopupPanel.ACTIONS, isExpanded = false, hasInput = true) }
        }
        _ui.update {
            it.copy(
                inputText = text,
                smartContext = detected,
                errorMessage = it.errorMessage.takeIf { isCutOff },
                infoMessage = null,
            )
        }
    }

    // Popup stages
    fun updatePopup(change: (PopupState) -> PopupState) = _popup.update(change)

    /** Starts the popup afresh. Nothing is sent here: every request needs a tap, or the drop setting. */
    fun startPopup(text: String, translateNow: Boolean = false) {
        clearWorkspace()
        setInputText(text)
        _popup.value = PopupState(hasInput = text.isBlank())
        if (translateNow && text.isNotBlank()) {
            _popup.update { it.open(PopupPanel.LANGUAGES) }
            runAction(WritingAction.TRANSLATE)
        }
    }

    /** False when there is no earlier stage, so the caller should close. */
    fun popupBack(): Boolean {
        val current = _popup.value
        val previous = current.back() ?: return false
        if (current.result != PopupResult.NONE && previous.result == PopupResult.NONE) dismissResult()
        _popup.value = previous
        return true
    }

    private fun dismissResult() {
        cancelActive()
        _popup.update { it.copy(result = PopupResult.NONE, showsTools = false) }
        _ui.update {
            it.copy(
                outputText = "",
                errorMessage = null,
                infoMessage = null,
                dictionaryResult = null,
                conversation = emptyList(),
            )
        }
    }

    /** The Stop button. Whatever has arrived stays; with nothing to show, the row is enough. */
    fun stopActive() {
        if (_ui.value.outputText.isEmpty()) dismissResult() else cancelActive()
    }

    /** A tap on a tool. Translate and Tone ask for a language or tone in the same row first. */
    fun pickAction(action: SmartAction) {
        if (_ui.value.inputText.isBlank()) {
            showEmptyInputHint()
            return
        }
        when (action) {
            SmartAction.Convert -> {
                dismissResult()
                recordUse(action)
                _popup.update { it.showResult(PopupResult.CONVERSION) }
            }
            is SmartAction.Write -> when (action.action) {
                WritingAction.TRANSLATE -> _popup.update { it.open(PopupPanel.LANGUAGES) }
                WritingAction.TONE -> _popup.update { it.open(PopupPanel.TONES) }
                else -> {
                    runAction(action.action)
                    recordUse(action)
                }
            }
        }
    }

    fun pickLanguage(language: TranslationLanguage) {
        runAction(WritingAction.TRANSLATE, languageOverride = language)
        recordUse(SmartAction.Write(WritingAction.TRANSLATE))
        updateSettings {
            it.copy(recentTranslationLanguages = SmartLanguageOrder.recordRecent(it.recentTranslationLanguages, language))
        }
    }

    fun pickTone(tone: WritingTone) {
        runAction(WritingAction.TONE, tone = tone)
        recordUse(SmartAction.Write(WritingAction.TONE))
    }

    fun pickEngine(engine: TranslationEngine) {
        runAction(WritingAction.TRANSLATE, engineOverride = engine)
        updateSettings { it.copy(translationEngine = engine) }
    }

    fun translateCurrentOutput() {
        val current = _ui.value
        val text = current.outputText.trim()
        if (text.isEmpty() || current.isLoading) return
        val s = settings.value
        val smartTarget = SmartLanguageOrder.targetsFor(
            inputText = text,
            defaultTarget = s.defaultTranslateTarget,
            uiLanguage = s.uiLanguage,
            recent = s.recentTranslationLanguages,
            pinned = s.pinnedTranslationLanguages,
        ).firstOrNull() ?: TranslationLanguage.AUTO.resolvedTarget(text)
        _ui.update {
            it.copy(
                inputText = text,
                smartContext = SmartContextDetector.detect(text, s.uiLanguage),
                dictionaryResult = null,
            )
        }
        _popup.update { it.open(PopupPanel.LANGUAGES) }
        recordUse(SmartAction.Write(WritingAction.TRANSLATE))
        runAction(WritingAction.TRANSLATE, languageOverride = smartTarget)
    }

    private fun recordUse(action: SmartAction) =
        updateSettings { it.copy(actionUseCounts = ActionUsage.record(it.actionUseCounts, action.id)) }

    private fun showEmptyInputHint() {
        _ui.update { it.copy(infoMessage = l10n.emptyInputHint) }
    }

    /** Every request starts here: one at a time, with a clean result area. */
    private fun beginTask(change: (WorkbenchUiState) -> WorkbenchUiState) {
        cancelActive()
        _popup.update { it.showResult() }
        _ui.update {
            change(
                it.copy(
                    isLoading = true,
                    outputText = "",
                    errorMessage = null,
                    infoMessage = null,
                    dictionaryResult = null,
                )
            )
        }
    }

    fun clearPendingImage() {
        _ui.update { it.copy(pendingImageBase64 = null, pendingImageMimeType = null) }
    }

    fun clearWorkspace() {
        cancelActive()
        _popup.value = PopupState()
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
        pendingAiRequest = null
        _ui.update { it.copy(isLoading = false, awaitingFreeConsent = false) }
    }

    fun retryLast() {
        when (val task = lastTask) {
            is LastExecutedTask.FollowUp -> runFollowUp(task)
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

        val hasImageInput = !attachedImg.isNullOrEmpty() && action != WritingAction.TRANSLATE
        if (text.isEmpty() && promptQuestion.isNullOrEmpty() && !hasImageInput) {
            showEmptyInputHint()
            return
        }

        lastTask = LastExecutedTask.Action(action, tone, promptQuestion)
        val engine = engineOverride ?: _ui.value.activeEngine
        val target = languageOverride ?: _ui.value.targetLanguage

        beginTask {
            it.copy(
                conversation = if (action == WritingAction.TRANSLATE && engine != TranslationEngine.AI_MODEL) emptyList() else it.conversation,
                infoMessage = if (action == WritingAction.TRANSLATE && engine == TranslationEngine.MLKIT_ON_DEVICE) {
                    l10n.offlineTranslationNote
                } else null,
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
        // Text already read from the image is enough for the writing tools, and the free source takes text only.
        val image = attachedImg?.takeIf {
            it.isNotEmpty() && (text.isEmpty() || action == WritingAction.VISION_SEARCH || action == WritingAction.ASK_AI)
        }
        val userMsg = ChatMessage(
            role = ChatMessage.Role.USER,
            text = built.userPrompt,
            imageBase64 = image,
            imageMimeType = image?.let { _ui.value.pendingImageMimeType ?: "image/jpeg" },
        )
        streamAI(
            actionLabel = action.rawValue,
            inputForHistory = text.ifEmpty { promptQuestion ?: "Image" },
            systemPrompt = built.systemPrompt,
            messages = listOf(userMsg),
            isFastTask = action != WritingAction.VISION_SEARCH,
            targetRaw = if (action == WritingAction.TRANSLATE) target.rawValue else null,
        )
    }

    fun runCustomPrompt(prompt: CustomPrompt) {
        lastTask = LastExecutedTask.CustomPromptTask(prompt)
        val text = _ui.value.inputText.trim()
        val built = PromptBuilder.buildCustom(prompt.instruction, text)
        beginTask { it.copy(activeAction = WritingAction.ASK_AI) }
        streamAI(
            actionLabel = prompt.title,
            inputForHistory = text.ifEmpty { prompt.title },
            systemPrompt = built.systemPrompt,
            messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = built.userPrompt)),
            isFastTask = true,
            targetRaw = null,
        )
    }

    fun sendFollowUp(followUp: String) {
        val q = followUp.trim()
        if (q.isEmpty()) return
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
        runFollowUp(LastExecutedTask.FollowUp(q, msgs))
    }

    private fun runFollowUp(task: LastExecutedTask.FollowUp) {
        lastTask = task
        beginTask { it }
        val langNote = if (settings.value.uiLanguage.rawValue == "ar") "Respond in clear Arabic unless requested otherwise." else "Respond in clear English unless requested otherwise."
        streamAI(
            actionLabel = WritingAction.ASK_AI.rawValue,
            inputForHistory = task.question,
            systemPrompt = "You are RitalAI, a helpful Android AI assistant refining the previous response. $langNote",
            messages = task.messages,
            isFastTask = true,
            targetRaw = null,
        )
    }

    /** From the full picker: also becomes the default target. */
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
            _popup.update { it.open(PopupPanel.LANGUAGES) }
            runAction(WritingAction.TRANSLATE, languageOverride = language)
        }
    }

    // OCR & Vision AI
    fun processImageForOcr(uri: Uri) {
        dismissResult()
        _ui.update { it.copy(isLoading = true) }
        activeJob = viewModelScope.launch {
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
                            l10n.imageWithoutText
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
                        errorMessage = if (encoded != null) null else l10n.imageUnreadable,
                        infoMessage = if (encoded != null) l10n.imageWithoutText else null,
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
        if (text.isEmpty()) {
            showEmptyInputHint()
            return
        }
        lastTask = LastExecutedTask.Dictionary
        beginTask { it.copy(activeAction = null, conversation = emptyList()) }
        activeJob = viewModelScope.launch {
            val result = app.dictionaryService.lookupDictionary(text, glossaries.value, settings.value.uiLanguage)
            if (result != null) {
                _ui.update { it.copy(isLoading = false, dictionaryResult = result, outputText = formatDictionary(result)) }
            } else {
                _ui.update {
                    it.copy(
                        isLoading = false,
                        errorMessage = l10n.noDefinition,
                    )
                }
            }
        }
    }

    fun lookupWikipedia() {
        val text = _ui.value.inputText.trim()
        if (text.isEmpty()) {
            showEmptyInputHint()
            return
        }
        lastTask = LastExecutedTask.Wikipedia
        beginTask { it.copy(activeAction = null, conversation = emptyList()) }
        activeJob = viewModelScope.launch {
            val result = app.dictionaryService.lookupWikipedia(text, settings.value.uiLanguage)
            if (result != null) {
                _ui.update { it.copy(isLoading = false, dictionaryResult = result, outputText = result.summaryText.orEmpty()) }
            } else {
                _ui.update {
                    it.copy(
                        isLoading = false,
                        errorMessage = l10n.noArticle,
                    )
                }
            }
        }
    }

    fun runExtension(ext: ExternalExtension) {
        val text = _ui.value.inputText.trim()
        if (text.isEmpty()) {
            showEmptyInputHint()
            return
        }
        if (ext.kind == ExternalExtension.Kind.URL_TEMPLATE) {
            SystemHelpers.openUrl(app, DictionaryAndReferenceService.formatExtensionUrl(ext, text))
            return
        }
        lastTask = LastExecutedTask.ExtensionTask(ext)
        beginTask { it.copy(activeAction = null, conversation = emptyList()) }
        activeJob = viewModelScope.launch {
            try {
                val out = app.dictionaryService.executeJSONAPIExtension(ext, text)
                _ui.update { it.copy(isLoading = false, outputText = out, infoMessage = ext.name) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showTaskError(e)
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
                .onFailure { e -> if (e is Exception && e !is CancellationException) showTaskError(e) }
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
                showTaskError(e)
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
                showTaskError(e)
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
        val request = AiRequest(actionLabel, inputForHistory, systemPrompt, messages, isFastTask, targetRaw)
        activeJob = viewModelScope.launch { runAi(request) }
    }

    private suspend fun runAi(request: AiRequest) {
        // Read from the store, not the cached state: the first request can start before that is loaded.
        val s = app.settingsStore.settings.first()
        val provider = s.selectedProvider
        if (provider == AIProvider.AUTO) {
            if (request.messages.any { !it.imageBase64.isNullOrEmpty() }) {
                showAiError(AIErrorKind.IMAGE_UNSUPPORTED, details = null)
                return
            }
            if (!s.freeSourceConsent) {
                pendingAiRequest = request
                _ui.update { it.copy(isLoading = false, awaitingFreeConsent = true) }
                return
            }
        }

        var usedModel = s.activeModelFor(provider)
        val sb = StringBuilder()
        try {
            val baseURL = s.baseUrlFor(provider)
            val apiKey = withContext(Dispatchers.IO) { app.secureKeyStore.getApiKey(provider, baseURL) }
            app.aiService.stream(
                provider = provider,
                model = usedModel,
                apiKey = apiKey,
                baseURL = baseURL,
                systemPrompt = request.systemPrompt,
                messages = request.messages,
                isFastTask = request.isFastTask,
                freeSourceConsent = s.freeSourceConsent,
                onModelResolved = { usedModel = it },
            ).collect { delta ->
                sb.append(delta)
                _ui.update { it.copy(outputText = sb.toString()) }
            }
            val finalOut = sb.toString().trim()
            val newConv = request.messages + ChatMessage(role = ChatMessage.Role.ASSISTANT, text = finalOut)
            _ui.update { it.copy(isLoading = false, outputText = finalOut, conversation = newConv) }
            if (finalOut.isNotEmpty()) {
                app.historyStore.add(
                    HistoryItem(
                        actionRaw = request.actionLabel,
                        inputText = request.inputForHistory,
                        outputText = finalOut,
                        engineLabel = "${provider.rawValue}:$usedModel",
                        targetLanguageRaw = request.targetRaw,
                    )
                )
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: AIServiceException) {
            showAiError(e.kind, e.message)
        } catch (e: Exception) {
            showAiError(AIErrorKind.UNKNOWN, e.message)
        }
    }

    private fun showAiError(kind: AIErrorKind, details: String?) {
        val info = AiErrorInfo(kind, l10n.aiError(kind), details?.takeIf { it.isNotBlank() })
        _ui.update { it.copy(isLoading = false, errorMessage = info.message, aiError = info) }
    }

    /** Translation, offline and extension errors, in the interface language. */
    private fun showTaskError(e: Exception) {
        when (e) {
            is OfflineTranslationException -> showPlainError(l10n.offlineError(e.problem, e.detail))
            is FreeTranslationException.InvalidURL -> showPlainError(l10n.invalidServerUrl)
            is FreeTranslationException.RateLimited -> showAiError(AIErrorKind.RATE_LIMIT, e.message)
            is FreeTranslationException.HttpError ->
                showAiError(if (e.code >= 500) AIErrorKind.SERVER else AIErrorKind.UNKNOWN, e.message)
            is IOException -> showAiError(AIErrorClassifier.classifyNetwork(e), e.message)
            // OkHttp can quote a whole URL or header here, including a key.
            is IllegalArgumentException -> showAiError(AIErrorKind.UNKNOWN, details = null)
            else -> showAiError(AIErrorKind.UNKNOWN, e.message)
        }
    }

    private fun showPlainError(message: String) {
        _ui.update { it.copy(isLoading = false, errorMessage = message) }
    }

    /** "Use the free source": remembers the answer, then the waiting action continues by itself. */
    fun acceptFreeSource() {
        _ui.update { it.copy(awaitingFreeConsent = false, isLoading = pendingAiRequest != null) }
        updateSettings { it.copy(freeSourceConsent = true) }
    }

    private fun resumePendingRequest() {
        val request = pendingAiRequest ?: return
        pendingAiRequest = null
        _ui.update { it.copy(awaitingFreeConsent = false, isLoading = true, errorMessage = null) }
        activeJob = viewModelScope.launch { runAi(request) }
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
        startedSpeech = !isSpeaking.value
        if (startedSpeech) app.readAloudManager.speak(text) else app.readAloudManager.stop()
    }

    override fun onCleared() {
        // The reader is shared by the whole app, so only stop what this screen started.
        if (startedSpeech) app.readAloudManager.stop()
        super.onCleared()
    }

    // API Keys
    fun getApiKey(provider: AIProvider, baseURL: String): String = app.secureKeyStore.getApiKey(provider, baseURL)
    fun setApiKey(provider: AIProvider, key: String, baseURL: String = provider.defaultBaseURL) {
        app.secureKeyStore.setApiKey(provider, key, baseURL)
        _providersWithKeys.update { cur -> if (key.isBlank()) cur.orEmpty() - provider else cur.orEmpty() + provider }
    }

    // OpenRouter sign-in (PKCE, paste-code)
    /** [beforeOpen] lets the popup put the settings screen behind the browser. */
    fun startOpenRouterSignIn(beforeOpen: () -> Unit = {}) {
        signInJob?.cancel()
        signInJob = viewModelScope.launch {
            val verifier = OpenRouterAuth.newVerifier()
            withContext(Dispatchers.IO) { app.secureKeyStore.savePendingSignIn(verifier) }
            _signIn.value = SignInState(SignInStep.WAITING_CODE)
            beforeOpen()
            SystemHelpers.openUrl(app, OpenRouterAuth.authorizationUrl(verifier))
        }
    }

    fun submitOpenRouterCode(input: String) {
        val code = OpenRouterAuth.cleanCode(input)
        if (code.isEmpty() || _signIn.value.step == SignInStep.EXCHANGING) return
        _signIn.value = SignInState(SignInStep.EXCHANGING)
        signInJob = viewModelScope.launch {
            try {
                val verifier = withContext(Dispatchers.IO) { app.secureKeyStore.pendingSignInVerifier() }
                if (verifier == null) {
                    _signIn.value = SignInState(SignInStep.IDLE, AIErrorKind.BAD_KEY)
                    return@launch
                }
                val key = OpenRouterAuth.exchange(app.sharedHttpClient, code, verifier)
                setApiKey(AIProvider.OPENROUTER, key)
                app.secureKeyStore.clearPendingSignIn()
                _signIn.value = SignInState()
                app.settingsStore.update { it.copy(selectedProvider = AIProvider.OPENROUTER, activeSavedModelId = null) }
                app.completedSignIns.update { it + 1 }
                fetchModels(AIProvider.OPENROUTER, silent = true)
            } catch (e: CancellationException) {
                throw e
            } catch (e: AIServiceException) {
                _signIn.value = SignInState(SignInStep.WAITING_CODE, e.kind)
            } catch (_: Exception) {
                _signIn.value = SignInState(SignInStep.WAITING_CODE, AIErrorKind.UNKNOWN)
            }
        }
    }

    fun cancelOpenRouterSignIn() {
        signInJob?.cancel()
        app.secureKeyStore.clearPendingSignIn()
        _signIn.value = SignInState()
    }

    fun signOutOpenRouter() {
        clearModelTestState()
        setApiKey(AIProvider.OPENROUTER, "")
        updateSettings { cur ->
            if (cur.selectedProvider != AIProvider.OPENROUTER) cur
            else cur.copy(selectedProvider = AIProvider.AUTO, activeSavedModelId = null)
        }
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

    /** [silent] refreshes the saved list in the background without showing progress or errors. */
    fun fetchModels(provider: AIProvider, silent: Boolean = false) {
        if (provider == AIProvider.AUTO) return
        if (silent && _ui.value.isFetchingModels) return
        fetchModelsJob?.cancel()
        _ui.update { it.copy(isFetchingModels = !silent, modelsStatus = null) }
        fetchModelsJob = viewModelScope.launch {
            try {
                val base = app.settingsStore.settings.first().baseUrlFor(provider)
                val key = withContext(Dispatchers.IO) { app.secureKeyStore.getApiKey(provider, base) }
                val list: List<ModelInfo> = ModelCatalogService.fetchLiveModels(provider, key, base)
                if (list.isNotEmpty()) {
                    app.settingsStore.update { cur ->
                        val nextCache = cur.cachedModelsByProvider.toMutableMap()
                        nextCache[provider.rawValue] = list
                        cur.copy(cachedModelsByProvider = nextCache)
                    }
                    if (!silent && settings.value.selectedProvider == provider) {
                        _ui.update { it.copy(isFetchingModels = false, modelsStatus = l10n.modelsCount(list.size)) }
                    } else {
                        _ui.update { it.copy(isFetchingModels = false) }
                    }
                } else {
                    _ui.update { it.copy(isFetchingModels = false, modelsStatus = if (silent) null else l10n.noModelsReturned) }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (!silent && settings.value.selectedProvider == provider) {
                    val message = when (e) {
                        is AIServiceException -> l10n.aiError(e.kind)
                        is IOException -> l10n.aiError(AIErrorClassifier.classifyNetwork(e))
                        // A malformed key makes OkHttp quote it in the message, so never show that text.
                        is IllegalArgumentException -> l10n.aiError(AIErrorKind.BAD_KEY)
                        else -> e.message
                    }
                    _ui.update { it.copy(isFetchingModels = false, modelsStatus = message) }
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

    /** Also the Cancel button: stops a running test without touching any user request. */
    fun clearModelTestState() {
        testModelJob?.cancel()
        testModelJob = null
        _ui.update { it.copy(connectionTest = null) }
    }

    fun testModelConnection(
        origin: TestOrigin,
        provider: AIProvider,
        rawModelInput: String = "",
        apiKeyDraft: String = "",
        baseURLDraft: String = "",
    ) {
        testModelJob?.cancel()
        val running = ConnectionTestState(origin, provider)
        _ui.update { it.copy(connectionTest = running) }
        testModelJob = viewModelScope.launch {
            val s = app.settingsStore.settings.first()
            val pastedKey = apiKeyDraft.trim()
            val baseURL = baseURLDraft.trim().ifEmpty { s.baseUrlFor(provider) }
            val requested = rawModelInput.trim().ifEmpty { s.activeModelFor(provider) }
            val model = ModelCatalogs.current.resolve(provider, requested)
            val finished = try {
                val key = pastedKey.ifEmpty { withContext(Dispatchers.IO) { app.secureKeyStore.getApiKey(provider, baseURL) } }
                val result = app.aiService.testConnection(
                    provider = provider,
                    model = model,
                    apiKey = key,
                    baseURL = baseURL,
                    freeSourceConsent = s.freeSourceConsent,
                )
                running.copy(
                    isRunning = false,
                    model = result.model,
                    elapsedMs = result.elapsedMs,
                    unavailableModel = model.takeIf { provider != AIProvider.AUTO && it != result.model },
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: AIServiceException) {
                running.copy(isRunning = false, errorKind = e.kind, details = e.message)
            } catch (e: Exception) {
                running.copy(isRunning = false, errorKind = AIErrorKind.UNKNOWN, details = e.message)
            }

            // Being offline or out of quota says nothing against the key, so only a refused one is dropped.
            if (origin == TestOrigin.PASTED_KEY && finished.errorKind != AIErrorKind.BAD_KEY) {
                setApiKey(provider, pastedKey, baseURL)
                app.settingsStore.update { cur ->
                    val next = cur.copy(selectedProvider = provider, activeSavedModelId = null)
                    if (provider != AIProvider.CUSTOM) next
                    else next.copy(
                        customBaseURL = baseURLDraft,
                        modelByProvider = cur.modelByProvider + (provider.rawValue to rawModelInput),
                    )
                }
            }
            if (finished.unavailableModel != null) {
                val before = s.modelByProvider[provider.rawValue]
                app.settingsStore.update { cur ->
                    // Another model picked while the test ran is the newer choice.
                    if (cur.modelByProvider[provider.rawValue] == before) cur.withDefaultModel(provider) else cur
                }
            }
            _ui.update { it.copy(connectionTest = finished) }
            if (finished.isSuccess) fetchModels(provider, silent = true)
        }
    }

    /** Tests a key from the "Paste a key" card and keeps it unless the provider refuses it. */
    fun testPastedKey(provider: AIProvider, key: String) {
        if (provider == AIProvider.CUSTOM) {
            testModelConnection(
                TestOrigin.PASTED_KEY,
                provider,
                rawModelInput = FreeLlmApiPreset.MODEL,
                apiKeyDraft = key,
                baseURLDraft = FreeLlmApiPreset.BASE_URL,
            )
        } else {
            testModelConnection(TestOrigin.PASTED_KEY, provider, apiKeyDraft = key)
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

    /** At most once a day, and only while the main screen is open. The popup never calls this. */
    fun maybeAutoCheckUpdates() {
        viewModelScope.launch {
            if (!app.settingsStore.settings.first().autoCheckUpdates) return@launch
            if (_ui.value.isCheckingUpdate || _ui.value.latestRelease != null) return@launch
            val age = System.currentTimeMillis() - updatePrefs.getLong(KEY_LAST_UPDATE_CHECK, 0L)
            val known = updatePrefs.getString(KEY_KNOWN_VERSION, null)
            val knownIsNewer = known != null && SemVerComparator.isNewer(known, BuildConfig.VERSION_NAME)
            if (age in 0 until UPDATE_CHECK_INTERVAL_MS && !knownIsNewer) return@launch
            checkForUpdates(BuildConfig.VERSION_NAME)
        }
    }

    private val updatePrefs by lazy { app.getSharedPreferences("rital_update_check", Context.MODE_PRIVATE) }

    fun checkForUpdates(currentVersion: String) {
        _ui.update { it.copy(isCheckingUpdate = true, updateStatus = null) }
        viewModelScope.launch {
            try {
                val release = app.updateService.fetchLatestRelease()
                val newer = SemVerComparator.isNewer(release.version, currentVersion)
                updatePrefs.edit()
                    .putLong(KEY_LAST_UPDATE_CHECK, System.currentTimeMillis())
                    .putString(KEY_KNOWN_VERSION, release.version)
                    .apply()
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

    private companion object {
        const val KEY_LAST_UPDATE_CHECK = "last_check"
        const val KEY_KNOWN_VERSION = "known_version"
        const val UPDATE_CHECK_INTERVAL_MS = 24L * 60 * 60 * 1000
    }
}
