import AppKit
import RitalAICore
import Foundation
import SwiftUI

@MainActor
enum ScreenshotExporter {
    static func exportAll(to outputDir: URL) throws {
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let suiteName = "com.ritalai.screenshot.demo.\(UUID().uuidString)"
        guard let demoDefaults = UserDefaults(suiteName: suiteName) else {
            throw NSError(domain: "ScreenshotExporter", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create ephemeral UserDefaults suite"])
        }
        defer {
            demoDefaults.removePersistentDomain(forName: suiteName)
        }

        let settings = SettingsStore(defaults: demoDefaults)
        settings.appearanceMode = .dark
        settings.accentTheme = .aura
        settings.glassStyle = .liquidGlass
        settings.uiLanguage = .arabic
        settings.radialPopupScale = 1.05
        settings.showFloatingBubble = true
        settings.bubbleEdge = .right
        settings.compactFloatingBarMode = false
        settings.translationEngine = .googleDirect
        settings.enabledTranslationEngines = TranslationEngine.allCases

        let geminiProfile = SavedModelProfile(
            name: "Gemini Flash المجاني",
            provider: .gemini,
            modelID: "gemini-2.5-flash",
            isAutoFree: true
        )
        let openaiProfile = SavedModelProfile(
            name: "OpenAI GPT-4.1 Mini",
            provider: .openai,
            modelID: "gpt-4.1-mini",
            isAutoFree: false
        )
        settings.savedModels = [geminiProfile, openaiProfile]
        settings.activeSavedModelID = geminiProfile.id
        settings.selectedProvider = .gemini
        settings.modelByProvider = [
            AIProvider.gemini.rawValue: "gemini-2.5-flash",
            AIProvider.openai.rawValue: "gpt-4.1-mini"
        ]

        let tempHistoryURL = FileManager.default.temporaryDirectory.appendingPathComponent("ritalai-demo-history-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempHistoryURL) }
        let history = HistoryStore(fileURL: tempHistoryURL)
        history.add(
            actionTitle: "ترجمة",
            inputText: "Good design is as little design as possible.",
            outputText: "التصميم الجيد هو أقل قدر ممكن من التصميم."
        )
        history.add(
            actionTitle: "تصحيح",
            inputText: "هذا النص يحتاج الي مراجعة نحوية سريعة.",
            outputText: "هذا النص يحتاج إلى مراجعة نحوية سريعة."
        )

        // 1. Radial Orbit Menu + Edge-Peek Floating Bubble
        let radialState = QuickPanelState()
        radialState.presentationStyle = .dropIconDock
        radialState.dockRevealed = true
        radialState.hasSelectionContext = true
        radialState.inputText = "Precision in language makes complex ideas effortless to understand."
        radialState.smartSuggestedAction = .translate
        radialState.hoveredDockID = "translate"

        let bubbleVM = FloatingBubbleViewModel()
        bubbleVM.isHovering = true

        let radialCanvas = ZStack {
            VStack(spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Selected Paragraph")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.45))
                    Text("Precision in language makes complex ideas effortless to understand across every desktop app.")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .lineSpacing(4)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(red: 0.13, green: 0.83, blue: 0.93).opacity(0.16))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(Color(red: 0.13, green: 0.83, blue: 0.93).opacity(0.35), lineWidth: 1)
                                )
                        )
                }
                .frame(maxWidth: 420, alignment: .leading)
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                        )
                )

                DropIconDockView(
                    state: radialState,
                    settings: settings,
                    onRunAction: { _, _, _ in },
                    onExpandFullPanel: {},
                    onOpenMoreTools: {},
                    onReturnToIconDock: {},
                    onStopStreaming: {},
                    onReplaceInApp: {},
                    onCopyOutput: {},
                    onRegenerate: {},
                    onSwitchTranslationEngine: { _ in },
                    onSwitchTranslationLanguage: { _ in },
                    onRunDictionary: {},
                    onRunWikipedia: {},
                    onShowSmartCard: {},
                    onRunExternalExtension: { _ in },
                    onRunCustomPrompt: { _ in },
                    onCircleToSearch: {},
                    onSwitchScope: { _ in },
                    onToggleSpeak: { _ in },
                    onRequestAccessibility: {},
                    onOpenSettings: {},
                    onClose: {}
                )
                .frame(width: 458, height: 193)
            }

            HStack {
                Spacer()
                FloatingBubbleView(settings: settings, viewModel: bubbleVM)
                    .frame(width: 72, height: 72)
                    .padding(.trailing, -8)
            }
        }
        try renderShowcasePNG(
            radialCanvas,
            contentSize: CGSize(width: 620, height: 390),
            padding: 28,
            wrapInWindowCard: false,
            outputURL: outputDir.appendingPathComponent("radial-menu.png")
        )

        // 2. Translation Result Card + Engine Switcher Dropdown
        let resultState = QuickPanelState()
        resultState.presentationStyle = .dropMorphResult
        resultState.dockRevealed = true
        resultState.hasSelectionContext = true
        resultState.lastActionWasTranslate = true
        resultState.lastActionTitle = "ترجمة"
        resultState.activeActionIcon = "globe"
        resultState.activeTranslationEngineUsed = .googleDirect
        resultState.showEngineDropdown = true
        resultState.inputText = "RitalAI brings instant translation and refined writing to every app on your desktop."
        resultState.outputText = "يقدّم RitalAI ترجمة فورية وكتابة متقنة في كل تطبيق على جهازك."

        let resultView = DropIconDockView(
            state: resultState,
            settings: settings,
            onRunAction: { _, _, _ in },
            onExpandFullPanel: {},
            onOpenMoreTools: {},
            onReturnToIconDock: {},
            onStopStreaming: {},
            onReplaceInApp: {},
            onCopyOutput: {},
            onRegenerate: {},
            onSwitchTranslationEngine: { _ in },
            onSwitchTranslationLanguage: { _ in },
            onRunDictionary: {},
            onRunWikipedia: {},
            onShowSmartCard: {},
            onRunExternalExtension: { _ in },
            onRunCustomPrompt: { _ in },
            onCircleToSearch: {},
            onSwitchScope: { _ in },
            onToggleSpeak: { _ in },
            onRequestAccessibility: {},
            onOpenSettings: {},
            onClose: {}
        )
        .frame(width: 440, height: 425)

        try renderShowcasePNG(
            resultView,
            contentSize: CGSize(width: 480, height: 445),
            padding: 28,
            wrapInWindowCard: false,
            outputURL: outputDir.appendingPathComponent("translation-result.png")
        )

        // 3. Quick Panel (Spotlight-style Full Panel)
        let quickState = QuickPanelState()
        quickState.presentationStyle = .fullPanel
        quickState.isCompactMode = false
        quickState.hasSelectionContext = true
        quickState.lastActionWasTranslate = true
        quickState.lastActionTitle = "ترجمة"
        quickState.activeTranslationEngineUsed = .googleDirect
        quickState.inputText = "Clear writing is clear thinking made visible."
        quickState.outputText = "الكتابة الواضحة هي تفكير واضح أصبح مرئياً."

        let quickView = QuickPanelView(
            state: quickState,
            settings: settings,
            history: history,
            onRunAction: { _, _, _ in },
            onRunCustomPrompt: { _ in },
            onSendAsk: {},
            onSendFollowUp: {},
            onStopStreaming: {},
            onReplaceInApp: {},
            onCopyOutput: {},
            onCopyOCR: {},
            onRegenerate: {},
            onCircleToSearch: {},
            onOpenSettings: {},
            onRequestAccessibility: {},
            onSwitchTranslationEngine: { _ in },
            onSwitchTranslationLanguage: { _ in },
            onCompleteAppleTranslation: { _ in },
            onReturnToIconDock: {},
            onExpandFromDropDock: {},
            onOpenMoreTools: {},
            onRunDictionary: {},
            onRunWikipedia: {},
            onShowSmartCard: {},
            onRunExternalExtension: { _ in },
            onRunCustomPrompt: { _ in },
            onCircleToSearch: {},
            onSwitchScope: { _ in },
            onToggleSpeak: { _ in },
            onClose: {}
        )
        .frame(width: 460, height: 580)

        try renderShowcasePNG(
            quickView,
            contentSize: CGSize(width: 460, height: 580),
            padding: 30,
            wrapInWindowCard: true,
            outputURL: outputDir.appendingPathComponent("quick-panel.png")
        )

        // 4. Settings — AI Providers + Smart Model Dropdown + Saved Models
        let permissions = PermissionsManager()
        let demoUpdater = AppUpdaterManager()
        let providersVM = SettingsViewModel()
        providersVM.selectedTab = 0
        providersVM.apiKeyDraft = "AIzaSyDemoKeyForShowcaseScreenshot0000"
        providersVM.modelInputDraft = "gemini-2.5-flash"
        providersVM.lastTestedSuccess = true
        providersVM.lastTestedResolvedModel = "gemini-2.5-flash"
        providersVM.testStatusMessage = "تم الاتصال بنجاح ✓ (gemini-2.5-flash)"
        providersVM.testStatusIsError = false
        providersVM.showModelDropdown = false

        let providersSettingsView = SettingsView(
            settings: settings,
            permissions: permissions,
            updater: demoUpdater,
            vm: providersVM,
            onHotKeysChanged: {}
        )
        try renderShowcasePNG(
            providersSettingsView,
            contentSize: CGSize(width: 760, height: 580),
            padding: 28,
            wrapInWindowCard: true,
            outputURL: outputDir.appendingPathComponent("settings-providers.png")
        )

        // 5. Settings — Appearance Studio (tab index 4)
        let appearanceVM = SettingsViewModel()
        appearanceVM.selectedTab = 4
        let appearanceSettingsView = SettingsView(
            settings: settings,
            permissions: permissions,
            updater: demoUpdater,
            vm: appearanceVM,
            onHotKeysChanged: {}
        )
        try renderShowcasePNG(
            appearanceSettingsView,
            contentSize: CGSize(width: 760, height: 580),
            padding: 28,
            wrapInWindowCard: true,
            outputURL: outputDir.appendingPathComponent("settings-appearance.png")
        )

        // 6. More Tools Panel (expanded writing actions + built-ins + external extensions)
        let moreState = QuickPanelState()
        moreState.presentationStyle = .dropMoreTools
        moreState.dockRevealed = true
        moreState.hasSelectionContext = true
        moreState.inputText = "RitalAI makes translating and refining paragraphs effortless."

        let moreView = DropIconDockView(
            state: moreState,
            settings: settings,
            onRunAction: { _, _, _ in },
            onExpandFullPanel: {},
            onOpenMoreTools: {},
            onReturnToIconDock: {},
            onStopStreaming: {},
            onReplaceInApp: {},
            onCopyOutput: {},
            onRegenerate: {},
            onSwitchTranslationEngine: { _ in },
            onSwitchTranslationLanguage: { _ in },
            onRunDictionary: {},
            onRunWikipedia: {},
            onShowSmartCard: {},
            onRunExternalExtension: { _ in },
            onRunCustomPrompt: { _ in },
            onCircleToSearch: {},
            onSwitchScope: { _ in },
            onToggleSpeak: { _ in },
            onRequestAccessibility: {},
            onOpenSettings: {},
            onClose: {}
        )
        .frame(width: 444)

        try renderShowcasePNG(
            moreView,
            contentSize: CGSize(width: 464, height: 326),
            padding: 28,
            wrapInWindowCard: false,
            outputURL: outputDir.appendingPathComponent("more-tools-panel.png")
        )

        // 7. Smart Converter Card (instant offline currency detection)
        let smartState = QuickPanelState()
        smartState.presentationStyle = .dropMorphResult
        smartState.dockRevealed = true
        smartState.hasSelectionContext = true
        smartState.showingSmartCard = true
        smartState.inputText = "$250"
        smartState.smartContextDetection = SmartContextDetector.detect(in: "$250", uiLanguage: .arabic)
        smartState.lastActionTitle = "تحويل ذكي"
        smartState.activeActionIcon = "wand.and.rays"
        smartState.outputText = smartState.smartContextDetection?.formattedResult ?? "$250"

        let smartView = DropIconDockView(
            state: smartState,
            settings: settings,
            onRunAction: { _, _, _ in },
            onExpandFullPanel: {},
            onOpenMoreTools: {},
            onReturnToIconDock: {},
            onStopStreaming: {},
            onReplaceInApp: {},
            onCopyOutput: {},
            onRegenerate: {},
            onSwitchTranslationEngine: { _ in },
            onSwitchTranslationLanguage: { _ in },
            onRunDictionary: {},
            onRunWikipedia: {},
            onShowSmartCard: {},
            onRunExternalExtension: { _ in },
            onRunCustomPrompt: { _ in },
            onCircleToSearch: {},
            onSwitchScope: { _ in },
            onToggleSpeak: { _ in },
            onRequestAccessibility: {},
            onOpenSettings: {},
            onClose: {}
        )
        .frame(width: 420)

        try renderShowcasePNG(
            smartView,
            contentSize: CGSize(width: 440, height: 246),
            padding: 28,
            wrapInWindowCard: false,
            outputURL: outputDir.appendingPathComponent("smart-converter-card.png")
        )

        // 8. Settings — Shortcuts, Auto-Popup & 5 Translation Engines (tab index 1)
        let shortcutsVM = SettingsViewModel()
        shortcutsVM.selectedTab = 1
        let shortcutsSettingsView = SettingsView(
            settings: settings,
            permissions: permissions,
            updater: demoUpdater,
            vm: shortcutsVM,
            onHotKeysChanged: {}
        )
        try renderShowcasePNG(
            shortcutsSettingsView,
            contentSize: CGSize(width: 760, height: 580),
            padding: 28,
            wrapInWindowCard: true,
            outputURL: outputDir.appendingPathComponent("settings-shortcuts-engines.png")
        )
    }

    private static func renderShowcasePNG<V: View>(
        _ content: V,
        contentSize: CGSize,
        padding: CGFloat,
        wrapInWindowCard: Bool,
        outputURL: URL
    ) throws {
        let totalSize = CGSize(width: contentSize.width + padding * 2, height: contentSize.height + padding * 2)

        let rootView = ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.027, green: 0.043, blue: 0.078),
                    Color(red: 0.051, green: 0.082, blue: 0.157),
                    Color(red: 0.035, green: 0.067, blue: 0.122)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [
                    Color(red: 0.13, green: 0.83, blue: 0.93).opacity(0.20),
                    Color(red: 0.13, green: 0.83, blue: 0.93).opacity(0.0)
                ],
                center: .topLeading,
                startRadius: 10,
                endRadius: totalSize.width * 0.62
            )

            RadialGradient(
                colors: [
                    Color(red: 0.39, green: 0.40, blue: 0.95).opacity(0.22),
                    Color(red: 0.39, green: 0.40, blue: 0.95).opacity(0.0)
                ],
                center: .bottomTrailing,
                startRadius: 10,
                endRadius: totalSize.width * 0.62
            )

            if wrapInWindowCard {
                content
                    .frame(width: contentSize.width, height: contentSize.height)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color(red: 0.055, green: 0.070, blue: 0.110).opacity(0.96))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.55), radius: 22, y: 12)
            } else {
                content
                    .frame(width: contentSize.width, height: contentSize.height)
            }
        }
        .frame(width: totalSize.width, height: totalSize.height)
        .environment(\.colorScheme, .dark)

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.appearance = NSAppearance(named: .darkAqua)
        hostingView.frame = CGRect(origin: .zero, size: totalSize)

        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -12000, y: -12000), size: totalSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.contentView = hostingView
        window.orderBack(nil)

        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.70))
        hostingView.layoutSubtreeIfNeeded()

        let scale: Int = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(totalSize.width) * scale,
            pixelsHigh: Int(totalSize.height) * scale,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "ScreenshotExporter", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate bitmap rep"])
        }
        rep.size = totalSize
        hostingView.cacheDisplay(in: hostingView.bounds, to: rep)
        window.close()

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "ScreenshotExporter", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
        }
        try pngData.write(to: outputURL, options: .atomic)
        print("Exported screenshot: \(outputURL.path) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
    }
}
