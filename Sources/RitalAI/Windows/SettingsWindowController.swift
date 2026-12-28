import AppKit
import Combine
import RitalAICore
import SwiftUI

@MainActor
public final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let settings: SettingsStore
    private let permissions: PermissionsManager
    private let updater: AppUpdaterManager
    private let onHotKeysChanged: () -> Void
    private let viewModel = SettingsViewModel()
    private var window: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    public init(
        settings: SettingsStore,
        permissions: PermissionsManager,
        updater: AppUpdaterManager,
        onHotKeysChanged: @escaping () -> Void
    ) {
        self.settings = settings
        self.permissions = permissions
        self.updater = updater
        self.onHotKeysChanged = onHotKeysChanged
        super.init()
        observeSettings()
    }

    private func observeSettings() {
        settings.$appearanceMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] mode in
                self?.window?.appearance = mode.nsAppearance
            }
            .store(in: &cancellables)

        settings.$uiLanguage
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, let window = self.window else { return }
                window.title = "RitalAI — \(self.settings.l10n.settings)"
            }
            .store(in: &cancellables)
    }

    public func show(tab: Int? = nil) {
        permissions.refresh()
        viewModel.apiKeyDraft = settings.apiKey(for: settings.selectedProvider)
        // Without a page asked for, settings open on the main one.
        viewModel.selectedTab = tab ?? -1

        if window == nil {
            let view = SettingsView(
                settings: settings,
                permissions: permissions,
                updater: updater,
                vm: viewModel,
                onHotKeysChanged: onHotKeysChanged
            )
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            win.minSize = NSSize(width: 460, height: 540)
            win.contentMinSize = NSSize(width: 460, height: 540)
            win.title = "RitalAI — \(settings.l10n.settings)"
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            win.isMovableByWindowBackground = true
            win.center()
            win.isReleasedWhenClosed = false
            win.delegate = self
            win.contentViewController = NSHostingController(rootView: view)
            self.window = win
        } else {
            window?.title = "RitalAI — \(settings.l10n.settings)"
        }
        window?.appearance = settings.appearanceMode.nsAppearance
        if viewModel.selectedTab == 3 {
            permissions.startPolling()
        }
        window?.orderFrontRegardless()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func applyHotKeyRegistrationResult(_ result: HotKeyManager.RegistrationResult) {
        viewModel.quickPanelHotKeyVM.registrationConflict = !result.quickPanelRegistered
        if result.quickPanelRegistered {
            viewModel.quickPanelHotKeyVM.conflictDisplayString = nil
        }
        viewModel.captureHotKeyVM.registrationConflict = !result.screenCaptureRegistered
        if result.screenCaptureRegistered {
            viewModel.captureHotKeyVM.conflictDisplayString = nil
        }
    }

    public func windowWillClose(_ notification: Notification) {
        permissions.stopPolling()
        viewModel.quickPanelHotKeyVM.stopRecording()
        viewModel.captureHotKeyVM.stopRecording()
        viewModel.cancelTest()
        viewModel.refreshModelsTask?.cancel()
        viewModel.refreshModelsTask = nil
        viewModel.isRefreshingModels = false
    }
}
