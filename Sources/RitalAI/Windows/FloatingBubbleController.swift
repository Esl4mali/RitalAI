import AppKit
import Combine
import RitalAICore
import SwiftUI

public final class FloatingBubblePanel: NSPanel {
    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }
}

extension Notification.Name {
    /// The settings page moved the icon; dragging it doesn't post this.
    static let floatingIconPlaceChanged = Notification.Name("ritalFloatingIconPlaceChanged")
}

@MainActor
public final class FloatingBubbleController {
    private let settings: SettingsStore
    private let viewModel = FloatingBubbleViewModel()
    private let hoverHighlight = HoverHighlightOverlayController()
    private let panel: FloatingBubblePanel
    private let panelSize = CGSize(width: 48, height: 48)

    private var preDragSelection: String?
    private var preDragApp: NSRunningApplication?
    private var lastProbeTimestamp: TimeInterval = 0
    private var lastValidHoverTime: CFAbsoluteTime = 0
    private var activeDragScope: TextScope = .paragraph
    nonisolated(unsafe) private var hoverProbeTask: Task<Void, Never>?
    nonisolated(unsafe) private var dwellOCRTask: Task<Void, Never>?
    nonisolated(unsafe) private var sleepTimerTask: Task<Void, Never>?
    private var lastDwellPoint: CGPoint = .zero
    private var currentHoveredTarget: HoveredTextTarget?
    private var suppressedByPopup = false
    private let dismissZone = DismissZoneController()
    private var isOverDismiss = false
    private var cancellables: Set<AnyCancellable> = []
    nonisolated(unsafe) private var landTask: Task<Void, Never>?
    private var restingAlpha: CGFloat { CGFloat(settings.uiOpacity) }
    private var suppressGeneration = 0
    private var dockedDisplayID: CGDirectDisplayID?
    private weak var interactionView: BubbleInteractionView?
    nonisolated(unsafe) private var resignActiveObserver: NSObjectProtocol?
    nonisolated(unsafe) private var screenParametersObserver: NSObjectProtocol?

    public var onBubbleClicked: ((NSRect) -> Void)?
    public var onBubbleDroppedOnText: ((CGPoint, String?, NSRunningApplication?, HoveredTextTarget?) -> Void)?
    public var onCircleToSearch: (() -> Void)?
    public var onOpenSettings: (() -> Void)?
    public var onOpenApp: (() -> Void)?
    /// Always shows the menu, unlike a click, which also closes it.
    public var onOpenMenu: ((NSRect) -> Void)?
    public var onHideBubble: (() -> Void)?
    public var onQuit: (() -> Void)?

    public var isActivelyDragging: Bool { viewModel.isTargetingText }

    public init(settings: SettingsStore) {
        self.settings = settings

        let initialRect = NSRect(origin: .zero, size: panelSize)
        self.panel = FloatingBubblePanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false

        let container = BubbleInteractionView(
            frame: NSRect(origin: .zero, size: panelSize),
            onDragBegan: { [weak self] in
                self?.wakeFromSleep()
                self?.capturePreDragContext()
                self?.showDismissZone()
            },
            onDragged: { [weak self] delta in
                self?.moveBubble(by: delta)
            },
            onDragEnded: { [weak self] in
                self?.handleDragEnded()
                self?.scheduleSleepTimer()
            },
            onClicked: { [weak self] in
                guard let self else { return }
                self.wakeFromSleep()
                self.watchForDoubleClick()
                self.onBubbleClicked?(self.panel.frame)
            },
            onPressBegan: { [weak self] in
                self?.wakeFromSleep()
            },
            onScrollGranularity: { [weak self] deltaY in
                self?.cycleDragScope(deltaY: deltaY)
            },
            onHoverChanged: { [weak self] hovering in
                guard let self, self.viewModel.isHovering != hovering else { return }
                self.viewModel.isHovering = hovering
                if hovering {
                    self.wakeFromSleep()
                } else {
                    self.scheduleSleepTimer()
                }
            },
            isCollapsedProvider: { [weak self] in
                self?.viewModel.isCollapsed ?? false
            },
            edgeProvider: { [weak self] in
                self?.settings.bubbleEdge ?? .right
            },
            menuProvider: { [weak self] in
                self?.buildContextMenu()
            },
            accessibilityLabelProvider: { [weak self] in
                self?.settings.l10n.openQuickPanel ?? "RitalAI"
            },
            accessibilityHelpProvider: { [weak self] in
                self?.settings.l10n.dragToSelectLabel ?? "Click to open quick actions or drag onto text"
            }
        )

        let hosting = NSHostingView(rootView: FloatingBubbleView(settings: settings, viewModel: viewModel))
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        container.layer?.masksToBounds = false
        container.addSubview(hosting)

        panel.contentView = container
        self.interactionView = container
        positionAtSavedEdge(animated: false)
        panel.alphaValue = restingAlpha

        // Publishers fire before the value is stored, so use the one they hand over.
        settings.$uiOpacity.dropFirst().sink { [weak self] value in
            self?.panel.alphaValue = CGFloat(value)
        }.store(in: &cancellables)
        settings.$hideBubbleWhenIdle.dropFirst().sink { [weak self] hide in
            guard let self else { return }
            self.wakeFromSleep()
            if hide { self.scheduleSleepTimer(force: true) }
        }.store(in: &cancellables)

        NotificationCenter.default.publisher(for: .floatingIconPlaceChanged).sink { [weak self] _ in
            self?.wakeFromSleep()
            self?.positionAtSavedEdge(animated: false)
        }.store(in: &cancellables)

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.cancelActiveDragIfNeeded()
            }
        }
        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.cancelActiveDragIfNeeded()
            }
        }
    }

    deinit {
        hoverProbeTask?.cancel()
        dwellOCRTask?.cancel()
        sleepTimerTask?.cancel()
        landTask?.cancel()
        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
        }
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
        }
    }

    private func wakeFromSleep() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        if viewModel.isSleeping {
            viewModel.isSleeping = false
        }
    }

    /// The small hop when the icon is put down or comes back.
    private func land() {
        landTask?.cancel()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            viewModel.landStart = nil
            return
        }
        viewModel.landStart = Date()
        let seconds = settings.motionSeconds
        landTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.viewModel.landStart = nil
        }
    }

    private func showDismissZone() {
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
            dismissZone.show(on: screen)
        }
    }

    private func scheduleSleepTimer(force: Bool = false) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        guard force || settings.hideBubbleWhenIdle else { return }
        guard !viewModel.isHovering && !viewModel.isTargetingText && !suppressedByPopup else { return }
        sleepTimerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard let self, !Task.isCancelled else { return }
            guard !self.viewModel.isHovering && !self.viewModel.isTargetingText && !self.suppressedByPopup else { return }
            self.viewModel.isSleeping = true
        }
    }

    public func cancelActiveDragIfNeeded() {
        let wasDragging = viewModel.isTargetingText || viewModel.hasLockedTarget || currentHoveredTarget != nil || (interactionView?.isDragging ?? false)
        hoverProbeTask?.cancel()
        hoverProbeTask = nil
        dwellOCRTask?.cancel()
        dwellOCRTask = nil
        interactionView?.resetDragState()
        dismissZone.hide()
        isOverDismiss = false
        viewModel.isTargetingText = false
        viewModel.hasLockedTarget = false
        viewModel.isHovering = false
        activeDragScope = .paragraph
        currentHoveredTarget = nil
        preDragSelection = nil
        preDragApp = nil
        hoverHighlight.hide()
        if wasDragging && settings.showFloatingBubble && !suppressedByPopup {
            positionAtSavedEdge(animated: false)
        }
        scheduleSleepTimer()
    }

    public func restoreAfterDrop() {
        positionAtSavedEdge(animated: false)
        if settings.showFloatingBubble && !suppressedByPopup {
            panel.alphaValue = restingAlpha
            panel.orderFrontRegardless()
            land()
            scheduleSleepTimer()
        }
        panel.ignoresMouseEvents = suppressedByPopup
    }

    /// A drop with no text under it: the icon stays at the edge nearest to `point`.
    public func dockAfterDrop(at point: CGPoint) {
        guard settings.showFloatingBubble, !suppressedByPopup else { return }
        panel.setFrameOrigin(CGPoint(x: point.x - panelSize.width / 2, y: point.y - panelSize.height / 2))
        panel.alphaValue = restingAlpha
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
        snapToNearestEdge(animated: true)
        land()
        scheduleSleepTimer()
    }

    public var frame: NSRect { panel.frame }

    public func setVisible(_ visible: Bool) {
        if visible {
            guard !suppressedByPopup else { return }
            positionAtSavedEdge(animated: false)
            panel.alphaValue = restingAlpha
            panel.ignoresMouseEvents = false
            panel.orderFrontRegardless()
            scheduleSleepTimer()
        } else {
            suppressGeneration += 1
            panel.orderOut(nil)
            panel.alphaValue = 1.0
        }
    }

    /// The bar starts as the icon and folds back into it, so the icon swaps with it without a motion of its own.
    public func setSuppressedByPopup(_ suppressed: Bool, isBar: Bool = false) {
        guard suppressedByPopup != suppressed else { return }
        suppressedByPopup = suppressed
        suppressGeneration += 1
        let gen = suppressGeneration
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if suppressed {
            sleepTimerTask?.cancel()
            sleepTimerTask = nil
            viewModel.isHovering = false
            viewModel.isSleeping = false
            panel.ignoresMouseEvents = true
            positionAtSavedEdge(animated: false)
            if isBar || reduceMotion || !panel.isVisible {
                panel.orderOut(nil)
                panel.alphaValue = 1.0
            } else {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.12
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 0
                }, completionHandler: { [weak self] in
                    Task { @MainActor in
                        guard let self, self.suppressGeneration == gen, self.suppressedByPopup else { return }
                        self.panel.orderOut(nil)
                        self.panel.alphaValue = 1.0
                    }
                })
            }
        } else if settings.showFloatingBubble {
            positionAtSavedEdge(animated: false)
            panel.ignoresMouseEvents = false
            panel.alphaValue = restingAlpha
            panel.orderFrontRegardless()
            if !isBar { land() }
            scheduleSleepTimer()
        }
    }

    private static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return CGDirectDisplayID(num.uint32Value)
    }

    private func resolvedDockedScreen() -> NSScreen? {
        if let dockedDisplayID,
           let matched = NSScreen.screens.first(where: { Self.displayID(for: $0) == dockedDisplayID }) {
            return matched
        }
        let fallback = NSScreen.main ?? NSScreen.screens.first
        if let fallback {
            dockedDisplayID = Self.displayID(for: fallback)
        }
        return fallback
    }

    public func positionAtSavedEdge(animated: Bool) {
        let screen = resolvedDockedScreen()
        guard let visible = screen?.visibleFrame else { return }

        let x = settings.bubbleEdge == .right
            ? visible.maxX - panelSize.width
            : visible.minX
        let minY = visible.minY + 12
        let maxY = max(minY, visible.maxY - panelSize.height - 12)
        let ratio = min(max(settings.bubbleVerticalRatio, 0.12), 0.88)
        let y = minY + (maxY - minY) * CGFloat(ratio)

        let target = NSRect(origin: CGPoint(x: x, y: y), size: panelSize)
        let shouldAnimate = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
        if shouldAnimate {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.18, 0.9, 0.3, 1.0)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            // Through the animator too, so a snap still running cannot leave the icon mid screen.
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0
                panel.animator().setFrame(target, display: true)
            }
            panel.setFrame(target, display: true)
        }
    }

    private func capturePreDragContext() {
        let frontApp = NSWorkspace.shared.frontmostApplication
        preDragApp = (frontApp?.bundleIdentifier == Bundle.main.bundleIdentifier) ? nil : frontApp
        preDragSelection = TextSelectionService.readSelectedTextViaAccessibility()
        activeDragScope = .paragraph
        lastValidHoverTime = 0
        viewModel.hasLockedTarget = false
    }

    private func cycleDragScope(deltaY: CGFloat) {
        guard abs(deltaY) > 0.2 else { return }
        let ordered: [TextScope] = [.word, .sentence, .paragraph]
        guard let idx = ordered.firstIndex(of: activeDragScope) else { return }
        let nextIdx = deltaY > 0 ? min(ordered.count - 1, idx + 1) : max(0, idx - 1)
        if nextIdx != idx {
            activeDragScope = ordered[nextIdx]
            lastProbeTimestamp = 0
            probeAtCurrentCursor(force: true)
        }
    }

    private func effectiveScopeForCurrentModifiers() -> TextScope {
        let flags = NSEvent.modifierFlags
        if flags.contains(.option) { return .word }
        return activeDragScope
    }

    private var iconNSColor: NSColor {
        let rgb = settings.effectiveIconRGB
        return NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
    }

    private func probeAtCurrentCursor(force: Bool = false) {
        let mouseLoc = NSEvent.mouseLocation
        let now = CFAbsoluteTimeGetCurrent()
        if !force && now - lastProbeTimestamp < 0.055 { return }
        lastProbeTimestamp = now

        let scope = effectiveScopeForCurrentModifiers()
        let primaryHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 0
        let screenSize = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) })?.frame.size
            ?? NSScreen.main?.frame.size
            ?? CGSize(width: 1440, height: 900)

        hoverProbeTask?.cancel()
        hoverProbeTask = Task { @MainActor [weak self] in
            let target = await Task.detached(priority: .userInitiated) {
                TextSelectionService.probeTextElementBackground(
                    at: mouseLoc,
                    preferredScope: scope,
                    primaryHeight: primaryHeight,
                    screenSize: screenSize
                )
            }.value
            guard let self, !Task.isCancelled, self.viewModel.isTargetingText else { return }
            let resolvedNow = CFAbsoluteTimeGetCurrent()

            if let target {
                self.dwellOCRTask?.cancel()
                self.dwellOCRTask = nil
                let wasLocked = self.viewModel.hasLockedTarget
                self.currentHoveredTarget = target
                self.lastValidHoverTime = resolvedNow
                self.viewModel.hasLockedTarget = true
                if !wasLocked {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                }
                self.hoverHighlight.show(
                    cocoaRect: target.cocoaFrame,
                    previewText: target.text,
                    scopeLabel: self.settings.l10n.title(for: target.scopes.activeScope),
                    accentColor: self.iconNSColor
                )
                return
            }

            // Sticky 140ms tolerance so highlight doesn't flicker between lines
            if self.currentHoveredTarget != nil && (resolvedNow - self.lastValidHoverTime) < 0.14 {
                return
            }

            self.currentHoveredTarget = nil
            self.viewModel.hasLockedTarget = false
            self.hoverHighlight.hide()

            // Dwell Live OCR when hovering steadily on non-AX surfaces (PDF/image/Figma)
            if hypot(mouseLoc.x - self.lastDwellPoint.x, mouseLoc.y - self.lastDwellPoint.y) > 6 || self.dwellOCRTask == nil {
                self.lastDwellPoint = mouseLoc
                self.dwellOCRTask?.cancel()
                self.dwellOCRTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 220_000_000)
                    guard let self, !Task.isCancelled, self.viewModel.isTargetingText else { return }
                    let pointNow = NSEvent.mouseLocation
                    guard hypot(pointNow.x - mouseLoc.x, pointNow.y - mouseLoc.y) <= 8 else { return }
                    if let ocrTarget = await TextSelectionService.probeTextViaLiveOCR(at: pointNow) {
                        guard !Task.isCancelled, self.viewModel.isTargetingText else { return }
                        let wasLocked = self.viewModel.hasLockedTarget
                        self.currentHoveredTarget = ocrTarget
                        self.lastValidHoverTime = CFAbsoluteTimeGetCurrent()
                        self.viewModel.hasLockedTarget = true
                        if !wasLocked {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                        }
                        self.hoverHighlight.show(
                            cocoaRect: ocrTarget.cocoaFrame,
                            previewText: ocrTarget.text,
                            scopeLabel: self.settings.l10n.scopeOCR,
                            accentColor: self.iconNSColor
                        )
                    }
                }
            }
        }
    }

    private func moveBubble(by delta: CGSize) {
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) }) ?? NSScreen.main ?? NSScreen.screens.first
        let isTargeting: Bool
        isOverDismiss = dismissZone.hover(mouseLoc)
        if let visible = screen?.visibleFrame, !isOverDismiss {
            isTargeting = settings.dragBubbleToSelectText && !GeometryMath.isPointInEdgeDockZone(mouseLoc, screenVisibleFrame: visible)
        } else {
            isTargeting = false
        }
        viewModel.isTargetingText = isTargeting

        if isTargeting {
            let offsetOrigin = CGPoint(x: mouseLoc.x + 8, y: mouseLoc.y - panelSize.height + 4)
            panel.setFrameOrigin(offsetOrigin)
            probeAtCurrentCursor()
        } else {
            hoverProbeTask?.cancel()
            hoverProbeTask = nil
            dwellOCRTask?.cancel()
            dwellOCRTask = nil
            currentHoveredTarget = nil
            viewModel.hasLockedTarget = false
            hoverHighlight.hide()
            var origin = panel.frame.origin
            origin.x += delta.width
            origin.y += delta.height
            panel.setFrameOrigin(origin)
        }
    }

    private func handleDragEnded() {
        hoverProbeTask?.cancel()
        hoverProbeTask = nil
        dwellOCRTask?.cancel()
        dwellOCRTask = nil
        viewModel.isTargetingText = false
        viewModel.hasLockedTarget = false
        activeDragScope = .paragraph
        hoverHighlight.hide()
        let lockedTarget = currentHoveredTarget
        currentHoveredTarget = nil

        let dropPoint = NSEvent.mouseLocation
        let dismissed = dismissZone.hover(dropPoint)
        dismissZone.hide()
        isOverDismiss = false
        if dismissed {
            preDragSelection = nil
            preDragApp = nil
            panel.orderOut(nil)
            onHideBubble?()
            return
        }
        let screen = NSScreen.screens.first(where: { $0.frame.contains(dropPoint) }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else {
            snapToNearestEdge(animated: true)
            return
        }

        if settings.dragBubbleToSelectText && !GeometryMath.isPointInEdgeDockZone(dropPoint, screenVisibleFrame: visible) {
            let capturedSelection = preDragSelection
            let capturedApp = preDragApp
            preDragSelection = nil
            preDragApp = nil

            panel.ignoresMouseEvents = true
            panel.orderOut(nil)

            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 45_000_000)
                self?.onBubbleDroppedOnText?(dropPoint, capturedSelection, capturedApp, lockedTarget)
            }
        } else {
            preDragSelection = nil
            preDragApp = nil
            snapToNearestEdge(animated: true)
            land()
        }
    }

    private func snapToNearestEdge(animated: Bool) {
        let midPoint = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(midPoint) }) ?? resolvedDockedScreen()
        guard let screen else { return }
        dockedDisplayID = Self.displayID(for: screen)
        let visible = screen.visibleFrame

        let edge = GeometryMath.snapBubbleEdge(bubbleMidX: panel.frame.midX, screenVisibleFrame: visible)
        settings.bubbleEdge = edge

        let minY = visible.minY + 12
        let maxY = max(minY, visible.maxY - panelSize.height - 12)
        let raw = (maxY > minY) ? Double((panel.frame.origin.y - minY) / (maxY - minY)) : 0.5
        let ratio = min(max(raw, 0.12), 0.88)
        settings.bubbleVerticalRatio = ratio
        let clampedY = minY + (maxY - minY) * CGFloat(ratio)

        let targetX = edge == .right ? visible.maxX - panelSize.width : visible.minX
        let target = NSRect(origin: CGPoint(x: targetX, y: clampedY), size: panelSize)

        let shouldAnimate = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
        if shouldAnimate {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.18, 0.9, 0.3, 1.0)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: true)
        }
    }

    private var doubleClickMonitor: Any?

    /// The first click already opened the menu, which covers the icon, so the second one is
    /// caught wherever it lands in the app and opens the app instead.
    private func watchForDoubleClick() {
        stopWatchingForDoubleClick()
        let icon = panel.frame
        let until = ProcessInfo.processInfo.systemUptime + NSEvent.doubleClickInterval
        doubleClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return event }
                self.stopWatchingForDoubleClick()
                guard event.timestamp <= until, icon.contains(NSEvent.mouseLocation) else { return event }
                self.onOpenApp?()
                return nil
            }
        }
    }

    private func stopWatchingForDoubleClick() {
        if let doubleClickMonitor { NSEvent.removeMonitor(doubleClickMonitor) }
        doubleClickMonitor = nil
    }

    private func buildContextMenu() -> NSMenu {
        let l10n = settings.l10n
        let menu = NSMenu()

        let appItem = NSMenuItem(title: l10n.openApp, action: #selector(MenuTarget.openApp), keyEquivalent: "")
        appItem.image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
        appItem.target = menuTarget
        menu.addItem(appItem)

        let openItem = NSMenuItem(title: l10n.mainMenu, action: #selector(MenuTarget.openMenu), keyEquivalent: "")
        openItem.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        openItem.target = menuTarget
        menu.addItem(openItem)

        let captureItem = NSMenuItem(title: l10n.circleToSearch, action: #selector(MenuTarget.capture), keyEquivalent: "")
        captureItem.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: nil)
        captureItem.target = menuTarget
        menu.addItem(captureItem)

        menu.addItem(.separator())

        let autoPopupItem = NSMenuItem(title: l10n.autoPopupOnSelectionLabel, action: #selector(MenuTarget.toggleAutoPopup), keyEquivalent: "")
        autoPopupItem.image = NSImage(systemSymbolName: "text.cursor", accessibilityDescription: nil)
        autoPopupItem.state = settings.autoPopupOnTextSelection ? .on : .off
        autoPopupItem.target = menuTarget
        menu.addItem(autoPopupItem)

        let settingsItem = NSMenuItem(title: l10n.settings, action: #selector(MenuTarget.openSettings), keyEquivalent: ",")
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        settingsItem.target = menuTarget
        menu.addItem(settingsItem)

        let hideItem = NSMenuItem(title: l10n.hideFloatingBubble, action: #selector(MenuTarget.hideBubble), keyEquivalent: "")
        hideItem.image = NSImage(systemSymbolName: "eye.slash", accessibilityDescription: nil)
        hideItem.target = menuTarget
        menu.addItem(hideItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: l10n.quit, action: #selector(MenuTarget.quitApp), keyEquivalent: "q")
        quitItem.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        quitItem.target = menuTarget
        menu.addItem(quitItem)
        return menu
    }

    private lazy var menuTarget = MenuTarget(controller: self)

    @MainActor
    private final class MenuTarget: NSObject {
        weak var controller: FloatingBubbleController?
        init(controller: FloatingBubbleController) { self.controller = controller }
        @objc func openMenu() {
            guard let controller else { return }
            controller.onOpenMenu?(controller.panel.frame)
        }
        @objc func openApp() { controller?.onOpenApp?() }
        @objc func capture() { controller?.onCircleToSearch?() }
        @objc func toggleAutoPopup() { controller?.settings.autoPopupOnTextSelection.toggle() }
        @objc func openSettings() { controller?.onOpenSettings?() }
        @objc func hideBubble() { controller?.onHideBubble?() }
        @objc func quitApp() { controller?.onQuit?() }
    }
}

private final class BubbleInteractionView: NSView {
    private let onDragBegan: () -> Void
    private let onDragged: (CGSize) -> Void
    private let onDragEnded: () -> Void
    private let onClicked: () -> Void
    private let onPressBegan: () -> Void
    private let onScrollGranularity: (CGFloat) -> Void
    private let onHoverChanged: (Bool) -> Void
    private let isCollapsedProvider: () -> Bool
    private let edgeProvider: () -> BubbleEdge
    private let menuProvider: () -> NSMenu?
    private let accessibilityLabelProvider: () -> String
    private let accessibilityHelpProvider: () -> String

    private var mouseDownScreenPoint: NSPoint = .zero
    private var lastScreenPoint: NSPoint = .zero
    private var didDrag = false
    /// A double click swallows the press, so its release must not count as a click.
    private var isPressed = false
    private var trackingArea: NSTrackingArea?

    var isDragging: Bool { didDrag }

    func resetDragState() {
        didDrag = false
    }

    init(
        frame: NSRect,
        onDragBegan: @escaping () -> Void,
        onDragged: @escaping (CGSize) -> Void,
        onDragEnded: @escaping () -> Void,
        onClicked: @escaping () -> Void,
        onPressBegan: @escaping () -> Void,
        onScrollGranularity: @escaping (CGFloat) -> Void,
        onHoverChanged: @escaping (Bool) -> Void,
        isCollapsedProvider: @escaping () -> Bool,
        edgeProvider: @escaping () -> BubbleEdge,
        menuProvider: @escaping () -> NSMenu?,
        accessibilityLabelProvider: @escaping () -> String,
        accessibilityHelpProvider: @escaping () -> String
    ) {
        self.onDragBegan = onDragBegan
        self.onDragged = onDragged
        self.onDragEnded = onDragEnded
        self.onClicked = onClicked
        self.onPressBegan = onPressBegan
        self.onScrollGranularity = onScrollGranularity
        self.onHoverChanged = onHoverChanged
        self.isCollapsedProvider = isCollapsedProvider
        self.edgeProvider = edgeProvider
        self.menuProvider = menuProvider
        self.accessibilityLabelProvider = accessibilityLabelProvider
        self.accessibilityHelpProvider = accessibilityHelpProvider
        super.init(frame: frame)
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { accessibilityLabelProvider() }
    override func accessibilityHelp() -> String? { accessibilityHelpProvider() }
    override func accessibilityPerformPress() -> Bool {
        onClicked()
        return true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        self.trackingArea = area
    }

    /// The part of the window the circle is drawn in: all of it, or the half left while tucked away.
    private func isOnIcon(_ local: NSPoint) -> Bool {
        guard hypot(local.x - bounds.midX, local.y - bounds.midY) <= bounds.width / 2
            || isCollapsedProvider() && bounds.contains(local) else { return false }
        guard isCollapsedProvider() else { return true }
        return edgeProvider() == .right ? local.x >= bounds.midX : local.x <= bounds.midX
    }

    override func mouseEntered(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if isOnIcon(local) {
            onHoverChanged(true)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        onHoverChanged(isOnIcon(local))
    }

    override func mouseExited(with event: NSEvent) {
        if !didDrag {
            onHoverChanged(false)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return isOnIcon(local) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownScreenPoint = NSEvent.mouseLocation
        lastScreenPoint = mouseDownScreenPoint
        didDrag = false
        isPressed = true
        onPressBegan()
    }

    override func mouseDragged(with event: NSEvent) {
        let current = NSEvent.mouseLocation
        let totalDist = hypot(current.x - mouseDownScreenPoint.x, current.y - mouseDownScreenPoint.y)
        if !didDrag && totalDist >= 5 {
            didDrag = true
            onDragBegan()
        }
        if didDrag {
            let delta = CGSize(width: current.x - lastScreenPoint.x, height: current.y - lastScreenPoint.y)
            lastScreenPoint = current
            onDragged(delta)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard isPressed else { return }
        isPressed = false
        let wasDrag = didDrag
        didDrag = false
        if wasDrag {
            onDragEnded()
        } else {
            onClicked()
        }
        if !isOnIcon(convert(event.locationInWindow, from: nil)) {
            onHoverChanged(false)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        if didDrag {
            onScrollGranularity(event.scrollingDeltaY)
        } else {
            super.scrollWheel(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = menuProvider() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}
