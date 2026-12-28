import AppKit
import Foundation

@MainActor
public final class HoverHighlightOverlayController {
    private let panel: NSPanel
    private let highlightView: HoverHighlightView

    public init() {
        self.panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false

        self.highlightView = HoverHighlightView(frame: .zero)
        panel.contentView = highlightView
    }

    public func show(
        cocoaRect: CGRect,
        previewText: String,
        scopeLabel: String = "",
        accentColor: NSColor = .systemCyan
    ) {
        let cocoaRect = cocoaRect.insetBy(dx: -6, dy: -6)
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(cocoaRect) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visibleMaxY = screen?.visibleFrame.maxY ?? (cocoaRect.maxY + 100)
        let placeBelow = (cocoaRect.maxY + 46) > visibleMaxY

        let padX: CGFloat = 14
        let padBottom: CGFloat = placeBelow ? 40 : 12
        let padTop: CGFloat = placeBelow ? 12 : 40

        let cleanPreview = previewText
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let snippet = cleanPreview.count > 44
            ? String(cleanPreview.prefix(44)) + "…"
            : cleanPreview

        let measuredPillWidth = HoverHighlightView.measurePillWidth(
            badgeText: snippet,
            scopeLabel: scopeLabel
        )
        let panelWidth = max(cocoaRect.width, measuredPillWidth) + padX * 2
        let panelHeight = cocoaRect.height + padBottom + padTop
        let desiredX = cocoaRect.minX - padX
        let clampedX: CGFloat
        if let visible = screen?.visibleFrame {
            clampedX = min(max(desiredX, visible.minX + 4), max(visible.minX + 4, visible.maxX - panelWidth - 4))
        } else {
            clampedX = desiredX
        }

        let expanded = CGRect(
            x: clampedX,
            y: cocoaRect.minY - padBottom,
            width: panelWidth,
            height: panelHeight
        )

        let localRect = CGRect(
            x: cocoaRect.minX - clampedX,
            y: padBottom,
            width: cocoaRect.width,
            height: cocoaRect.height
        )

        highlightView.update(
            targetRect: localRect,
            badgeText: snippet,
            scopeLabel: scopeLabel,
            placeBelow: placeBelow,
            accentColor: accentColor
        )

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !panel.isVisible {
            panel.setFrame(expanded, display: true)
            if reduceMotion {
                panel.alphaValue = 1.0
                panel.orderFrontRegardless()
            } else {
                panel.alphaValue = 0
                panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.10
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 1.0
                }
            }
        } else if reduceMotion {
            panel.alphaValue = 1.0
            panel.setFrame(expanded, display: true)
        } else {
            // Liquid magnetic glide between hovered text targets
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.11
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().alphaValue = 1.0
                panel.animator().setFrame(expanded, display: true)
            }
        }
    }

    public func hide() {
        if panel.isVisible {
            panel.orderOut(nil)
        }
    }
}

private final class HoverHighlightView: NSView {
    private var targetRect: CGRect = .zero
    private var badgeText: String = ""
    private var scopeLabel: String = ""
    private var placeBelow: Bool = false
    private var accentColor: NSColor = .systemCyan

    private static let maxPillWidth: CGFloat = 340

    private static let badgeFont = NSFont.systemFont(ofSize: 11, weight: .medium)
    private static let scopeFont = NSFont.systemFont(ofSize: 10.5, weight: .bold)

    static func measurePillWidth(badgeText: String, scopeLabel: String) -> CGFloat {
        guard !badgeText.isEmpty || !scopeLabel.isEmpty else { return 0 }
        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = .natural
        style.lineBreakMode = .byTruncatingTail
        let textSize = NSAttributedString(
            string: badgeText,
            attributes: [.font: badgeFont, .paragraphStyle: style]
        ).size()
        let hasScope = !scopeLabel.isEmpty
        let scopeSize = hasScope
            ? NSAttributedString(string: scopeLabel, attributes: [.font: scopeFont]).size()
            : .zero
        let scopeChipW = hasScope ? (scopeSize.width + 12) : 0
        let scopeGap: CGFloat = hasScope ? 6 : 0
        return min(max(scopeChipW + scopeGap + textSize.width + 18, 66), maxPillWidth)
    }

    private static func contrastingForeground(for color: NSColor) -> NSColor {
        guard let rgb = color.usingColorSpace(.sRGB) else { return .white }
        func linearize(_ channel: CGFloat) -> CGFloat {
            channel <= 0.04045 ? (channel / 12.92) : pow((channel + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linearize(rgb.redComponent)
            + 0.7152 * linearize(rgb.greenComponent)
            + 0.0722 * linearize(rgb.blueComponent)
        return luminance > 0.45
            ? NSColor(calibratedRed: 0.06, green: 0.09, blue: 0.16, alpha: 1.0)
            : .white
    }

    func update(
        targetRect: CGRect,
        badgeText: String,
        scopeLabel: String,
        placeBelow: Bool,
        accentColor: NSColor
    ) {
        self.targetRect = targetRect
        self.badgeText = badgeText
        self.scopeLabel = scopeLabel
        self.placeBelow = placeBelow
        self.accentColor = accentColor
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard targetRect.width > 2, targetRect.height > 2 else { return }

        let boxPath = NSBezierPath(roundedRect: targetRect, xRadius: 12, yRadius: 12)
        accentColor.withAlphaComponent(44.0 / 255).setFill()
        boxPath.fill()
        accentColor.withAlphaComponent(220.0 / 255).setStroke()
        boxPath.lineWidth = 2.0
        boxPath.stroke()

        guard !badgeText.isEmpty || !scopeLabel.isEmpty else { return }

        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = .natural
        style.lineBreakMode = .byTruncatingTail

        let textAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.badgeFont,
            .foregroundColor: NSColor.white,
            .paragraphStyle: style
        ]
        let scopeAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.scopeFont,
            .foregroundColor: Self.contrastingForeground(for: accentColor)
        ]

        let attrText = NSAttributedString(string: badgeText, attributes: textAttrs)
        let textSize = attrText.size()

        let hasScope = !scopeLabel.isEmpty
        let attrScope = NSAttributedString(string: scopeLabel, attributes: scopeAttrs)
        let scopeSize = hasScope ? attrScope.size() : .zero
        let scopeChipW = hasScope ? (scopeSize.width + 12) : 0
        let scopeGap: CGFloat = hasScope ? 6 : 0

        let pillW = min(max(scopeChipW + scopeGap + textSize.width + 18, 66), max(bounds.width - 8, 66))
        let pillH: CGFloat = 23
        let pillX = min(max(targetRect.minX, 4), max(4, bounds.width - pillW - 4))
        let pillY = placeBelow ? (targetRect.minY - pillH - 7) : (targetRect.maxY + 7)

        let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillH / 2, yRadius: pillH / 2)
        NSColor(srgbRed: 12 / 255, green: 18 / 255, blue: 30 / 255, alpha: 232.0 / 255).setFill()
        pillPath.fill()

        accentColor.withAlphaComponent(175.0 / 255).setStroke()
        pillPath.lineWidth = 1.0
        pillPath.stroke()

        var cursorX = pillRect.minX + 6
        if hasScope {
            let chipRect = CGRect(x: cursorX, y: pillRect.minY + 3.5, width: scopeChipW, height: pillH - 7)
            let chipPath = NSBezierPath(roundedRect: chipRect, xRadius: (pillH - 7) / 2, yRadius: (pillH - 7) / 2)
            accentColor.withAlphaComponent(0.85).setFill()
            chipPath.fill()
            attrScope.draw(in: CGRect(
                x: chipRect.minX + 6,
                y: chipRect.minY + (chipRect.height - scopeSize.height) / 2,
                width: scopeSize.width,
                height: scopeSize.height
            ))
            cursorX += scopeChipW + scopeGap
        } else {
            cursorX += 3
        }

        let remainingW = max(10, pillRect.maxX - cursorX - 8)
        let textRect = CGRect(
            x: cursorX,
            y: pillRect.minY + (pillH - textSize.height) / 2,
            width: remainingW,
            height: textSize.height
        )
        attrText.draw(in: textRect)
    }
}

/// The X at the bottom of the screen: dropping the floating icon on it hides the icon.
@MainActor
final class DismissZoneController {
    private let panel: NSPanel
    private let zoneView = DismissZoneView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
    private var centre: CGPoint = .zero

    init() {
        panel = NSPanel(
            contentRect: zoneView.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.contentView = zoneView
    }

    func show(on screen: NSScreen) {
        let visible = screen.visibleFrame
        centre = CGPoint(x: visible.midX, y: visible.minY + 42)
        zoneView.isHit = false
        panel.setFrame(CGRect(x: centre.x - 50, y: centre.y - 50, width: 100, height: 100), display: true)
        panel.orderFrontRegardless()
    }

    /// True while `point` is on the X.
    func hover(_ point: CGPoint) -> Bool {
        guard panel.isVisible else { return false }
        let hit = hypot(point.x - centre.x, point.y - centre.y) < 50
        if hit != zoneView.isHit {
            zoneView.isHit = hit
            if hit {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
            }
        }
        return hit
    }

    func hide() {
        panel.orderOut(nil)
    }
}

private final class DismissZoneView: NSView {
    var isHit = false {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let x = bounds.midX
        let y = bounds.midY
        let r: CGFloat = isHit ? 28 * 1.2 : 28
        (isHit
            ? NSColor(srgbRed: 185 / 255, green: 28 / 255, blue: 28 / 255, alpha: 1)
            : NSColor(srgbRed: 31 / 255, green: 41 / 255, blue: 55 / 255, alpha: 0.8)).setFill()
        NSBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()

        let cross = NSBezierPath()
        cross.lineWidth = 1.8
        cross.lineCapStyle = .round
        cross.move(to: CGPoint(x: x - 6, y: y - 6))
        cross.line(to: CGPoint(x: x + 6, y: y + 6))
        cross.move(to: CGPoint(x: x - 6, y: y + 6))
        cross.line(to: CGPoint(x: x + 6, y: y - 6))
        NSColor.white.setStroke()
        cross.stroke()
    }
}
