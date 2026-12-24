import AppKit
import RitalAICore
import Combine
import Foundation
import SwiftUI

public enum QuickPanelPresentationStyle: Equatable, Sendable {
    case dropIconDock
    case dropMoreTools
    case dropMorphResult
    case compactBar
    case fullPanel
}

@MainActor
public final class QuickPanelState: ObservableObject {
    @Published public var inputText: String = ""
    @Published public var askInput: String = ""
    @Published public var followUpInput: String = ""
    @Published public var outputText: String = ""
    @Published public var errorMessage: String? {
        didSet {
            errorDetails = nil
            errorKind = nil
            showErrorDetails = false
        }
    }
    /// Raw provider text behind the localized `errorMessage`.
    @Published public private(set) var errorDetails: String?
    @Published public private(set) var errorKind: AIErrorKind?
    @Published public var showErrorDetails: Bool = false
    /// Shows the inline choice between the free source and signing in.
    @Published public var isChoosingSource: Bool = false
    @Published public var statusNotice: String?
    @Published public var isStreaming: Bool = false
    @Published public var isPinned: Bool = false
    @Published public var isCompactMode: Bool = true
    @Published public var presentationStyle: QuickPanelPresentationStyle = .compactBar
    @Published public var hoveredDockID: String? = nil
    @Published public var smartSuggestedAction: WritingAction? = nil
    @Published public var activeActionIcon: String = "sparkles"
    @Published public var capturedScopes: CapturedTextScopes = CapturedTextScopes()
    @Published public var smartContextDetection: SmartContextDetection? = nil
    @Published public var dictionaryResult: DictionaryResult? = nil
    @Published public var showingSmartCard: Bool = false
    @Published public var isSpeaking: Bool = false
    @Published public var activeExtensionID: String? = nil
    @Published public var lastWritingAction: WritingAction? = nil
    @Published public var dockRevealed: Bool = false
    @Published public var needsAccessibilityAction: Bool = false
    @Published public var didCopyOutput: Bool = false
    @Published public var didCopyOCR: Bool = false
    @Published public var showTonePicker: Bool = false
    @Published public var showLanguagePicker: Bool = false
    @Published public var languageSearchQuery: String = ""
    @Published public var showEngineDropdown: Bool = false
    @Published public var showMoreActions: Bool = false
    @Published public var showHistory: Bool = false
    @Published public var hasSelectionContext: Bool = false
    @Published public var capturedImage: NSImage?
    @Published public var capturedImageBase64: String?
    @Published public var capturedOCRText: String = ""
    @Published public var conversationHistory: [ChatMessage] = []
    @Published public var lastSystemPrompt: String = ""
    @Published public var lastActionTitle: String = ""
    @Published public var lastActionWasReplacement: Bool = false
    @Published public var lastActionWasTranslate: Bool = false
    @Published public var lastTranslateTarget: TranslationLanguage = .auto
    @Published public var activeTranslationEngineUsed: TranslationEngine? = nil
    @Published public var pendingAppleSourceCode: String? = nil
    @Published public var pendingAppleTargetCode: String? = nil
    @Published public var appleTranslationRequestID: UUID? = nil

    public var targetApp: NSRunningApplication?
    public var streamingTask: Task<Void, Never>?
    /// The request to continue once the user picks a source.
    public var pendingAction: (() -> Void)?
    public var pendingRequest: PendingAIRequest?
    public var onUseFreeSource: (() -> Void)?
    public var onSignIn: (() -> Void)?

    public init() {}

    /// Extra popup height needed by the error actions and details.
    public var errorExtraHeight: CGFloat {
        guard errorMessage != nil else { return 0 }
        let hasActions = errorDetails != nil || errorKind?.offersSignIn == true
        return (hasActions ? 30 : 0) + (showErrorDetails ? 64 : 0)
    }

    public func showError(_ error: Error, model: String, l10n: L10n) {
        let kind = AIErrorClassifier.kind(of: error, model: model)
        errorMessage = l10n.message(for: kind)
        errorKind = kind
        switch error {
        case AIServiceError.timedOut, AIServiceError.freeSourceTextOnly, AIServiceError.freeSourceConsentRequired:
            break
        default:
            errorDetails = error.localizedDescription
        }
    }

    public func resetForNewSession(
        selectedText: String?,
        capturedRegion: CapturedRegion?,
        targetApp: NSRunningApplication?
    ) {
        streamingTask?.cancel()
        streamingTask = nil
        pendingAction = nil
        pendingRequest = nil
        isChoosingSource = false
        isStreaming = false
        errorMessage = nil
        statusNotice = nil
        outputText = ""
        askInput = ""
        followUpInput = ""
        conversationHistory = []
        showTonePicker = false
        showLanguagePicker = false
        languageSearchQuery = ""
        showEngineDropdown = false
        showMoreActions = false
        showHistory = false
        hoveredDockID = nil
        smartSuggestedAction = nil
        activeActionIcon = "sparkles"
        capturedScopes = CapturedTextScopes()
        smartContextDetection = nil
        dictionaryResult = nil
        showingSmartCard = false
        isSpeaking = false
        activeExtensionID = nil
        lastWritingAction = nil
        dockRevealed = false
        needsAccessibilityAction = false
        didCopyOutput = false
        didCopyOCR = false
        lastActionWasTranslate = false
        lastTranslateTarget = .auto
        activeTranslationEngineUsed = nil
        pendingAppleSourceCode = nil
        pendingAppleTargetCode = nil
        appleTranslationRequestID = nil
        self.targetApp = targetApp

        if let region = capturedRegion {
            self.capturedImage = region.nsImage
            self.capturedImageBase64 = region.jpegBase64
            self.capturedOCRText = region.ocrText
            self.inputText = selectedText ?? ""
            self.hasSelectionContext = false
        } else {
            self.capturedImage = nil
            self.capturedImageBase64 = nil
            self.capturedOCRText = ""
            let clean = selectedText ?? ""
            self.inputText = clean
            self.hasSelectionContext = !clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public func clearCapturedImage() {
        capturedImage = nil
        capturedImageBase64 = nil
        capturedOCRText = ""
    }
}

public final class QuickActionPanel: NSPanel {
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }
}

/// The selection popup opens without taking focus, so its first click must reach the button.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
public final class QuickPanelController: NSObject, NSWindowDelegate {
    public let state = QuickPanelState()
    private let settings: SettingsStore
    private let history: HistoryStore
    private let aiService = AIService()
    private let freeTranslator = FreeTranslationService()
    private let referenceService = DictionaryAndReferenceService()
    private let speechManager = SpeechManager()
    private let translationCache = TranslationCache()
    private let panel: QuickActionPanel
    private let fullPanelSize = CGSize(width: 460, height: 580)

    private var escMonitor: Any?
    private var globalKeyMonitor: Any?
    private var globalClickMonitor: Any?
    private var lastShownAt: Date = .distantPast
    private var cancellables: Set<AnyCancellable> = []
    private var userManuallyResized = false
    private var copyResetTask: Task<Void, Never>?
    private var ocrCopyResetTask: Task<Void, Never>?

    public var onRequestCircleToSearch: (() -> Void)?
    public var onRequestOpenSettings: (() -> Void)?
    public var onRequestAccessibility: (() -> Void)?

    public init(settings: SettingsStore, history: HistoryStore) {
        self.settings = settings
        self.history = history

        self.panel = QuickActionPanel(
            contentRect: NSRect(origin: .zero, size: fullPanelSize),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.minSize = CGSize(width: 130, height: 130)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.appearance = settings.appearanceMode.nsAppearance
        panel.delegate = self

        let rootView = QuickPanelView(
            state: state,
            settings: settings,
            history: history,
            onRunAction: { [weak self] action, tone, language in
                self?.runWritingAction(action, tone: tone, language: language)
            },
            onRunCustomPrompt: { [weak self] prompt in
                self?.runCustomPrompt(prompt)
            },
            onSendAsk: { [weak self] in
                self?.runAskAI()
            },
            onSendFollowUp: { [weak self] in
                self?.runFollowUp()
            },
            onStopStreaming: { [weak self] in
                self?.stopStreaming()
            },
            onReplaceInApp: { [weak self] in
                self?.replaceInApp()
            },
            onCopyOutput: { [weak self] in
                self?.copyOutput()
            },
            onCopyOCR: { [weak self] in
                self?.copyOCRText()
            },
            onRegenerate: { [weak self] in
                self?.regenerateLast()
            },
            onCircleToSearch: { [weak self] in
                self?.dismiss()
                self?.onRequestCircleToSearch?()
            },
            onOpenSettings: { [weak self] in
                self?.onRequestOpenSettings?()
            },
            onRequestAccessibility: { [weak self] in
                self?.onRequestAccessibility?()
            },
            onSwitchTranslationEngine: { [weak self] engine in
                self?.switchTranslationEngine(engine)
            },
            onSwitchTranslationLanguage: { [weak self] lang in
                self?.switchTranslationLanguage(lang)
            },
            onCompleteAppleTranslation: { [weak self] requestID, result in
                self?.completeAppleTranslation(result, requestID: requestID)
            },
            onReturnToIconDock: { [weak self] in
                self?.returnToIconDock()
            },
            onExpandFromDropDock: { [weak self] in
                self?.expandFromDropDock()
            },
            onOpenMoreTools: { [weak self] in
                self?.openRadialMoreTools()
            },
            onRunDictionary: { [weak self] in
                self?.runDictionaryLookup()
            },
            onRunWikipedia: { [weak self] in
                self?.runWikipediaLookup()
            },
            onShowSmartCard: { [weak self] in
                self?.showSmartConverterCard()
            },
            onRunExternalExtension: { [weak self] ext in
                self?.runExternalExtension(ext)
            },
            onSwitchScope: { [weak self] scope in
                self?.switchCapturedScope(scope)
            },
            onToggleSpeak: { [weak self] text in
                self?.toggleSpeak(text)
            },
            onClose: { [weak self] in
                self?.dismiss()
            }
        )

        state.onUseFreeSource = { [weak self] in
            guard let self else { return }
            self.settings.freeSourceConsent = true
            if let id = self.state.pendingRequest?.id { self.continuePendingAction(choiceFor: id) }
        }
        state.onSignIn = { [weak self] in
            self?.signInAndContinue()
        }

        let hosting = FirstMouseHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: fullPanelSize)
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting

        speechManager.onStateChanged = { [weak self] speaking in
            self?.state.isSpeaking = speaking
        }

        observeLayoutChanges()
    }

    public var isVisible: Bool { panel.isVisible }

    private func observeLayoutChanges() {
        settings.$appearanceMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] mode in
                self?.panel.appearance = mode.nsAppearance
            }
            .store(in: &cancellables)

        state.$presentationStyle
            .receive(on: DispatchQueue.main)
            .sink { [weak self] style in
                self?.panel.hasShadow = !(style == .dropIconDock || style == .dropMoreTools || style == .dropMorphResult)
            }
            .store(in: &cancellables)

        let resizeSignals: [AnyPublisher<Void, Never>] = [
            state.$presentationStyle.map { _ in () }.eraseToAnyPublisher(),
            state.$isCompactMode.map { _ in () }.eraseToAnyPublisher(),
            state.$showTonePicker.map { _ in () }.eraseToAnyPublisher(),
            state.$showLanguagePicker.map { _ in () }.eraseToAnyPublisher(),
            state.$showEngineDropdown.map { _ in () }.eraseToAnyPublisher(),
            state.$showMoreActions.map { _ in () }.eraseToAnyPublisher(),
            state.$showHistory.map { _ in () }.eraseToAnyPublisher(),
            state.$dictionaryResult.map { $0 == nil }.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            state.$showingSmartCard.map { _ in () }.eraseToAnyPublisher(),
            state.$capturedScopes.map { $0.availableScopes.count }.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            state.$isStreaming.map { _ in () }.eraseToAnyPublisher(),
            state.$outputText.map { $0.isEmpty }.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            state.$errorMessage.map { $0 == nil }.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            state.$statusNotice.map { $0 == nil }.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            state.$capturedImage.map { $0 == nil }.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            state.$needsAccessibilityAction.map { _ in () }.eraseToAnyPublisher(),
            state.$isChoosingSource.map { _ in () }.eraseToAnyPublisher(),
            state.$errorDetails.map { $0 == nil }.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            state.$showErrorDetails.map { _ in () }.eraseToAnyPublisher(),
            settings.$customPrompts.map { _ in () }.eraseToAnyPublisher(),
            settings.$enabledTranslationEngines.map { _ in () }.eraseToAnyPublisher(),
            settings.$translationEngine.map { _ in () }.eraseToAnyPublisher(),
            settings.$enabledBuiltInExtensions.map { _ in () }.eraseToAnyPublisher(),
            settings.$externalExtensions.map { _ in () }.eraseToAnyPublisher(),
            settings.$dockPinnedActions.map { _ in () }.eraseToAnyPublisher(),
            settings.$radialPopupScale.map { _ in () }.eraseToAnyPublisher(),
            settings.$customAccentRGB.map { _ in () }.eraseToAnyPublisher(),
            settings.$savedModels.map { _ in () }.eraseToAnyPublisher(),
            settings.$activeSavedModelID.map { _ in () }.eraseToAnyPublisher(),
            settings.$serviceOrder.map { _ in () }.eraseToAnyPublisher(),
            settings.$disabledServices.map { _ in () }.eraseToAnyPublisher(),
            settings.$customServiceTitles.map { _ in () }.eraseToAnyPublisher(),
            state.$outputText
                .throttle(for: .milliseconds(90), scheduler: DispatchQueue.main, latest: true)
                .map { _ in () }
                .eraseToAnyPublisher()
        ]

        Publishers.MergeMany(resizeSignals)
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.updatePanelSize(animated: true)
        }
        .store(in: &cancellables)
    }

    public func windowDidEndLiveResize(_ notification: Notification) {
        userManuallyResized = true
    }

    private func desiredPanelSize() -> CGSize {
        if state.showHistory || state.capturedImage != nil {
            return fullPanelSize
        }

        switch state.presentationStyle {
        case .dropIconDock:
            return GeometryMath.radialPopupSize(
                scale: settings.radialPopupScale,
                hasBanner: state.needsAccessibilityAction || state.statusNotice != nil
            )

        case .dropMoreTools:
            return GeometryMath.radialMoreToolsCardSize(
                hasCustomPrompts: !settings.customPrompts.isEmpty,
                hasExternalExtensions: !settings.externalExtensions.filter { $0.isEnabled }.isEmpty
            )

        case .dropMorphResult:
            let mid = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
            let screen = NSScreen.screens.first(where: { $0.frame.contains(mid) }) ?? NSScreen.main ?? NSScreen.screens.first
            let maxH = screen?.visibleFrame.height ?? 800
            let previewSourceText: String = {
                if let dict = state.dictionaryResult {
                    let defs = dict.entries.flatMap { $0.definitions }.joined(separator: " ")
                    return (dict.summaryText ?? "") + defs
                }
                return state.outputText
            }()
            let hasScopeBar = state.capturedScopes.availableScopes.count > 1
            let hasOriginal = (state.lastActionWasTranslate || state.dictionaryResult != nil) && !state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !state.showingSmartCard
            return GeometryMath.morphResultCardSize(
                text: previewSourceText,
                isStreaming: state.isStreaming,
                hasError: state.errorMessage != nil,
                hasEngineDropdown: state.lastActionWasTranslate && state.showEngineDropdown,
                enabledEngineCount: settings.activeEnabledTranslationEngines.count,
                maxVisibleHeight: maxH,
                hasScopeBar: hasScopeBar,
                hasOriginalPreview: hasOriginal,
                isDictionaryCard: state.dictionaryResult != nil,
                isSmartCard: state.showingSmartCard,
                hasLanguageDropdown: state.lastActionWasTranslate && state.showLanguagePicker,
                extraHeight: state.errorExtraHeight
                    + (state.isChoosingSource ? 112 : 0)
                    + (state.statusNotice != nil ? 34 : 0)
            )

        case .fullPanel:
            return fullPanelSize

        case .compactBar:
            if !state.isCompactMode {
                return fullPanelSize
            }
            let rows = 2
            let hasPicker = state.showTonePicker || state.showLanguagePicker
            let enabledCount = settings.activeEnabledTranslationEngines.count
            let dropdownHeight: CGFloat = state.showEngineDropdown ? CGFloat(min(enabledCount, 5)) * 38.0 + 18.0 : 0
            let missingKey = !settings.hasConfiguredActiveKey && settings.translationEngine == .aiModel

            let hasResult = state.isStreaming || !state.outputText.isEmpty || state.errorMessage != nil || state.isChoosingSource
            if hasResult {
                let mid = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
                let screen = NSScreen.screens.first(where: { $0.frame.contains(mid) }) ?? NSScreen.main ?? NSScreen.screens.first
                let maxH = screen?.visibleFrame.height ?? 800
                return GeometryMath.dynamicResultPanelSize(
                    text: state.outputText,
                    hasError: state.errorMessage != nil,
                    showFollowUp: !state.isStreaming && !state.outputText.isEmpty,
                    hasMissingKeyBanner: missingKey,
                    hasAccessibilityBanner: state.needsAccessibilityAction,
                    hasPickerStrip: hasPicker,
                    serviceRows: rows,
                    maxVisibleHeight: maxH,
                    extraDropdownHeight: dropdownHeight + state.errorExtraHeight
                        + (state.isChoosingSource ? 112 : 0)
                        + (state.statusNotice != nil ? 24 : 0),
                    showMoreActions: state.showMoreActions
                )
            }

            return GeometryMath.compactIdlePanelSize(
                serviceRows: rows,
                hasPickerStrip: hasPicker,
                hasMissingKeyBanner: missingKey,
                hasAccessibilityBanner: state.needsAccessibilityAction,
                hasNotice: state.statusNotice != nil,
                extraDropdownHeight: dropdownHeight,
                showMoreActions: state.showMoreActions
            )
        }
    }

    private func updatePanelSize(animated: Bool) {
        if userManuallyResized { return }
        let targetSize = desiredPanelSize()
        let currentFrame = panel.frame
        if abs(currentFrame.width - targetSize.width) < 1 && abs(currentFrame.height - targetSize.height) < 1 {
            return
        }

        let mid = CGPoint(x: currentFrame.midX, y: currentFrame.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mid) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)

        let isMorphMode = (state.presentationStyle == .dropIconDock || state.presentationStyle == .dropMoreTools || state.presentationStyle == .dropMorphResult)
        let targetFrame = GeometryMath.anchorMorphFrame(
            from: currentFrame,
            targetSize: targetSize,
            visibleFrame: visible,
            keepCenteredHorizontally: isMorphMode
        )

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.26
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }

    public func showDropIconDock(
        at point: CGPoint,
        selectedText: String?,
        targetApp: NSRunningApplication?,
        isReplaceable: Bool,
        notice: String? = nil,
        needsAccessibility: Bool = false,
        scopes: CapturedTextScopes? = nil,
        takesFocus: Bool = true
    ) {
        speechManager.stop()
        state.resetForNewSession(selectedText: selectedText, capturedRegion: nil, targetApp: targetApp)
        let cleanText = (selectedText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        state.hasSelectionContext = isReplaceable && !cleanText.isEmpty
        state.statusNotice = notice
        state.needsAccessibilityAction = needsAccessibility
        state.capturedScopes = scopes ?? CapturedTextScopes(sentence: cleanText, activeScope: .sentence)
        state.smartSuggestedAction = SmartActionSuggester.suggestedAction(for: cleanText, uiLanguage: settings.uiLanguage)
        state.smartContextDetection = settings.isBuiltInExtensionEnabled(.smartConverter)
            ? SmartContextDetector.detect(in: cleanText, uiLanguage: settings.uiLanguage)
            : nil
        state.isCompactMode = true
        state.presentationStyle = .dropIconDock
        panel.hasShadow = false

        let size = desiredPanelSize()
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = GeometryMath.anchorRadialMenuCentered(at: point, size: size, visibleFrame: visible)
        show(at: origin, size: size, takesFocus: takesFocus)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000)
            self?.state.dockRevealed = true
        }
    }

    public func showDropIconDockAndTranslate(
        at point: CGPoint,
        selectedText: String,
        targetApp: NSRunningApplication?
    ) {
        showDropIconDock(
            at: point,
            selectedText: selectedText,
            targetApp: targetApp,
            isReplaceable: true
        )
        runWritingAction(.translate, tone: nil, language: settings.defaultTranslateTarget)
    }

    public func showFloatingAt(
        point: CGPoint,
        selectedText: String?,
        targetApp: NSRunningApplication?,
        isReplaceable: Bool,
        notice: String? = nil,
        needsAccessibility: Bool = false
    ) {
        state.resetForNewSession(selectedText: selectedText, capturedRegion: nil, targetApp: targetApp)
        let cleanText = (selectedText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        state.hasSelectionContext = isReplaceable && !cleanText.isEmpty
        state.statusNotice = notice
        state.needsAccessibilityAction = needsAccessibility
        state.isCompactMode = settings.compactFloatingBarMode
        state.presentationStyle = state.isCompactMode ? .compactBar : .fullPanel
        panel.hasShadow = true

        let size = desiredPanelSize()
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)

        let origin: CGPoint
        if state.isCompactMode {
            origin = GeometryMath.anchorCompactBarAboveOrBelow(point: point, barSize: size, visibleFrame: visible)
        } else {
            origin = GeometryMath.anchorPanelNearCursor(cursor: point, panelSize: size, visibleFrame: visible)
        }
        show(at: origin, size: size)
    }

    public func showNearCursor(selectedText: String?, targetApp: NSRunningApplication?) {
        let isReplaceable = !(selectedText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        showFloatingAt(
            point: NSEvent.mouseLocation,
            selectedText: selectedText,
            targetApp: targetApp,
            isReplaceable: isReplaceable
        )
    }

    public func showBesideBubble(bubbleFrame: NSRect, selectedText: String?, targetApp: NSRunningApplication?) {
        state.resetForNewSession(selectedText: selectedText, capturedRegion: nil, targetApp: targetApp)
        state.isCompactMode = settings.compactFloatingBarMode
        state.presentationStyle = state.isCompactMode ? .compactBar : .fullPanel
        panel.hasShadow = true
        let size = desiredPanelSize()
        let mid = CGPoint(x: bubbleFrame.midX, y: bubbleFrame.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mid) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = GeometryMath.anchorPanelBesideBubble(
            bubbleFrame: bubbleFrame,
            edge: settings.bubbleEdge,
            panelSize: size,
            visibleFrame: visible
        )
        show(at: origin, size: size)
    }

    public func showWithCapturedRegion(_ region: CapturedRegion, targetApp: NSRunningApplication?) {
        state.resetForNewSession(selectedText: nil, capturedRegion: region, targetApp: targetApp)
        state.isCompactMode = false
        state.presentationStyle = .fullPanel
        panel.hasShadow = true
        let size = desiredPanelSize()
        let cursor = CGPoint(x: region.cocoaRect.midX, y: region.cocoaRect.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = GeometryMath.anchorPanelNearCursor(cursor: cursor, panelSize: size, visibleFrame: visible)
        show(at: origin, size: size)
    }

    /// With `takesFocus: false` the app the user is typing in stays active and keeps its selection.
    private func show(at origin: CGPoint, size: CGSize, takesFocus: Bool = true) {
        userManuallyResized = false
        lastShownAt = Date()
        let startFrame = NSRect(origin: CGPoint(x: origin.x, y: origin.y - 6), size: size)
        let targetFrame = NSRect(origin: origin, size: size)
        panel.alphaValue = 0
        panel.setFrame(startFrame, display: true)
        panel.becomesKeyOnlyIfNeeded = !takesFocus
        if takesFocus {
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: false)
        } else {
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            panel.animator().alphaValue = 1.0
            panel.animator().setFrame(targetFrame, display: true)
        }
        installMonitors()
    }

    public func dismiss() {
        stopStreaming()
        speechManager.stop()
        removeMonitors()
        panel.orderOut(nil)
    }

    /// Clicks and keys elsewhere close the popup, except while it is waiting for something outside it.
    private var staysOpen: Bool {
        state.isPinned
            || state.appleTranslationRequestID != nil
            || (state.pendingAction != nil && OpenRouterSignIn.shared.isBusy)
    }

    public func windowDidResignKey(_ notification: Notification) {
        if !staysOpen && panel.isVisible {
            if let keyWin = NSApp.keyWindow, keyWin != panel {
                if keyWin.className.contains("NSPopup") || !keyWin.sheets.isEmpty || keyWin.isSheet {
                    return
                }
            }
            dismiss()
        }
    }

    private func installMonitors() {
        removeMonitors()
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Esc
                if self.state.showLanguagePicker {
                    self.state.showLanguagePicker = false
                    return nil
                }
                if self.state.showEngineDropdown {
                    self.state.showEngineDropdown = false
                    return nil
                }
                if self.state.presentationStyle == .dropMoreTools || self.state.presentationStyle == .dropMorphResult {
                    self.returnToIconDock()
                    return nil
                }
                self.dismiss()
                return nil
            }
            // Dismiss easily on any key press when not actively typing inside a text field
            if self.panel.isVisible && !self.staysOpen {
                let isTypingInField = (self.panel.firstResponder is NSTextView)
                    || self.state.showLanguagePicker
                    || self.state.presentationStyle == .fullPanel
                let isCopyShortcut = event.modifierFlags.contains(.command) && event.keyCode == 8
                if !isTypingInField && !isCopyShortcut && Date().timeIntervalSince(self.lastShownAt) > 0.22 {
                    self.dismiss()
                }
            }
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isVisible, !self.staysOpen else { return }
            let elapsed = Date().timeIntervalSince(self.lastShownAt)
            guard elapsed > 0.22 else { return }
            // Allow double Cmd+C right after auto-popup appears
            if event.modifierFlags.contains(.command) && event.keyCode == 8 && elapsed < 0.55 {
                return
            }
            self.dismiss()
        }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            guard let self, self.panel.isVisible, !self.staysOpen else { return }
            guard Date().timeIntervalSince(self.lastShownAt) > 0.15 else { return }
            let clickLoc = NSEvent.mouseLocation
            if !self.panel.frame.contains(clickLoc) {
                self.dismiss()
            }
        }
    }

    private func removeMonitors() {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
            self.escMonitor = nil
        }
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
    }

    private func returnToIconDock() {
        stopStreaming()
        speechManager.stop()
        userManuallyResized = false
        state.outputText = ""
        state.errorMessage = nil
        state.dictionaryResult = nil
        state.showingSmartCard = false
        state.activeExtensionID = nil
        state.showEngineDropdown = false
        state.hoveredDockID = nil
        state.lastActionWasTranslate = false
        state.activeTranslationEngineUsed = nil
        state.presentationStyle = .dropIconDock
        updatePanelSize(animated: true)
    }

    private func openRadialMoreTools() {
        userManuallyResized = false
        state.hoveredDockID = nil
        state.presentationStyle = .dropMoreTools
        updatePanelSize(animated: true)
    }

    private func expandFromDropDock() {
        userManuallyResized = false
        state.hoveredDockID = nil
        state.dictionaryResult = nil
        state.showingSmartCard = false
        state.isCompactMode = false
        state.presentationStyle = .fullPanel
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.makeKey()
        updatePanelSize(animated: true)
    }

    private func toggleSpeak(_ text: String) {
        let target = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        speechManager.speak(target)
    }

    private func switchCapturedScope(_ scope: TextScope) {
        state.capturedScopes.activeScope = scope
        let newText = state.capturedScopes.activeText
        guard !newText.isEmpty else { return }
        state.inputText = newText
        state.smartContextDetection = settings.isBuiltInExtensionEnabled(.smartConverter)
            ? SmartContextDetector.detect(in: newText, uiLanguage: settings.uiLanguage)
            : nil

        if state.activeExtensionID == "dictionary" {
            runDictionaryLookup()
        } else if state.activeExtensionID == "wikipedia" {
            runWikipediaLookup()
        } else if let action = state.lastWritingAction {
            runWritingAction(action, tone: nil, language: state.lastTranslateTarget)
        }
    }

    private func runDictionaryLookup() {
        let term = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        stopStreaming()
        speechManager.stop()
        userManuallyResized = false
        state.hoveredDockID = nil
        state.errorMessage = nil
        state.outputText = ""
        state.dictionaryResult = nil
        state.showingSmartCard = false
        state.showEngineDropdown = false
        state.lastActionWasTranslate = false
        state.activeTranslationEngineUsed = nil
        state.lastWritingAction = nil
        state.activeExtensionID = "dictionary"
        state.activeActionIcon = BuiltInExtensionID.dictionary.symbolName
        state.lastActionTitle = settings.l10n.title(for: .dictionary)
        state.presentationStyle = .dropMorphResult
        state.isStreaming = true

        let glossaries = settings.customGlossaries
        let uiLang = settings.uiLanguage
        let noMatch = settings.l10n.noDictionaryMatch

        state.streamingTask = Task { [weak self] in
            guard let self else { return }
            let result = await referenceService.lookupDictionary(
                term: term,
                customGlossaries: glossaries,
                localSystemLookup: { AppleSystemDictionary.lookup($0) },
                uiLanguage: uiLang
            )
            if Task.isCancelled { return }
            self.state.isStreaming = false
            if let result {
                self.state.dictionaryResult = result
                var plain = result.word
                if let summary = result.summaryText {
                    plain += "\n\n" + summary
                } else {
                    plain += "\n" + result.entries.flatMap { $0.definitions }.joined(separator: "\n")
                }
                self.state.outputText = plain
            } else {
                self.state.errorMessage = noMatch
            }
            self.updatePanelSize(animated: true)
        }
    }

    private func runWikipediaLookup() {
        let term = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        stopStreaming()
        speechManager.stop()
        userManuallyResized = false
        state.hoveredDockID = nil
        state.errorMessage = nil
        state.outputText = ""
        state.dictionaryResult = nil
        state.showingSmartCard = false
        state.showEngineDropdown = false
        state.lastActionWasTranslate = false
        state.activeTranslationEngineUsed = nil
        state.lastWritingAction = nil
        state.activeExtensionID = "wikipedia"
        state.activeActionIcon = BuiltInExtensionID.wikipedia.symbolName
        state.lastActionTitle = settings.l10n.title(for: .wikipedia)
        state.presentationStyle = .dropMorphResult
        state.isStreaming = true

        let uiLang = settings.uiLanguage
        let noMatch = settings.l10n.noDictionaryMatch

        state.streamingTask = Task { [weak self] in
            guard let self else { return }
            let result = await referenceService.lookupWikipedia(term: term, preferredLanguage: uiLang)
            if Task.isCancelled { return }
            self.state.isStreaming = false
            if let result {
                self.state.dictionaryResult = result
                self.state.outputText = result.summaryText ?? result.word
            } else {
                self.state.errorMessage = noMatch
            }
            self.updatePanelSize(animated: true)
        }
    }

    private func showSmartConverterCard() {
        guard let detection = state.smartContextDetection else { return }
        stopStreaming()
        speechManager.stop()
        userManuallyResized = false
        state.hoveredDockID = nil
        state.errorMessage = nil
        state.dictionaryResult = nil
        state.showingSmartCard = true
        state.showEngineDropdown = false
        state.lastActionWasTranslate = false
        state.activeTranslationEngineUsed = nil
        state.activeExtensionID = "smartConverter"
        state.activeActionIcon = detection.symbolName
        state.lastActionTitle = detection.title
        state.outputText = detection.formattedResult
        state.isStreaming = false
        state.presentationStyle = .dropMorphResult
        updatePanelSize(animated: true)
    }

    private func runExternalExtension(_ ext: ExternalExtension) {
        let text = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        switch ext.kind {
        case .urlTemplate:
            let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
            let urlString = ext.endpoint.replacingOccurrences(of: "{text}", with: encoded)
            if let url = URL(string: urlString),
               let scheme = url.scheme?.lowercased(),
               (scheme == "http" || scheme == "https") {
                NSWorkspace.shared.open(url)
                dismiss()
            }

        case .jsonAPI:
            stopStreaming()
            state.hoveredDockID = nil
            state.errorMessage = nil
            state.dictionaryResult = nil
            state.showingSmartCard = false
            state.showEngineDropdown = false
            state.lastActionWasTranslate = false
            state.activeExtensionID = ext.id.uuidString
            state.activeActionIcon = ext.symbolName
            state.lastActionTitle = ext.name
            state.outputText = ""
            state.presentationStyle = .dropMorphResult
            state.isStreaming = true
            state.streamingTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let result = try await self.referenceService.executeJSONAPIExtension(ext, text: text)
                    if Task.isCancelled { return }
                    self.state.outputText = result
                } catch {
                    if Task.isCancelled { return }
                    self.state.errorMessage = error.localizedDescription
                }
                self.state.isStreaming = false
                self.updatePanelSize(animated: true)
            }

        case .appleShortcut:
            stopStreaming()
            state.hoveredDockID = nil
            state.errorMessage = nil
            state.dictionaryResult = nil
            state.showingSmartCard = false
            state.showEngineDropdown = false
            state.lastActionWasTranslate = false
            state.activeExtensionID = ext.id.uuidString
            state.activeActionIcon = ext.symbolName
            state.lastActionTitle = ext.name
            state.outputText = ""
            state.presentationStyle = .dropMorphResult
            state.isStreaming = true
            state.streamingTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let result = try await AppleShortcutRunner.run(shortcutName: ext.endpoint, inputText: text)
                    if Task.isCancelled { return }
                    self.state.outputText = result
                } catch {
                    if Task.isCancelled { return }
                    self.state.errorMessage = error.localizedDescription
                }
                self.state.isStreaming = false
                self.updatePanelSize(animated: true)
            }
        }
    }

    // MARK: - AI Execution
    private func runWritingAction(
        _ action: WritingAction,
        tone: WritingTone?,
        language: TranslationLanguage?,
        bypassCache: Bool = false
    ) {
        let l10n = settings.l10n
        let targetLang = language ?? settings.defaultTranslateTarget
        state.dictionaryResult = nil
        state.showingSmartCard = false
        state.activeExtensionID = nil
        state.lastWritingAction = action
        state.activeActionIcon = action.symbolName
        if state.presentationStyle == .dropIconDock || state.presentationStyle == .dropMoreTools {
            state.hoveredDockID = nil
            state.presentationStyle = .dropMorphResult
        }
        guard hasTextToProcess(allowImage: action != .translate) else {
            state.lastActionWasTranslate = false
            state.lastActionTitle = settings.displayTitle(for: action)
            return
        }
        let built = PromptBuilder.build(
            action: action,
            inputText: state.inputText,
            tone: tone,
            targetLanguage: targetLang,
            uiLanguage: settings.uiLanguage,
            userQuestion: nil,
            hasImage: state.capturedImageBase64 != nil,
            customInstruction: settings.customPromptOverride(for: action)
        )

        var title = settings.displayTitle(for: action)
        if let tone { title += " · \(l10n.title(for: tone))" }
        if action == .translate { title += " · \(l10n.shortLanguageTitle(for: targetLang))" }

        let modelOverride = (action == .translate) ? settings.fastTranslationModel(for: settings.selectedProvider) : nil
        let isFast = (action == .translate || action == .fixGrammar || action == .rewrite || action == .tone || action == .paraphrase)

        if action == .translate {
            let engine = settings.translationEngine
            let cleanInput = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
            state.lastActionWasTranslate = true
            state.lastTranslateTarget = targetLang
            state.activeTranslationEngineUsed = engine

            let cacheModel = cacheModelFor(engine: engine, modelOverride: modelOverride)
            if !bypassCache, let cached = translationCache.get(
                engine: engine,
                provider: settings.selectedProvider,
                model: cacheModel,
                targetLanguage: targetLang,
                text: cleanInput
            ) {
                stopStreaming()
                state.errorMessage = nil
                state.statusNotice = nil
                state.conversationHistory = []
                state.showTonePicker = false
                state.showLanguagePicker = false
                state.showHistory = false
                state.lastSystemPrompt = built.systemPrompt
                state.lastActionTitle = title
                state.lastActionWasReplacement = true
                state.outputText = cached
                state.isStreaming = false
                updatePanelSize(animated: true)
                return
            }

            if engine.isFreeService {
                runFreeTranslation(
                    text: cleanInput,
                    engine: engine,
                    targetLang: targetLang,
                    actionTitle: title
                )
                return
            }
        } else {
            state.lastActionWasTranslate = false
            state.activeTranslationEngineUsed = nil
        }

        let message = ChatMessage(
            role: .user,
            text: built.userPrompt.isEmpty ? title : built.userPrompt,
            imageBase64: state.capturedImageBase64,
            imageMimeType: state.capturedImageBase64 != nil ? "image/jpeg" : nil
        )
        startStream(
            systemPrompt: built.systemPrompt,
            messages: [message],
            actionTitle: title,
            isReplacement: action.isDirectTextReplacement,
            modelOverride: modelOverride,
            isFastTask: isFast,
            cacheTranslationTarget: action == .translate ? targetLang : nil
        )
    }

    private func switchTranslationEngine(_ engine: TranslationEngine) {
        settings.selectDefaultTranslationEngine(engine)
        state.showEngineDropdown = false
        let trimmed = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty,
           (state.lastActionWasTranslate || state.showLanguagePicker || !state.outputText.isEmpty || state.errorMessage != nil) {
            runWritingAction(.translate, tone: nil, language: state.lastTranslateTarget)
        }
    }

    private func switchTranslationLanguage(_ language: TranslationLanguage) {
        state.lastTranslateTarget = language
        state.showLanguagePicker = false
        state.languageSearchQuery = ""
        let trimmed = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        runWritingAction(.translate, tone: nil, language: language)
    }

    /// Cache identity for a translation engine. LibreTranslate results depend on the configured
    /// server URL, so include it in the model slot to avoid returning stale results after a switch.
    private func cacheModelFor(
        engine: TranslationEngine,
        modelOverride: String?,
        libreURLOverride: String? = nil
    ) -> String {
        if engine == .aiModel {
            return modelOverride ?? settings.activeModel
        }
        if engine == .libreTranslate {
            let raw = libreURLOverride ?? settings.libreTranslateURL
            let url = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return "\(engine.rawValue)|\(url)"
        }
        return engine.rawValue
    }

    private func runFreeTranslation(
        text: String,
        engine: TranslationEngine,
        targetLang: TranslationLanguage,
        actionTitle: String
    ) {
        stopStreaming()
        userManuallyResized = false
        // A follow-up must not continue an older AI conversation.
        state.conversationHistory = []
        state.lastSystemPrompt = ""
        state.errorMessage = nil
        state.statusNotice = nil
        state.outputText = ""
        state.showTonePicker = false
        state.showLanguagePicker = false
        state.showEngineDropdown = false
        state.showHistory = false
        state.isStreaming = true
        state.lastActionTitle = "\(actionTitle) (\(settings.l10n.shortTitle(for: engine)))"
        state.lastActionWasReplacement = true
        state.lastActionWasTranslate = true
        state.lastTranslateTarget = targetLang
        state.activeTranslationEngineUsed = engine

        let libreURL = settings.libreTranslateURL
        let provider = settings.selectedProvider
        let l10n = settings.l10n

        state.streamingTask = Task { [weak self] in
            guard let self else { return }
            do {
                if engine == .appleOnDevice {
                    let attempt = await AppleTranslationService.translateIfInstalled(
                        text: text,
                        target: targetLang,
                        l10n: l10n
                    )
                    if Task.isCancelled { return }
                    switch attempt {
                    case .translated(let out):
                        self.state.outputText = out
                        self.state.isStreaming = false
                        self.updatePanelSize(animated: true)
                        self.translationCache.set(
                            out,
                            engine: .appleOnDevice,
                            provider: provider,
                            model: TranslationEngine.appleOnDevice.rawValue,
                            targetLanguage: targetLang,
                            text: text
                        )
                        self.history.add(
                            actionTitle: self.state.lastActionTitle,
                            inputText: text,
                            outputText: out,
                            hadImage: false
                        )
                    case .needsDownload(let srcCode, let dstCode):
                        self.state.statusNotice = l10n.appleTranslateNotInstalled
                        self.state.pendingAppleSourceCode = srcCode
                        self.state.pendingAppleTargetCode = dstCode
                        self.state.appleTranslationRequestID = UUID()
                    case .unsupported(let msg):
                        self.state.isStreaming = false
                        self.state.errorMessage = msg
                    }
                    return
                }

                let translated = try await self.freeTranslator.translate(
                    text: text,
                    engine: engine,
                    target: targetLang,
                    libreBaseURL: libreURL
                )
                if Task.isCancelled { return }
                self.state.outputText = translated
                self.state.isStreaming = false
                self.updatePanelSize(animated: true)
                self.translationCache.set(
                    translated,
                    engine: engine,
                    provider: provider,
                    model: self.cacheModelFor(engine: engine, modelOverride: nil, libreURLOverride: libreURL),
                    targetLanguage: targetLang,
                    text: text
                )
                self.history.add(
                    actionTitle: self.state.lastActionTitle,
                    inputText: text,
                    outputText: translated,
                    hadImage: false
                )
            } catch is CancellationError {
                if !Task.isCancelled { self.state.isStreaming = false }
            } catch let err as FreeTranslationError where err == .rateLimited {
                guard !Task.isCancelled else { return }
                self.state.isStreaming = false
                self.state.errorMessage = l10n.googleRateLimitedHint
            } catch {
                guard !Task.isCancelled else { return }
                self.state.isStreaming = false
                self.state.errorMessage = error.localizedDescription
            }
        }
    }

    private func completeAppleTranslation(_ result: Result<String, Error>, requestID: UUID) {
        // A late answer must not replace the result of a newer action.
        guard requestID == state.appleTranslationRequestID else { return }
        state.isStreaming = false
        state.statusNotice = nil
        state.appleTranslationRequestID = nil
        switch result {
        case .success(let out):
            let clean = out.trimmingCharacters(in: .whitespacesAndNewlines)
            state.outputText = clean
            updatePanelSize(animated: true)
            let inputClean = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                translationCache.set(
                    clean,
                    engine: .appleOnDevice,
                    provider: settings.selectedProvider,
                    model: TranslationEngine.appleOnDevice.rawValue,
                    targetLanguage: state.lastTranslateTarget,
                    text: inputClean
                )
                history.add(
                    actionTitle: state.lastActionTitle,
                    inputText: inputClean,
                    outputText: clean,
                    hadImage: false
                )
            }
        case .failure(let error):
            state.errorMessage = error.localizedDescription
        }
    }

    /// Shows a short hint instead of sending an empty request.
    private func hasTextToProcess(allowImage: Bool) -> Bool {
        if allowImage && state.capturedImageBase64 != nil { return true }
        if !state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        stopStreaming()
        state.outputText = ""
        state.errorMessage = settings.l10n.emptyTextNotice
        return false
    }

    /// Clears what the previous action left behind, so regenerate and scope changes repeat the right one.
    private func resetActionContext() {
        state.dictionaryResult = nil
        state.showingSmartCard = false
        state.activeExtensionID = nil
        state.lastWritingAction = nil
        state.lastActionWasTranslate = false
        state.activeTranslationEngineUsed = nil
    }

    private func runCustomPrompt(_ prompt: CustomPrompt) {
        resetActionContext()
        state.activeActionIcon = prompt.symbolName
        if state.presentationStyle == .dropIconDock || state.presentationStyle == .dropMoreTools {
            state.hoveredDockID = nil
            state.presentationStyle = .dropMorphResult
        }
        guard hasTextToProcess(allowImage: true) else {
            state.lastActionTitle = prompt.title
            return
        }
        let built = PromptBuilder.buildCustom(instruction: prompt.instruction, inputText: state.inputText)
        let message = ChatMessage(
            role: .user,
            text: built.userPrompt,
            imageBase64: state.capturedImageBase64,
            imageMimeType: state.capturedImageBase64 != nil ? "image/jpeg" : nil
        )
        startStream(
            systemPrompt: built.systemPrompt,
            messages: [message],
            actionTitle: prompt.title,
            isReplacement: false
        )
    }

    private func runAskAI() {
        let q = state.askInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty || state.capturedImageBase64 != nil else { return }
        resetActionContext()

        let action: WritingAction = state.capturedImageBase64 != nil ? .visionSearch : .askAI
        let built = PromptBuilder.build(
            action: action,
            inputText: state.inputText,
            uiLanguage: settings.uiLanguage,
            userQuestion: q,
            hasImage: state.capturedImageBase64 != nil
        )
        state.askInput = ""
        let message = ChatMessage(
            role: .user,
            text: built.userPrompt,
            imageBase64: state.capturedImageBase64,
            imageMimeType: state.capturedImageBase64 != nil ? "image/jpeg" : nil
        )
        startStream(
            systemPrompt: built.systemPrompt,
            messages: [message],
            actionTitle: q.isEmpty ? settings.l10n.title(for: .visionSearch) : String(q.prefix(32)),
            isReplacement: false
        )
    }

    private func runFollowUp() {
        let q = state.followUpInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        resetActionContext()
        state.followUpInput = ""

        var msgs = state.conversationHistory
        let cleanOutput = state.outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanInput = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        if msgs.isEmpty && !cleanInput.isEmpty {
            msgs.append(ChatMessage(role: .user, text: cleanInput))
        }
        if !cleanOutput.isEmpty {
            msgs.append(ChatMessage(role: .assistant, text: state.outputText))
        }
        msgs.append(ChatMessage(role: .user, text: q))

        startStream(
            systemPrompt: state.lastSystemPrompt,
            messages: msgs,
            actionTitle: state.lastActionTitle,
            isReplacement: state.lastActionWasReplacement
        )
    }

    private func regenerateLast() {
        if state.lastActionWasTranslate,
           !state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            runWritingAction(.translate, tone: nil, language: state.lastTranslateTarget, bypassCache: true)
            return
        }
        guard !state.conversationHistory.isEmpty else { return }
        startStream(
            systemPrompt: state.lastSystemPrompt,
            messages: state.conversationHistory,
            actionTitle: state.lastActionTitle,
            isReplacement: state.lastActionWasReplacement
        )
    }

    private func startStream(
        systemPrompt: String,
        messages: [ChatMessage],
        actionTitle: String,
        isReplacement: Bool,
        modelOverride: String? = nil,
        isFastTask: Bool = false,
        cacheTranslationTarget: TranslationLanguage? = nil
    ) {
        // Repeats this request after the user picks a source; the provider may be another one by then.
        let retry: () -> Void = { [weak self] in
            guard let self else { return }
            self.startStream(
                systemPrompt: systemPrompt,
                messages: messages,
                actionTitle: actionTitle,
                isReplacement: isReplacement,
                modelOverride: modelOverride == nil ? nil : self.settings.fastTranslationModel(for: self.settings.selectedProvider),
                isFastTask: isFastTask,
                cacheTranslationTarget: cacheTranslationTarget
            )
        }
        stopStreaming()
        userManuallyResized = false
        state.errorMessage = nil
        state.statusNotice = nil
        state.outputText = ""
        state.showTonePicker = false
        state.showLanguagePicker = false
        state.showEngineDropdown = false
        state.showHistory = false
        state.lastSystemPrompt = systemPrompt
        state.lastActionTitle = actionTitle
        state.lastActionWasReplacement = isReplacement
        state.conversationHistory = messages

        let provider = settings.selectedProvider
        let hasImage = messages.contains { !($0.imageBase64 ?? "").isEmpty }
        if provider == .auto && (hasImage || !settings.freeSourceConsent) {
            if hasImage {
                state.showError(AIServiceError.freeSourceTextOnly, model: "", l10n: settings.l10n)
            } else {
                state.isChoosingSource = true
            }
            waitForSource(retry)
            updatePanelSize(animated: true)
            return
        }

        state.isStreaming = true
        let model = modelOverride ?? settings.activeModel
        let apiKey = settings.activeAPIKey
        let baseURL = settings.activeBaseURL
        let inputPreview = state.inputText.isEmpty ? (messages.last?.text ?? "") : state.inputText
        let hadImage = state.capturedImageBase64 != nil
        let freeSourceConsent = settings.freeSourceConsent

        state.streamingTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stream = aiService.streamCompletion(
                    provider: provider,
                    model: model,
                    apiKey: apiKey,
                    baseURL: baseURL,
                    systemPrompt: systemPrompt,
                    messages: messages,
                    isFastTask: isFastTask,
                    freeSourceConsent: freeSourceConsent
                )
                for try await delta in stream {
                    if Task.isCancelled { return }
                    self.state.outputText += delta
                }
                guard !Task.isCancelled else { return }
                self.state.isStreaming = false
                self.updatePanelSize(animated: true)
                if !self.state.outputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if let targetLang = cacheTranslationTarget {
                        self.translationCache.set(
                            self.state.outputText,
                            engine: .aiModel,
                            provider: provider,
                            model: model,
                            targetLanguage: targetLang,
                            text: inputPreview
                        )
                    }
                    self.history.add(
                        actionTitle: actionTitle,
                        inputText: inputPreview,
                        outputText: self.state.outputText,
                        hadImage: hadImage
                    )
                } else {
                    self.state.showError(AIServiceError.emptyResponse, model: model, l10n: self.settings.l10n)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.state.isStreaming = false
                self.state.showError(error, model: model, l10n: self.settings.l10n)
                if self.state.errorKind?.offersSignIn == true {
                    self.waitForSource(retry)
                }
            }
        }
    }

    // MARK: - Choosing a source
    private func waitForSource(_ action: @escaping () -> Void) {
        state.pendingAction = action
        state.pendingRequest = PendingAIRequest(text: state.inputText, hasImage: state.capturedImageBase64 != nil)
    }

    private func continuePendingAction(choiceFor id: UUID) {
        // A sign-in can finish long after its popup was closed, even while a newer popup waits.
        guard let request = state.pendingRequest, request.id == id else { return }
        let action = state.pendingAction
        state.pendingAction = nil
        state.pendingRequest = nil
        state.isChoosingSource = false
        guard request.canResume(
            choiceFor: id,
            text: state.inputText,
            hasImage: state.capturedImageBase64 != nil,
            isPopupOpen: panel.isVisible
        ) else { return }
        action?()
    }

    private func signInAndContinue() {
        guard let id = state.pendingRequest?.id else { return }
        if settings.hasKey(for: .openrouter) {
            settings.activeSavedModelID = nil
            settings.selectedProvider = .openrouter
            continuePendingAction(choiceFor: id)
            return
        }
        state.errorMessage = nil
        state.isChoosingSource = true
        OpenRouterSignIn.shared.start(settings: settings) { [weak self] in
            self?.continuePendingAction(choiceFor: id)
        }
    }

    private func stopStreaming() {
        state.pendingAction = nil
        state.pendingRequest = nil
        state.isChoosingSource = false
        state.streamingTask?.cancel()
        state.streamingTask = nil
        state.appleTranslationRequestID = nil
        state.pendingAppleSourceCode = nil
        state.pendingAppleTargetCode = nil
        state.isStreaming = false
    }

    private func replaceInApp() {
        let text = state.outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let target = state.targetApp
        Task { @MainActor in
            let ok = await TextSelectionService.replaceSelectedText(with: text, targetApp: target)
            if ok {
                if !self.state.isPinned {
                    self.dismiss()
                }
            } else {
                self.state.statusNotice = self.settings.l10n.accessibilityNeededForReplace
            }
        }
    }

    private func copyOutput() {
        let text = state.outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        TextSelectionService.forgetLateCopy()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        state.didCopyOutput = true
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            self?.state.didCopyOutput = false
        }
    }

    private func copyOCRText() {
        let text = state.capturedOCRText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        TextSelectionService.forgetLateCopy()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        state.didCopyOCR = true
        ocrCopyResetTask?.cancel()
        ocrCopyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            self?.state.didCopyOCR = false
        }
    }
}
