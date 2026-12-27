import AppKit
import RitalAICore
import Foundation

@MainActor
public final class ScreenCaptureOverlayController {
    private var overlayWindows: [OverlayWindow] = []
    nonisolated(unsafe) private var keyMonitor: Any?
    nonisolated(unsafe) private var resignObserver: NSObjectProtocol?

    public init() {}

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
    }

    public func beginCapture(
        instructionText: String,
        onCaptured: @escaping (CapturedRegion) -> Void,
        onError: @escaping (String) -> Void
    ) {
        dismissOverlays()
        guard !TextSelectionService.isSecureInputActive() else {
            onError("Screen capture is disabled while secure input is active.")
            return
        }

        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        for screen in screens {
            let window = OverlayWindow(
                screen: screen,
                instructionText: instructionText,
                onComplete: { [weak self] globalCocoaRect in
                    guard let self else { return }
                    self.dismissOverlays()
                    let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 80_000_000) // 80ms so overlays disappear cleanly
                        do {
                            let region = try await ScreenCaptureService.capture(
                                cocoaRect: globalCocoaRect,
                                primaryScreenHeight: primaryHeight
                            )
                            onCaptured(region)
                        } catch {
                            onError(error.localizedDescription)
                        }
                    }
                },
                onCancel: { [weak self] in
                    self?.dismissOverlays()
                }
            )
            overlayWindows.append(window)
            window.makeKeyAndOrderFront(nil)
        }

        NSApp.activate(ignoringOtherApps: true)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Esc
                self?.dismissOverlays()
                return nil
            }
            return event
        }

        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismissOverlays()
            }
        }
    }

    public func dismissOverlays() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
            self.resignObserver = nil
        }
        for win in overlayWindows {
            win.orderOut(nil)
        }
        overlayWindows.removeAll()
    }
}

private final class OverlayWindow: NSPanel {
    init(
        screen: NSScreen,
        instructionText: String,
        onComplete: @escaping (CGRect) -> Void,
        onCancel: @escaping () -> Void
    ) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .screenSaver
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.ignoresMouseEvents = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let canvas = SelectionCanvasView(
            frame: NSRect(origin: .zero, size: screen.frame.size),
            instructionText: instructionText,
            onComplete: { [weak self] localRect in
                guard let self else { return }
                let globalRect = self.convertToScreen(localRect)
                onComplete(globalRect)
            },
            onCancel: onCancel
        )
        self.contentView = canvas
    }

    override var canBecomeKey: Bool { true }
}

private final class SelectionCanvasView: NSView {
    private let instructionText: String
    private let onComplete: (CGRect) -> Void
    private let onCancel: () -> Void
    private var points: [CGPoint] = []
    private var isDragging = false

    init(
        frame: NSRect,
        instructionText: String,
        onComplete: @escaping (CGRect) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.instructionText = instructionText
        self.onComplete = onComplete
        self.onCancel = onCancel
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        points = [pt]
        isDragging = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        let pt = convert(event.locationInWindow, from: nil)
        points.append(pt)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard isDragging else { return }
        isDragging = false
        let rect = GeometryMath.boundingBox(of: points, padding: 6, bounds: bounds)
        if rect.width >= 16, rect.height >= 16 {
            onComplete(rect)
        } else {
            points.removeAll()
            needsDisplay = true
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.28).setFill()
        bounds.fill()

        drawInstructionPill()

        guard points.count > 1 else { return }

        let bounding = GeometryMath.boundingBox(of: points, padding: 6, bounds: bounds)
        if bounding.width > 4, bounding.height > 4 {
            let boxPath = NSBezierPath(roundedRect: bounding, xRadius: 10, yRadius: 10)
            NSColor.white.withAlphaComponent(0.08).setFill()
            boxPath.fill()

            let dash: [CGFloat] = [6, 4]
            boxPath.setLineDash(dash, count: 2, phase: 0)
            boxPath.lineWidth = 1.5
            NSColor.white.withAlphaComponent(0.55).setStroke()
            boxPath.stroke()
        }

        let path = NSBezierPath()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to: points[0])
        for pt in points.dropFirst() {
            path.line(to: pt)
        }

        // Outer glow
        NSColor.systemCyan.withAlphaComponent(0.35).setStroke()
        path.lineWidth = 10
        path.stroke()

        // Inner bright stroke
        NSColor.systemTeal.withAlphaComponent(0.95).setStroke()
        path.lineWidth = 3.2
        path.stroke()
    }

    private func drawInstructionPill() {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let attrStr = NSAttributedString(string: instructionText, attributes: attrs)
        let textSize = attrStr.size()
        let pillW = textSize.width + 32
        let pillH: CGFloat = 34
        let pillRect = CGRect(
            x: (bounds.width - pillW) / 2,
            y: bounds.height - 64,
            width: pillW,
            height: pillH
        )
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillH / 2, yRadius: pillH / 2)
        NSColor.black.withAlphaComponent(0.72).setFill()
        pillPath.fill()
        NSColor.white.withAlphaComponent(0.18).setStroke()
        pillPath.lineWidth = 1
        pillPath.stroke()

        let textPoint = CGPoint(
            x: pillRect.minX + 16,
            y: pillRect.minY + (pillH - textSize.height) / 2
        )
        attrStr.draw(at: textPoint)
    }
}
