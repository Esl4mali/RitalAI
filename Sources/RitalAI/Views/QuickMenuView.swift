import AppKit
import RitalAICore
import SwiftUI

public enum MenuView: Equatable, Sendable {
    case grid, translate, improve, understand, reply, ask, summarize, fix, more, tones, reference, text

    init(_ item: MenuItem) {
        switch item {
        case .translate: self = .translate
        case .improve: self = .improve
        case .understand: self = .understand
        case .reply: self = .reply
        case .ask: self = .ask
        case .summarize: self = .summarize
        case .fix: self = .fix
        }
    }
}

public enum MenuPick: Equatable, Sendable {
    case language, engine
}

extension MenuItem {
    var icon: Lucide {
        switch self {
        case .translate: return .languages
        case .improve: return .wandSparkles
        case .understand: return .lightbulb
        case .reply: return .reply
        case .ask: return .messageCircleQuestion
        case .summarize: return .shortText
        case .fix: return .fix
        }
    }
}

private struct Tile {
    let label: String
    let icon: Lucide
    let action: () -> Void
}

/// The whole menu: a small grid that morphs into one card per tool. Mirrors Android's `QuickMenu.kt`.
/// With `page` it is the lower half of the home screen: full width, larger, under its own text field.
struct QuickMenuView: View {
    @ObservedObject var state: QuickPanelState
    @ObservedObject var settings: SettingsStore
    let actions: PanelActions
    var page = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var question = ""
    /// A tool was tapped on the page before there was anything to work on.
    @State private var needsText = false

    private var l10n: L10n { settings.l10n }
    private var colors: MenuColors { .of(colorScheme) }
    private var scale: CGFloat { CGFloat(settings.uiScale) / 100 * (page ? 1.2 : 1) }
    private func u(_ value: CGFloat) -> CGFloat { value * scale }

    private var hasText: Bool {
        !state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var narrow: Bool {
        state.menuPick == nil && (state.menuView == .grid || state.menuView == .more)
    }

    private var viewKey: String { "\(state.menuView)-\(String(describing: state.menuPick))" }

    private var morph: Animation? {
        reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.26)
    }

    var body: some View {
        Group {
            if page { pageCard } else { floatingCard }
        }
        .environment(\.layoutDirection, settings.uiLanguage == .arabic ? .rightToLeft : .leftToRight)
    }

    private var views: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .id(viewKey)
        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .identity))
    }

    private var pageCard: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return views
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(u(8))
            .background(shape.fill(colors.bg))
            .clipShape(shape)
            .overlay(shape.strokeBorder(colors.line, lineWidth: 1))
            .animation(morph, value: viewKey)
            .onChange(of: hasText) { _, has in
                needsText = false
                // Emptying the field leaves nothing for a result card to be about.
                if !has && ![MenuView.grid, .ask, .more].contains(state.menuView) { backToGrid() }
            }
    }

    private var floatingCard: some View {
        let shape = RoundedRectangle(cornerRadius: u(20), style: .continuous)
        return views
        .frame(width: u(narrow ? 222 : 272), alignment: .leading)
        .padding(u(10))
        .background(shape.fill(colors.bg))
        .clipShape(shape)
        .overlay(shape.strokeBorder(colors.line, lineWidth: 1))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.36 : 0.17), radius: 12, y: 5)
        .opacity(settings.uiOpacity)
        .animation(morph, value: viewKey)
        .fixedSize()
        .background(
            GeometryReader { geometry in
                Color.clear
                    .onAppear { actions.sizeChanged(geometry.size) }
                    .onChange(of: geometry.size) { _, size in actions.sizeChanged(size) }
            }
        )
        .modifier(MenuEntrance(progress: state.menuProgress, closing: state.menuClosing, origin: state.menuOrigin, slide: state.menuSlide))
        .padding(QuickPanelController.popupShadowPad)
    }

    @ViewBuilder
    private var content: some View {
        if state.needsAccessibilityAction {
            note(l10n.accessibilityRequiredForDrop)
            segment([l10n.enableNow], selected: -1) { _ in actions.requestAccessibility() }
        }
        if let notice = state.statusNotice { note(notice) }
        if state.capturedScopes.availableScopes.count > 1 && state.menuView == .grid {
            let scopes = state.capturedScopes.availableScopes
            segment(scopes.map { l10n.title(for: $0) }, selected: scopes.firstIndex(of: state.capturedScopes.activeScope) ?? -1) {
                actions.switchScope(scopes[$0])
            }
            .padding(.bottom, u(8))
        }

        // The page shows what translates, and into what, before anything is asked for.
        if page && state.menuPick == nil && (state.menuView == .grid || state.menuView == .translate) {
            translationChoices
                .padding(.bottom, u(6))
        }
        if page && needsText && !hasText {
            note(l10n.text("اكتب أو الصق نصًا أولًا.", "Type or paste some text first."))
        }

        if state.menuPick == .language {
            header(l10n.translateTo, onBack: { state.menuPick = nil }) { EmptyView() }
            optionList(languages, selected: currentLanguage, title: title(of:)) {
                state.menuPick = nil
                if page {
                    // Over an empty field it waits for the next translation.
                    guard hasText else {
                        state.pageTarget = $0
                        return
                    }
                    state.pageTarget = nil
                    state.menuView = .translate
                }
                actions.switchLanguage($0)
            }
        } else if state.menuPick == .engine {
            header(l10n.translationProvider, onBack: { state.menuPick = nil }) { EmptyView() }
            optionList(settings.activeEnabledTranslationEngines, selected: currentEngine, title: { l10n.title(for: $0) }) {
                state.menuPick = nil
                let fromPageGrid = page && state.menuView == .grid && hasText
                // With nothing to translate this only remembers the choice.
                actions.switchEngine($0)
                // Picked on the page's grid, the translation needs its card to show in.
                if fromPageGrid { actions.openMenu(.translate) }
            }
        } else {
            switch state.menuView {
            case .grid:
                MenuGrid(tiles: gridTiles, colors: colors, scale: scale, seconds: settings.motionSeconds)
            case .more:
                header(l10n.moreActions, onBack: backToGrid) { EmptyView() }
                ScrollView {
                    MenuGrid(tiles: moreTiles, colors: colors, scale: scale, seconds: settings.motionSeconds)
                }
                // The page scrolls as a whole; only the popup needs a list of its own.
                .frame(height: page ? CGFloat((moreTiles.count + 2) / 3) * u(55) : min(CGFloat((moreTiles.count + 2) / 3) * u(55), u(260)))
            case .tones:
                header(l10n.tones, onBack: { state.menuView = .more }) { EmptyView() }
                optionList(WritingTone.allCases, selected: state.lastTone, title: { l10n.title(for: $0) }) { tone in
                    state.menuView = .reference
                    actions.run(.tone, tone, nil)
                }
            case .text:
                textEditor
            default:
                resultCard
            }
        }
    }

    private func backToGrid() {
        actions.resetResult()
        state.menuPick = nil
        state.menuView = .grid
    }

    // MARK: - Grid

    private var gridTiles: [Tile] {
        var tiles = settings.menuItems.map(itemTile)
        if hasText {
            // Copying the text sits right after Translate, or first without it.
            let place = settings.menuItems.firstIndex(of: .translate).map { $0 + 1 } ?? 0
            tiles.insert(Tile(label: l10n.copy, icon: state.didCopyInput ? .check : .copy, action: actions.copyInput), at: place)
        }
        tiles.append(Tile(label: l10n.moreActions, icon: .ellipsis) { state.menuView = .more })
        return tiles
    }

    private func itemTile(_ item: MenuItem) -> Tile {
        Tile(label: l10n.menuItem(item), icon: item.icon) {
            // Asking needs no text; the other tools work on it.
            if item == .ask {
                needsText = false
                actions.openMenu(.ask)
            } else { onText { actions.openMenu(MenuView(item)) } }
        }
    }

    /// On the page an empty field gets a hint instead of an empty card.
    private func onText(_ action: () -> Void) {
        if page && !hasText { needsText = true } else { action() }
    }

    private var moreTiles: [Tile] {
        var tiles = MenuItem.allCases.filter { !settings.menuItems.contains($0) }.map(itemTile)
        tiles.append(Tile(label: l10n.title(for: BuiltInExtensionID.dictionary), icon: .bookOpen) {
            onText {
                state.menuView = .reference
                actions.dictionary()
            }
        })
        tiles.append(Tile(label: l10n.title(for: BuiltInExtensionID.wikipedia), icon: .globe) {
            onText {
                state.menuView = .reference
                actions.wikipedia()
            }
        })
        tiles.append(Tile(label: l10n.searchShort, icon: .search) {
            onText {
                var parts = URLComponents(string: "https://www.google.com/search")
                parts?.queryItems = [URLQueryItem(name: "q", value: state.inputText)]
                if hasText, let url = parts?.url { NSWorkspace.shared.open(url) }
            }
        })
        tiles.append(Tile(label: l10n.visual, icon: .scan, action: actions.circleToSearch))
        tiles.append(Tile(label: l10n.settings, icon: .settings, action: actions.openSettingsHome))
        tiles.append(Tile(label: l10n.tones, icon: .mood) { onText { state.menuView = .tones } })
        for action in [WritingAction.rewrite, .expand] {
            tiles.append(Tile(label: settings.displayTitle(for: action), icon: action == .expand ? .expand : .wandSparkles) {
                onText {
                    state.menuView = .reference
                    actions.run(action, nil, nil)
                }
            })
        }
        if state.smartContextDetection != nil {
            tiles.append(Tile(label: l10n.text("تحويل", "Convert"), icon: .calculator) {
                onText {
                    state.menuView = .reference
                    actions.convert()
                }
            })
        }
        for prompt in settings.customPrompts {
            tiles.append(Tile(label: prompt.title, icon: .person) {
                onText {
                    state.menuView = .reference
                    actions.runCustom(prompt)
                }
            })
        }
        for ext in settings.externalExtensions where ext.isEnabled {
            tiles.append(Tile(label: ext.name, icon: .extensionPiece) {
                onText {
                    state.menuView = .reference
                    actions.external(ext)
                }
            })
        }
        // The page has its own field and paste button, and it is the full window already.
        if !page {
            tiles.append(Tile(label: l10n.edit, icon: .edit) { state.menuView = .text })
            tiles.append(Tile(label: l10n.paste, icon: .paste) {
                if let clip = QuickPanelController.readSafeClipboardText(), !clip.isEmpty { state.inputText = clip }
                state.menuView = .text
            })
            tiles.append(Tile(label: l10n.openFullPanelLabel, icon: .apps, action: actions.expand))
        }
        // Kept from the Mac popup.
        tiles.append(Tile(label: state.isPinned ? l10n.unpinPanel : l10n.pinPanel, icon: .pin) { state.isPinned.toggle() })
        return tiles
    }

    // MARK: - Cards

    private var replies: [SmartReplies.Reply] {
        state.menuView == .reply && !state.isStreaming ? SmartReplies.parse(state.outputText) : []
    }

    private var shown: String {
        if state.menuView == .reply {
            // Half an answer of JSON is not worth showing.
            if state.isStreaming { return "" }
            let list = replies
            return list.isEmpty ? state.outputText : list[min(state.menuSub, list.count - 1)].text
        }
        return state.outputText
    }

    private var cardTitle: String {
        switch state.menuView {
        case .translate: return l10n.menuItem(.translate)
        case .improve: return l10n.menuItem(.improve)
        case .understand: return l10n.menuItem(.understand)
        case .reply: return l10n.menuItem(.reply)
        case .ask: return l10n.menuItem(.ask)
        case .summarize: return l10n.menuItem(.summarize)
        case .fix: return l10n.menuItem(.fix)
        default: return state.lastActionTitle.isEmpty ? l10n.moreActions : state.lastActionTitle
        }
    }

    @ViewBuilder
    private var resultCard: some View {
        header(cardTitle, onBack: backToGrid) { headerButtons }

        let chips: [String] = {
            switch state.menuView {
            case .improve: return [l10n.fixShort, l10n.formal, l10n.shorter]
            case .understand: return [l10n.explainShort, l10n.summarizeShort, l10n.bullets]
            case .reply: return replies.map(\.label)
            default: return []
            }
        }()
        if !chips.isEmpty {
            segment(chips, selected: state.menuSub, height: 27, size: 10.5) { index in
                if state.menuView == .reply { state.menuSub = index } else { actions.runChip(index) }
            }
            .padding(.top, u(8))
        }

        if state.isChoosingSource {
            SourceChoiceCard(state: state, settings: settings, onRequestKeyboard: actions.requestKeyboard)
                .padding(.top, u(8))
        }
        if state.showingSmartCard, let detection = state.smartContextDetection {
            PopupConversionCard(detection: detection, accent: colors.text)
                .padding(.top, u(8))
        } else if let dictionary = state.dictionaryResult {
            PopupDictionaryCard(
                result: dictionary,
                l10n: l10n,
                accent: colors.text,
                secondary: colors.muted,
                direction: direction(of:)
            )
            .padding(.top, u(8))
        } else if state.isStreaming && (state.menuView == .reply || !state.hasOutput) {
            working
        } else if state.menuView == .reply {
            if !shown.isEmpty { answer(shown) }
        } else if state.hasOutput {
            MenuStreamText(stream: state.streamingOutput, colors: colors, scale: scale, maxHeight: u(page ? 180 : 110), direction: direction(of:))
        }

        if let error = state.errorMessage {
            if state.menuView == .reply { note(l10n.replyNeedsAi) }
            AIErrorCard(
                state: state,
                settings: settings,
                message: error,
                showsSettingsButton: state.errorKind == .missingKey || state.errorKind == .badKey || state.errorKind == .freeTextOnly,
                onOpenSettings: actions.openSettings
            )
            .padding(.top, u(8))
            if !settings.freeModel.isEmpty && settings.selectedProvider == .auto {
                segment([l10n.switchToAuto], selected: -1) { _ in
                    settings.freeModel = ""
                    actions.regenerate()
                }
                .padding(.top, u(4))
            }
        }

        if state.menuView == .ask { askField }

        if state.menuView == .translate {
            // The page has them above the card.
            if !page {
                translationChoices
                    .padding(.top, u(4))
            }
        } else if !page && state.hasOutput && !state.isStreaming && state.menuView != .reply && state.dictionaryResult == nil && !state.showingSmartCard {
            segment([l10n.title(for: WritingAction.translate)], selected: -1) { _ in actions.translateOutput() }
                .padding(.top, u(4))
        }
    }

    @ViewBuilder
    private var headerButtons: some View {
        if state.isStreaming {
            headerButton(.stop, l10n.stop, actions.stop)
        } else if !shown.isEmpty {
            let text = shown
            if state.hasSelectionContext && state.errorMessage == nil && state.dictionaryResult == nil {
                headerButton(.replace, l10n.replaceInApp) { actions.replaceText(text) }
            }
            if settings.isBuiltInExtensionEnabled(.readAloud) {
                headerButton(state.isSpeaking ? .stop : .volume, state.isSpeaking ? l10n.stopSpeaking : l10n.speakAloud) {
                    actions.speak(text)
                }
            }
            ShareLink(item: text) {
                LucideIcon(icon: .share, size: u(16), color: colors.muted)
                    .frame(width: u(32), height: u(32))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(l10n.text("مشاركة", "Share"))
            headerButton(.refresh, l10n.regenerate, actions.regenerate)
            headerButton(state.didCopySmartChip ? .check : .copy, l10n.copy) { actions.copySmartValue(text) }
        }
    }

    private var askField: some View {
        let send = {
            let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !asked.isEmpty else { return }
            if !state.conversationHistory.isEmpty && !state.outputText.isEmpty {
                state.followUpInput = asked
                actions.followUp()
            } else {
                state.askInput = asked
                actions.ask()
            }
            question = ""
        }
        return field(l10n.askAboutText, text: $question, lines: 3, onSend: send)
            .padding(.top, u(6))
    }

    @ViewBuilder
    private var textEditor: some View {
        header(l10n.edit, onBack: backToGrid) { EmptyView() }
        field(l10n.selectedTextPlaceholder, text: $state.inputText, lines: 4, onSend: nil)
            .padding(.top, u(8))
        if state.capturedImageBase64 != nil {
            segment([l10n.title(for: WritingAction.visionSearch)], selected: -1) { _ in
                state.menuView = .reference
                actions.ask()
            }
            .padding(.top, u(4))
        }
        if hasText {
            segment([l10n.copy], selected: -1) { _ in actions.copyInput() }
                .padding(.top, u(4))
        }
    }

    private func focusField() {
        actions.requestKeyboard()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            focused = true
        }
    }

    private func field(_ placeholder: String, text: Binding<String>, lines: Int, onSend: (() -> Void)?) -> some View {
        HStack(spacing: u(4)) {
            TextField(placeholder, text: text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: u(13)))
                .foregroundStyle(colors.text)
                .lineLimit(1...lines)
                .focused($focused)
                .environment(\.layoutDirection, direction(of: text.wrappedValue))
                .onSubmit { onSend?() }
                .simultaneousGesture(TapGesture().onEnded { focusField() })
            VoiceButton(l10n: l10n, tint: colors.muted, size: u(30), focus: focusField)
            if let onSend {
                Button(action: onSend) {
                    LucideIcon(icon: .arrowUp, size: u(16), color: colors.bg)
                        .frame(width: u(30), height: u(30))
                        .background(Circle().fill(colors.strong))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.send)
            }
        }
        .padding(.leading, u(12))
        .padding(.trailing, u(4))
        .padding(.vertical, u(4))
        .background(RoundedRectangle(cornerRadius: u(14)).fill(colors.chip))
    }

    // MARK: - Translation choices

    private var translationChoices: some View {
        // With an empty field there is no text to choose by yet.
        let language = hasText || state.pageTarget != nil || state.menuView != .grid ? currentLanguage : settings.defaultTranslateTarget
        return HStack(spacing: 1) {
            footButton(.globe, title(of: language)) { state.menuPick = .language }
            footButton(.server, l10n.shortTitle(for: currentEngine)) { state.menuPick = .engine }
        }
        .background(colors.line)
        .clipShape(RoundedRectangle(cornerRadius: u(10)))
    }

    private var currentLanguage: TranslationLanguage {
        let chosen = state.lastActionWasTranslate ? state.lastTranslateTarget : state.pageTarget ?? settings.autoTarget(for: state.inputText)
        return chosen.resolvedTarget(for: String(state.inputText.prefix(512)))
    }

    private var currentEngine: TranslationEngine {
        state.activeTranslationEngineUsed ?? settings.translationEngine
    }

    private var languages: [TranslationLanguage] {
        var seen = Set<TranslationLanguage>([.auto])
        return ([settings.myLanguage, settings.otherLanguage] + state.orderedTargetLanguages + TranslationLanguage.allCases)
            .filter { seen.insert($0).inserted }
    }

    private func title(of language: TranslationLanguage) -> String {
        settings.uiLanguage == .arabic ? language.arabicName : language.englishName
    }

    private func direction(of text: String) -> LayoutDirection {
        LanguageDetector.writingDirection(for: String(text.prefix(256)), fallback: settings.uiLanguage) == .rtl ? .rightToLeft : .leftToRight
    }

    // MARK: - Pieces

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: u(12)))
            .foregroundStyle(colors.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(u(6))
    }

    private var working: some View {
        ProgressView()
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .padding(u(14))
    }

    private func answer(_ text: String) -> some View {
        MenuText(text: text, colors: colors, scale: scale, maxHeight: u(page ? 180 : 110), direction: direction(of: text))
    }

    private func header<Actions: View>(_ title: String, onBack: @escaping () -> Void, @ViewBuilder actions: () -> Actions) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button(action: onBack) {
                    HStack(spacing: u(5)) {
                        LucideIcon(icon: .chevronRight, size: u(18), color: colors.muted)
                            .rotationEffect(.degrees(settings.uiLanguage == .arabic ? 0 : 180))
                        Text(title)
                            .font(.system(size: u(12)))
                            .foregroundStyle(colors.muted)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(height: u(32))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                actions()
            }
            .frame(height: u(37))
            Rectangle().fill(colors.line).frame(height: 1)
        }
    }

    private func headerButton(_ icon: Lucide, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            LucideIcon(icon: icon, size: u(16), color: colors.muted)
                .frame(width: u(32), height: u(32))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func segment(_ labels: [String], selected: Int, height: CGFloat = 34, size: CGFloat = 11.5, onPick: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 1) {
            ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                Button { onPick(index) } label: {
                    Text(label)
                        .font(.system(size: u(size)))
                        .foregroundStyle(index == selected ? colors.strong : colors.muted)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: u(height))
                        .background(index == selected ? colors.chip : colors.bg)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(colors.line)
        .clipShape(RoundedRectangle(cornerRadius: u(10)))
    }

    private func footButton(_ icon: Lucide, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: u(6)) {
                LucideIcon(icon: icon, size: u(15), color: colors.muted)
                Text(label)
                    .font(.system(size: u(11.5)))
                    .foregroundStyle(colors.muted)
                    .lineLimit(1)
                LucideIcon(icon: .chevronDown, size: u(15), color: colors.muted)
            }
            .frame(maxWidth: .infinity)
            .frame(height: u(36))
            .background(colors.bg)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Choices unfold inside the card: rows and a check mark, never a system menu.
    private func optionList<T: Hashable>(_ options: [T], selected: T?, title: @escaping (T) -> String, onPick: @escaping (T) -> Void) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(options, id: \.self) { option in
                    Button { onPick(option) } label: {
                        HStack {
                            Text(title(option)).font(.system(size: u(12.5))).foregroundStyle(colors.text)
                            Spacer()
                            if option == selected { LucideIcon(icon: .check, size: u(16), color: colors.text) }
                        }
                        .padding(.horizontal, u(14))
                        .frame(height: u(40))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Rectangle().fill(colors.line).frame(height: 1)
                }
            }
        }
        .frame(height: min(CGFloat(options.count) * u(41), u(200)))
        .padding(.top, u(8))
    }
}

/// Cells separated by hairlines, three to a row.
private struct MenuGrid: View {
    let tiles: [Tile]
    let colors: MenuColors
    let scale: CGFloat
    let seconds: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var clock: Double = 0

    var body: some View {
        VStack(spacing: 1) {
            ForEach(Array(stride(from: 0, to: tiles.count, by: 3)), id: \.self) { start in
                HStack(spacing: 1) {
                    ForEach(0..<3, id: \.self) { column in
                        if start + column < tiles.count {
                            cell(tiles[start + column], index: start + column)
                        } else {
                            colors.bg.frame(maxWidth: .infinity).frame(height: 54 * scale)
                        }
                    }
                }
            }
        }
        .background(colors.line)
        .clipShape(RoundedRectangle(cornerRadius: 10 * scale))
        .onAppear {
            if reduceMotion {
                clock = 1
            } else {
                withAnimation(.linear(duration: seconds * 0.8)) { clock = 1 }
            }
        }
    }

    private func cell(_ tile: Tile, index: Int) -> some View {
        Button(action: tile.action) {
            VStack(spacing: 4 * scale) {
                LucideIcon(icon: tile.icon, size: 18 * scale, color: colors.tile)
                    .modifier(IconPop(clock: clock, index: index))
                Text(tile.label)
                    .font(.system(size: 10.5 * scale))
                    .foregroundStyle(colors.tile)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54 * scale)
            .background(colors.bg)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// An answer that scrolls once it is taller than `maxHeight`.
struct MenuText: View {
    let text: String
    let colors: MenuColors
    let scale: CGFloat
    let maxHeight: CGFloat
    let direction: LayoutDirection
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 13.5 * scale))
                .lineSpacing(6 * scale)
                .foregroundStyle(colors.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12 * scale)
                .padding(.vertical, 10 * scale)
                .background(
                    GeometryReader { geometry in
                        Color.clear
                            .onAppear { height = geometry.size.height }
                            .onChange(of: geometry.size.height) { _, value in height = value }
                    }
                )
        }
        .frame(height: min(max(height, 28), maxHeight))
        .environment(\.layoutDirection, direction)
    }
}

/// Redraws while the answer streams, without redrawing the whole card.
struct MenuStreamText: View {
    @ObservedObject var stream: StreamingOutputStore
    let colors: MenuColors
    let scale: CGFloat
    let maxHeight: CGFloat
    let direction: (String) -> LayoutDirection

    var body: some View {
        MenuText(text: stream.text, colors: colors, scale: scale, maxHeight: maxHeight, direction: direction(stream.text))
    }
}
