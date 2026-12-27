import AppKit
import RitalAICore
import SwiftUI

/// The only place for the popup's radii, spacing, sizes and motion.
enum PopupTokens {
    static let popupRadius: CGFloat = 18
    static let cardRadius: CGFloat = 12
    static let tileRadius: CGFloat = 10
    static let space: CGFloat = 6
    static let padding: CGFloat = 10
    /// Content widths; with the padding the popup stays within about 430.
    static let wideWidth: CGFloat = 400
    static let emptyWidth: CGFloat = 356
    static let rowLimit: CGFloat = 408
    static let minWidth: CGFloat = 200
    static let resultMaxHeight: CGFloat = 240
    static let spring = Animation.spring(response: 0.26, dampingFraction: 0.88)
    static let exit = Animation.easeIn(duration: 0.13)
    static let reducedFade = Animation.easeOut(duration: 0.12)
}

/// Shared actions between Quick Popup and Full Quick Panel.
public struct PanelActions {
    public var run: (WritingAction, WritingTone?, TranslationLanguage?) -> Void = { _, _, _ in }
    public var runCustom: (CustomPrompt) -> Void = { _ in }
    public var ask: () -> Void = {}
    public var followUp: () -> Void = {}
    public var stop: () -> Void = {}
    public var replace: () -> Void = {}
    public var copy: () -> Void = {}
    public var copyInput: () -> Void = {}
    public var copyOCR: () -> Void = {}
    public var translateOutput: () -> Void = {}
    public var regenerate: () -> Void = {}
    public var switchEngine: (TranslationEngine) -> Void = { _ in }
    public var switchLanguage: (TranslationLanguage) -> Void = { _ in }
    public var completeAppleTranslation: (UUID, Result<String, Error>) -> Void = { _, _ in }
    public var convert: () -> Void = {}
    public var dictionary: () -> Void = {}
    public var wikipedia: () -> Void = {}
    public var external: (ExternalExtension) -> Void = { _ in }
    public var circleToSearch: () -> Void = {}
    public var switchScope: (TextScope) -> Void = { _ in }
    public var speak: (String) -> Void = { _ in }
    public var back: () -> Void = {}
    public var expand: () -> Void = {}
    public var close: () -> Void = {}
    public var requestKeyboard: () -> Void = {}
    public var requestAccessibility: () -> Void = {}
    public var openSettings: () -> Void = {}
    public var sizeChanged: (CGSize) -> Void = { _ in }

    public init(
        run: @escaping (WritingAction, WritingTone?, TranslationLanguage?) -> Void = { _, _, _ in },
        runCustom: @escaping (CustomPrompt) -> Void = { _ in },
        ask: @escaping () -> Void = {},
        followUp: @escaping () -> Void = {},
        stop: @escaping () -> Void = {},
        replace: @escaping () -> Void = {},
        copy: @escaping () -> Void = {},
        copyInput: @escaping () -> Void = {},
        copyOCR: @escaping () -> Void = {},
        translateOutput: @escaping () -> Void = {},
        regenerate: @escaping () -> Void = {},
        switchEngine: @escaping (TranslationEngine) -> Void = { _ in },
        switchLanguage: @escaping (TranslationLanguage) -> Void = { _ in },
        completeAppleTranslation: @escaping (UUID, Result<String, Error>) -> Void = { _, _ in },
        convert: @escaping () -> Void = {},
        dictionary: @escaping () -> Void = {},
        wikipedia: @escaping () -> Void = {},
        external: @escaping (ExternalExtension) -> Void = { _ in },
        circleToSearch: @escaping () -> Void = {},
        switchScope: @escaping (TextScope) -> Void = { _ in },
        speak: @escaping (String) -> Void = { _ in },
        back: @escaping () -> Void = {},
        expand: @escaping () -> Void = {},
        close: @escaping () -> Void = {},
        requestKeyboard: @escaping () -> Void = {},
        requestAccessibility: @escaping () -> Void = {},
        openSettings: @escaping () -> Void = {},
        sizeChanged: @escaping (CGSize) -> Void = { _ in }
    ) {
        self.run = run
        self.runCustom = runCustom
        self.ask = ask
        self.followUp = followUp
        self.stop = stop
        self.replace = replace
        self.copy = copy
        self.copyInput = copyInput
        self.copyOCR = copyOCR
        self.translateOutput = translateOutput
        self.regenerate = regenerate
        self.switchEngine = switchEngine
        self.switchLanguage = switchLanguage
        self.completeAppleTranslation = completeAppleTranslation
        self.convert = convert
        self.dictionary = dictionary
        self.wikipedia = wikipedia
        self.external = external
        self.circleToSearch = circleToSearch
        self.switchScope = switchScope
        self.speak = speak
        self.back = back
        self.expand = expand
        self.close = close
        self.requestKeyboard = requestKeyboard
        self.requestAccessibility = requestAccessibility
        self.openSettings = openSettings
        self.sizeChanged = sizeChanged
    }
}

typealias PopupActions = PanelActions

/// Lays tiles in one line and wraps to the next only when they don't fit. Mirrored by SwiftUI in RTL.
private struct PopupFlowLayout: Layout {
    var limit: CGFloat
    var spacing: CGFloat = PopupTokens.space

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width + 0.5 {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return (origins, CGSize(width: widest, height: y + lineHeight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: min(proposal.width ?? limit, limit)).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let origins = arrange(subviews, width: min(bounds.width, limit)).origins
        for (view, origin) in zip(subviews, origins) {
            view.place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                anchor: .topLeading,
                proposal: .unspecified
            )
        }
    }
}

private enum PopupTileStyle {
    case normal, suggested, selected, quiet, danger
}

private struct PopupTile: View {
    let label: String
    var icon: String? = nil
    var writingAction: WritingAction? = nil
    var emoji: String? = nil
    var iconOnly = false
    var style: PopupTileStyle = .normal
    var order = 0
    let accent: Color
    let action: () -> Void

    @State private var hasAppeared = false
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var fill: Color {
        let isDark = colorScheme == .dark
        switch style {
        case .selected: return accent.opacity(isDark ? 0.28 : 0.20)
        case .suggested: return accent.opacity(isHovered ? (isDark ? 0.22 : 0.18) : (isDark ? 0.15 : 0.12))
        case .danger: return Color.red.opacity(isHovered ? 0.22 : 0.14)
        case .quiet: return Color.primary.opacity(isHovered ? 0.09 : 0.0)
        case .normal: return Color.primary.opacity(isHovered ? 0.12 : (isDark ? 0.06 : 0.07))
        }
    }

    private var foreground: Color {
        switch style {
        case .danger:
            return colorScheme == .dark ? Color(red: 1.0, green: 0.50, blue: 0.50) : Color(red: 0.72, green: 0.10, blue: 0.12)
        case .selected, .suggested:
            return .primary
        case .quiet, .normal:
            return .primary
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let emoji {
                    Text(emoji).font(.system(size: 12))
                } else if let writingAction {
                    ExpressiveServiceIconView(action: writingAction, size: 13, color: foreground)
                } else if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(foreground)
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                }
                if !iconOnly {
                    Text(label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(foreground)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, iconOnly ? 9 : 11)
            .frame(minWidth: 30, minHeight: 30)
            .background(RoundedRectangle(cornerRadius: PopupTokens.tileRadius, style: .continuous).fill(fill))
            .overlay(
                RoundedRectangle(cornerRadius: PopupTokens.tileRadius, style: .continuous)
                    .strokeBorder(style == .selected ? accent.opacity(0.75) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(AuraTileButtonStyle())
        .onHover { hovering in
            withAnimation(reduceMotion ? PopupTokens.reducedFade : AuraMotion.snappy) {
                isHovered = hovering
            }
        }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(style == .selected ? .isSelected : [])
        .opacity(hasAppeared ? 1 : 0)
        .offset(y: (hasAppeared || reduceMotion) ? 0 : 4)
        .onAppear {
            if reduceMotion {
                withAnimation(PopupTokens.reducedFade) {
                    hasAppeared = true
                }
            } else {
                withAnimation(PopupTokens.spring.delay(Double(min(order, 10)) * 0.025)) {
                    hasAppeared = true
                }
            }
        }
    }
}

private struct PopupOption: Identifiable {
    let id: String
    let label: String
    var icon: String? = nil
    var writingAction: WritingAction? = nil
    var emoji: String? = nil
    var isSelected = false
    let action: () -> Void
}

/// Isolated observer for streaming output deltas so `PopupView` doesn't re-evaluate on every 30ms chunk.
private struct PopupStreamingOutputView: View {
    @ObservedObject var streamingOutput: StreamingOutputStore
    let direction: LayoutDirection
    @State private var resultHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            Text(streamingOutput.text)
                .font(.system(size: 13.5))
                .lineSpacing(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(
                    GeometryReader { geometry in
                        Color.clear
                            .onAppear { resultHeight = geometry.size.height }
                            .onChange(of: geometry.size.height) { _, height in resultHeight = height }
                    }
                )
        }
        .frame(height: min(max(resultHeight, 28), PopupTokens.resultMaxHeight))
        .environment(\.layoutDirection, direction)
    }
}

/// The one popup: a preview or input, one row, and the result below it.
struct PopupView: View {
    @ObservedObject var state: QuickPanelState
    @ObservedObject var settings: SettingsStore
    let actions: PanelActions

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var focusedField: Field?

    private enum Field { case input, question, followUp, search }

    private var morphAnchor: UnitPoint {
        guard let edge = state.morphEdge else { return .center }
        let anchorX: CGFloat = ((edge == .right) != (layoutDirection == .rightToLeft)) ? 1.0 : 0.0
        return UnitPoint(x: anchorX, y: 0.25)
    }

    private var morphOffsetX: CGFloat {
        guard !state.morphExpanded, let edge = state.morphEdge else { return 0 }
        let physicalShift: CGFloat = (edge == .right) ? 18 : -18
        return layoutDirection == .rightToLeft ? -physicalShift : physicalShift
    }

    private var l10n: L10n { settings.l10n }
    private var accent: Color { settings.resolvedPrimaryColor }
    private var readableAccent: Color { settings.readableAccent(for: colorScheme) }
    private var readableSecondary: Color { settings.readableSecondaryAccent(for: colorScheme) }
    private var popup: PopupState { state.popup }

    private var hasText: Bool {
        !state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// A fixed width once anything wider than the row shows, so only the height changes while streaming.
    private var isEmptyCompact: Bool {
        !hasText && popup.showsInput && popup.result == .none && !popup.isAsking
            && state.statusNotice == nil && !state.needsAccessibilityAction
    }

    private var isWide: Bool {
        popup.showsInput || popup.result != .none || popup.isExpanded || popup.panel == .ask
            || state.statusNotice != nil || state.needsAccessibilityAction
            || state.capturedScopes.availableScopes.count > 1
    }

    private func layoutDir(_ dir: TextDirection) -> LayoutDirection {
        dir == .rtl ? .rightToLeft : .leftToRight
    }

    private func direction(for text: String) -> LayoutDirection {
        LanguageDetector.writingDirection(for: String(text.prefix(400)), fallback: settings.uiLanguage) == .rtl ? .rightToLeft : .leftToRight
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PopupTokens.popupRadius, style: .continuous)
        VStack(alignment: .leading, spacing: PopupTokens.space) {
            if !isEmptyCompact { header }
            if state.needsAccessibilityAction { accessibilityHint }
            if state.capturedScopes.availableScopes.count > 1 { scopeBar }
            if popup.showsInput { inputField }
            row
            if let notice = state.statusNotice {
                Text(notice)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            result
        }
        .frame(width: isEmptyCompact ? PopupTokens.emptyWidth : (isWide ? PopupTokens.wideWidth : nil), alignment: .leading)
        .frame(minWidth: PopupTokens.minWidth, alignment: .leading)
        .padding(PopupTokens.padding)
        .background(
            AuraGlassBackground(
                style: settings.glassStyle,
                cornerRadius: PopupTokens.popupRadius,
                themePrimary: accent,
                themeSecondary: settings.resolvedSecondaryColor
            )
        )
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.16), lineWidth: 0.9))
        .fixedSize()
        .background(
            GeometryReader { geometry in
                Color.clear
                    .onAppear { actions.sizeChanged(geometry.size) }
                    .onChange(of: geometry.size) { _, size in actions.sizeChanged(size) }
            }
        )
        .animation(reduceMotion ? PopupTokens.reducedFade : PopupTokens.spring, value: popup)
        .scaleEffect(
            x: (state.morphExpanded || reduceMotion || state.morphEdge == nil) ? 1.0 : 0.28,
            y: (state.morphExpanded || reduceMotion || state.morphEdge == nil) ? 1.0 : 0.62,
            anchor: morphAnchor
        )
        .offset(x: reduceMotion ? 0 : morphOffsetX)
        .opacity((state.morphExpanded || state.morphEdge == nil) ? 1.0 : 0.0)
        .animation(
            reduceMotion
                ? PopupTokens.reducedFade
                : (state.morphExpanded ? PopupTokens.spring : PopupTokens.exit),
            value: state.morphExpanded
        )
    }

    // MARK: - Preview, input

    /// Takes the width of the row instead of the length of the text.
    private var header: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 22)
            .overlay {
                HStack(spacing: 4) {
                    if hasText && !popup.showsInput {
                        let line = state.inputText.prefix(300).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                        Button {
                            state.popup = popup.editing()
                            focus(.input)
                        } label: {
                            Text(line)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(l10n.edit)
                        .accessibilityLabel(l10n.edit)
                        .accessibilityHint(l10n.edit)
                    } else {
                        Spacer(minLength: 0)
                    }
                    headerButton("rectangle.grid.2x2", l10n.openFullPanelLabel, actions.expand)
                    headerButton(state.isPinned ? "pin.fill" : "pin", state.isPinned ? l10n.unpinPanel : l10n.pinPanel) {
                        state.isPinned.toggle()
                    }
                    headerButton("xmark", l10n.close, actions.close)
                }
                .padding(.horizontal, 3)
            }
    }

    private func headerButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var inputField: some View {
        // Opened empty and asking: the field holds the question, not the text to work on.
        let asking = popup.isAsking && !popup.isEditing
        return field(
            asking ? l10n.askQuestion : l10n.selectedTextPlaceholder,
            text: asking ? $state.askInput : $state.inputText,
            focus: .input,
            direction: asking ? direction(for: state.askInput) : layoutDir(state.inputWritingDirection)
        ) {
            if asking { actions.ask() }
        }
        .simultaneousGesture(TapGesture().onEnded { focus(.input) })
    }

    private func field(
        _ placeholder: String,
        text: Binding<String>,
        focus: Field,
        direction: LayoutDirection,
        onSubmit: @escaping () -> Void
    ) -> some View {
        TextField(placeholder, text: text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .lineLimit(1...4)
            .focused($focusedField, equals: focus)
            .environment(\.layoutDirection, direction)
            .onSubmit(onSubmit)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: PopupTokens.tileRadius, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    /// The panel only takes the keyboard when the user heads for a text field.
    private func focus(_ field: Field) {
        actions.requestKeyboard()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            focusedField = field
        }
    }

    private var scopeBar: some View {
        PopupFlowLayout(limit: PopupTokens.rowLimit) {
            ForEach(state.capturedScopes.availableScopes) { scope in
                PopupTile(
                    label: l10n.title(for: scope),
                    style: state.capturedScopes.activeScope == scope ? .selected : .quiet,
                    accent: readableAccent
                ) {
                    actions.switchScope(scope)
                }
            }
        }
    }

    private var accessibilityHint: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
            Text(l10n.accessibilityRequiredForDrop)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(l10n.enableNow, action: actions.requestAccessibility)
                .controlSize(.small)
        }
    }

    // MARK: - The row

    @ViewBuilder
    private var row: some View {
        if popup.isAsking {
            PopupFlowLayout(limit: PopupTokens.rowLimit) {
                backTile { actions.back() }
                if popup.result == .none {
                    PopupTile(label: l10n.title(for: .askAI), icon: "sparkles", style: .suggested, accent: readableAccent, action: actions.ask)
                }
            }
        } else if !hasText {
            HStack(spacing: PopupTokens.space) {
                PopupTile(label: l10n.paste, icon: "doc.on.clipboard", style: .suggested, accent: readableAccent) {
                    if let clip = NSPasteboard.general.string(forType: .string) { state.inputText = clip }
                }
                PopupTile(label: l10n.title(for: .visionSearch), icon: WritingAction.visionSearch.symbolName, order: 1, accent: readableAccent, action: actions.circleToSearch)
                PopupTile(label: l10n.title(for: .askAI), icon: "sparkles", order: 2, accent: readableAccent) {
                    state.popup = popup.asking()
                    focus(.input)
                }
                if isEmptyCompact {
                    Spacer(minLength: 4)
                    headerButton("rectangle.grid.2x2", l10n.openFullPanelLabel, actions.expand)
                    headerButton(state.isPinned ? "pin.fill" : "pin", state.isPinned ? l10n.unpinPanel : l10n.pinPanel) {
                        state.isPinned.toggle()
                    }
                    headerButton("xmark", l10n.close, actions.close)
                }
            }
        } else {
            switch popup.panel {
            case .actions: actionRow
            case .languages: languageRow
            case .tones: toneRow
            case .engines: engineRow
            case .ask: askRow
            }
        }
    }

    private func backTile(_ action: @escaping () -> Void) -> some View {
        PopupTile(label: l10n.back, icon: "chevron.backward", iconOnly: true, style: .quiet, accent: readableAccent, action: action)
    }

    private func optionRow(all: [PopupOption], best: [PopupOption]) -> some View {
        let shown = popup.isExpanded ? all : best
        let hasSelection = shown.contains { $0.isSelected }
        return PopupFlowLayout(limit: PopupTokens.rowLimit) {
            if popup.panel != .actions {
                backTile { state.popup = popup.leavingPanel() }
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, option in
                PopupTile(
                    label: option.label,
                    icon: option.icon,
                    writingAction: option.writingAction,
                    emoji: option.emoji,
                    style: option.isSelected ? .selected : (index == 0 && !hasSelection ? .suggested : .normal),
                    order: index,
                    accent: readableAccent,
                    action: option.action
                )
            }
            if all.count > best.count || popup.isExpanded {
                PopupTile(
                    label: popup.isExpanded ? l10n.lessActions : l10n.moreActions,
                    icon: popup.isExpanded ? "chevron.up" : "ellipsis",
                    iconOnly: !popup.isExpanded && popup.panel != .actions,
                    style: .quiet,
                    order: shown.count,
                    accent: readableAccent
                ) {
                    state.popup = popup.toggledExpanded()
                }
            }
        }
        // A new set of options slides in instead of relabelling the old one.
        .id(popup.panel)
    }

    private var actionRow: some View {
        let ranked = state.rankedActions.isEmpty
            ? SmartActionRanker.rank(
                text: state.inputText,
                uiLanguage: settings.uiLanguage,
                enabled: settings.orderedEnabledServices,
                isEditable: state.hasSelectionContext,
                hasConversion: state.smartContextDetection != nil,
                useCounts: settings.actionUseCounts
            )
            : state.rankedActions
        let options: [PopupOption] = ranked.map { item in
            switch item {
            case .convert:
                return PopupOption(
                    id: item.id,
                    label: state.smartContextDetection?.title ?? "",
                    icon: state.smartContextDetection?.symbolName,
                    isSelected: popup.result == .conversion,
                    action: { pick(item) }
                )
            case .write(let action):
                return PopupOption(
                    id: item.id,
                    label: settings.displayTitle(for: action),
                    writingAction: action,
                    isSelected: popup.result == .text && state.lastWritingAction == action,
                    action: { pick(item) }
                )
            }
        }
        let copyOption = PopupOption(
            id: "copyInput",
            label: state.didCopyInput ? l10n.copied : l10n.copy,
            icon: state.didCopyInput ? "checkmark" : "doc.on.doc",
            action: actions.copyInput
        )
        let dockExtOptions: [PopupOption] = settings.activeDockExternalExtensions.map { ext in
            PopupOption(
                id: "dock.\(ext.id.uuidString)",
                label: ext.name,
                icon: ext.symbolName,
                isSelected: state.activeExtensionID == ext.id.uuidString,
                action: { actions.external(ext) }
            )
        }
        var bestOptions = Array(options.prefix(SmartActionRanker.visibleCount))
        if let tIdx = bestOptions.firstIndex(where: { $0.id == WritingAction.translate.rawValue }) {
            bestOptions.insert(copyOption, at: tIdx + 1)
        } else {
            bestOptions.append(copyOption)
        }
        bestOptions.append(contentsOf: dockExtOptions)

        var allOptions = options
        if let tIdx = allOptions.firstIndex(where: { $0.id == WritingAction.translate.rawValue }) {
            allOptions.insert(copyOption, at: tIdx + 1)
        } else {
            allOptions.append(copyOption)
        }
        return optionRow(all: allOptions + extraOptions, best: bestOptions)
    }

    private var extraOptions: [PopupOption] {
        var extras = [
            PopupOption(id: "ask", label: l10n.title(for: .askAI), icon: "sparkles") {
                state.popup = popup.opening(.ask)
                focus(.question)
            }
        ]
        extras += settings.customPrompts.map { prompt in
            PopupOption(id: prompt.id.uuidString, label: prompt.title, icon: prompt.symbolName) {
                actions.runCustom(prompt)
            }
        }
        if settings.isBuiltInExtensionEnabled(.dictionary) {
            extras.append(PopupOption(id: "dictionary", label: l10n.title(for: .dictionary), icon: BuiltInExtensionID.dictionary.symbolName, action: actions.dictionary))
        }
        if settings.isBuiltInExtensionEnabled(.wikipedia) {
            extras.append(PopupOption(id: "wikipedia", label: l10n.title(for: .wikipedia), icon: BuiltInExtensionID.wikipedia.symbolName, action: actions.wikipedia))
        }
        extras += settings.externalExtensions.filter { $0.isEnabled }.map { ext in
            PopupOption(id: ext.id.uuidString, label: ext.name, icon: ext.symbolName) {
                actions.external(ext)
            }
        }
        extras.append(PopupOption(id: "lens", label: l10n.title(for: .visionSearch), icon: WritingAction.visionSearch.symbolName, action: actions.circleToSearch))
        return extras
    }

    private func pick(_ item: SmartAction) {
        switch item {
        case .convert:
            settings.recordActionUse(item.id)
            actions.convert()
        case .write(.translate):
            state.popup = popup.opening(.languages)
        case .write(.tone):
            state.popup = popup.opening(.tones)
        case .write(let action):
            settings.recordActionUse(item.id)
            actions.run(action, nil, nil)
        }
    }

    private var languageRow: some View {
        let languages = state.orderedTargetLanguages.isEmpty
            ? SmartLanguageOrder.targets(
                for: state.inputText,
                defaultTarget: settings.defaultTranslateTarget,
                uiLanguage: settings.uiLanguage,
                recent: settings.recentTranslationLanguages,
                pinned: settings.pinnedTranslationLanguages
            )
            : state.orderedTargetLanguages
        let selected: TranslationLanguage? = popup.result == .text && state.lastActionWasTranslate
            ? state.lastTranslateTarget.resolvedTarget(for: state.inputText)
            : nil
        func option(_ language: TranslationLanguage) -> PopupOption {
            PopupOption(
                id: language.rawValue,
                label: l10n.shortLanguageTitle(for: language),
                emoji: language.flagEmoji,
                isSelected: language == selected
            ) {
                settings.recordActionUse(WritingAction.translate.rawValue)
                settings.recordRecentLanguage(language)
                state.languageSearchQuery = ""
                actions.run(.translate, nil, language)
            }
        }
        let matches = languages.filter { $0.matchesSearch(state.languageSearchQuery) }
        return VStack(alignment: .leading, spacing: PopupTokens.space) {
            if popup.isExpanded {
                field(
                    l10n.searchLanguagesPlaceholder,
                    text: $state.languageSearchQuery,
                    focus: .search,
                    direction: direction(for: state.languageSearchQuery)
                ) {
                    if let first = matches.first { option(first).action() }
                }
                .simultaneousGesture(TapGesture().onEnded { focus(.search) })
            }
            optionRow(
                all: (popup.isExpanded ? matches : languages).map(option),
                best: PopupState.shortList(languages, selected: selected).map(option)
            )
            if popup.isExpanded && matches.isEmpty {
                Text(l10n.noLanguageMatch)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var toneRow: some View {
        let first: [WritingTone] = [.formal, .friendly, .concise]
        let tones = first + WritingTone.allCases.filter { !first.contains($0) }
        let selected: WritingTone? = popup.result == .text && state.lastWritingAction == .tone ? state.lastTone : nil
        func option(_ tone: WritingTone) -> PopupOption {
            PopupOption(id: tone.rawValue, label: l10n.title(for: tone), isSelected: tone == selected) {
                settings.recordActionUse(WritingAction.tone.rawValue)
                actions.run(.tone, tone, nil)
            }
        }
        return optionRow(all: tones.map(option), best: PopupState.shortList(tones, selected: selected).map(option))
    }

    private var engineRow: some View {
        let engines = settings.activeEnabledTranslationEngines
        let selected: TranslationEngine? = state.activeTranslationEngineUsed
        func option(_ engine: TranslationEngine) -> PopupOption {
            PopupOption(id: engine.rawValue, label: l10n.shortTitle(for: engine), icon: engine.symbolName, isSelected: engine == selected) {
                actions.switchEngine(engine)
            }
        }
        return optionRow(all: engines.map(option), best: PopupState.shortList(engines, selected: selected).map(option))
    }

    private var askRow: some View {
        HStack(alignment: .center, spacing: PopupTokens.space) {
            backTile { state.popup = popup.leavingPanel() }
            field(
                l10n.askAboutText,
                text: $state.askInput,
                focus: .question,
                direction: direction(for: state.askInput),
                onSubmit: actions.ask
            )
            .simultaneousGesture(TapGesture().onEnded { focus(.question) })
        }
    }

    // MARK: - Result

    @ViewBuilder
    private var result: some View {
        switch popup.result {
        case .none:
            EmptyView()
        case .conversion:
            if let detection = state.smartContextDetection {
                PopupConversionCard(detection: detection, accent: readableAccent)
                PopupFlowLayout(limit: PopupTokens.rowLimit) {
                    copyTile
                    expandTile
                }
            }
        case .text:
            textResult
        }
    }

    @ViewBuilder
    private var textResult: some View {
        if state.isChoosingSource {
            SourceChoiceCard(state: state, settings: settings, onRequestKeyboard: actions.requestKeyboard)
        }
        if let dictionary = state.dictionaryResult {
            PopupDictionaryCard(
                result: dictionary,
                l10n: l10n,
                accent: readableAccent,
                secondary: readableSecondary,
                direction: direction(for:)
            )
        } else if state.hasOutput {
            PopupStreamingOutputView(
                streamingOutput: state.streamingOutput,
                direction: layoutDir(state.outputWritingDirection)
            )
        } else if state.isStreaming {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(state.lastActionWasTranslate ? l10n.translatingStatus : l10n.processingStatus)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        // The answer may have stopped half way: what arrived stays above.
        if let error = state.errorMessage {
            AIErrorCard(
                state: state,
                settings: settings,
                message: error,
                showsSettingsButton: state.errorKind == .missingKey || state.errorKind == .badKey || state.errorKind == .freeTextOnly,
                onOpenSettings: actions.openSettings
            )
        }
        resultTiles
        if popup.showsTools && !state.isStreaming {
            resultTools
        }
    }

    private var copyTile: some View {
        PopupTile(
            label: state.didCopyOutput ? l10n.copied : l10n.copy,
            icon: state.didCopyOutput ? "checkmark" : "doc.on.doc",
            style: .suggested,
            accent: readableAccent,
            action: actions.copy
        )
    }

    private var expandTile: some View {
        PopupTile(label: l10n.expandFullPanel, icon: "arrow.up.left.and.arrow.down.right", iconOnly: true, accent: readableAccent, action: actions.expand)
    }

    private var resultTiles: some View {
        PopupFlowLayout(limit: PopupTokens.rowLimit) {
            if state.isStreaming {
                PopupTile(label: l10n.stop, icon: "stop.fill", style: .danger, accent: readableAccent, action: actions.stop)
            } else {
                if state.hasOutput {
                    copyTile
                    if !state.lastActionWasTranslate {
                        PopupTile(
                            label: l10n.title(for: .translate),
                            icon: WritingAction.translate.symbolName,
                            accent: readableAccent,
                            action: actions.translateOutput
                        )
                    }
                    // A cut-off answer is worth copying, but not worth putting into the user's document.
                    if state.hasSelectionContext && state.errorMessage == nil && state.dictionaryResult == nil {
                        PopupTile(label: l10n.replaceInApp, icon: "arrow.left.arrow.right", accent: readableAccent, action: actions.replace)
                    }
                    expandTile
                }
                if state.errorMessage != nil && canRegenerate {
                    PopupTile(label: l10n.regenerate, icon: "arrow.clockwise", accent: readableAccent, action: actions.regenerate)
                }
                PopupTile(
                    label: popup.showsTools ? l10n.lessActions : l10n.moreActions,
                    icon: "ellipsis",
                    iconOnly: true,
                    style: popup.showsTools ? .selected : .quiet,
                    accent: readableAccent
                ) {
                    state.popup = popup.toggledTools()
                }
            }
        }
    }

    private var canRegenerate: Bool {
        state.dictionaryResult == nil && (state.lastActionWasTranslate || !state.conversationHistory.isEmpty)
    }

    @ViewBuilder
    private var resultTools: some View {
        PopupFlowLayout(limit: PopupTokens.rowLimit) {
            if state.lastActionWasTranslate {
                let engine = state.activeTranslationEngineUsed ?? settings.translationEngine
                PopupTile(label: l10n.shortTitle(for: engine), icon: engine.symbolName, accent: readableAccent) {
                    state.popup = popup.opening(.engines)
                }
            }
            if canRegenerate && state.errorMessage == nil {
                PopupTile(label: l10n.regenerate, icon: "arrow.clockwise", accent: readableAccent, action: actions.regenerate)
            }
            if settings.isBuiltInExtensionEnabled(.readAloud) {
                let spoken = state.dictionaryResult?.word ?? (state.outputText.isEmpty ? state.inputText : state.outputText)
                PopupTile(
                    label: state.isSpeaking ? l10n.stopSpeaking : l10n.speakAloud,
                    icon: state.isSpeaking ? "stop.circle" : "speaker.wave.2",
                    accent: readableAccent
                ) {
                    actions.speak(spoken)
                }
            }
            if settings.isBuiltInExtensionEnabled(.wikipedia) && state.activeExtensionID == "dictionary" {
                PopupTile(label: l10n.title(for: .wikipedia), icon: BuiltInExtensionID.wikipedia.symbolName, accent: readableAccent, action: actions.wikipedia)
            }
            if let link = state.dictionaryResult?.externalURL,
               let url = URL(string: link),
               ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                PopupTile(label: l10n.openInBrowser, icon: "safari", accent: readableAccent) {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        if state.dictionaryResult == nil && state.hasOutput {
            field(
                l10n.followUpPlaceholder,
                text: $state.followUpInput,
                focus: .followUp,
                direction: direction(for: state.followUpInput),
                onSubmit: actions.followUp
            )
            .simultaneousGesture(TapGesture().onEnded { focus(.followUp) })
        }
    }
}
