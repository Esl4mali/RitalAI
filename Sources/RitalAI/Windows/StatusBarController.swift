import AppKit
import RitalAICore

@MainActor
public final class StatusBarController {
    private let statusItem: NSStatusItem
    private let settings: SettingsStore

    public var onOpenQuickPanel: (() -> Void)?
    public var onCircleToSearch: (() -> Void)?
    public var onToggleBubble: (() -> Void)?
    public var onOpenSettings: (() -> Void)?
    public var onToggleLaunchAtLogin: (() -> Void)?
    public var onCheckUpdates: (() -> Void)?
    public var onQuit: (() -> Void)?
    public var availableUpdateVersion: String?

    public init(settings: SettingsStore) {
        self.settings = settings
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let img = Self.makeRitalMenuBarIcon()
            button.image = img
        }
        rebuildMenu()
    }

    private static func makeRitalMenuBarIcon() -> NSImage {
        // Template version of the mark in docs/logo.svg (flipped: same y-down coordinates).
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            let scale = rect.width / 72
            func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: rect.midX + (x - 50) * scale, y: rect.midY + (y - 50) * scale)
            }
            let path = NSBezierPath()
            func quad(_ to: NSPoint, _ c: NSPoint) {
                let from = path.currentPoint
                path.curve(to: to,
                           controlPoint1: NSPoint(x: from.x + (c.x - from.x) * 2 / 3, y: from.y + (c.y - from.y) * 2 / 3),
                           controlPoint2: NSPoint(x: to.x + (c.x - to.x) * 2 / 3, y: to.y + (c.y - to.y) * 2 / 3))
            }

            path.move(to: pt(21, 83))
            path.line(to: pt(21, 31))
            quad(pt(35, 17), pt(21, 17))
            path.line(to: pt(57, 17))
            path.appendArc(withCenter: pt(57, 39.5), radius: 22.5 * scale, startAngle: -90, endAngle: 87, clockwise: false)
            path.curve(to: pt(79, 74), controlPoint1: pt(62, 68), controlPoint2: pt(70, 74))
            path.line(to: pt(79, 83))
            path.curve(to: pt(47.6, 62), controlPoint1: pt(66, 83), controlPoint2: pt(54, 75))
            path.line(to: pt(39.8, 62))
            path.line(to: pt(30.5, 70))
            path.line(to: pt(30.5, 83))
            path.close()

            path.move(to: pt(30.5, 57.5))
            path.line(to: pt(30.5, 31))
            quad(pt(35, 26.5), pt(30.5, 26.5))
            path.line(to: pt(56, 26.5))
            path.appendArc(withCenter: pt(56, 39.5), radius: 13 * scale, startAngle: -90, endAngle: 90, clockwise: false)
            path.line(to: pt(40.5, 52.5))
            quad(pt(37.8, 53.7), pt(39, 52.5))
            path.line(to: pt(31.8, 58.5))
            quad(pt(30.5, 57.5), pt(30.5, 59.3))
            path.close()

            NSColor.black.setFill()
            NSColor.black.setStroke()
            path.windingRule = .evenOdd
            path.fill()
            path.lineWidth = 3 * scale
            path.lineJoinStyle = .round
            path.stroke()

            path.removeAllPoints()
            for (cx, cy, r) in [(41.0, 39.5, 3.5), (50.0, 39.5, 4.9), (59.0, 39.5, 3.5)] as [(CGFloat, CGFloat, CGFloat)] {
                let k = r * 0.24
                path.move(to: pt(cx, cy - r))
                quad(pt(cx + r, cy), pt(cx + k, cy - k))
                quad(pt(cx, cy + r), pt(cx + k, cy + k))
                quad(pt(cx - r, cy), pt(cx - k, cy + k))
                quad(pt(cx, cy - r), pt(cx - k, cy - k))
                path.close()
            }
            path.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "RitalAI"
        return image
    }

    public func rebuildMenu() {
        let l10n = settings.l10n
        let menu = NSMenu()

        let openItem = NSMenuItem(title: l10n.openQuickPanel, action: #selector(handleOpenPanel), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let captureItem = NSMenuItem(title: l10n.circleToSearch, action: #selector(handleCircleToSearch), keyEquivalent: "")
        captureItem.target = self
        menu.addItem(captureItem)

        let bubbleTitle = settings.showFloatingBubble ? l10n.hideFloatingBubble : l10n.showFloatingBubble
        let bubbleItem = NSMenuItem(title: bubbleTitle, action: #selector(handleToggleBubble), keyEquivalent: "")
        bubbleItem.target = self
        menu.addItem(bubbleItem)

        menu.addItem(.separator())

        let launchItem = NSMenuItem(title: l10n.launchAtLoginTitle, action: #selector(handleToggleLaunch), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = settings.launchAtLogin ? .on : .off
        menu.addItem(launchItem)

        let updateTitle = availableUpdateVersion.map { l10n.updateAvailableTitle($0) } ?? l10n.checkForUpdates
        let updateItem = NSMenuItem(title: updateTitle, action: #selector(handleCheckUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        let settingsItem = NSMenuItem(title: l10n.settings, action: #selector(handleOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: l10n.quit, action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func handleOpenPanel() { onOpenQuickPanel?() }
    @objc private func handleCircleToSearch() { onCircleToSearch?() }
    @objc private func handleToggleBubble() { onToggleBubble?() }
    @objc private func handleOpenSettings() { onOpenSettings?() }
    @objc private func handleToggleLaunch() { onToggleLaunchAtLogin?() }
    @objc private func handleCheckUpdates() { onCheckUpdates?() }
    @objc private func handleQuit() { onQuit?() }
}
