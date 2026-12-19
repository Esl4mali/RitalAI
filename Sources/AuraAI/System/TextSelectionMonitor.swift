import AppKit
import ApplicationServices
import Foundation

@MainActor
public final class TextSelectionMonitor {
    private var downMonitor: Any?
    private var upMonitor: Any?
    private var mouseDownPoint: CGPoint = .zero
    private var debounceTask: Task<Void, Never>?

    private var lastTriggeredText: String = ""
    private var lastTriggeredPoint: CGPoint = .zero
    private var lastTriggeredTime: CFAbsoluteTime = 0

    public var isSuppressed: (() -> Bool)?
    public var onTextSelected: ((CGPoint, String, NSRunningApplication?) -> Void)?

    public init() {}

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
                self.debounceTask?.cancel()
                self.debounceTask = nil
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
        guard AXIsProcessTrusted() else { return }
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

        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self, !Task.isCancelled else { return }
            guard !(self.isSuppressed?() ?? false) else { return }
            guard let raw = TextSelectionService.readSelectedTextViaAccessibility() else { return }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 && trimmed.count <= 4000 else { return }

            let now = CFAbsoluteTimeGetCurrent()
            if trimmed == self.lastTriggeredText,
               (now - self.lastTriggeredTime) < 2.0,
               hypot(upPoint.x - self.lastTriggeredPoint.x, upPoint.y - self.lastTriggeredPoint.y) < 40 {
                return
            }

            self.lastTriggeredText = trimmed
            self.lastTriggeredPoint = upPoint
            self.lastTriggeredTime = now
            self.onTextSelected?(upPoint, trimmed, frontApp)
        }
    }
}
