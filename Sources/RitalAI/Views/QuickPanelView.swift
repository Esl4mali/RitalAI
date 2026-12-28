import AppKit
import RitalAICore
import SwiftUI
#if canImport(Translation)
import Translation
#endif

public struct AuraTileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(AuraMotion.morph(AuraMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

private struct QuickPanelStreamingOutputView: View {
    @ObservedObject var streamingOutput: StreamingOutputStore
    let direction: LayoutDirection

    var body: some View {
        Text(streamingOutput.text)
            .font(.system(size: 13.5))
            .lineSpacing(direction == .rightToLeft ? 5.5 : 4.5)
            .multilineTextAlignment(.leading)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .environment(\.layoutDirection, direction)
    }
}

public struct QuickPanelView: View {
    @ObservedObject var state: QuickPanelState
    @ObservedObject var settings: SettingsStore
    @ObservedObject var history: HistoryStore
    let actions: PanelActions

    @Namespace private var panelNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var forceAskMode: Bool = false
    @State private var showModelPopover: Bool = false
    @State private var modelFilterQuery: String = ""

    private var l10n: L10n { settings.l10n }
    private var themePrimary: Color { settings.resolvedPrimaryColor }
    private var themeSecondary: Color { settings.resolvedSecondaryColor }
    private var readablePrimary: Color { settings.readableAccent(for: colorScheme) }
    private var readableSecondary: Color { settings.readableSecondaryAccent(for: colorScheme) }
    #if canImport(Translation)
    @State private var appleTranslationConfig: Any? = nil
    #endif

    public init(
        state: QuickPanelState,
        settings: SettingsStore,
        history: HistoryStore,
        actions: PanelActions = PanelActions()
    ) {
        self.state = state
        self.settings = settings
        self.history = history
        self.actions = actions
    }

    private func layoutDirection(for text: String) -> LayoutDirection {
        LanguageDetector.writingDirection(for: String(text.prefix(400)), fallback: settings.uiLanguage) == .rtl ? .rightToLeft : .leftToRight
    }

    private func layoutDir(_ dir: TextDirection) -> LayoutDirection {
        dir == .rtl ? .rightToLeft : .leftToRight
    }

    private var canUseFollowUpBar: Bool {
        !state.isStreaming && state.hasOutput && state.dictionaryResult == nil && !state.showingSmartCard
    }

    private var isFollowUpInputActive: Bool {
        canUseFollowUpBar && !forceAskMode
    }

    public var body: some View {
        appleTranslationHost(
            Group {
                if state.presentationStyle == .popup {
                    QuickMenuView(state: state, settings: settings, actions: actions)
                } else if state.presentationStyle == .askBar {
                    AskBarView(state: state, settings: settings, actions: actions)
                } else {
                    fullPanelBody
                }
            }
            .environment(\.layoutDirection, settings.uiLanguage == .arabic ? .rightToLeft : .leftToRight)
            .preferredColorScheme(settings.appearanceMode.colorScheme)
            .animation(AuraMotion.morph(AuraMotion.expand, reduceMotion: reduceMotion), value: state.presentationStyle)
            .animation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion), value: state.showTonePicker)
            .animation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion), value: state.showLanguagePicker)
            .animation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion), value: state.showEngineDropdown)
            .animation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion), value: state.showHistory)
            .animation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion), value: state.isStreaming)
            .animation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion), value: state.hasOutput)
            .onChange(of: state.isStreaming) { _, streaming in
                if streaming {
                    forceAskMode = false
                }
            }
        )
    }

    @ViewBuilder
    private func appleTranslationHost<Content: View>(_ content: Content) -> some View {
        #if canImport(Translation)
        if #available(macOS 15.0, *) {
            content
                .onChange(of: state.appleTranslationRequestID) { _, newID in
                    guard newID != nil,
                          let src = state.pendingAppleSourceCode,
                          let dst = state.pendingAppleTargetCode else {
                        appleTranslationConfig = nil
                        return
                    }
                    var config = TranslationSession.Configuration(
                        source: Locale.Language(identifier: src),
                        target: Locale.Language(identifier: dst)
                    )
                    // An unchanged language pair does not rerun .translationTask; invalidate() does.
                    if var previous = appleTranslationConfig as? TranslationSession.Configuration,
                       previous.source == config.source, previous.target == config.target {
                        previous.invalidate()
                        config = previous
                    }
                    appleTranslationConfig = config
                }
                .translationTask(appleTranslationConfig as? TranslationSession.Configuration) { session in
                    guard let requestID = state.appleTranslationRequestID else { return }
                    let input = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !input.isEmpty else {
                        await MainActor.run {
                            appleTranslationConfig = nil
                            actions.completeAppleTranslation(requestID, .failure(NSError(
                                domain: "RitalAI.AppleTranslation",
                                code: -1,
                                userInfo: [NSLocalizedDescriptionKey: l10n.selectedTextPlaceholder]
                            )))
                        }
                        return
                    }
                    do {
                        let response = try await session.translate(input)
                        await MainActor.run {
                            appleTranslationConfig = nil
                            actions.completeAppleTranslation(requestID, .success(response.targetText))
                        }
                    } catch {
                        await MainActor.run {
                            appleTranslationConfig = nil
                            actions.completeAppleTranslation(requestID, .failure(error))
                        }
                    }
                }
        } else {
            content
        }
        #else
        content
        #endif
    }

    // MARK: - Balanced 4-Column Services Grid (4×3 for 12 default tools, honors custom order & names)
    private func servicesGrid(includeExtraBuiltins: Bool) -> some View {
        let services = settings.orderedEnabledServices.filter { includeExtraBuiltins || $0 != .expand }
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
            spacing: 8
        ) {
            ForEach(Array(services.enumerated()), id: \.element.id) { idx, action in
                configuredServiceTile(action, index: idx)
            }

            ServiceActionTileView(
                title: l10n.title(for: .visionSearch),
                writingAction: .visionSearch,
                compact: true,
                index: services.count,
                accentColor: readablePrimary,
                action: actions.circleToSearch
            )

            ForEach(Array(settings.customPrompts.enumerated()), id: \.element.id) { offset, prompt in
                ServiceActionTileView(
                    title: prompt.title,
                    systemImage: prompt.symbolName,
                    compact: true,
                    index: services.count + 1 + offset,
                    accentColor: readablePrimary
                ) {
                    actions.runCustom(prompt)
                }
            }
        }
    }

    private func configuredServiceTile(_ action: WritingAction, index: Int) -> some View {
        ServiceActionTileView(
            title: settings.displayTitle(for: action),
            writingAction: action == .tone ? nil : action,
            systemImage: action == .tone ? "paintpalette" : action.symbolName,
            isMulticolor: false,
            isHighlighted: (action == .translate && state.showLanguagePicker) || (action == .tone && state.showTonePicker),
            compact: true,
            index: index,
            accentColor: readablePrimary
        ) {
            if action == .translate {
                actions.run(.translate, nil, settings.defaultTranslateTarget)
            } else if action == .tone {
                state.showLanguagePicker = false
                state.showTonePicker.toggle()
            } else {
                actions.run(action, nil, nil)
            }
        }
    }

    private func serviceTile(
        title: String,
        systemImage: String,
        iconAccent: Color? = nil,
        isPrimaryTint: Bool = false,
        isHighlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let baseFill: Color
        if isHighlighted {
            baseFill = (iconAccent ?? readablePrimary).opacity(0.20)
        } else if isPrimaryTint {
            baseFill = readablePrimary.opacity(0.14)
        } else {
            baseFill = Color.primary.opacity(0.055)
        }

        let border: Color = isHighlighted
            ? (iconAccent ?? readablePrimary).opacity(0.55)
            : Color.clear

        return Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(iconAccent ?? Color.primary.opacity(0.78))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: true)
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(Capsule().fill(baseFill))
            .overlay(Capsule().strokeBorder(border, lineWidth: 0.8))
        }
        .buttonStyle(AuraTileButtonStyle())
    }

    private func singleToolButton(_ tool: WritingAction) -> some View {
        let empty = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && state.capturedImage == nil
        return Button {
            if tool == .translate {
                actions.run(.translate, nil, settings.defaultTranslateTarget)
            } else if tool == .tone {
                state.showLanguagePicker = false
                state.showTonePicker.toggle()
            } else {
                actions.run(tool, nil, nil)
            }
        } label: {
            Text(settings.displayTitle(for: tool))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(AppColors.onAccent)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AppColors.accent))
        }
        .buttonStyle(AuraTileButtonStyle())
        .disabled(empty || state.isStreaming)
        .opacity(empty || state.isStreaming ? 0.4 : 1)
    }

    private var workspaceTitle: String {
        if state.showHistory { return l10n.history }
        if let tool = state.workspaceTool { return settings.displayTitle(for: tool) }
        return l10n.text("اسأل الذكاء الاصطناعي", "Chat with AI")
    }

    // MARK: - Full Panel
    @ViewBuilder
    private var fullPanelBody: some View {
        let panelCard = ZStack {
            AuraGlassBackground(
                style: settings.glassStyle,
                cornerRadius: 18,
                themePrimary: themePrimary,
                themeSecondary: themeSecondary
            )

            if state.showHome {
                HomeView(state: state, settings: settings, actions: actions)
            } else {
            VStack(spacing: 10) {
                headerBar

                if !settings.hasConfiguredActiveKey && settings.translationEngine == .aiModel {
                    missingKeyBanner
                }
                if state.needsAccessibilityAction {
                    accessibilityBanner
                }

                if state.showHistory {
                    historyDrawer
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)
                                )
                        )
                } else {
                    contextSection
                    if let tool = state.workspaceTool {
                        // ASK_AI needs no button: the bar below asks.
                        if tool != .askAI {
                            singleToolButton(tool)
                        }
                    } else {
                        servicesGrid(includeExtraBuiltins: true)
                        extensionsQuickStrip
                    }
                    if state.showTonePicker {
                        tonePickerStrip
                            .clipped()
                            .geometryGroup()
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                    }
                    if state.showLanguagePicker {
                        unifiedLanguagePickerPanel
                            .clipped()
                            .geometryGroup()
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                    }
                    outputSection
                }

                bottomInputBar
            }
            .padding(14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.28 : 0.55),
                            readablePrimary.opacity(0.28),
                            readableSecondary.opacity(0.14)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )

        if !reduceMotion {
            panelCard.matchedGeometryEffect(id: "panelShell", in: panelNS)
        } else {
            panelCard
        }
    }

    private var extensionsQuickStrip: some View {
        let enabledExt = settings.externalExtensions.filter { $0.isEnabled }
        let showSmart = settings.isBuiltInExtensionEnabled(.smartConverter) && state.smartContextDetection != nil
        let showDict = settings.isBuiltInExtensionEnabled(.dictionary)
        let showWiki = settings.isBuiltInExtensionEnabled(.wikipedia)
        return Group {
            if showSmart || showDict || showWiki || !enabledExt.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        if showSmart, let detection = state.smartContextDetection {
                            serviceTile(
                                title: detection.title,
                                systemImage: detection.symbolName,
                                iconAccent: readablePrimary,
                                isPrimaryTint: true,
                                isHighlighted: state.showingSmartCard
                            ) {
                                actions.convert()
                            }
                        }
                        if showDict {
                            serviceTile(
                                title: l10n.title(for: .dictionary),
                                systemImage: BuiltInExtensionID.dictionary.symbolName,
                                iconAccent: readablePrimary,
                                isHighlighted: state.activeExtensionID == "dictionary"
                            ) {
                                actions.dictionary()
                            }
                        }
                        if showWiki {
                            serviceTile(
                                title: l10n.title(for: .wikipedia),
                                systemImage: BuiltInExtensionID.wikipedia.symbolName,
                                iconAccent: readableSecondary,
                                isHighlighted: state.activeExtensionID == "wikipedia"
                            ) {
                                actions.wikipedia()
                            }
                        }
                        ForEach(enabledExt) { ext in
                            serviceTile(
                                title: ext.name,
                                systemImage: ext.symbolName,
                                isHighlighted: state.activeExtensionID == ext.id.uuidString
                            ) {
                                actions.external(ext)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Header
    private var headerBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    state.showHistory = false
                    state.showHome = true
                } label: {
                    // Back points to where the reading starts.
                    LucideIcon(icon: settings.uiLanguage == .arabic ? .arrowRight : .arrowLeft, size: 18, color: AppColors.textPrimary)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.text("رجوع", "Back"))
                Text(workspaceTitle)
                    .font(.system(size: 13.5, weight: .bold))
                    .lineLimit(1)
            }

            Button {
                modelFilterQuery = ""
                showModelPopover.toggle()
            } label: {
                HStack(spacing: 4.5) {
                    ProviderBrandIconView(provider: settings.selectedProvider, size: 13)
                    Text(settings.activeModelLabel)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Image(systemName: showModelPopover ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(AuraTileButtonStyle())
            .popover(isPresented: $showModelPopover, arrowEdge: .bottom) {
                modelPickerPopover
            }
            .accessibilityLabel("\(l10n.modelLabel): \(settings.activeModelLabel)")

            Spacer(minLength: 4)

            iconButton(
                systemName: "globe",
                help: l10n.title(for: .translate),
                isActive: state.showLanguagePicker
            ) {
                state.showTonePicker = false
                state.showEngineDropdown = false
                state.showLanguagePicker.toggle()
            }

            iconButton(
                systemName: "arrow.down.right.and.arrow.up.left",
                help: l10n.collapsePanel
            ) {
                actions.collapse()
            }

            iconButton(
                systemName: state.isPinned ? "pin.fill" : "pin",
                help: state.isPinned ? l10n.unpinPanel : l10n.pinPanel,
                isActive: state.isPinned
            ) {
                state.isPinned.toggle()
            }

            iconButton(
                systemName: "clock.arrow.circlepath",
                help: l10n.history,
                isActive: state.showHistory
            ) {
                state.showHistory.toggle()
            }

            iconButton(systemName: "gearshape", help: l10n.settings) {
                actions.openSettingsHome()
            }

            iconButton(systemName: "xmark", help: l10n.close) {
                actions.close()
            }
        }
    }

    private var modelPickerPopover: some View {
        let allModels = settings.availableModels(for: settings.selectedProvider)
        let q = modelFilterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filteredModels = q.isEmpty
            ? allModels
            : allModels.filter {
                $0.id.localizedCaseInsensitiveContains(q) || $0.displayName.localizedCaseInsensitiveContains(q)
            }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField(l10n.searchModelsPlaceholder, text: $modelFilterQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !modelFilterQuery.isEmpty {
                    Button {
                        modelFilterQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(l10n.clear)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if !settings.savedModels.isEmpty && q.isEmpty {
                        Text(l10n.savedModelsSection)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.top, 2)
                        ForEach(settings.savedModels) { profile in
                            let isActive = settings.activeSavedModelID == profile.id
                            Button {
                                settings.activateSavedModel(profile)
                                showModelPopover = false
                            } label: {
                                HStack(spacing: 6) {
                                    ProviderBrandIconView(provider: profile.provider, size: 14)
                                    Text(profile.name)
                                        .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                                        .lineLimit(1)
                                    Spacer()
                                    if isActive {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(readablePrimary)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isActive ? readablePrimary.opacity(0.14) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        Divider().padding(.vertical, 4)
                    }

                    ForEach(filteredModels) { model in
                        let isActive = settings.activeSavedModelID == nil && model.id == settings.activeModel
                        Button {
                            settings.activeSavedModelID = nil
                            settings.setActiveModel(model.id)
                            showModelPopover = false
                        } label: {
                            HStack(spacing: 6) {
                                Text(model.id)
                                    .font(.system(size: 11.5, weight: isActive ? .semibold : .regular, design: .monospaced))
                                    .lineLimit(1)
                                Spacer()
                                if isActive {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(readablePrimary)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isActive ? readablePrimary.opacity(0.14) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 240)

            Divider()

            Button {
                showModelPopover = false
                actions.openSettings()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11.5))
                    Text(l10n.settings)
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .frame(width: 280)
        .environment(\.layoutDirection, settings.uiLanguage == .arabic ? .rightToLeft : .leftToRight)
    }

    private func iconButton(systemName: String, help: String, isActive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .medium))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .frame(width: 24, height: 24)
                .background(
                    Circle().fill(isActive ? readablePrimary.opacity(0.22) : Color.primary.opacity(0.06))
                )
                .foregroundStyle(isActive ? readablePrimary : Color.primary.opacity(0.85))
        }
        .buttonStyle(AuraTileButtonStyle())
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    // MARK: - Missing Key & Accessibility Banners
    private var accessibilityBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(.orange)
            Text(l10n.accessibilityRequiredForDrop)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(2)
            Spacer()
            Button(l10n.enableNow) {
                actions.requestAccessibility()
            }
            .buttonStyle(AccentButtonStyle())
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.orange.opacity(0.14))
        )
    }

    private var missingKeyBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "key.fill")
                .foregroundStyle(.orange)
            Text(l10n.missingAPIKeyBanner)
                .font(.system(size: 11.5, weight: .medium))
            Spacer()
            Button(l10n.configureNow) {
                actions.openSettings()
            }
            .buttonStyle(AccentButtonStyle())
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.orange.opacity(0.14))
        )
    }

    // MARK: - Context Section
    private var contextSection: some View {
        VStack(spacing: 6) {
            if state.capturedScopes.availableScopes.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(state.capturedScopes.availableScopes) { scope in
                            let selected = state.capturedScopes.activeScope == scope
                            serviceTile(
                                title: l10n.title(for: scope),
                                systemImage: scope == .word ? "textformat.abc" : (scope == .sentence ? "text.line.first.and.arrowtriangle.forward" : "text.alignleft"),
                                iconAccent: readablePrimary,
                                isHighlighted: selected
                            ) {
                                actions.switchScope(scope)
                            }
                        }
                    }
                }
            }

            if let img = state.capturedImage {
                HStack(spacing: 10) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 58, height: 46)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.20 : 0.16), lineWidth: 1)
                        )

                    VStack(alignment: .leading, spacing: 4) {
                        Text(l10n.title(for: .visionSearch))
                            .font(.system(size: 11.5, weight: .semibold))
                        if !state.capturedOCRText.isEmpty {
                            Button(action: actions.copyOCR) {
                                HStack(spacing: 5) {
                                    Image(systemName: state.didCopyOCR ? "checkmark.circle.fill" : "doc.on.doc")
                                        .foregroundStyle(state.didCopyOCR ? Color.green : readablePrimary)
                                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                                    Text(state.didCopyOCR ? l10n.copied : l10n.copyOCRText)
                                        .foregroundStyle(state.didCopyOCR ? Color.green : readablePrimary)
                                }
                                .font(.system(size: 11, weight: .medium))
                                .scaleEffect(state.didCopyOCR && !reduceMotion ? 1.04 : 1.0)
                                .animation(AuraMotion.morph(AuraMotion.press, reduceMotion: reduceMotion), value: state.didCopyOCR)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Spacer()

                    Button {
                        state.clearCapturedImage()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(l10n.clear)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $state.inputText)
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .environment(\.layoutDirection, layoutDir(state.inputWritingDirection))
                    .frame(height: state.capturedImage != nil ? 44 : 66)
                    .padding(6)
                    .voiceField(l10n)

                if state.inputText.isEmpty {
                    Text(l10n.selectedTextPlaceholder)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary.opacity(0.75))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .allowsHitTesting(false)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.14), lineWidth: 1)
            )
        }
    }

    private var tonePickerStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(WritingTone.allCases) { tone in
                    Button(l10n.title(for: tone)) {
                        actions.run(.tone, tone, nil)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(readablePrimary.opacity(0.16)))
                    .buttonStyle(AuraTileButtonStyle())
                }
            }
        }
    }

    private var unifiedLanguagePickerPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(settings.activeEnabledTranslationEngines) { engine in
                        let isActive = settings.translationEngine == engine
                        Button {
                            actions.switchEngine(engine)
                        } label: {
                            HStack(spacing: 4.5) {
                                TranslationEngineIconView(engine: engine, size: 14, accentTheme: settings.accentTheme)
                                Text(l10n.shortTitle(for: engine))
                                    .font(.system(size: 11, weight: isActive ? .semibold : .medium))
                            }
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(isActive ? readablePrimary.opacity(0.22) : Color.primary.opacity(0.06)))
                            .overlay(Capsule().strokeBorder(isActive ? readablePrimary.opacity(0.65) : Color.clear, lineWidth: 0.8))
                        }
                        .buttonStyle(AuraTileButtonStyle())
                        .accessibilityLabel(l10n.title(for: engine))
                        .accessibilityAddTraits(isActive ? .isSelected : [])
                    }
                }
            }

            SmartLanguagePickerView(
                settings: settings,
                selectedLanguage: state.lastTranslateTarget,
                searchQuery: $state.languageSearchQuery,
                onSelect: actions.switchLanguage
            )
        }
    }

    // MARK: - Output Section
    private var outputSection: some View {
        let outputDir = layoutDir(state.outputWritingDirection)

        return VStack(alignment: .leading, spacing: 7) {
            if let err = state.errorMessage, !state.hasOutput {
                errorCard(err)
            }
            if state.isChoosingSource {
                SourceChoiceCard(state: state, settings: settings, onRequestKeyboard: actions.requestKeyboard)
            }

            if let notice = state.statusNotice {
                Text(notice)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if state.showingSmartCard, let detection = state.smartContextDetection {
                PopupConversionCard(detection: detection, accent: readablePrimary)
            } else if let dictionary = state.dictionaryResult {
                PopupDictionaryCard(
                    result: dictionary,
                    l10n: l10n,
                    accent: readablePrimary,
                    secondary: readableSecondary,
                    direction: layoutDirection(for:)
                )
            } else {
                ScrollView {
                    if !state.hasOutput && !state.isStreaming {
                        VStack(spacing: 6) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 22))
                                .foregroundStyle(.secondary.opacity(0.5))
                            Text(settings.uiLanguage == .arabic
                                 ? "اختر أداة من الأعلى أو اكتب سؤالك في الأسفل"
                                 : "Pick an action above or ask anything below")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 130)
                    } else {
                        QuickPanelStreamingOutputView(
                            streamingOutput: state.streamingOutput,
                            direction: outputDir
                        )
                    }
                }
                .frame(minHeight: 84, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.14), lineWidth: 1)
                )
            }

            // The answer stopped half way: keep what arrived.
            if let err = state.errorMessage, state.hasOutput {
                errorCard(err)
            }

            if state.isStreaming || state.hasOutput || state.dictionaryResult != nil || state.showingSmartCard {
                let canReplace = state.hasSelectionContext
                    && state.errorMessage == nil
                    && state.dictionaryResult == nil
                    && !state.showingSmartCard

                HStack(spacing: 7) {
                    if state.isStreaming {
                        ProgressView()
                            .controlSize(.small)
                        Button(l10n.stop, action: actions.stop)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    } else {
                        // Single dominant primary CTA: Replace when editable selection exists, otherwise Copy.
                        if canReplace {
                            Button(action: actions.replace) {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.left.arrow.right")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(l10n.replaceInApp)
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                .foregroundStyle(settings.contrastOnAccent)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5.5)
                                .background(Capsule().fill(themePrimary))
                            }
                            .buttonStyle(AuraTileButtonStyle())
                        }

                        // Coordinated animated Copy pill (elevated to primary CTA when read-only).
                        Button(action: actions.copy) {
                            let isPrimaryCTA = !canReplace && !state.didCopyOutput
                            HStack(spacing: 5) {
                                Image(systemName: state.didCopyOutput ? "checkmark.circle.fill" : "doc.on.doc")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(
                                        state.didCopyOutput
                                            ? (colorScheme == .dark ? Color.green : Color(red: 0.05, green: 0.48, blue: 0.22))
                                            : (isPrimaryCTA ? settings.contrastOnAccent : Color.primary)
                                    )
                                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                                Text(state.didCopyOutput ? l10n.copied : l10n.copy)
                                    .font(.system(size: 11.5, weight: isPrimaryCTA ? .semibold : .medium))
                                    .foregroundStyle(
                                        state.didCopyOutput
                                            ? (colorScheme == .dark ? Color.green : Color(red: 0.05, green: 0.48, blue: 0.22))
                                            : (isPrimaryCTA ? settings.contrastOnAccent : Color.primary)
                                    )
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                            .background(
                                Capsule().fill(
                                    state.didCopyOutput
                                        ? Color.green.opacity(0.16)
                                        : (isPrimaryCTA ? themePrimary : Color.primary.opacity(0.08))
                                )
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    state.didCopyOutput
                                        ? Color.green.opacity(0.5)
                                        : (isPrimaryCTA ? Color.clear : Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.14)),
                                    lineWidth: 1
                                )
                            )
                            .scaleEffect(state.didCopyOutput && !reduceMotion ? 1.04 : 1.0)
                            .animation(AuraMotion.morph(AuraMotion.press, reduceMotion: reduceMotion), value: state.didCopyOutput)
                        }
                        .buttonStyle(AuraTileButtonStyle())

                        if state.dictionaryResult == nil && !state.showingSmartCard && (state.lastActionWasTranslate || !state.conversationHistory.isEmpty) {
                            Button(action: actions.regenerate) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11, weight: .semibold))
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(Color.primary.opacity(0.08)))
                            }
                            .buttonStyle(AuraTileButtonStyle())
                            .help(l10n.regenerate)
                            .accessibilityLabel(l10n.regenerate)
                        }

                        if settings.isBuiltInExtensionEnabled(.readAloud) {
                            let spoken = state.dictionaryResult?.word ?? (state.outputText.isEmpty ? state.inputText : state.outputText)
                            if !spoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button {
                                    actions.speak(spoken)
                                } label: {
                                    Image(systemName: state.isSpeaking ? "stop.fill" : "speaker.wave.2")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(state.isSpeaking ? readablePrimary : Color.primary)
                                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                                        .frame(width: 26, height: 26)
                                        .background(Circle().fill(state.isSpeaking ? readablePrimary.opacity(0.18) : Color.primary.opacity(0.08)))
                                }
                                .buttonStyle(AuraTileButtonStyle())
                                .help(state.isSpeaking ? l10n.stopSpeaking : l10n.speakAloud)
                                .accessibilityLabel(state.isSpeaking ? l10n.stopSpeaking : l10n.speakAloud)
                            }
                        }

                        if let link = state.dictionaryResult?.externalURL,
                           let url = URL(string: link),
                           ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Image(systemName: "safari")
                                    .font(.system(size: 11, weight: .semibold))
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(Color.primary.opacity(0.08)))
                            }
                            .buttonStyle(AuraTileButtonStyle())
                            .help(l10n.openInBrowser)
                            .accessibilityLabel(l10n.openInBrowser)
                        }

                        if state.lastActionWasTranslate {
                            Button {
                                withAnimation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion)) {
                                    state.showEngineDropdown = false
                                    state.showLanguagePicker.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(state.lastTranslateTarget.flagEmoji)
                                        .font(.system(size: 11))
                                    Text(l10n.shortLanguageTitle(for: state.lastTranslateTarget))
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                    Image(systemName: state.showLanguagePicker ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4.5)
                                .background(Capsule().fill(readableSecondary.opacity(state.showLanguagePicker ? 0.24 : 0.14)))
                                .overlay(
                                    Capsule().strokeBorder(readableSecondary.opacity(state.showLanguagePicker ? 0.55 : 0.24), lineWidth: 0.8)
                                )
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .buttonStyle(AuraTileButtonStyle())
                            .accessibilityLabel(l10n.changeLanguage)
                            .accessibilityValue(l10n.title(for: state.lastTranslateTarget))

                            let currentEngine = state.activeTranslationEngineUsed ?? settings.translationEngine
                            Button {
                                withAnimation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion)) {
                                    state.showLanguagePicker = false
                                    state.showEngineDropdown.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    TranslationEngineIconView(engine: currentEngine, size: 13.5, accentTheme: settings.accentTheme)
                                    Text(l10n.shortTitle(for: currentEngine))
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                    Image(systemName: state.showEngineDropdown ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4.5)
                                .background(Capsule().fill(readablePrimary.opacity(state.showEngineDropdown ? 0.24 : 0.14)))
                                .overlay(
                                    Capsule().strokeBorder(readablePrimary.opacity(state.showEngineDropdown ? 0.55 : 0.24), lineWidth: 0.8)
                                )
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .buttonStyle(AuraTileButtonStyle())
                            .accessibilityLabel(l10n.chooseTranslationService)
                            .accessibilityValue(l10n.title(for: currentEngine))
                        }
                    }
                    Spacer(minLength: 0)
                }

                if state.lastActionWasTranslate && state.showEngineDropdown {
                    engineDropdownCard
                }
            }
        }
    }

    @ViewBuilder
    private func errorCard(_ message: String) -> some View {
        if !settings.freeModel.isEmpty && settings.selectedProvider == .auto {
            Button(l10n.switchToAuto) { settings.freeModel = "" }
                .buttonStyle(AccentButtonStyle())
        }
        AIErrorCard(
            state: state,
            settings: settings,
            message: message,
            showsSettingsButton: state.errorKind == .missingKey || state.errorKind == .badKey || state.errorKind == .freeTextOnly,
            onOpenSettings: actions.openSettings
        )
    }

    private var engineDropdownCard: some View {
        let currentEngine = state.activeTranslationEngineUsed ?? settings.translationEngine
        return VStack(spacing: 4) {
            ForEach(settings.activeEnabledTranslationEngines) { engine in
                let isSelected = engine == currentEngine
                Button {
                    actions.switchEngine(engine)
                } label: {
                    HStack(spacing: 9) {
                        TranslationEngineIconView(engine: engine, size: 18, accentTheme: settings.accentTheme)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(l10n.title(for: engine))
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(.primary)
                            Text(l10n.subtitle(for: engine, activeModel: settings.activeModelLabel))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(readablePrimary)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? readablePrimary.opacity(0.14) : Color.primary.opacity(0.04))
                    )
                }
                .buttonStyle(AuraTileButtonStyle())
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8)
                )
        )
        .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 4)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
    }

    // MARK: - History Drawer
    private var historyDrawer: some View {
        VStack(spacing: 8) {
            HStack {
                Text(l10n.history)
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                if !history.items.isEmpty {
                    Button(l10n.clearHistory) {
                        history.clear()
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.link)
                }
            }

            if history.items.isEmpty {
                Spacer()
                Text(l10n.noHistoryYet)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(history.items) { item in
                            Button {
                                state.dictionaryResult = nil
                                state.showingSmartCard = false
                                state.outputText = item.outputText
                                state.showHistory = false
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(item.actionTitle)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(readablePrimary)
                                        Spacer()
                                        Text(item.timestamp, style: .time)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(item.outputText)
                                        .font(.system(size: 11.5))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                        .foregroundStyle(.primary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .environment(\.layoutDirection, layoutDirection(for: item.outputText))
                                }
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                            }
                            .buttonStyle(AuraTileButtonStyle())
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - Single Mode-Aware Input Bar (Follow-up or Ask AI)
    private var bottomInputBar: some View {
        let followUpMode = isFollowUpInputActive
        let textBinding = followUpMode ? $state.followUpInput : $state.askInput
        let currentText = followUpMode ? state.followUpInput : state.askInput
        let isEmptyText = currentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let canSend = followUpMode ? !isEmptyText : (!isEmptyText || state.capturedImageBase64 != nil)

        return HStack(spacing: 8) {
            if canUseFollowUpBar {
                Button {
                    withAnimation(AuraMotion.morph(AuraMotion.press, reduceMotion: reduceMotion)) {
                        forceAskMode.toggle()
                    }
                } label: {
                    Image(systemName: followUpMode ? "arrow.turn.down.right" : "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(readablePrimary)
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(readablePrimary.opacity(0.14)))
                }
                .buttonStyle(AuraTileButtonStyle())
                .help(followUpMode ? l10n.title(for: .askAI) : l10n.followUpPlaceholder)
                .accessibilityLabel(followUpMode ? l10n.title(for: .askAI) : l10n.followUpPlaceholder)
            }

            TextField(
                followUpMode ? l10n.followUpPlaceholder : l10n.askAIPlaceholder,
                text: textBinding
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .environment(\.layoutDirection, layoutDirection(for: currentText))
            .voiceField(l10n)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
            .onSubmit {
                if followUpMode { actions.followUp() } else { actions.ask() }
            }

            Button {
                if followUpMode { actions.followUp() } else { actions.ask() }
            } label: {
                Image(systemName: followUpMode ? "arrow.up" : "paperplane.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(themePrimary))
                    .foregroundStyle(settings.contrastOnAccent)
            }
            .buttonStyle(AuraTileButtonStyle())
            .disabled(!canSend)
            .accessibilityLabel(l10n.send)
        }
    }
}
