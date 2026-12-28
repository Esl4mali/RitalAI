import AppKit
import RitalAICore
import Combine
import Foundation
import SwiftUI

public enum QuickPanelPresentationStyle: Equatable, Sendable {
    case popup
    case fullPanel
}

@MainActor
public final class StreamingOutputStore: ObservableObject {
    @Published public var text: String = ""
    public init() {}
}

@MainActor
public final class QuickPanelState: ObservableObject {
    public let streamingOutput = StreamingOutputStore()
    @Published public var inputText: String = ""
    @Published public var askInput: String = ""
    @Published public var followUpInput: String = ""
    @Published public var hasOutput: Bool = false
    @Published public var outputText: String = "" {
        didSet {
            hasOutput = !outputText.isEmpty
            if streamingOutput.text != outputText {
                streamingOutput.text = outputText
            }
            refreshOutputDirection(for: outputText, fallback: currentUILanguage)
        }
    }
    @Published public var rankedActions: [SmartAction] = []
    @Published public var orderedTargetLanguages: [TranslationLanguage] = []
    @Published public var inputWritingDirection: TextDirection = .ltr
    @Published public var outputWritingDirection: TextDirection = .ltr
    private var currentUILanguage: AppLanguage = .arabic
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
    @Published public var popup: PopupState = PopupState()
    @Published public var presentationStyle: QuickPanelPresentationStyle = .popup
    @Published public var morphEdge: BubbleEdge? = nil
    @Published public var morphExpanded: Bool = true
    @Published public var morphAnchorY: CGFloat = 0.5
    @Published public var morphTargetSize: CGSize = CGSize(width: 280, height: 56)
    @Published public var clipboardPreview: String? = nil
    @Published public var didCopySmartChip: Bool = false
    @Published public var activeActionIcon: String = "sparkles"
    @Published public var capturedScopes: CapturedTextScopes = CapturedTextScopes()
    @Published public var smartContextDetection: SmartContextDetection? = nil
    @Published public var dictionaryResult: DictionaryResult? = nil
    @Published public var showingSmartCard: Bool = false
    @Published public var isSpeaking: Bool = false
    @Published public var activeExtensionID: String? = nil
    @Published public var lastWritingAction: WritingAction? = nil
    @Published public var lastTone: WritingTone? = nil
    @Published public var needsAccessibilityAction: Bool = false
    @Published public var didCopyOutput: Bool = false
    @Published public var didCopyInput: Bool = false
    @Published public var didCopyOCR: Bool = false
    @Published public var showTonePicker: Bool = false
    @Published public var showLanguagePicker: Bool = false
    @Published public var languageSearchQuery: String = ""
    @Published public var showEngineDropdown: Bool = false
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
    public var pendingAskInput: String = ""
    public var lastActionWasFastTask: Bool = true
    public var onUseFreeSource: (() -> Void)?
    public var onSignIn: (() -> Void)?

    public init() {}

    public func refreshDerivedCache(settings: SettingsStore) {
        currentUILanguage = settings.uiLanguage
        let clean = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixSample = String(inputText.prefix(400))
        let nextInputDir = LanguageDetector.writingDirection(for: prefixSample, fallback: settings.uiLanguage)
        if inputWritingDirection != nextInputDir {
            inputWritingDirection = nextInputDir
        }
        let nextSmart = settings.isBuiltInExtensionEnabled(.smartConverter)
            ? SmartContextDetector.detect(in: clean, uiLanguage: settings.uiLanguage)
            : nil
        if smartContextDetection != nextSmart {
            smartContextDetection = nextSmart
        }
        let nextActions = SmartActionRanker.rank(
            text: inputText,
            uiLanguage: settings.uiLanguage,
            enabled: settings.orderedEnabledServices,
            isEditable: hasSelectionContext,
            hasConversion: nextSmart != nil,
            useCounts: settings.actionUseCounts
        )
        if rankedActions != nextActions {
            rankedActions = nextActions
        }
        let nextLanguages = SmartLanguageOrder.targets(
            for: inputText,
            defaultTarget: settings.defaultTranslateTarget,
            uiLanguage: settings.uiLanguage,
            recent: settings.recentTranslationLanguages,
            pinned: settings.pinnedTranslationLanguages
        )
        if orderedTargetLanguages != nextLanguages {
            orderedTargetLanguages = nextLanguages
        }
    }

    public func refreshOutputDirection(for text: String, fallback: AppLanguage) {
        currentUILanguage = fallback
        let dir = LanguageDetector.writingDirection(for: String(text.prefix(400)), fallback: fallback)
        if outputWritingDirection != dir {
            outputWritingDirection = dir
        }
    }

    public func applyStreamingText(_ text: String, fallback: AppLanguage) {
        currentUILanguage = fallback
        let nonEmpty = !text.isEmpty
        if !hasOutput && nonEmpty {
            hasOutput = true
            refreshOutputDirection(for: text, fallback: fallback)
        }
        if streamingOutput.text != text {
            streamingOutput.text = text
        }
    }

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
        pendingAskInput = ""
        lastActionWasFastTask = true
        isChoosingSource = false
        isStreaming = false
        errorMessage = nil
        statusNotice = nil
        hasOutput = false
        streamingOutput.text = ""
        outputText = ""
        askInput = ""
        followUpInput = ""
        conversationHistory = []
        showTonePicker = false
        showLanguagePicker = false
        languageSearchQuery = ""
        showEngineDropdown = false
        showHistory = false
        popup = PopupState(hasInput: capturedRegion == nil && (selectedText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        activeActionIcon = "sparkles"
        capturedScopes = CapturedTextScopes()
        smartContextDetection = nil
        dictionaryResult = nil
        showingSmartCard = false
        isSpeaking = false
        activeExtensionID = nil
        lastWritingAction = nil
        lastTone = nil
        needsAccessibilityAction = false
        didCopyOutput = false
        didCopyInput = false
        didCopyOCR = false
        didCopySmartChip = false
        clipboardPreview = nil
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
    public static let popupShadowPad: CGFloat = 18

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

    nonisolated(unsafe) private var escMonitor: Any?
    nonisolated(unsafe) private var globalKeyMonitor: Any?
    nonisolated(unsafe) private var globalClickMonitor: Any?
    private var lastShownAt: Date = .distantPast
    private var cancellables: Set<AnyCancellable> = []
    private var userManuallyResized = false
    nonisolated(unsafe) private var copyResetTask: Task<Void, Never>?
    nonisolated(unsafe) private var inputCopyResetTask: Task<Void, Never>?
    nonisolated(unsafe) private var ocrCopyResetTask: Task<Void, Never>?
    nonisolated(unsafe) private var smartCopyResetTask: Task<Void, Never>?
    nonisolated(unsafe) private var shrinkPanelTask: Task<Void, Never>?
    nonisolated(unsafe) private var appleSheetGuardTask: Task<Void, Never>?
    private var popupPin = PopupPin()
    private var lastMeasuredPopupSize = CGSize(width: 280, height: 56)
    private var lastBubbleMidY: CGFloat? = nil
    private var openedFromBubble = false
    private var isBubbleSuppressed = false
    private var isDismissing = false
    private var visibilityGeneration = 0

    deinit {
        copyResetTask?.cancel()
        inputCopyResetTask?.cancel()
        ocrCopyResetTask?.cancel()
        smartCopyResetTask?.cancel()
        shrinkPanelTask?.cancel()
        appleSheetGuardTask?.cancel()
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        if let globalKeyMonitor { NSEvent.removeMonitor(globalKeyMonitor) }
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
    }

    public var isPointInBubble: ((CGPoint) -> Bool)?
    public var onBubbleSuppressedChanged: ((Bool) -> Void)?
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
        panel.minSize = CGSize(width: 76, height: 76)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.appearance = settings.appearanceMode.nsAppearance
        panel.delegate = self

        let panelActions = PanelActions(
            run: { [weak self] action, tone, language in
                self?.runWritingAction(action, tone: tone, language: language)
            },
            runCustom: { [weak self] prompt in
                self?.runCustomPrompt(prompt)
            },
            ask: { [weak self] in
                self?.runAskAI()
            },
            followUp: { [weak self] in
                self?.runFollowUp()
            },
            stop: { [weak self] in
                self?.stopStreaming()
            },
            replace: { [weak self] in
                self?.replaceInApp()
            },
            copy: { [weak self] in
                self?.copyOutput()
            },
            copyInput: { [weak self] in
                self?.copyInput()
            },
            copyOCR: { [weak self] in
                self?.copyOCRText()
            },
            translateOutput: { [weak self] in
                self?.translateCurrentOutput()
            },
            regenerate: { [weak self] in
                self?.regenerateLast()
            },
            switchEngine: { [weak self] engine in
                self?.switchTranslationEngine(engine)
            },
            switchLanguage: { [weak self] lang in
                self?.switchTranslationLanguage(lang)
            },
            completeAppleTranslation: { [weak self] requestID, result in
                self?.completeAppleTranslation(result, requestID: requestID)
            },
            convert: { [weak self] in
                self?.showSmartConverterCard()
            },
            dictionary: { [weak self] in
                self?.runDictionaryLookup()
            },
            wikipedia: { [weak self] in
                self?.runWikipediaLookup()
            },
            external: { [weak self] ext in
                self?.runExternalExtension(ext)
            },
            circleToSearch: { [weak self] in
                self?.dismiss()
                self?.onRequestCircleToSearch?()
            },
            switchScope: { [weak self] scope in
                self?.switchCapturedScope(scope)
            },
            speak: { [weak self] text in
                self?.toggleSpeak(text)
            },
            back: { [weak self] in
                self?.popupBack()
            },
            expand: { [weak self] in
                self?.expandToFullPanel()
            },
            collapse: { [weak self] in
                self?.collapseToCompactPopup()
            },
            close: { [weak self] in
                self?.dismiss()
            },
            requestKeyboard: { [weak self] in
                self?.activateForTyping()
            },
            requestAccessibility: { [weak self] in
                self?.onRequestAccessibility?()
            },
            openSettings: { [weak self] in
                self?.onRequestOpenSettings?()
            },
            copySmartValue: { [weak self] value in
                self?.copySmartValue(value)
            },
            sizeChanged: { [weak self] size in
                self?.handlePopupSizeChanged(size)
            }
        )

        let rootView = QuickPanelView(
            state: state,
            settings: settings,
            history: history,
            actions: panelActions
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

    public var isVisible: Bool { panel.isVisible && !isDismissing }

    private func setBubbleSuppressed(_ suppressed: Bool) {
        guard isBubbleSuppressed != suppressed else { return }
        isBubbleSuppressed = suppressed
        onBubbleSuppressedChanged?(suppressed)
    }

    private func observeLayoutChanges() {
        settings.$appearanceMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] mode in
                self?.panel.appearance = mode.nsAppearance
            }
            .store(in: &cancellables)

        state.$inputText
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.state.refreshDerivedCache(settings: self.settings)
            }
            .store(in: &cancellables)

        state.$hasSelectionContext
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.state.refreshDerivedCache(settings: self.settings)
            }
            .store(in: &cancellables)

        let settingsTriggers: [AnyPublisher<Void, Never>] = [
            settings.$uiLanguage.map { _ in () }.eraseToAnyPublisher(),
            settings.$serviceOrder.map { _ in () }.eraseToAnyPublisher(),
            settings.$disabledServices.map { _ in () }.eraseToAnyPublisher(),
            settings.$actionUseCounts.map { _ in () }.eraseToAnyPublisher(),
            settings.$defaultTranslateTarget.map { _ in () }.eraseToAnyPublisher(),
            settings.$recentTranslationLanguages.map { _ in () }.eraseToAnyPublisher(),
            settings.$pinnedTranslationLanguages.map { _ in () }.eraseToAnyPublisher(),
            settings.$enabledBuiltInExtensions.map { _ in () }.eraseToAnyPublisher()
        ]
        Publishers.MergeMany(settingsTriggers)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                self.state.refreshDerivedCache(settings: self.settings)
            }
            .store(in: &cancellables)
    }

    public func windowDidEndLiveResize(_ notification: Notification) {
        if state.presentationStyle == .fullPanel {
            userManuallyResized = true
        }
    }

    private func handlePopupSizeChanged(_ size: CGSize) {
        guard state.presentationStyle == .popup,
              state.morphExpanded,
              !isDismissing,
              size.width >= 20,
              size.height >= 20 else { return }
        lastMeasuredPopupSize = size
        state.morphTargetSize = size
        guard panel.isVisible else { return }

        let pad = Self.popupShadowPad
        let currentPanel = panel.frame
        let currentVisual = currentPanel.insetBy(dx: pad, dy: pad)
        let mid = CGPoint(x: currentVisual.midX, y: currentVisual.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mid) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let targetVisual = PopupPlacement.resized(currentVisual, to: size, pin: popupPin, visibleFrame: visible)
        let targetPanel = targetVisual.insetBy(dx: -pad, dy: -pad)

        if abs(targetPanel.origin.x - currentPanel.origin.x) < 1
            && abs(targetPanel.origin.y - currentPanel.origin.y) < 1
            && abs(targetPanel.size.width - currentPanel.size.width) < 1
            && abs(targetPanel.size.height - currentPanel.size.height) < 1 {
            shrinkPanelTask?.cancel()
            shrinkPanelTask = nil
            return
        }

        // Size the transparent panel envelope immediately without AppKit frame animations fighting SwiftUI's spring.
        shrinkPanelTask?.cancel()
        shrinkPanelTask = nil
        panel.setFrame(targetPanel, display: true)
    }

    private func measuredInitialPopupSize() -> CGSize {
        state.morphEdge = nil
        state.morphExpanded = true
        if let hosting = panel.contentView {
            hosting.needsLayout = true
            hosting.layoutSubtreeIfNeeded()
            CATransaction.flush()
            hosting.layoutSubtreeIfNeeded()
            let fitting = hosting.fittingSize
            let pad = Self.popupShadowPad * 2
            let visualW = fitting.width - pad
            let visualH = fitting.height - pad
            if visualW >= 80, visualH >= 36 {
                let measured = CGSize(width: visualW, height: visualH)
                lastMeasuredPopupSize = measured
                state.morphTargetSize = measured
                return measured
            }
        }
        return lastMeasuredPopupSize
    }

    private static let sensitivePasteboardTypes: Set<String> = [
        "org.nspasteboard.ConcealedType",
        "org.nspasteboard.TransientType",
        "org.nspasteboard.AutoGeneratedType",
        "com.agilebits.onepassword"
    ]

    /// Clipboard text, or nil when a password manager marked it concealed/transient.
    static func readSafeClipboardText() -> String? {
        let pb = NSPasteboard.general
        if let types = pb.types, types.contains(where: { sensitivePasteboardTypes.contains($0.rawValue) }) {
            return nil
        }
        for item in pb.pasteboardItems ?? [] {
            if item.types.contains(where: { sensitivePasteboardTypes.contains($0.rawValue) }) {
                return nil
            }
        }
        return pb.string(forType: .string)
    }

    private static func readSafeClipboardPreview() -> String? {
        guard let raw = readSafeClipboardText() else { return nil }
        let singleLine = raw
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !singleLine.isEmpty else { return nil }
        if singleLine.count > 28 {
            return String(singleLine.prefix(28)) + "…"
        }
        return singleLine
    }

    private func activateForTyping() {
        panel.becomesKeyOnlyIfNeeded = false
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func updatePanelSize(animated: Bool) {
        guard state.presentationStyle == .fullPanel, !userManuallyResized else { return }
        let targetSize = fullPanelSize
        let currentFrame = panel.frame
        if abs(currentFrame.width - targetSize.width) < 1 && abs(currentFrame.height - targetSize.height) < 1 {
            return
        }

        let mid = CGPoint(x: currentFrame.midX, y: currentFrame.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mid) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let targetFrame = GeometryMath.anchorMorphFrame(
            from: currentFrame,
            targetSize: targetSize,
            visibleFrame: visible,
            keepCenteredHorizontally: false
        )

        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }

    public func showPopupBesideBubble(
        bubbleFrame: NSRect,
        selectedText: String?,
        targetApp: NSRunningApplication?,
        isBubbleClick: Bool = true,
        isReplaceable: Bool = false
    ) {
        let cleanText = (selectedText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch PopupRelaunch.decide(
            wasVisible: isVisible,
            isDrop: false,
            isBubbleClick: isBubbleClick,
            hasText: !cleanText.isEmpty
        ) {
        case .close:
            dismiss()
            return
        case .keep:
            return
        case .restart:
            break
        }

        speechManager.stop()
        state.resetForNewSession(selectedText: selectedText, capturedRegion: nil, targetApp: targetApp)
        state.hasSelectionContext = isReplaceable && !cleanText.isEmpty
        state.clipboardPreview = cleanText.isEmpty ? Self.readSafeClipboardPreview() : nil
        state.capturedScopes = CapturedTextScopes(sentence: cleanText, activeScope: .sentence)
        state.presentationStyle = .popup
        state.refreshDerivedCache(settings: settings)
        panel.hasShadow = false

        let size = measuredInitialPopupSize()
        let mid = CGPoint(x: bubbleFrame.midX, y: bubbleFrame.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mid) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let placed = PopupPlacement.besideBubble(
            bubbleFrame,
            edge: settings.bubbleEdge,
            size: size,
            visibleFrame: visible
        )
        popupPin = placed.pin
        state.morphTargetSize = placed.frame.size
        lastBubbleMidY = bubbleFrame.midY
        state.morphAnchorY = PopupPlacement.morphAnchorY(bubbleMidY: bubbleFrame.midY, popupFrame: placed.frame)
        openedFromBubble = true
        show(at: placed.frame.origin, size: placed.frame.size, takesFocus: false, morphFromEdge: settings.bubbleEdge)
    }

    public func showPopupNearPoint(
        at point: CGPoint,
        selectedText: String?,
        targetApp: NSRunningApplication?,
        isReplaceable: Bool,
        isDrop: Bool = false,
        notice: String? = nil,
        needsAccessibility: Bool = false,
        scopes: CapturedTextScopes? = nil,
        takesFocus: Bool = false
    ) {
        let cleanText = (selectedText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if PopupRelaunch.decide(
            wasVisible: isVisible,
            isDrop: isDrop,
            isBubbleClick: false,
            hasText: !cleanText.isEmpty
        ) == .keep {
            return
        }

        if openedFromBubble || isBubbleSuppressed {
            openedFromBubble = false
            setBubbleSuppressed(false)
        }
        speechManager.stop()
        state.resetForNewSession(selectedText: selectedText, capturedRegion: nil, targetApp: targetApp)
        state.hasSelectionContext = isReplaceable && !cleanText.isEmpty
        state.clipboardPreview = cleanText.isEmpty ? Self.readSafeClipboardPreview() : nil
        state.statusNotice = notice
        state.needsAccessibilityAction = needsAccessibility
        state.capturedScopes = scopes ?? CapturedTextScopes(sentence: cleanText, activeScope: .sentence)
        state.presentationStyle = .popup
        state.refreshDerivedCache(settings: settings)
        panel.hasShadow = false

        let size = measuredInitialPopupSize()
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let placed = PopupPlacement.nearPoint(point, size: size, visibleFrame: visible)
        popupPin = placed.pin
        state.morphTargetSize = placed.frame.size
        lastBubbleMidY = nil
        state.morphAnchorY = 0.5
        show(at: placed.frame.origin, size: placed.frame.size, takesFocus: takesFocus)
    }

    public func runImmediateTranslation(language: TranslationLanguage? = nil) {
        state.popup = state.popup.opening(.languages)
        runWritingAction(.translate, tone: nil, language: language ?? settings.defaultTranslateTarget)
    }

    /// The main window, from a long press on the floating icon.
    public func showFullPanel(targetApp: NSRunningApplication?) {
        if openedFromBubble || isBubbleSuppressed {
            openedFromBubble = false
            setBubbleSuppressed(false)
        }
        speechManager.stop()
        state.resetForNewSession(selectedText: nil, capturedRegion: nil, targetApp: targetApp)
        state.presentationStyle = .fullPanel
        state.refreshDerivedCache(settings: settings)
        panel.hasShadow = true
        let cursor = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = GeometryMath.anchorPanelNearCursor(cursor: cursor, panelSize: fullPanelSize, visibleFrame: visible)
        show(at: origin, size: fullPanelSize, takesFocus: true)
    }

    public func showWithCapturedRegion(_ region: CapturedRegion, targetApp: NSRunningApplication?) {
        if openedFromBubble || isBubbleSuppressed {
            openedFromBubble = false
            setBubbleSuppressed(false)
        }
        state.resetForNewSession(selectedText: nil, capturedRegion: region, targetApp: targetApp)
        state.presentationStyle = .fullPanel
        state.refreshDerivedCache(settings: settings)
        panel.hasShadow = true
        let cursor = CGPoint(x: region.cocoaRect.midX, y: region.cocoaRect.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = GeometryMath.anchorPanelNearCursor(cursor: cursor, panelSize: fullPanelSize, visibleFrame: visible)
        show(at: origin, size: fullPanelSize, takesFocus: true)
    }

    /// With `takesFocus: false` the app the user is typing in stays active and keeps its selection.
    private func show(at origin: CGPoint, size: CGSize, takesFocus: Bool = true, morphFromEdge: BubbleEdge? = nil) {
        shrinkPanelTask?.cancel()
        shrinkPanelTask = nil
        userManuallyResized = false
        isDismissing = false
        panel.ignoresMouseEvents = false
        visibilityGeneration += 1
        let gen = visibilityGeneration
        lastShownAt = Date()

        let visualFrame = NSRect(origin: origin, size: size)
        let isPopup = state.presentationStyle == .popup
        let targetFrame = isPopup ? visualFrame.insetBy(dx: -Self.popupShadowPad, dy: -Self.popupShadowPad) : visualFrame
        panel.minSize = isPopup ? CGSize(width: 76, height: 76) : CGSize(width: 360, height: 420)
        panel.hasShadow = !isPopup
        panel.becomesKeyOnlyIfNeeded = !takesFocus
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if reduceMotion {
            state.morphEdge = morphFromEdge
            state.morphExpanded = true
            panel.setFrame(targetFrame, display: true)
            panel.alphaValue = 0
            if takesFocus {
                panel.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: false)
            } else {
                panel.orderFrontRegardless()
            }
            if morphFromEdge != nil {
                setBubbleSuppressed(true)
            }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.11
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1.0
            }
        } else if let edge = morphFromEdge, isPopup {
            // Stage 1: render the exact 40×40 orb inside the padded morph canvas at the bubble's screen coordinates.
            state.morphTargetSize = size
            state.morphEdge = edge
            state.morphExpanded = false
            panel.alphaValue = 1.0
            panel.setFrame(targetFrame, display: true)
            if takesFocus {
                panel.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: false)
            } else {
                panel.orderFrontRegardless()
            }
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.contentView?.displayIfNeeded()
            CATransaction.flush()
            // Atomically suppress the idle bubble once the morph orb occupies its exact coordinates (zero blink).
            setBubbleSuppressed(true)
            // Stage 2: trigger the single SwiftUI container morph spring on the next display tick.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { [weak self] in
                guard let self, self.visibilityGeneration == gen else { return }
                self.state.morphExpanded = true
            }
        } else {
            state.morphEdge = nil
            state.morphExpanded = true
            panel.alphaValue = 0
            panel.setFrame(targetFrame, display: true)
            if takesFocus {
                panel.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: false)
            } else {
                panel.orderFrontRegardless()
            }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().alphaValue = 1.0
            }
        }
        installMonitors()
    }

    public func dismiss() {
        shrinkPanelTask?.cancel()
        shrinkPanelTask = nil
        visibilityGeneration += 1
        let gen = visibilityGeneration
        let wasFromBubble = openedFromBubble || isBubbleSuppressed
        openedFromBubble = false
        stopStreaming()
        speechManager.stop()
        removeMonitors()

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if wasFromBubble && panel.isVisible && state.presentationStyle == .popup && !reduceMotion {
            // Reverse container morph: collapse toolbar back into the 40×40 orb at the docked edge,
            // then swap back to the idle floating bubble atomically with zero blank gap.
            isDismissing = true
            panel.ignoresMouseEvents = true
            let currentVisual = panel.frame.insetBy(dx: Self.popupShadowPad, dy: Self.popupShadowPad)
            if currentVisual.width >= 60, currentVisual.height >= 36 {
                state.morphTargetSize = currentVisual.size
                if let bubbleMidY = lastBubbleMidY {
                    state.morphAnchorY = PopupPlacement.morphAnchorY(bubbleMidY: bubbleMidY, popupFrame: currentVisual)
                }
            }
            panel.alphaValue = 1.0
            state.morphEdge = state.morphEdge ?? settings.bubbleEdge
            state.morphExpanded = false

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.21) { [weak self] in
                guard let self, self.visibilityGeneration == gen else { return }
                self.setBubbleSuppressed(false)
                CATransaction.flush()
                self.isDismissing = false
                self.panel.ignoresMouseEvents = false
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1.0
                self.state.morphExpanded = true
            }
        } else if panel.isVisible {
            isDismissing = true
            panel.ignoresMouseEvents = true
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = reduceMotion ? 0.11 : 0.13
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.visibilityGeneration == gen else { return }
                    if wasFromBubble {
                        self.setBubbleSuppressed(false)
                    }
                    self.isDismissing = false
                    self.panel.ignoresMouseEvents = false
                    self.panel.orderOut(nil)
                    self.panel.alphaValue = 1.0
                    self.state.morphExpanded = true
                }
            })
        } else {
            isDismissing = false
            panel.ignoresMouseEvents = false
            panel.orderOut(nil)
            panel.alphaValue = 1.0
            state.morphExpanded = true
            if wasFromBubble {
                setBubbleSuppressed(false)
            }
        }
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
                let lower = keyWin.className.lowercased()
                if lower.contains("nspopup") || lower.contains("popover") || !keyWin.sheets.isEmpty || keyWin.isSheet {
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
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let isTypingInField = (self.panel.firstResponder is NSTextView)

            if event.keyCode == 53 { // Esc
                if self.state.presentationStyle == .fullPanel {
                    if self.state.showLanguagePicker {
                        self.state.showLanguagePicker = false
                        return nil
                    }
                    if self.state.showEngineDropdown {
                        self.state.showEngineDropdown = false
                        return nil
                    }
                    if self.state.showHistory {
                        self.state.showHistory = false
                        return nil
                    }
                    self.dismiss()
                } else {
                    self.popupBack()
                }
                return nil
            }

            // ⌘↵ replaces in-app and dismisses when a valid result is ready.
            if mods == .command && (event.keyCode == 36 || event.keyCode == 76) {
                if self.state.hasOutput
                    && self.state.hasSelectionContext
                    && self.state.errorMessage == nil
                    && self.state.dictionaryResult == nil
                    && !self.state.showingSmartCard
                    && !self.state.isStreaming {
                    self.replaceInApp()
                    return nil
                }
            }

            // ⌘C copies output (or input if no output) when not editing text inside a field.
            if mods == .command && event.keyCode == 8 && !isTypingInField {
                if self.state.hasOutput {
                    self.copyOutput()
                    return nil
                } else if !self.state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.copyInput()
                    return nil
                }
            }

            // ⌘E toggles between compact popup and full panel.
            if mods == .command && event.keyCode == 14 && !isTypingInField {
                if self.state.presentationStyle == .popup {
                    self.expandToFullPanel()
                } else {
                    self.collapseToCompactPopup()
                }
                return nil
            }

            // Number keys 1–4 trigger top visible popup actions directly (when not typing in a field).
            if self.state.presentationStyle == .popup && !isTypingInField && mods.isEmpty {
                let digitIndex: Int?
                switch event.keyCode {
                case 18: digitIndex = 0 // 1
                case 19: digitIndex = 1 // 2
                case 20: digitIndex = 2 // 3
                case 21: digitIndex = 3 // 4
                default: digitIndex = nil
                }
                if let digitIndex, self.triggerQuickPopupOption(at: digitIndex) {
                    return nil
                }
            }

            // Dismiss easily on typing outside a text field, but exempt keyboard & VoiceOver navigation keys.
            if self.isVisible && !self.staysOpen {
                let isInFullPanel = isTypingInField || self.state.presentationStyle == .fullPanel
                let isCopyShortcut = mods.contains(.command) && event.keyCode == 8
                let navigationKeys: Set<UInt16> = [36, 48, 49, 76, 115, 116, 119, 121, 123, 124, 125, 126]
                let isNavigationOrActivation = navigationKeys.contains(event.keyCode)
                let isVoiceOverChord = mods.contains([.control, .option])
                if !isInFullPanel && !isCopyShortcut && !isNavigationOrActivation && !isVoiceOverChord && Date().timeIntervalSince(self.lastShownAt) > 0.22 {
                    self.dismiss()
                }
            }
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible, !self.staysOpen else { return }
            if event.keyCode == 53 {
                self.popupBack()
                return
            }
            if event.modifierFlags.contains([.control, .option]) {
                return
            }
            let elapsed = Date().timeIntervalSince(self.lastShownAt)
            guard elapsed > 0.22 else { return }
            // Allow double Cmd+C right after auto-popup appears
            if event.modifierFlags.contains(.command) && event.keyCode == 8 && elapsed < 0.55 {
                return
            }
            self.dismiss()
        }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            guard let self, self.isVisible, !self.staysOpen else { return }
            guard Date().timeIntervalSince(self.lastShownAt) > 0.15 else { return }
            let clickLoc = NSEvent.mouseLocation
            let activeHitFrame = self.state.presentationStyle == .popup
                ? self.panel.frame.insetBy(dx: Self.popupShadowPad, dy: Self.popupShadowPad)
                : self.panel.frame
            if activeHitFrame.contains(clickLoc) || self.isPointInBubble?(clickLoc) == true {
                return
            }
            self.dismiss()
        }
    }

    private func triggerQuickPopupOption(at index: Int) -> Bool {
        guard state.presentationStyle == .popup, !state.popup.isAsking else { return false }
        let hasText = !state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !hasText {
            switch index {
            case 0:
                if let clip = Self.readSafeClipboardText(), !clip.isEmpty {
                    state.inputText = clip
                    return true
                }
            case 1:
                dismiss()
                onRequestCircleToSearch?()
                return true
            case 2:
                state.popup = state.popup.asking()
                activateForTyping()
                return true
            default:
                break
            }
            return false
        }

        switch state.popup.panel {
        case .actions:
            let ranked = state.rankedActions
            var quickItems: [() -> Void] = []

            if state.popup.isExpanded {
                // Mirrors PopupView.expandedMoreTools Writing section order.
                var sawTranslate = false
                for item in ranked {
                    guard case .write(let action) = item else { continue }
                    switch action {
                    case .translate:
                        sawTranslate = true
                        quickItems.append { [weak self] in
                            guard let self else { return }
                            self.state.popup = self.state.popup.opening(.languages)
                        }
                        quickItems.append { [weak self] in
                            self?.copyInput()
                        }
                    case .tone:
                        quickItems.append { [weak self] in
                            guard let self else { return }
                            self.state.popup = self.state.popup.opening(.tones)
                        }
                    default:
                        quickItems.append { [weak self] in
                            self?.settings.recordActionUse(item.id)
                            self?.runWritingAction(action, tone: nil, language: nil)
                        }
                    }
                }
                if !sawTranslate {
                    quickItems.append { [weak self] in self?.copyInput() }
                }
                quickItems.append { [weak self] in
                    guard let self else { return }
                    self.state.popup = self.state.popup.opening(.ask)
                    self.activateForTyping()
                }
            } else {
                // Mirrors PopupView.compactActionRow tile order 1-for-1 (including convert.details chevron).
                var sawTranslate = false
                for item in ranked.prefix(SmartActionRanker.visibleCount) {
                    switch item {
                    case .convert:
                        if let det = state.smartContextDetection {
                            quickItems.append { [weak self] in
                                self?.settings.recordActionUse(item.id)
                                self?.copySmartValue(Self.primaryCopyText(for: det))
                            }
                            if Self.isMultiValueDetection(det) {
                                quickItems.append { [weak self] in
                                    self?.settings.recordActionUse(item.id)
                                    self?.showSmartConverterCard()
                                }
                            }
                        }
                    case .write(.translate):
                        sawTranslate = true
                        quickItems.append { [weak self] in
                            guard let self else { return }
                            self.state.popup = self.state.popup.opening(.languages)
                        }
                        quickItems.append { [weak self] in
                            self?.copyInput()
                        }
                    case .write(.tone):
                        quickItems.append { [weak self] in
                            guard let self else { return }
                            self.state.popup = self.state.popup.opening(.tones)
                        }
                    case .write(let action):
                        quickItems.append { [weak self] in
                            self?.settings.recordActionUse(item.id)
                            self?.runWritingAction(action, tone: nil, language: nil)
                        }
                    }
                }
                if !sawTranslate {
                    quickItems.append { [weak self] in self?.copyInput() }
                }
                for ext in settings.activeDockExternalExtensions {
                    quickItems.append { [weak self] in
                        self?.runExternalExtension(ext)
                    }
                }
            }

            guard quickItems.indices.contains(index) else { return false }
            quickItems[index]()
            return true

        case .languages:
            let baseLangs = state.orderedTargetLanguages
            let langs = state.popup.isExpanded
                ? baseLangs.filter { $0.matchesSearch(state.languageSearchQuery) }
                : baseLangs
            guard langs.indices.contains(index) else { return false }
            let lang = langs[index]
            settings.recordActionUse(WritingAction.translate.rawValue)
            settings.recordRecentLanguage(lang)
            state.languageSearchQuery = ""
            runWritingAction(.translate, tone: nil, language: lang)
            return true

        case .tones:
            let first: [WritingTone] = [.formal, .friendly, .concise]
            let tones = first + WritingTone.allCases.filter { !first.contains($0) }
            guard tones.indices.contains(index) else { return false }
            settings.recordActionUse(WritingAction.tone.rawValue)
            runWritingAction(.tone, tone: tones[index], language: nil)
            return true

        case .engines:
            let engines = settings.activeEnabledTranslationEngines
            guard engines.indices.contains(index) else { return false }
            switchTranslationEngine(engines[index])
            return true

        case .ask:
            return false
        }
    }

    private static func isMultiValueDetection(_ detection: SmartContextDetection) -> Bool {
        switch detection.kind {
        case .currency, .hexColor, .formattedJSON:
            return true
        case .unitConversion, .mathResult:
            return false
        }
    }

    public static func primaryCopyText(for detection: SmartContextDetection) -> String {
        switch detection.kind {
        case .hexColor(let hex, _, _, _, _):
            return hex
        case .currency(_, let conversions):
            return conversions.first?.formatted ?? detection.formattedResult
        case .unitConversion(_, let targetFormatted):
            return targetFormatted
        case .mathResult(_, let result):
            return result
        case .formattedJSON(let pretty):
            return pretty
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

    private func popupBack() {
        guard state.presentationStyle == .popup else {
            dismiss()
            return
        }
        if let next = state.popup.back() {
            if state.popup.result != .none && next.result == .none {
                stopStreaming()
                speechManager.stop()
                state.outputText = ""
                state.errorMessage = nil
                state.dictionaryResult = nil
                state.showingSmartCard = false
                state.activeExtensionID = nil
                state.isChoosingSource = false
            }
            state.popup = next
        } else {
            dismiss()
        }
    }

    private func expandToFullPanel() {
        shrinkPanelTask?.cancel()
        shrinkPanelTask = nil
        let currentVisual = state.presentationStyle == .popup
            ? panel.frame.insetBy(dx: Self.popupShadowPad, dy: Self.popupShadowPad)
            : panel.frame
        userManuallyResized = false
        state.morphEdge = nil
        state.morphExpanded = true
        panel.minSize = CGSize(width: 360, height: 420)
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        let mid = CGPoint(x: currentVisual.midX, y: currentVisual.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mid) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let targetFrame = GeometryMath.anchorMorphFrame(
            from: currentVisual,
            targetSize: fullPanelSize,
            visibleFrame: visible,
            keepCenteredHorizontally: false
        )
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(targetFrame, display: true)
        withAnimation(AuraMotion.morph(AuraMotion.expand, reduceMotion: reduceMotion)) {
            state.presentationStyle = .fullPanel
        }
    }

    private func collapseToCompactPopup() {
        shrinkPanelTask?.cancel()
        shrinkPanelTask = nil
        userManuallyResized = false
        let currentFrame = panel.frame
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        state.showHistory = false
        state.showLanguagePicker = false
        state.showTonePicker = false
        state.showEngineDropdown = false
        state.morphEdge = nil
        state.morphExpanded = true
        panel.minSize = CGSize(width: 76, height: 76)
        panel.hasShadow = false
        withAnimation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion)) {
            state.presentationStyle = .popup
        }

        let initialVisualSize: CGSize
        if lastMeasuredPopupSize.width >= 80,
           lastMeasuredPopupSize.height >= 36,
           lastMeasuredPopupSize.width <= PopupTokens.wideWidth + PopupTokens.padding * 2 + 12,
           lastMeasuredPopupSize.height < fullPanelSize.height - 80 {
            initialVisualSize = lastMeasuredPopupSize
        } else {
            initialVisualSize = CGSize(
                width: PopupTokens.wideWidth + PopupTokens.padding * 2,
                height: state.hasOutput ? 220 : 88
            )
        }
        let mid = CGPoint(x: currentFrame.midX, y: currentFrame.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mid) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let targetVisual = GeometryMath.anchorMorphFrame(
            from: currentFrame,
            targetSize: initialVisualSize,
            visibleFrame: visible,
            keepCenteredHorizontally: false
        )
        let targetPanel = targetVisual.insetBy(dx: -Self.popupShadowPad, dy: -Self.popupShadowPad)
        panel.setFrame(targetPanel, display: true)
    }

    private func translateCurrentOutput() {
        let text = state.outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !state.isStreaming else { return }
        state.inputText = text
        state.capturedScopes = CapturedTextScopes(sentence: text, activeScope: .sentence)
        state.dictionaryResult = nil
        state.showingSmartCard = false
        state.activeExtensionID = nil
        state.refreshDerivedCache(settings: settings)
        let smartTarget = state.orderedTargetLanguages.first ?? TranslationLanguage.auto.resolvedTarget(for: text)
        if state.presentationStyle == .popup {
            state.popup = state.popup.opening(.languages)
        }
        settings.recordActionUse(WritingAction.translate.rawValue)
        runWritingAction(.translate, tone: nil, language: smartTarget)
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
        state.refreshDerivedCache(settings: settings)

        if state.activeExtensionID == "dictionary" {
            runDictionaryLookup()
        } else if state.activeExtensionID == "wikipedia" {
            runWikipediaLookup()
        } else if let action = state.lastWritingAction {
            runWritingAction(action, tone: state.lastTone, language: state.lastTranslateTarget)
        }
    }

    private func runDictionaryLookup() {
        let term = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        stopStreaming()
        speechManager.stop()
        resetActionContext()
        userManuallyResized = false
        state.errorMessage = nil
        state.statusNotice = nil
        state.outputText = ""
        state.activeExtensionID = "dictionary"
        state.activeActionIcon = BuiltInExtensionID.dictionary.symbolName
        state.lastActionTitle = settings.l10n.title(for: .dictionary)
        if state.presentationStyle == .popup {
            state.popup = state.popup.showingResult(.text)
        }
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
        resetActionContext()
        userManuallyResized = false
        state.errorMessage = nil
        state.statusNotice = nil
        state.outputText = ""
        state.activeExtensionID = "wikipedia"
        state.activeActionIcon = BuiltInExtensionID.wikipedia.symbolName
        state.lastActionTitle = settings.l10n.title(for: .wikipedia)
        if state.presentationStyle == .popup {
            state.popup = state.popup.showingResult(.text)
        }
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
        if state.presentationStyle == .popup {
            state.popup = state.popup.showingResult(.conversion)
        }
        updatePanelSize(animated: true)
    }

    private func runExternalExtension(_ ext: ExternalExtension) {
        let text = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        switch ext.kind {
        case .urlTemplate:
            let queryValueAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
            let encoded = text.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? text
            let urlString = ext.endpoint.replacingOccurrences(of: "{text}", with: encoded)
            if let url = URL(string: urlString),
               let scheme = url.scheme?.lowercased(),
               (scheme == "http" || scheme == "https") {
                NSWorkspace.shared.open(url)
                dismiss()
            }

        case .jsonAPI:
            stopStreaming()
            state.errorMessage = nil
            state.dictionaryResult = nil
            state.showingSmartCard = false
            state.showEngineDropdown = false
            state.lastActionWasTranslate = false
            state.activeExtensionID = ext.id.uuidString
            state.activeActionIcon = ext.symbolName
            state.lastActionTitle = ext.name
            state.outputText = ""
            if state.presentationStyle == .popup {
                state.popup = state.popup.showingResult(.text)
            }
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
            state.errorMessage = nil
            state.dictionaryResult = nil
            state.showingSmartCard = false
            state.showEngineDropdown = false
            state.lastActionWasTranslate = false
            state.activeExtensionID = ext.id.uuidString
            state.activeActionIcon = ext.symbolName
            state.lastActionTitle = ext.name
            state.outputText = ""
            if state.presentationStyle == .popup {
                state.popup = state.popup.showingResult(.text)
            }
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
        state.lastTone = tone
        state.activeActionIcon = action.symbolName
        if state.presentationStyle == .popup {
            state.popup = state.popup.showingResult(.text)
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
        let isFast: Bool
        if state.presentationStyle == .popup {
            isFast = (action != .visionSearch)
        } else {
            isFast = (action != .explain && action != .expand && action != .tone && action != .visionSearch && action != .askAI)
        }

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
                        self.state.isStreaming = false
                        self.state.outputText = out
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
                    case .installed(let srcCode, let dstCode):
                        self.state.statusNotice = nil
                        self.state.pendingAppleSourceCode = srcCode
                        self.state.pendingAppleTargetCode = dstCode
                        let reqID = UUID()
                        self.state.appleTranslationRequestID = reqID
                        // Longer text takes longer on device: 20s minimum, 120s cap.
                        let timeout = UInt64(min(120, 20 + text.count / 100))
                        self.scheduleAppleSheetGuard(requestID: reqID, timeoutSeconds: timeout)
                    case .needsDownload(let srcCode, let dstCode):
                        self.state.statusNotice = l10n.appleTranslateNotInstalled
                        self.state.pendingAppleSourceCode = srcCode
                        self.state.pendingAppleTargetCode = dstCode
                        let reqID = UUID()
                        self.state.appleTranslationRequestID = reqID
                        self.scheduleAppleSheetGuard(requestID: reqID, timeoutSeconds: 90)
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
                self.state.isStreaming = false
                self.state.outputText = translated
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

    private func scheduleAppleSheetGuard(requestID: UUID, timeoutSeconds: UInt64) {
        appleSheetGuardTask?.cancel()
        appleSheetGuardTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: timeoutSeconds * 1_000_000_000)
            guard !Task.isCancelled, let self, self.state.appleTranslationRequestID == requestID else { return }
            self.state.isStreaming = false
            self.state.statusNotice = nil
            self.state.appleTranslationRequestID = nil
            self.state.pendingAppleSourceCode = nil
            self.state.pendingAppleTargetCode = nil
            self.state.errorMessage = self.settings.l10n.appleTranslateTimedOut
        }
    }

    private func completeAppleTranslation(_ result: Result<String, Error>, requestID: UUID) {
        // A late answer must not replace the result of a newer action.
        guard requestID == state.appleTranslationRequestID else { return }
        appleSheetGuardTask?.cancel()
        appleSheetGuardTask = nil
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
            if !(error is CancellationError) {
                state.errorMessage = error.localizedDescription
            }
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
        if state.presentationStyle == .popup {
            state.popup = state.popup.showingResult(.text)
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
            isReplacement: false,
            isFastTask: state.presentationStyle == .popup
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
        if state.presentationStyle == .popup {
            state.popup = state.popup.showingResult(.text)
        } else {
            state.askInput = ""
        }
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
            isReplacement: false,
            isFastTask: state.presentationStyle == .popup && action != .visionSearch
        )
    }

    private func runFollowUp() {
        let q = state.followUpInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        resetActionContext()
        state.followUpInput = ""
        if state.presentationStyle == .popup {
            state.popup = state.popup.showingResult(.text)
        }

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
            isReplacement: state.lastActionWasReplacement,
            isFastTask: state.presentationStyle == .popup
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
            isReplacement: state.lastActionWasReplacement,
            isFastTask: state.lastActionWasFastTask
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
        state.lastActionWasFastTask = isFastTask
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
        let fallbackLang = settings.uiLanguage

        @MainActor
        final class StreamBuffer {
            var accumulated = ""
            var dirty = false
            var flushedFirst = false
        }

        state.streamingTask = Task { [weak self] in
            guard let self else { return }
            let buffer = StreamBuffer()
            let coalesceTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 30_000_000)
                    guard !Task.isCancelled, let self else { break }
                    if buffer.dirty {
                        buffer.dirty = false
                        self.state.applyStreamingText(buffer.accumulated, fallback: fallbackLang)
                    }
                }
            }
            defer { coalesceTask.cancel() }

            do {
                let stream = aiService.streamCompletion(
                    provider: provider,
                    model: model,
                    apiKey: apiKey,
                    baseURL: baseURL,
                    systemPrompt: systemPrompt,
                    messages: messages,
                    isFastTask: isFastTask,
                    freeSourceConsent: freeSourceConsent,
                    freeModel: settings.freeModel
                )
                for try await delta in stream {
                    if Task.isCancelled {
                        coalesceTask.cancel()
                        return
                    }
                    buffer.accumulated += delta
                    if !buffer.flushedFirst {
                        buffer.flushedFirst = true
                        buffer.dirty = false
                        self.state.applyStreamingText(buffer.accumulated, fallback: fallbackLang)
                    } else {
                        buffer.dirty = true
                    }
                }
                coalesceTask.cancel()
                guard !Task.isCancelled else { return }
                self.state.isStreaming = false
                self.state.outputText = buffer.accumulated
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
                coalesceTask.cancel()
                guard !Task.isCancelled else { return }
                self.state.isStreaming = false
                if !buffer.accumulated.isEmpty {
                    self.state.outputText = buffer.accumulated
                }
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
        state.pendingAskInput = state.askInput
        state.pendingRequest = PendingAIRequest(text: state.inputText, hasImage: state.capturedImageBase64 != nil)
    }

    private func continuePendingAction(choiceFor id: UUID) {
        // A sign-in can finish long after its popup was closed, even while a newer popup waits.
        guard let request = state.pendingRequest, request.id == id else { return }
        let action = state.pendingAction
        let expectedAsk = state.pendingAskInput
        state.pendingAction = nil
        state.pendingRequest = nil
        state.pendingAskInput = ""
        state.isChoosingSource = false
        guard state.askInput == expectedAsk,
              request.canResume(
                  choiceFor: id,
                  text: state.inputText,
                  hasImage: state.capturedImageBase64 != nil,
                  isPopupOpen: isVisible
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
        appleSheetGuardTask?.cancel()
        appleSheetGuardTask = nil
        state.pendingAction = nil
        state.pendingRequest = nil
        state.pendingAskInput = ""
        state.isChoosingSource = false
        state.streamingTask?.cancel()
        state.streamingTask = nil
        state.appleTranslationRequestID = nil
        state.pendingAppleSourceCode = nil
        state.pendingAppleTargetCode = nil
        let wasStreaming = state.isStreaming
        state.isStreaming = false
        if wasStreaming && !state.streamingOutput.text.isEmpty && state.outputText != state.streamingOutput.text {
            state.outputText = state.streamingOutput.text
        }
    }

    private func replaceInApp() {
        let text = state.outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let target = state.targetApp
        Task { @MainActor [weak self] in
            guard let self else { return }
            let ok = await TextSelectionService.replaceSelectedText(with: text, targetApp: target)
            if ok {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                if !self.state.isPinned {
                    self.dismiss()
                }
            } else {
                // Replace can also be refused with access granted (protected app, secure input).
                TextSelectionService.forgetLateCopy()
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                self.state.statusNotice = AXIsProcessTrusted()
                    ? self.settings.l10n.replaceRefusedCopied
                    : self.settings.l10n.accessibilityNeededForReplace
            }
        }
    }

    private func copySmartValue(_ value: String) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        TextSelectionService.forgetLateCopy()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        state.didCopySmartChip = true
        smartCopyResetTask?.cancel()
        smartCopyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            self?.state.didCopySmartChip = false
        }
    }

    private func copyInput() {
        let text = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        TextSelectionService.forgetLateCopy()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        state.didCopyInput = true
        inputCopyResetTask?.cancel()
        inputCopyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            self?.state.didCopyInput = false
        }
    }

    private func copyOutput() {
        let text = state.outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        TextSelectionService.forgetLateCopy()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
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
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        state.didCopyOCR = true
        ocrCopyResetTask?.cancel()
        ocrCopyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            self?.state.didCopyOCR = false
        }
    }
}
