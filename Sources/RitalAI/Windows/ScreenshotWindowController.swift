import AppKit
import RitalAICore
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

@MainActor
final class ScreenshotModel: ObservableObject {
    @Published var image: CGImage?
    @Published var text = ""
    @Published var isReading = false
    @Published var notice: String?
    /// The text the user can select on the picture. Empty where Live Text is not available.
    let overlay = ImageAnalysisOverlayView()

    private var noticeTask: Task<Void, Never>?

    /// What is selected on the picture, or everything that was read.
    var chosenText: String {
        let selected = overlay.hasActiveTextSelection ? overlay.selectedText : ""
        return selected.isEmpty ? text : selected
    }

    func say(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }
}

/// Shows a screenshot, with its text ready to select, copy and translate.
@MainActor
final class ScreenshotWindowController: NSObject, NSWindowDelegate {
    private let settings: SettingsStore
    private let model = ScreenshotModel()
    private var window: NSWindow?
    private var readTask: Task<Void, Never>?

    /// The text, and where its translation should open.
    var onTranslate: ((String, CGPoint) -> Void)?
    var onAsk: ((CapturedRegion) -> Void)?
    var onNewScreenshot: (() -> Void)?

    init(settings: SettingsStore) {
        self.settings = settings
        super.init()
    }

    /// Out of the way of the next screenshot.
    func hide() {
        window?.orderOut(nil)
    }

    /// The next screenshot was cancelled, so the last one comes back.
    func restore() {
        if model.image != nil { window?.makeKeyAndOrderFront(nil) }
    }

    func show(_ image: CGImage) {
        model.image = image
        model.text = ""
        model.notice = nil
        model.isReading = true
        model.overlay.analysis = nil
        read(image)

        let window = self.window ?? makeWindow()
        self.window = window
        window.title = settings.l10n.screenshot
        window.appearance = settings.appearanceMode.nsAppearance
        place(window, for: image)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.alphaValue = reduceMotion ? 1 : 0
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        guard !reduceMotion else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
        }
    }

    func windowWillClose(_ notification: Notification) {
        readTask?.cancel()
        model.image = nil
        model.text = ""
        model.overlay.analysis = nil
    }

    private func read(_ image: CGImage) {
        readTask?.cancel()
        readTask = Task { [model] in
            async let recognised = ScreenCaptureService.extractText(from: image)
            if ImageAnalyzer.isSupported {
                let analyzer = ImageAnalyzer()
                let analysis = try? await analyzer.analyze(
                    image, orientation: .up, configuration: ImageAnalyzer.Configuration([.text, .machineReadableCode])
                )
                if !Task.isCancelled { model.overlay.analysis = analysis }
            }
            let text = await recognised
            guard !Task.isCancelled else { return }
            model.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            model.isReading = false
        }
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 520, height: 300)
        window.delegate = self
        let view = ScreenshotView(
            model: model,
            settings: settings,
            onCopyImage: { [weak self] in self?.copyImage() },
            onCopyText: { [weak self] in self?.copyText() },
            onSave: { [weak self] in self?.save() },
            onTranslate: { [weak self] in self?.translate() },
            onAsk: { [weak self] in self?.ask() },
            onNew: { [weak self] in self?.onNewScreenshot?() }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        window.contentView = hosting
        return window
    }

    /// As large as the picture, as far as the screen under the pointer allows.
    private func place(_ window: NSWindow, for image: CGImage) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let picture = CGSize(width: CGFloat(image.width) / screen.backingScaleFactor, height: CGFloat(image.height) / screen.backingScaleFactor)
        let bar = ScreenshotView.barHeight
        let room = CGSize(width: visible.width * 0.85, height: visible.height * 0.85 - bar)
        let fit = min(1, room.width / max(picture.width, 1), room.height / max(picture.height, 1))
        let content = CGSize(
            width: max(520, picture.width * fit + ScreenshotView.margin * 2),
            height: max(300, picture.height * fit + ScreenshotView.margin * 2 + bar)
        )
        let frame = window.frameRect(forContentRect: CGRect(origin: .zero, size: content))
        window.setFrame(CGRect(
            x: visible.midX - frame.width / 2,
            y: visible.midY - frame.height / 2,
            width: frame.width,
            height: frame.height
        ), display: true)
    }

    // MARK: - Actions

    private var l10n: L10n { settings.l10n }

    private func copyImage() {
        guard let image = model.image else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([NSImage(cgImage: image, size: .zero)])
        model.say(l10n.copied)
    }

    private func copyText() {
        let text = model.chosenText
        guard !text.isEmpty else { return model.say(l10n.noTextInScreenshot) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        model.say(l10n.copied)
    }

    private func save() {
        guard let image = model.image, let window,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "RitalAI \(stamp.string(from: Date())).png"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try png.write(to: url, options: .atomic)
                self?.model.say(self?.l10n.saved ?? "")
            } catch {
                self?.model.say(error.localizedDescription)
            }
        }
    }

    private func translate() {
        let text = model.chosenText
        guard !text.isEmpty else { return model.say(l10n.noTextInScreenshot) }
        onTranslate?(text, NSEvent.mouseLocation)
    }

    private func ask() {
        guard let image = model.image, let window else { return }
        onAsk?(ScreenCaptureService.region(from: image, ocrText: model.text, cocoaRect: window.frame))
    }
}

private struct ScreenshotView: View {
    static let barHeight: CGFloat = 52
    static let margin: CGFloat = 14

    @ObservedObject var model: ScreenshotModel
    @ObservedObject var settings: SettingsStore
    let onCopyImage: () -> Void
    let onCopyText: () -> Void
    let onSave: () -> Void
    let onTranslate: () -> Void
    let onAsk: () -> Void
    let onNew: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var l10n: L10n { settings.l10n }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                button("text.viewfinder", l10n.copyText, onCopyText).disabled(model.isReading)
                button("translate", l10n.text("ترجمة", "Translate"), onTranslate).disabled(model.isReading)
                button("photo.on.rectangle", l10n.copyImage, onCopyImage)
                button("square.and.arrow.down", l10n.text("حفظ", "Save"), onSave)
                    .keyboardShortcut("s", modifiers: .command)
                button("sparkles", l10n.text("اسأل", "Ask AI"), onAsk).disabled(model.isReading)
                Spacer(minLength: 0)
                if model.isReading { ProgressView().controlSize(.small) }
                button("camera.viewfinder", l10n.text("لقطة جديدة", "New"), onNew)
            }
            .padding(.horizontal, 10)
            .frame(height: Self.barHeight)
            Divider()
            picture
                .padding(Self.margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(AppColors.background)
        .overlay(alignment: .bottom) {
            if let notice = model.notice {
                Text(notice)
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 18)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
            }
        }
        .animation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion), value: model.notice)
        .animation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion), value: model.isReading)
        .environment(\.layoutDirection, settings.uiLanguage == .arabic ? .rightToLeft : .leftToRight)
    }

    @ViewBuilder
    private var picture: some View {
        if let image = model.image {
            Image(decorative: image, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .overlay(LiveText(overlay: model.overlay))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(AppColors.border, lineWidth: 1))
                // A picture never mirrors with the interface.
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: symbol)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(MenuPressStyle(cornerRadius: 9))
    }
}

/// The text of the picture, selectable in place.
private struct LiveText: NSViewRepresentable {
    let overlay: ImageAnalysisOverlayView

    func makeNSView(context: Context) -> ImageAnalysisOverlayView {
        overlay.preferredInteractionTypes = .automatic
        return overlay
    }

    func updateNSView(_ view: ImageAnalysisOverlayView, context: Context) {}
}
