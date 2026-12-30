package com.ritalai.app.ui

import android.app.Application
import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.ritalai.app.BuildConfig
import com.ritalai.app.RitalApplication
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.AppLanguage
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
import com.ritalai.app.core.service.PlainText
import com.ritalai.app.core.service.SmartReplies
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
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.UUID
import java.util.concurrent.atomic.AtomicReference
import kotlin.coroutines.cancellation.CancellationException

@Immutable
data class UiSnackbarEvent(
    val message: String,
    val actionLabel: String? = null,
    val onUndo: (() -> Unit)? = null,
)

sealed interface LastExecutedTask {
    data class Action(
        val action: WritingAction,
        val tone: WritingTone?,
        val question: String?,
        val isFastTask: Boolean = true,
    ) : LastExecutedTask

    data class FollowUp(
        val question: String,
        val messages: List<ChatMessage>,
        val isFastTask: Boolean = true,
    ) : LastExecutedTask

    data object Dictionary : LastExecutedTask
    data object Wikipedia : LastExecutedTask
    data class CustomPromptTask(val prompt: CustomPrompt, val isFastTask: Boolean = true) : LastExecutedTask
    data class ExtensionTask(val extension: ExternalExtension) : LastExecutedTask
}

@Immutable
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
    val ocrLowConfidence: Boolean = false,
    val isFetchingModels: Boolean = false,
    val modelsStatus: String? = null,
    val connectionTest: ConnectionTestState? = null,
    val isCheckingUpdate: Boolean = false,
    val latestRelease: GitHubReleaseInfo? = null,
    val updateStatus: String? = null,
    /** "Not now" on the update card: that version stays quiet until this time. */
    val snoozedUpdate: String? = null,
    val updateSnoozedUntil: Long = 0L,
    val downloadedMlKitCodes: Set<String> = emptySet(),
    val downloadingMlKitCodes: Set<String> = emptySet(),
    val mlKitError: String? = null,
    val glossaryStatus: String? = null,
    val extensionStatus: String? = null,
) {
    /** Null once another message (or none) has replaced the AI error. */
    val shownAiError: AiErrorInfo?
        get() = aiError?.takeIf { it.message == errorMessage }
}

@Immutable
data class AiErrorInfo(val kind: AIErrorKind, val message: String, val details: String?)

/** Which settings card started the test, so only that card shows the result. */
enum class TestOrigin { AUTOMATIC, PASTED_KEY, ADVANCED }

@Immutable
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

@Immutable
data class SignInState(val step: SignInStep = SignInStep.IDLE, val errorKind: AIErrorKind? = null)

private data class AiRequest(
    val actionLabel: String,
    val inputForHistory: String,
    val systemPrompt: String,
    val messages: List<ChatMessage>,
    val isFastTask: Boolean,
    val targetRaw: String?,
)

private class SafFileTooLargeException : IOException()

class MainViewModel(application: Application) : AndroidViewModel(application) {
    private val app = application as RitalApplication
    private val ttsOwnerId = "vm_${UUID.randomUUID()}"

    private val _settings = MutableStateFlow(RitalSettings())
    val settings: StateFlow<RitalSettings> = _settings.asStateFlow()

    private val l10n: L10n get() = L10n(settings.value.uiLanguage)

    private val _settingsReady = MutableStateFlow(false)
    /** True once [settings] holds the saved values rather than the defaults. */
    val settingsReady: StateFlow<Boolean> = _settingsReady.asStateFlow()

    val history: StateFlow<List<HistoryItem>> = app.historyStore.items
    val glossaries: StateFlow<List<CustomGlossaryEntry>> = app.glossaryStore.glossaries
    val extensions: StateFlow<List<ExternalExtension>> = app.glossaryStore.extensions
    val storageDegraded: StateFlow<Boolean> = app.secureKeyStore.storageDegraded

    val isSpeaking: StateFlow<Boolean> = combine(
        app.readAloudManager.isSpeaking,
        app.readAloudManager.activeOwnerId,
    ) { speaking, owner ->
        speaking && owner == ttsOwnerId
    }.stateIn(viewModelScope, SharingStarted.Eagerly, false)

    private val _ui = MutableStateFlow(WorkbenchUiState())
    val ui: StateFlow<WorkbenchUiState> = _ui.asStateFlow()

    /** Isolated high-frequency (~32ms) streaming text flow collected only inside ResultText. */
    private val _streamingOutput = MutableStateFlow("")
    val streamingOutput: StateFlow<String> = _streamingOutput.asStateFlow()

    private val _popup = MutableStateFlow(PopupState())
    val popup: StateFlow<PopupState> = _popup.asStateFlow()

    private val _snackbarEvents = MutableSharedFlow<UiSnackbarEvent>(extraBufferCapacity = 8)
    val snackbarEvents: SharedFlow<UiSnackbarEvent> = _snackbarEvents.asSharedFlow()

    private var customBaseUrlDebounceJob: Job? = null
    private var activeModelDebounceJob: Job? = null
    private var libreUrlDebounceJob: Job? = null

    private var activeJob: Job? = null
    private var fetchModelsJob: Job? = null
    private var testModelJob: Job? = null
    private var signInJob: Job? = null
    private var updateJob: Job? = null
    private var lastTask: LastExecutedTask? = null
    private var pendingAiRequest: AiRequest? = null
    private var accountStateJob: Job? = null
    private var isHostVisible = false
    private var awaitingSignInReturn = false
    private var signInSeqAtStart = 0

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
                if (s.translationEngine != old?.translationEngine) {
                    _ui.update { it.copy(activeEngine = s.translationEngine) }
                }
                if (s.defaultTranslateTarget != old?.defaultTranslateTarget) {
                    _ui.update { it.copy(targetLanguage = s.defaultTranslateTarget) }
                }
                _settingsReady.value = true
                if (old != null && (s.customBaseURL != old.customBaseURL || s.ollamaBaseURL != old.ollamaBaseURL)) {
                    refreshAccountState()
                }
                if (s.freeSourceConsent && isHostVisible) resumePendingRequest()
            }
        }
        viewModelScope.launch {
            app.completedSignIns.drop(1).collect {
                if (isHostVisible) resumePendingRequest()
            }
        }
        refreshMlKitModels()
        refreshAccountState()
        app.catalogStore.refreshIfStale()
    }

    fun onHostStart() {
        isHostVisible = true
        if (awaitingSignInReturn && app.completedSignIns.value > signInSeqAtStart) {
            resumePendingRequest()
        }
    }

    fun onHostStop() {
        isHostVisible = false
        if (!awaitingSignInReturn) {
            pendingAiRequest = null
            _ui.update { it.copy(awaitingFreeConsent = false) }
        }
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
        val current = _ui.value
        val changed = text != current.inputText
        val detected = SmartContextDetector.detect(text, settings.value.uiLanguage)
        if (changed) {
            pendingAiRequest = null
            awaitingSignInReturn = false
            if (current.awaitingFreeConsent) dismissResult()
        }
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
                conversation = if (changed) emptyList() else it.conversation,
                ocrLowConfidence = if (changed) false else it.ocrLowConfidence,
                errorMessage = it.errorMessage.takeIf { isCutOff },
                infoMessage = null,
            )
        }
    }

    // Popup stages
    fun updatePopup(change: (PopupState) -> PopupState) = _popup.update(change)

    /** Starts the popup afresh. Nothing is sent here: every request needs a tap, or the drop setting. */
    fun startPopup(text: String, translateTo: TranslationLanguage? = null) {
        clearWorkspace()
        setInputText(text)
        _popup.value = PopupState(hasInput = text.isBlank())
        if (translateTo != null && text.isNotBlank()) {
            runAction(WritingAction.TRANSLATE, languageOverride = translateTo, isFastTask = true)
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

    /** The menu moved to another tool, so the previous answer must not follow it. */
    fun resetResult() {
        dismissResult()
        _ui.update { it.copy(activeAction = null) }
    }

    private fun dismissResult() {
        cancelActive()
        _streamingOutput.value = ""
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
        val partial = _streamingOutput.value.ifEmpty { _ui.value.outputText }
        if (partial.isEmpty()) {
            dismissResult()
        } else {
            cancelActive()
            _streamingOutput.value = partial
            _ui.update { it.copy(outputText = partial) }
        }
    }

    /** A tap on a tool. Translate and Tone ask for a language or tone in the same row first. */
    fun pickAction(action: SmartAction, isPopup: Boolean = true) {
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
                    val fast = if (isPopup) {
                        action.action != WritingAction.VISION_SEARCH
                    } else {
                        action.action !in DEEP_QUICK_PANEL_ACTIONS
                    }
                    runAction(action.action, isFastTask = fast)
                    recordUse(action)
                }
            }
        }
    }

    fun pickLanguage(language: TranslationLanguage) {
        runAction(WritingAction.TRANSLATE, languageOverride = language, isFastTask = true)
        recordUse(SmartAction.Write(WritingAction.TRANSLATE))
        updateSettings {
            it.copy(recentTranslationLanguages = SmartLanguageOrder.recordRecent(it.recentTranslationLanguages, language))
        }
    }

    fun pickTone(tone: WritingTone, isPopup: Boolean = true) {
        runAction(WritingAction.TONE, tone = tone, isFastTask = isPopup)
        recordUse(SmartAction.Write(WritingAction.TONE))
    }

    fun pickEngine(engine: TranslationEngine, language: TranslationLanguage? = null) {
        runAction(WritingAction.TRANSLATE, languageOverride = language, engineOverride = engine, isFastTask = true)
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
        runAction(WritingAction.TRANSLATE, languageOverride = smartTarget, isFastTask = true)
    }

    private fun recordUse(action: SmartAction) =
        updateSettings { it.copy(actionUseCounts = ActionUsage.record(it.actionUseCounts, action.id)) }

    private fun showEmptyInputHint() {
        _ui.update { it.copy(infoMessage = l10n.emptyInputHint) }
    }

    /** Every request starts here: one at a time, with a clean result area. */
    private fun beginTask(change: (WorkbenchUiState) -> WorkbenchUiState) {
        cancelActive()
        _streamingOutput.value = ""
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
        _ui.update { it.copy(pendingImageBase64 = null, pendingImageMimeType = null, ocrLowConfidence = false) }
    }

    fun clearWorkspace() {
        cancelActive()
        _streamingOutput.value = ""
        _popup.value = PopupState()
        _ui.update {
            WorkbenchUiState(
                activeEngine = settings.value.translationEngine,
                targetLanguage = settings.value.defaultTranslateTarget,
                downloadedMlKitCodes = it.downloadedMlKitCodes,
                downloadingMlKitCodes = it.downloadingMlKitCodes,
                // The update offer is about the app, not about the text being cleared.
                isCheckingUpdate = it.isCheckingUpdate,
                latestRelease = it.latestRelease,
                updateStatus = it.updateStatus,
                snoozedUpdate = it.snoozedUpdate,
                updateSnoozedUntil = it.updateSnoozedUntil,
            )
        }
    }

    /** Shows a past answer under its own text, never under the text of the last run. */
    fun openHistory(item: HistoryItem) {
        clearWorkspace()
        lastTask = null
        _streamingOutput.value = item.outputText
        _popup.update { it.showResult() }
        _ui.update {
            it.copy(
                inputText = item.inputText,
                outputText = item.outputText,
                activeAction = WritingAction.fromRaw(item.actionRaw),
                smartContext = SmartContextDetector.detect(item.inputText, settings.value.uiLanguage),
            )
        }
    }

    fun cancelActive() {
        activeJob?.cancel()
        activeJob = null
        pendingAiRequest = null
        awaitingSignInReturn = false
        _ui.update { it.copy(isLoading = false, awaitingFreeConsent = false) }
    }

    fun retryLast() {
        when (val task = lastTask) {
            is LastExecutedTask.FollowUp -> runFollowUp(task)
            is LastExecutedTask.Dictionary -> lookupDictionary()
            is LastExecutedTask.Wikipedia -> lookupWikipedia()
            is LastExecutedTask.CustomPromptTask -> runCustomPrompt(task.prompt, isFastTask = task.isFastTask)
            is LastExecutedTask.ExtensionTask -> runExtension(task.extension)
            is LastExecutedTask.Action -> runAction(
                task.action,
                tone = task.tone,
                question = task.question,
                isFastTask = task.isFastTask,
            )
            null -> runAction(_ui.value.activeAction ?: WritingAction.TRANSLATE, tone = _ui.value.activeTone)
        }
    }

    fun runAction(
        action: WritingAction,
        tone: WritingTone? = null,
        engineOverride: TranslationEngine? = null,
        languageOverride: TranslationLanguage? = null,
        question: String? = null,
        isFastTask: Boolean = action != WritingAction.VISION_SEARCH,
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

        lastTask = LastExecutedTask.Action(action, tone, promptQuestion, isFastTask)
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
            isFastTask = isFastTask && action != WritingAction.VISION_SEARCH,
            targetRaw = if (action == WritingAction.TRANSLATE) target.rawValue else null,
        )
    }

    /** The name of the user's own tool, while its answer is the one shown. */
    val ownToolTitle: String? get() = (lastTask as? LastExecutedTask.CustomPromptTask)?.prompt?.title

    fun runCustomPrompt(prompt: CustomPrompt, isFastTask: Boolean = true) {
        lastTask = LastExecutedTask.CustomPromptTask(prompt, isFastTask)
        val text = _ui.value.inputText.trim()
        val built = PromptBuilder.buildCustom(prompt.instruction, text)
        beginTask { it.copy(activeAction = WritingAction.ASK_AI) }
        streamAI(
            actionLabel = prompt.title,
            inputForHistory = text.ifEmpty { prompt.title },
            systemPrompt = built.systemPrompt,
            messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = built.userPrompt)),
            isFastTask = isFastTask,
            targetRaw = null,
        )
    }

    fun sendFollowUp(followUp: String, isFastTask: Boolean = true) {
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
        runFollowUp(LastExecutedTask.FollowUp(q, msgs, isFastTask))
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
            isFastTask = task.isFastTask,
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
            runAction(WritingAction.TRANSLATE, languageOverride = language, isFastTask = true)
        }
    }

    // OCR & Vision AI
    fun processImageForOcr(uri: Uri) {
        dismissResult()
        _ui.update { it.copy(isLoading = true, ocrLowConfidence = false) }
        activeJob = viewModelScope.launch {
            var encoded: EncodedImage? = null
            try {
                val (enc, ocrResult) = coroutineScope {
                    val encDeferred = async { OcrService.encodeUriToResizedBase64(app, uri) }
                    val ocrDeferred = async { OcrService.recognizeTextDetailedFromUri(app, uri) }
                    encDeferred.await() to ocrDeferred.await()
                }
                encoded = enc
                val hasUsableText = ocrResult.text.isNotBlank() && !ocrResult.lowConfidence
                val hint = when {
                    ocrResult.needsVisionFallback && encoded != null -> {
                        if (ocrResult.lowConfidence && ocrResult.text.isNotBlank()) {
                            localized(
                                "قد يكون النص عربياً أو غير واضح لـ OCR المحلي — اضغط «تحليل الصورة بالذكاء» لقراءته بدقة.",
                                "Local OCR had low confidence (e.g. non-Latin script). Tap Analyze Image (AI) for accurate reading.",
                            )
                        } else {
                            l10n.imageWithoutText
                        }
                    }
                    ocrResult.text.isBlank() -> l10n.imageWithoutText
                    else -> null
                }
                _ui.update {
                    it.copy(
                        isLoading = false,
                        pendingImageBase64 = encoded?.base64,
                        pendingImageMimeType = encoded?.mimeType ?: it.pendingImageMimeType,
                        ocrLowConfidence = ocrResult.needsVisionFallback && encoded != null,
                        inputText = if (hasUsableText) ocrResult.text else it.inputText,
                        smartContext = if (hasUsableText) {
                            SmartContextDetector.detect(ocrResult.text, settings.value.uiLanguage)
                        } else {
                            it.smartContext
                        },
                        infoMessage = hint,
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                _ui.update {
                    it.copy(
                        isLoading = false,
                        pendingImageBase64 = encoded?.base64 ?: it.pendingImageBase64,
                        pendingImageMimeType = encoded?.mimeType ?: it.pendingImageMimeType,
                        ocrLowConfidence = encoded != null,
                        errorMessage = if (encoded != null) null else l10n.imageUnreadable,
                        infoMessage = if (encoded != null) l10n.imageWithoutText else null,
                    )
                }
            }
        }
    }

    fun analyzePendingImage() {
        if (_ui.value.pendingImageBase64.isNullOrEmpty()) return
        runAction(WritingAction.VISION_SEARCH, question = null, isFastTask = false)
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
                val formatted = formatDictionary(result)
                _streamingOutput.value = formatted
                _ui.update { it.copy(isLoading = false, dictionaryResult = result, outputText = formatted) }
            } else {
                _ui.update { it.copy(isLoading = false, errorMessage = l10n.noDefinition) }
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
                val summary = result.summaryText.orEmpty()
                _streamingOutput.value = summary
                _ui.update { it.copy(isLoading = false, dictionaryResult = result, outputText = summary) }
            } else {
                _ui.update { it.copy(isLoading = false, errorMessage = l10n.noArticle) }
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
                _streamingOutput.value = out
                _ui.update { it.copy(isLoading = false, outputText = out, infoMessage = ext.name) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showTaskError(e)
            }
        }
    }

    // Glossary & Extensions management (all SAF I/O off main thread with 2 MB cap)
    fun addGlossaryEntry(term: String, definition: String, category: String? = null) {
        if (term.isBlank() || definition.isBlank()) return
        viewModelScope.launch {
            app.glossaryStore.addGlossaryEntry(
                CustomGlossaryEntry(term = term.trim(), definition = definition.trim(), category = category?.trim()?.ifEmpty { null })
            )
        }
    }

    fun importGlossaryFromUri(uri: Uri) {
        viewModelScope.launch {
            try {
                val (ext, content) = withContext(Dispatchers.IO) {
                    val name = queryDisplayName(uri) ?: "glossary.csv"
                    val extension = name.substringAfterLast('.', "csv")
                    extension to readSafTextWithLimit(uri)
                }
                val parsed = GlossaryParser.parse(content, ext)
                app.glossaryStore.importGlossaryEntries(parsed)
                _ui.update { it.copy(glossaryStatus = "+${parsed.size}") }
            } catch (e: CancellationException) {
                throw e
            } catch (_: SafFileTooLargeException) {
                _ui.update {
                    it.copy(
                        glossaryStatus = localized(
                            "حجم الملف يتجاوز الحد الأقصى (2 ميجابايت).",
                            "File exceeds the 2 MB size limit.",
                        )
                    )
                }
            } catch (e: Exception) {
                _ui.update {
                    it.copy(
                        glossaryStatus = e.message?.takeIf { m -> m.isNotBlank() }
                            ?: localized("تعذّر استيراد ملف القاموس.", "Couldn't import glossary file.")
                    )
                }
            }
        }
    }

    fun exportGlossaryToUri(uri: Uri) {
        viewModelScope.launch {
            try {
                val csv = GlossaryParser.exportCsv(glossaries.value)
                withContext(Dispatchers.IO) {
                    val out = app.contentResolver.openOutputStream(uri)
                        ?: throw IOException("Unable to open output stream")
                    out.use { it.write(csv.toByteArray(Charsets.UTF_8)) }
                }
                _ui.update {
                    it.copy(glossaryStatus = localized("تم تصدير القاموس بنجاح.", "Glossary exported."))
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                _ui.update {
                    it.copy(glossaryStatus = localized("تعذّر تصدير القاموس.", "Couldn't export glossary."))
                }
            }
        }
    }

    fun importExtensionFromUri(uri: Uri) {
        viewModelScope.launch {
            try {
                val raw = withContext(Dispatchers.IO) { readSafTextWithLimit(uri) }
                val parsed = app.glossaryStore.parseExtensionFiles(raw)
                if (parsed.isEmpty()) {
                    _ui.update {
                        it.copy(
                            extensionStatus = localized(
                                "لم يُعثر على إضافات صالحة (تأكّد من استخدام HTTPS الآمن).",
                                "No valid extensions found (HTTPS endpoints required).",
                            )
                        )
                    }
                    return@launch
                }
                parsed.forEach { app.glossaryStore.addExtension(it) }
                _ui.update { it.copy(extensionStatus = "+${parsed.size}") }
            } catch (e: CancellationException) {
                throw e
            } catch (_: SafFileTooLargeException) {
                _ui.update {
                    it.copy(
                        extensionStatus = localized(
                            "حجم ملف الإضافة يتجاوز 2 ميجابايت.",
                            "Extension file exceeds the 2 MB size limit.",
                        )
                    )
                }
            } catch (_: Exception) {
                _ui.update {
                    it.copy(
                        extensionStatus = localized("تعذّر قراءة ملف الإضافة.", "Couldn't read extension file.")
                    )
                }
            }
        }
    }

    private fun queryDisplayName(uri: Uri): String? = runCatching {
        app.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        }
    }.getOrNull()

    private fun readSafTextWithLimit(uri: Uri, maxBytes: Int = MAX_SAF_BYTES): String {
        runCatching {
            app.contentResolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val idx = c.getColumnIndex(OpenableColumns.SIZE)
                    if (idx >= 0 && !c.isNull(idx) && c.getLong(idx) > maxBytes) {
                        throw SafFileTooLargeException()
                    }
                }
            }
        }.onFailure { if (it is SafFileTooLargeException) throw it }

        val input = app.contentResolver.openInputStream(uri) ?: throw IOException("Unable to open file")
        return input.use { stream ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(8192)
            var total = 0
            while (true) {
                val n = stream.read(buf)
                if (n <= 0) break
                total += n
                if (total > maxBytes) throw SafFileTooLargeException()
                out.write(buf, 0, n)
            }
            out.toString(Charsets.UTF_8.name())
        }
    }

    fun deleteGlossaryEntry(id: String) = viewModelScope.launch { app.glossaryStore.deleteGlossaryEntry(id) }
    fun clearGlossaries() = viewModelScope.launch { app.glossaryStore.clearGlossaries() }

    fun addExtension(name: String, endpoint: String, subtitle: String = "") {
        if (name.isBlank() || endpoint.isBlank()) return
        viewModelScope.launch {
            app.glossaryStore.addExtension(ExternalExtension(name = name.trim(), subtitle = subtitle.trim(), endpoint = endpoint.trim()))
        }
    }

    fun toggleExtension(id: String, enabled: Boolean) = viewModelScope.launch { app.glossaryStore.toggleExtension(id, enabled) }
    fun deleteExtension(id: String) = viewModelScope.launch { app.glossaryStore.deleteExtension(id) }
    fun resetExtensions() = viewModelScope.launch { app.glossaryStore.resetExtensions() }

    // ML Kit Offline Models
    fun refreshMlKitModels() {
        viewModelScope.launch {
            try {
                val codes = app.mlKitTranslationService.getDownloadedLanguageCodes()
                _ui.update { it.copy(downloadedMlKitCodes = codes) }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // Keep previous set on transient error.
            }
        }
    }

    fun downloadMlKitPackInline(langIso: String) {
        val lang = TranslationLanguage.entries.firstOrNull {
            it.isoCode.equals(langIso, ignoreCase = true)
        } ?: return
        downloadMlKitModel(lang)
    }

    fun downloadMlKitModel(lang: TranslationLanguage) {
        val code = lang.isoCode
        if (code in _ui.value.downloadingMlKitCodes) return
        _ui.update { it.copy(downloadingMlKitCodes = it.downloadingMlKitCodes + code, mlKitError = null) }
        viewModelScope.launch {
            try {
                app.mlKitTranslationService.downloadModel(lang)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                val msg = when (e) {
                    is OfflineTranslationException -> l10n.offlineError(e.problem, e.detail)
                    is IOException -> l10n.aiError(AIErrorClassifier.classifyNetwork(e))
                    else -> e.message?.takeIf { it.isNotBlank() } ?: l10n.aiError(AIErrorKind.UNKNOWN)
                }
                _ui.update { it.copy(mlKitError = msg) }
            } finally {
                refreshMlKitModels()
                _ui.update { it.copy(downloadingMlKitCodes = it.downloadingMlKitCodes - code) }
            }
        }
    }

    fun deleteMlKitModel(lang: TranslationLanguage) {
        viewModelScope.launch {
            try {
                app.mlKitTranslationService.deleteModel(lang)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // Ignore deletion failure; refresh reflects actual state.
            }
            refreshMlKitModels()
        }
    }

    private fun runMlKitTranslation(text: String, target: TranslationLanguage) {
        activeJob = viewModelScope.launch {
            try {
                val translated = app.mlKitTranslationService.translate(text, target)
                _streamingOutput.value = translated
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

                _streamingOutput.value = translated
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
        val s = app.settingsStore.settings.first()
        val provider = s.selectedProvider
        if (provider == AIProvider.AUTO) {
            if (request.messages.any { !it.imageBase64.isNullOrEmpty() }) {
                pendingAiRequest = request
                showAiError(AIErrorKind.IMAGE_UNSUPPORTED, details = null)
                return
            }
            if (!s.freeSourceConsent) {
                pendingAiRequest = request
                _ui.update { it.copy(isLoading = false, awaitingFreeConsent = true) }
                return
            }
        }

        val usedModelRef = AtomicReference(s.activeModelFor(provider))
        // The reply reader needs the marks to tell the replies apart.
        fun clean(answer: String) =
            if (request.actionLabel == SmartReplies.LABEL) answer else PlainText.of(answer, request.inputForHistory)
        val sb = StringBuilder()
        var lastEmitMs = 0L
        try {
            val baseURL = s.baseUrlFor(provider)
            val apiKey = withContext(Dispatchers.IO) { app.secureKeyStore.getApiKey(provider, baseURL) }
            app.aiService.stream(
                provider = provider,
                model = usedModelRef.get(),
                apiKey = apiKey,
                baseURL = baseURL,
                systemPrompt = request.systemPrompt,
                messages = request.messages,
                isFastTask = request.isFastTask,
                freeSourceConsent = s.freeSourceConsent,
                freeModel = s.freeModel,
                onModelResolved = { usedModelRef.set(it) },
            ).collect { delta ->
                sb.append(delta)
                val nowMs = System.nanoTime() / 1_000_000L
                if (nowMs - lastEmitMs >= STREAM_COALESCE_MS) {
                    _streamingOutput.value = clean(sb.toString())
                    lastEmitMs = nowMs
                }
            }
            val finalOut = clean(sb.toString().trim())
            _streamingOutput.value = finalOut
            val newConv = request.messages + ChatMessage(role = ChatMessage.Role.ASSISTANT, text = finalOut)
            _ui.update { it.copy(isLoading = false, outputText = finalOut, conversation = newConv) }
            if (finalOut.isNotEmpty() && request.actionLabel != SmartReplies.LABEL) {
                app.historyStore.add(
                    HistoryItem(
                        actionRaw = request.actionLabel,
                        inputText = request.inputForHistory,
                        outputText = finalOut,
                        engineLabel = "${provider.rawValue}:${usedModelRef.get()}",
                        targetLanguageRaw = request.targetRaw,
                    )
                )
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: AIServiceException) {
            if (e.kind in RESUMABLE_ERROR_KINDS) {
                pendingAiRequest = request
            }
            showAiError(e.kind, e.message)
        } catch (e: Exception) {
            showAiError(AIErrorKind.UNKNOWN, e.message)
        }
    }

    private fun showAiError(kind: AIErrorKind, details: String?) {
        val info = AiErrorInfo(kind, l10n.aiError(kind), details?.takeIf { it.isNotBlank() })
        _ui.update { it.copy(isLoading = false, errorMessage = info.message, aiError = info) }
    }

    private fun showTaskError(e: Exception) {
        when (e) {
            is OfflineTranslationException -> showPlainError(l10n.offlineError(e.problem, e.detail))
            is FreeTranslationException.InvalidURL -> showPlainError(l10n.invalidServerUrl)
            is FreeTranslationException.RateLimited -> showAiError(AIErrorKind.RATE_LIMIT, e.message)
            is FreeTranslationException.HttpError ->
                showAiError(if (e.code >= 500) AIErrorKind.SERVER else AIErrorKind.UNKNOWN, e.message)
            is IOException -> showAiError(AIErrorClassifier.classifyNetwork(e), e.message)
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
        if (!isHostVisible) return
        val request = pendingAiRequest ?: return
        pendingAiRequest = null
        awaitingSignInReturn = false
        activeJob?.cancel()
        _streamingOutput.value = ""
        _ui.update { it.copy(awaitingFreeConsent = false, isLoading = true, errorMessage = null, outputText = "") }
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

    // TTS with explicit ownerId ownership
    fun toggleSpeak(text: String) {
        if (isSpeaking.value) {
            app.readAloudManager.stop(ttsOwnerId)
        } else {
            app.readAloudManager.speak(text, ttsOwnerId)
        }
    }

    override fun onCleared() {
        app.readAloudManager.stop(ttsOwnerId)
        super.onCleared()
    }

    // API Keys (off main thread)
    suspend fun loadApiKey(provider: AIProvider, baseURL: String): String =
        withContext(Dispatchers.IO) { app.secureKeyStore.getApiKey(provider, baseURL) }

    fun setApiKey(provider: AIProvider, key: String, baseURL: String = provider.defaultBaseURL) {
        viewModelScope.launch {
            withContext(Dispatchers.IO) { app.secureKeyStore.setApiKey(provider, key, baseURL) }
            _providersWithKeys.update { cur -> if (key.isBlank()) cur.orEmpty() - provider else cur.orEmpty() + provider }
        }
    }

    // OpenRouter sign-in (PKCE, paste-code)
    fun startOpenRouterSignIn(beforeOpen: () -> Unit = {}) {
        signInJob?.cancel()
        awaitingSignInReturn = true
        signInSeqAtStart = app.completedSignIns.value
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
                withContext(Dispatchers.IO) {
                    app.secureKeyStore.setApiKey(AIProvider.OPENROUTER, key, AIProvider.OPENROUTER.defaultBaseURL)
                    app.secureKeyStore.clearPendingSignIn()
                }
                _providersWithKeys.update { cur -> cur.orEmpty() + AIProvider.OPENROUTER }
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
        awaitingSignInReturn = false
        viewModelScope.launch {
            withContext(Dispatchers.IO) { app.secureKeyStore.clearPendingSignIn() }
        }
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

    fun setUseDynamicColor(enabled: Boolean) {
        viewModelScope.launch { app.settingsStore.setUseDynamicColor(enabled) }
    }

    fun setCustomBaseUrlDebounced(url: String) {
        customBaseUrlDebounceJob?.cancel()
        customBaseUrlDebounceJob = viewModelScope.launch {
            delay(350L)
            app.settingsStore.update { it.copy(customBaseURL = url) }
        }
    }

    fun setActiveModelDebounced(model: String) {
        activeModelDebounceJob?.cancel()
        activeModelDebounceJob = viewModelScope.launch {
            delay(350L)
            app.settingsStore.update { cur ->
                cur.copy(
                    activeSavedModelId = null,
                    modelByProvider = cur.modelByProvider + (cur.selectedProvider.rawValue to model),
                )
            }
        }
    }

    fun setLibreTranslateUrlDebounced(url: String) {
        libreUrlDebounceJob?.cancel()
        libreUrlDebounceJob = viewModelScope.launch {
            delay(350L)
            app.settingsStore.update { it.copy(libreTranslateURL = url) }
        }
    }

    fun swapTranslationLanguages() {
        val current = _ui.value
        val nextTarget = when (current.targetLanguage) {
            TranslationLanguage.ARABIC -> TranslationLanguage.ENGLISH
            TranslationLanguage.ENGLISH -> TranslationLanguage.ARABIC
            TranslationLanguage.AUTO -> {
                val resolved = TranslationLanguage.AUTO.resolvedTarget(current.inputText)
                if (resolved == TranslationLanguage.ARABIC) TranslationLanguage.ENGLISH else TranslationLanguage.ARABIC
            }
            else -> if (current.targetLanguage == settings.value.defaultTranslateTarget) {
                TranslationLanguage.ENGLISH
            } else {
                settings.value.defaultTranslateTarget
            }
        }
        val nextInput = current.outputText.trim().ifEmpty { current.inputText }
        _ui.update { it.copy(inputText = nextInput, targetLanguage = nextTarget) }
        if (nextInput.isNotBlank()) {
            runAction(WritingAction.TRANSLATE, languageOverride = nextTarget, isFastTask = true)
        }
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
        _ui.update {
            it.copy(
                isFetchingModels = !silent,
                modelsStatus = if (silent) it.modelsStatus else null,
            )
        }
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
                    _ui.update {
                        it.copy(
                            isFetchingModels = false,
                            modelsStatus = if (silent) it.modelsStatus else l10n.noModelsReturned,
                        )
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (!silent && settings.value.selectedProvider == provider) {
                    val message = when (e) {
                        is AIServiceException -> l10n.aiError(e.kind)
                        is IOException -> l10n.aiError(AIErrorClassifier.classifyNetwork(e))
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

            // Stage keys locally before test; persist once verified (or if failure isn't BAD_KEY).
            if ((origin == TestOrigin.PASTED_KEY || origin == TestOrigin.ADVANCED) &&
                pastedKey.isNotEmpty() &&
                finished.errorKind != AIErrorKind.BAD_KEY
            ) {
                withContext(Dispatchers.IO) { app.secureKeyStore.setApiKey(provider, pastedKey, baseURL) }
                _providersWithKeys.update { cur -> cur.orEmpty() + provider }
                if (origin == TestOrigin.PASTED_KEY) {
                    app.settingsStore.update { cur ->
                        val next = cur.copy(selectedProvider = provider, activeSavedModelId = null)
                        if (provider != AIProvider.CUSTOM) next
                        else next.copy(
                            customBaseURL = baseURLDraft,
                            modelByProvider = cur.modelByProvider + (provider.rawValue to rawModelInput),
                        )
                    }
                }
            }
            if (finished.unavailableModel != null) {
                val before = s.modelByProvider[provider.rawValue]
                app.settingsStore.update { cur ->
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
            val (age, known) = withContext(Dispatchers.IO) {
                val a = System.currentTimeMillis() - updatePrefs.getLong(KEY_LAST_UPDATE_CHECK, 0L)
                val k = updatePrefs.getString(KEY_KNOWN_VERSION, null)
                a to k
            }
            val knownIsNewer = known != null && SemVerComparator.isNewer(known, BuildConfig.VERSION_NAME)
            if (age in 0 until UPDATE_CHECK_INTERVAL_MS && !knownIsNewer) return@launch
            checkForUpdates(BuildConfig.VERSION_NAME)
        }
    }

    private val updatePrefs by lazy { app.getSharedPreferences("rital_update_check", Context.MODE_PRIVATE) }

    fun checkForUpdates(currentVersion: String) {
        updateJob?.cancel()
        _ui.update { it.copy(isCheckingUpdate = true, updateStatus = null) }
        updateJob = viewModelScope.launch {
            try {
                val release = app.updateService.fetchLatestRelease()
                val newer = SemVerComparator.isNewer(release.version, currentVersion)
                withContext(Dispatchers.IO) {
                    updatePrefs.edit()
                        .putLong(KEY_LAST_UPDATE_CHECK, System.currentTimeMillis())
                        .putString(KEY_KNOWN_VERSION, release.version)
                        .apply()
                }
                _ui.update {
                    it.copy(
                        isCheckingUpdate = false,
                        latestRelease = if (newer) release else null,
                        updateStatus = if (newer) "v${release.version}" else "latest",
                        snoozedUpdate = updatePrefs.getString(KEY_SNOOZED_VERSION, null),
                        updateSnoozedUntil = updatePrefs.getLong(KEY_SNOOZED_UNTIL, 0L),
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _ui.update { it.copy(isCheckingUpdate = false, updateStatus = e.message) }
            }
        }
    }

    /** Hides the card for a while; the header icon and Settings still offer the update. */
    fun snoozeUpdate() {
        val version = _ui.value.latestRelease?.version ?: return
        val until = System.currentTimeMillis() + UPDATE_SNOOZE_MS
        updatePrefs.edit().putString(KEY_SNOOZED_VERSION, version).putLong(KEY_SNOOZED_UNTIL, until).apply()
        _ui.update { it.copy(snoozedUpdate = version, updateSnoozedUntil = until) }
    }

    fun showUpdate() = _ui.update { it.copy(updateSnoozedUntil = 0L) }

    fun deleteHistory(id: String) = viewModelScope.launch { app.historyStore.delete(id) }
    fun clearHistory() = viewModelScope.launch { app.historyStore.clear() }

    private fun localized(ar: String, en: String): String =
        if (settings.value.uiLanguage == AppLanguage.ARABIC) ar else en

    private companion object {
        const val KEY_LAST_UPDATE_CHECK = "last_check"
        const val KEY_KNOWN_VERSION = "known_version"
        const val UPDATE_CHECK_INTERVAL_MS = 24L * 60 * 60 * 1000
        const val KEY_SNOOZED_VERSION = "snoozed_version"
        const val KEY_SNOOZED_UNTIL = "snoozed_until"
        const val UPDATE_SNOOZE_MS = 3 * UPDATE_CHECK_INTERVAL_MS
        const val STREAM_COALESCE_MS = 32L
        const val MAX_SAF_BYTES = 2 * 1024 * 1024
        val DEEP_QUICK_PANEL_ACTIONS = setOf(
            WritingAction.ASK_AI,
            WritingAction.EXPLAIN,
            WritingAction.EXPAND,
            WritingAction.TONE,
            WritingAction.VISION_SEARCH,
        )
        val RESUMABLE_ERROR_KINDS = setOf(
            AIErrorKind.FREE_EXHAUSTED,
            AIErrorKind.FREE_UNAVAILABLE,
            AIErrorKind.IMAGE_UNSUPPORTED,
            AIErrorKind.MISSING_KEY,
        )
    }
}
