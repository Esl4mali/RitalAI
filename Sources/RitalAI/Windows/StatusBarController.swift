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
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSColor.black.setStroke()
            let w = rect.width
            let h = rect.height
            let cx = rect.midX
            let cy = rect.midY

            // Flat geometric "R" (bottom-left origin)
            let rH = h * 0.56
            let rBottom = cy - h * 0.36
            let rTop = rBottom + rH
            let rLeft = cx - w * 0.30
            let stemW = w * 0.145
            let bowlH = rH * 0.56
            let bowlBottom = rTop - bowlH
            let bowlCY = (rTop + bowlBottom) * 0.5
            let bowlOuterR = bowlH * 0.5
            let bowlCX = rLeft + w * 0.28

            let outer = NSBezierPath()
            outer.move(to: NSPoint(x: rLeft, y: rBottom))
            outer.line(to: NSPoint(x: rLeft + stemW, y: rBottom))
            outer.line(to: NSPoint(x: rLeft + stemW, y: bowlBottom))
            outer.line(to: NSPoint(x: bowlCX, y: bowlBottom))
            outer.appendArc(withCenter: NSPoint(x: bowlCX, y: bowlCY), radius: bowlOuterR, startAngle: -90, endAngle: 90, clockwise: false)
            outer.line(to: NSPoint(x: rLeft, y: rTop))
            outer.close()

            let innerR = max(0.8, bowlOuterR - stemW * 0.88)
            let inner = NSBezierPath()
            inner.move(to: NSPoint(x: rLeft + stemW, y: bowlBottom + stemW * 0.88))
            inner.line(to: NSPoint(x: bowlCX, y: bowlBottom + stemW * 0.88))
            inner.appendArc(withCenter: NSPoint(x: bowlCX, y: bowlCY), radius: innerR, startAngle: -90, endAngle: 90, clockwise: false)
            inner.line(to: NSPoint(x: rLeft + stemW, y: rTop - stemW * 0.88))
            inner.close()

            let rPath = NSBezierPath()
            rPath.windingRule = .evenOdd
            rPath.append(outer)
            rPath.append(inner)
            rPath.fill()

            let leg = NSBezierPath()
            leg.move(to: NSPoint(x: rLeft + w * 0.23, y: bowlBottom + stemW * 0.25))
            leg.line(to: NSPoint(x: rLeft + w * 0.23 + stemW * 1.05, y: bowlBottom + stemW * 0.25))
            leg.line(to: NSPoint(x: rLeft + w * 0.58, y: rBottom))
            leg.line(to: NSPoint(x: rLeft + w * 0.58 - stemW * 1.1, y: rBottom))
            leg.close()
            leg.fill()

            // Maddah wave (~) above "R"
            let waveY = rTop + h * 0.16
            let waveL = cx - w * 0.26
            let waveM = cx - w * 0.02
            let waveR = cx + w * 0.22
            let amp = h * 0.075
            let wave = NSBezierPath()
            wave.move(to: NSPoint(x: waveL, y: waveY - amp * 0.25))
            wave.curve(to: NSPoint(x: waveM, y: waveY), controlPoint1: NSPoint(x: waveL + w * 0.06, y: waveY + amp * 1.35), controlPoint2: NSPoint(x: waveM - w * 0.06, y: waveY + amp * 1.1))
            wave.curve(to: NSPoint(x: waveR, y: waveY + amp * 0.25), controlPoint1: NSPoint(x: waveM + w * 0.06, y: waveY - amp * 1.1), controlPoint2: NSPoint(x: waveR - w * 0.06, y: waveY - amp * 1.35))
            wave.lineWidth = 1.4
            wave.lineCapStyle = .round
            wave.stroke()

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
