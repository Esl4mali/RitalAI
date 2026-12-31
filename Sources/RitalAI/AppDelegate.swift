import AppKit
import RitalAICore
import Combine

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = SettingsStore()
    private let history = HistoryStore()
    private let permissions = PermissionsManager()
    private let updater = AppUpdaterManager()
    private let hotKeyManager = HotKeyManager()
    private let selectionMonitor = TextSelectionMonitor()

    private var statusBarController: StatusBarController!
    private var bubbleController: FloatingBubbleController!
    private var quickPanelController: QuickPanelController!
    private var settingsController: SettingsWindowController!
    private lazy var screenshotController = ScreenshotWindowController(settings: settings)
    private var cancellables: Set<AnyCancellable> = []
    nonisolated(unsafe) private var screenObserver: NSObjectProtocol?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        terminateDuplicateInstances()
        setupMainMenu()

        statusBarController = StatusBarController(settings: settings)
        bubbleController = FloatingBubbleController(settings: settings)
        quickPanelController = QuickPanelController(settings: settings, history: history, updater: updater)
        settingsController = SettingsWindowController(
            settings: settings,
            permissions: permissions,
            updater: updater,
            onHotKeysChanged: { [weak self] in
                self?.registerHotKeys()
            }
        )

        wireCallbacks()
        observeSettings()
        registerHotKeys()

        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        selectionMonitor.isSuppressed = { [weak self] in
            (self?.bubbleController.isActivelyDragging ?? false) || (self?.quickPanelController.isVisible ?? false)
        }
        selectionMonitor.isSmartConverterEnabled = { [weak self] in
            self?.settings.isBuiltInExtensionEnabled(.smartConverter) ?? false
        }
        selectionMonitor.onTextSelected = { [weak self] point, text, app, isEditable in
            guard let self else { return }
            self.quickPanelController.showPopupNearPoint(
                at: point,
                selectedText: text,
                targetApp: app,
                isReplaceable: isEditable,
                scopes: CapturedTextScopes(sentence: text, activeScope: .sentence),
                takesFocus: false,
                autoStart: false
            )
        }
        selectionMonitor.setEnabled(settings.autoPopupOnTextSelection)
        Task.detached(priority: .background) {
            await ModelCatalogStore.shared.refreshIfNeeded()
        }
        settings.launchAtLogin = LaunchAtLoginService.isEnabled()

        if settings.autoCheckUpdates {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                self?.updater.checkForUpdates(silent: true)
            }
        }
        // The app stays open for days, so look again once a day.
        Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.settings.autoCheckUpdates else { return }
                self.updater.checkForUpdates(silent: true)
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.bubbleController.positionAtSavedEdge(animated: false)
            }
        }

        let defaults = UserDefaults(suiteName: "com.ritalai.macos") ?? .standard
        if defaults.bool(forKey: "aura.reopenSettingsAfterRestart") {
            defaults.removeObject(forKey: "aura.reopenSettingsAfterRestart")
            bubbleController.setVisible(settings.showFloatingBubble)
            settingsController.show(tab: 3)
        } else {
            bubbleController.setVisible(settings.showFloatingBubble)
            quickPanelController.showFullPanel(targetApp: nil)
        }
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.showFloatingBubble = true
        bubbleController.setVisible(true)
        quickPanelController.showFullPanel(targetApp: nil)
        return true
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    private func terminateDuplicateInstances() {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.ritalai.macos"
        let currentPID = NSRunningApplication.current.processIdentifier
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) where app.processIdentifier != currentPID {
            app.terminate()
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "RitalAI")
        appMenu.addItem(withTitle: settings.l10n.settings, action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: settings.l10n.quit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func openSettingsFromMenu() {
        settingsController.show()
    }

    private func wireCallbacks() {
        statusBarController.onOpenQuickPanel = { [weak self] in
            self?.openQuickPanelAtCursor()
        }
        statusBarController.onCircleToSearch = { [weak self] in
            self?.startScreenshot()
        }
        statusBarController.onToggleBubble = { [weak self] in
            guard let self else { return }
            self.settings.showFloatingBubble.toggle()
        }
        statusBarController.onOpenSettings = { [weak self] in
            self?.settingsController.show()
        }
        statusBarController.onToggleLaunchAtLogin = { [weak self] in
            guard let self else { return }
            let next = !self.settings.launchAtLogin
            self.settings.launchAtLogin = LaunchAtLoginService.setEnabled(next)
            self.statusBarController.rebuildMenu()
        }
        statusBarController.onCheckUpdates = { [weak self] in
            self?.settingsController.show(tab: 3)
            self?.updater.checkForUpdates(silent: false)
        }
        statusBarController.onQuit = {
            NSApp.terminate(nil)
        }

        bubbleController.onBubbleClicked = { [weak self] bubbleFrame in
            self?.openQuickPanelBesideBubble(bubbleFrame: bubbleFrame)
        }
        bubbleController.onBubbleDroppedOnText = { [weak self] dropPoint, preDragSelection, preDragApp, hoveredTarget in
            self?.handleBubbleDroppedOnText(
                dropPoint: dropPoint,
                preDragSelection: preDragSelection,
                preDragApp: preDragApp,
                hoveredTarget: hoveredTarget
            )
        }
        bubbleController.onOpenMenu = { [weak self] bubbleFrame in
            guard let self else { return }
            if self.quickPanelController.isVisible { self.quickPanelController.dismiss() }
            self.openQuickPanelBesideBubble(bubbleFrame: bubbleFrame)
        }
        bubbleController.onCircleToSearch = { [weak self] in
            self?.startScreenshot()
        }
        bubbleController.onOpenSettings = { [weak self] in
            self?.settingsController.show()
        }
        bubbleController.onOpenApp = { [weak self] in
            let front = NSWorkspace.shared.frontmostApplication
            self?.quickPanelController.showFullPanel(
                targetApp: front?.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : front
            )
        }
        bubbleController.onHideBubble = { [weak self] in
            self?.settings.showFloatingBubble = false
        }
        bubbleController.onQuit = {
            NSApp.terminate(nil)
        }

        quickPanelController.isPointInBubble = { [weak self] pt in
            self?.bubbleController.frame.contains(pt) ?? false
        }
        quickPanelController.onBubbleSuppressedChanged = { [weak self] suppressed, isBar in
            self?.bubbleController.setSuppressedByPopup(suppressed, isBar: isBar)
        }
        quickPanelController.onRequestCircleToSearch = { [weak self] in
            self?.startScreenshot()
        }
        quickPanelController.onRequestOpenSettings = { [weak self] in
            self?.settingsController.show(tab: 0)
        }
        quickPanelController.onRequestOpenSettingsHome = { [weak self] in
            self?.settingsController.show()
        }
        quickPanelController.onRequestAccessibility = { [weak self] in
            self?.permissions.requestAccessibility()
            self?.permissions.openAccessibilitySettings()
        }

        screenshotController.onNewScreenshot = { [weak self] in
            self?.startScreenshot()
        }
        screenshotController.onTranslate = { [weak self] text, point in
            guard let self else { return }
            self.quickPanelController.showPopupNearPoint(
                at: point,
                selectedText: text,
                targetApp: nil,
                isReplaceable: false,
                takesFocus: false,
                autoStart: false
            )
            self.quickPanelController.runImmediateTranslation()
        }
        screenshotController.onAsk = { [weak self] region in
            self?.quickPanelController.showWithCapturedRegion(region, targetApp: nil)
        }

        hotKeyManager.onQuickPanelTriggered = { [weak self] in
            self?.openQuickPanelAtCursor()
        }
        hotKeyManager.onScreenCaptureTriggered = { [weak self] in
            self?.startScreenshot()
        }
    }

    private func observeSettings() {
        settings.$showFloatingBubble
            .receive(on: DispatchQueue.main)
            .sink { [weak self] visible in
                self?.bubbleController.setVisible(visible)
                self?.statusBarController.rebuildMenu()
            }
            .store(in: &cancellables)

        settings.$uiLanguage
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.setupMainMenu()
                self?.statusBarController.rebuildMenu()
            }
            .store(in: &cancellables)

        settings.$launchAtLogin
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.statusBarController.rebuildMenu()
            }
            .store(in: &cancellables)

        settings.$autoPopupOnTextSelection
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                self?.selectionMonitor.setEnabled(enabled)
            }
            .store(in: &cancellables)

        updater.$pendingRelease
            .receive(on: DispatchQueue.main)
            .sink { [weak self] release in
                self?.statusBarController.availableUpdateVersion = release?.version
                self?.statusBarController.rebuildMenu()
            }
            .store(in: &cancellables)
    }

    @objc public func translateSelectionFromService(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let raw = pboard.string(forType: .string) else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let frontApp = NSWorkspace.shared.frontmostApplication
        let targetApp = (frontApp?.bundleIdentifier == Bundle.main.bundleIdentifier) ? nil : frontApp
        let cursor = NSEvent.mouseLocation
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.quickPanelController.showPopupNearPoint(
                at: cursor,
                selectedText: trimmed,
                targetApp: targetApp,
                isReplaceable: true,
                takesFocus: false
            )
            self.quickPanelController.runImmediateTranslation()
        }
    }

    private func registerHotKeys() {
        let result = hotKeyManager.register(
            quickPanel: settings.quickPanelHotKey,
            screenCapture: settings.captureHotKey
        )
        settingsController?.applyHotKeyRegistrationResult(result)
        if !result.allSucceeded {
            NSLog("RitalAI: HotKey registration conflict (quickPanel=%@, screenCapture=%@)",
                  result.quickPanelRegistered ? "ok" : "conflict",
                  result.screenCaptureRegistered ? "ok" : "conflict")
        }
    }

    private func openQuickPanelAtCursor() {
        let cursor = NSEvent.mouseLocation
        let frontApp = NSWorkspace.shared.frontmostApplication
        let targetApp = (frontApp?.bundleIdentifier == Bundle.main.bundleIdentifier) ? nil : frontApp
        let axSnapshot = TextSelectionService.captureSelectedTextAXOnly(for: targetApp)
        if let axText = axSnapshot.text {
            quickPanelController.showPopupNearPoint(
                at: cursor,
                selectedText: axText,
                targetApp: targetApp,
                isReplaceable: axSnapshot.isEditable,
                takesFocus: false
            )
            return
        }
        Task { @MainActor in
            let selected = await TextSelectionService.captureSelectedText()
            self.quickPanelController.showPopupNearPoint(
                at: cursor,
                selectedText: selected,
                targetApp: targetApp,
                isReplaceable: axSnapshot.isEditable,
                takesFocus: false
            )
        }
    }

    private func handleBubbleDroppedOnText(
        dropPoint: CGPoint,
        preDragSelection: String?,
        preDragApp: NSRunningApplication?,
        hoveredTarget: HoveredTextTarget?
    ) {
        Task { @MainActor in
            let cleanPreDrag = preDragSelection?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !cleanPreDrag.isEmpty {
                let sameApp = hoveredTarget?.app?.processIdentifier == preDragApp?.processIdentifier
                let matchesHover = hoveredTarget != nil
                    ? (sameApp && hoveredTarget!.text.localizedCaseInsensitiveContains(cleanPreDrag))
                    : false
                if matchesHover {
                    self.bubbleController.restoreAfterDrop()
                    self.quickPanelController.showPopupNearPoint(
                        at: dropPoint,
                        selectedText: cleanPreDrag,
                        targetApp: preDragApp ?? hoveredTarget?.app,
                        isReplaceable: hoveredTarget?.isEditable ?? true,
                        isDrop: true,
                        notice: nil,
                        scopes: CapturedTextScopes(sentence: cleanPreDrag, activeScope: .sentence),
                        takesFocus: false,
                        target: hoveredTarget?.cocoaFrame
                    )
                    return
                }
            }

            if let hovered = hoveredTarget,
               !hovered.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if !hovered.isFromOCR {
                    TextSelectionService.applySelection(for: hovered)
                }
                self.bubbleController.restoreAfterDrop()
                self.quickPanelController.showPopupNearPoint(
                    at: dropPoint,
                    selectedText: hovered.text,
                    targetApp: hovered.app ?? preDragApp,
                    isReplaceable: hovered.isEditable,
                    isDrop: true,
                    notice: nil,
                    scopes: hovered.scopes,
                    takesFocus: false,
                    target: hovered.cocoaFrame
                )
                return
            }

            let result = await TextSelectionService.selectAndCaptureText(
                at: dropPoint,
                preDragSelection: preDragSelection,
                preDragApp: preDragApp
            )
            if case .noTextAtPoint = result.status {
                self.bubbleController.dockAfterDrop(at: dropPoint)
                return
            }
            self.bubbleController.restoreAfterDrop()

            let notice: String?
            switch result.status {
            case .found:
                notice = nil
            case .foundViaOCR:
                notice = self.settings.l10n.ocrCapturedNotice
            case .accessibilityNotGranted:
                notice = nil
            case .noTextAtPoint:
                notice = nil
            }

            self.quickPanelController.showPopupNearPoint(
                at: dropPoint,
                selectedText: result.text,
                targetApp: result.targetApp,
                isReplaceable: result.isReplaceable,
                isDrop: true,
                notice: notice,
                needsAccessibility: result.status == .accessibilityNotGranted,
                takesFocus: false
            )
        }
    }

    private func openQuickPanelBesideBubble(bubbleFrame: NSRect) {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let targetApp = (frontApp?.bundleIdentifier == Bundle.main.bundleIdentifier) ? nil : frontApp
        let snapshot = TextSelectionService.captureSelectedTextAXOnly(for: targetApp)
        quickPanelController.showAskBar(
            bubbleFrame: bubbleFrame,
            selectedText: snapshot.text,
            targetApp: targetApp,
            isReplaceable: snapshot.isEditable
        )
    }

    private func startScreenshot() {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let targetApp = (frontApp?.bundleIdentifier == Bundle.main.bundleIdentifier) ? nil : frontApp
        let showError: (String) -> Void = { [weak self] message in
            guard let self else { return }
            // Showing the panel starts a new session, so the error goes in afterwards.
            self.quickPanelController.showPopupNearPoint(
                at: NSEvent.mouseLocation,
                selectedText: nil,
                targetApp: targetApp,
                isReplaceable: false,
                takesFocus: false
            )
            self.quickPanelController.state.errorMessage = message
        }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            showError(settings.l10n.screenPermissionNeeded)
            return
        }
        if quickPanelController.isVisible { quickPanelController.dismiss() }
        screenshotController.hide()
        Task { @MainActor [weak self] in
            // Our own windows leave the screen first.
            try? await Task.sleep(nanoseconds: 180_000_000)
            do {
                guard let image = try await ScreenshotService.pick() else {
                    self?.screenshotController.restore()
                    return
                }
                self?.screenshotController.show(image)
            } catch {
                showError(error.localizedDescription)
            }
        }
    }
}
