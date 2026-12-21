import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

@MainActor
public final class PermissionsManager: ObservableObject {
    @Published public private(set) var accessibilityGranted: Bool = false
    @Published public private(set) var screenRecordingGranted: Bool = false

    private var pollTimer: Timer?
    private var activeObserver: NSObjectProtocol?

    public init() {
        refresh()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    deinit {
        pollTimer?.invalidate()
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    public func refresh() {
        accessibilityGranted = AXIsProcessTrusted()
        screenRecordingGranted = CGPreflightScreenCaptureAccess()
    }

    public func startPolling() {
        stopPolling()
        refresh()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    public func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    public func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openAccessibilitySettings()
        refresh()
    }

    public func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        openScreenRecordingSettings()
        refresh()
    }

    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    public func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    public func relaunchApp() {
        UserDefaults(suiteName: "com.ritalai.macos")?.set(true, forKey: "aura.reopenSettingsAfterRestart")
        let pid = ProcessInfo.processInfo.processIdentifier
        let bundlePath = Bundle.main.bundlePath
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            "pid=$1; app=$2; i=0; while kill -0 \"$pid\" 2>/dev/null && [ $i -lt 30 ]; do sleep 0.1; i=$((i+1)); done; open \"$app\"",
            "_",
            "\(pid)",
            bundlePath
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        NSApp.terminate(nil)
    }
}
