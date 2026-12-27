import AppKit
import ApplicationServices
import Foundation
import RitalAICore

@MainActor
public final class TextSelectionMonitor {
    nonisolated(unsafe) private var downMonitor: Any?
    nonisolated(unsafe) private var upMonitor: Any?
    private var mouseDownPoint: CGPoint = .zero
    private var mouseDownSelection: String?
    private var mouseDownGeneration: UInt64 = 0
    nonisolated(unsafe) private var debounceTask: Task<Void, Never>?

    private var lastTriggeredText: String = ""
    private var lastTriggeredPoint: CGPoint = .zero
    private var lastTriggeredTime: CFAbsoluteTime = 0

    public var isSuppressed: (() -> Bool)?
    public var isSmartConverterEnabled: (() -> Bool)?
    public var onTextSelected: ((CGPoint, String, NSRunningApplication?, Bool) -> Void)?

    public init() {}

    deinit {
        debounceTask?.cancel()
        if let downMonitor {
            NSEvent.removeMonitor(downMonitor)
        }
        if let upMonitor {
            NSEvent.removeMonitor(upMonitor)
        }
    }

    public func setEnabled(_ enabled: Bool) {
        if enabled {
            installMonitors()
        } else {
            removeMonitors()
        }
    }

    public func resetSuppression() {
        lastTriggeredTime = 0
        lastTriggeredText = ""
    }

    private func installMonitors() {
        guard downMonitor == nil, upMonitor == nil else { return }

        downMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.mouseDownPoint = NSEvent.mouseLocation
                self.mouseDownSelection = nil
                self.mouseDownGeneration &+= 1
                let gen = self.mouseDownGeneration
                self.debounceTask?.cancel()
                self.debounceTask = nil

                guard AXIsProcessTrusted(), !TextSelectionService.isSecureInputActive() else { return }
                let snap = await Task.detached(priority: .userInitiated) {
                    TextSelectionService.readFocusedSelectionSnapshotBackground()
                }.value
                guard self.mouseDownGeneration == gen, !snap.isSensitive else { return }
                self.mouseDownSelection = snap.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        upMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] event in
            let clickCount = event.clickCount
            let upPoint = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.handleMouseUp(at: upPoint, clickCount: clickCount)
            }
        }
    }

    private func removeMonitors() {
        debounceTask?.cancel()
        debounceTask = nil
        if let downMonitor {
            NSEvent.removeMonitor(downMonitor)
            self.downMonitor = nil
        }
        if let upMonitor {
            NSEvent.removeMonitor(upMonitor)
            self.upMonitor = nil
        }
    }

    private func handleMouseUp(at upPoint: CGPoint, clickCount: Int) {
        guard AXIsProcessTrusted(), !TextSelectionService.isSecureInputActive() else { return }
        if isSuppressed?() ?? false { return }

        let frontApp = NSWorkspace.shared.frontmostApplication
        if frontApp?.bundleIdentifier == Bundle.main.bundleIdentifier {
            return
        }
        if NSApp.windows.contains(where: { $0.isVisible && $0.frame.contains(upPoint) }) {
            return
        }

        let dragDist = hypot(upPoint.x - mouseDownPoint.x, upPoint.y - mouseDownPoint.y)
        guard dragDist >= 10 || clickCount >= 2 else { return }

        let initialSelection = mouseDownSelection
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self, !Task.isCancelled else { return }
            guard !(self.isSuppressed?() ?? false), !TextSelectionService.isSecureInputActive() else { return }

            let snap = await Task.detached(priority: .userInitiated) {
                TextSelectionService.readFocusedSelectionSnapshotBackground()
            }.value
            guard !Task.isCancelled, !snap.isSensitive, let raw = snap.text else { return }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            // Allow meaningful text or Smart Converter patterns (when enabled) while rejecting bare numbers/dates/phones.
            let smartEnabled = self.isSmartConverterEnabled?() ?? false
            guard SelectionTextPolicy.shouldTriggerAutoPopup(trimmed, smartConverterEnabled: smartEnabled) else { return }

            // Require an actual selection change on drag (prevents triggering on scrollbar/titlebar drags).
            if clickCount < 2, let initialSelection, trimmed == initialSelection {
                return
            }

            let now = CFAbsoluteTimeGetCurrent()
            if trimmed == self.lastTriggeredText,
               (now - self.lastTriggeredTime) < 0.9,
               hypot(upPoint.x - self.lastTriggeredPoint.x, upPoint.y - self.lastTriggeredPoint.y) < 40 {
                return
            }

            self.lastTriggeredText = trimmed
            self.lastTriggeredPoint = upPoint
            self.lastTriggeredTime = now
            self.onTextSelected?(upPoint, trimmed, frontApp, snap.isEditable)
        }
    }
}
