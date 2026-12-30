import RitalAICore
import SwiftUI

/// Tiles side by side, wrapping onto the next line.
struct WrapLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(
            width: frames.map(\.maxX).max() ?? 0,
            height: frames.map(\.maxY).max() ?? 0
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(subviews, width: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var frames: [CGRect] = []
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            // Half a point of slack: the width comes back rounded.
            if x > 0 && x + size.width > width + 0.5 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return frames
    }
}

/// The ranked row of the workspace (`ActionRow.kt`): the best three, "More", and the language and
/// tone choices that take its place.
struct WorkspaceActionRow: View {
    @ObservedObject var state: QuickPanelState
    @ObservedObject var settings: SettingsStore
    let actions: PanelActions

    private enum Panel { case actions, languages, tones }
    private enum TileStyle { case normal, suggested, selected, quiet }

    private struct Option: Identifiable {
        let id: String
        let label: String
        var action: WritingAction? = nil
        var icon: Lucide? = nil
        var emoji: String? = nil
        var isSelected = false
        let run: () -> Void
    }

    private static let bestTones: [WritingTone] = [.formal, .friendly, .concise]

    @State private var panel: Panel = .actions
    /// On the state, so the panel can show the rest of its tools along with "More".
    private var expanded: Bool {
        get { state.actionsExpanded }
        nonmutating set { state.actionsExpanded = newValue }
    }
    @State private var query = ""
    @State private var showsEmptyHint = false
    @State private var tilesHeight: CGFloat = 0

    private var l10n: L10n { settings.l10n }

    private var isEmpty: Bool {
        state.capturedImage == nil && state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasAnswer: Bool { state.hasOutput || state.isStreaming }

    var body: some View {
        let (all, best) = options
        let shown = expanded ? all : best
        VStack(alignment: .leading, spacing: 8) {
            if panel == .languages && expanded {
                TextField(l10n.searchLanguagesPlaceholder, text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .voiceField(l10n)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(AppColors.elevated))
            }
            if expanded {
                ScrollView {
                    tiles(shown, showsMore: true)
                        .background(
                            GeometryReader { geometry in
                                Color.clear
                                    .onAppear { tilesHeight = geometry.size.height }
                                    .onChange(of: geometry.size.height) { _, value in tilesHeight = value }
                            }
                        )
                }
                .frame(height: min(max(tilesHeight, 36), 170))
            } else {
                tiles(shown, showsMore: all.count > best.count)
            }
            if panel == .languages && expanded && all.count == 1 {
                Text(l10n.text("لا توجد نتائج مطابقة", "No matching results"))
                    .font(.system(size: 12))
                    .foregroundStyle(AppColors.textSecondary)
            }
            if showsEmptyHint {
                Text(l10n.text("اكتب أو الصق نصًا أولًا.", "Type or paste some text first."))
                    .font(.system(size: 12))
                    .foregroundStyle(AppColors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { expanded = false }
        .onChange(of: isEmpty) { _, empty in
            if empty { open(.actions) } else { showsEmptyHint = false }
        }
    }

    private func tiles(_ shown: [Option], showsMore: Bool) -> some View {
        let hasSelection = shown.contains { $0.isSelected }
        return WrapLayout(spacing: 8) {
            if panel != .actions {
                tile(
                    Option(
                        id: "back",
                        label: l10n.back,
                        icon: settings.uiLanguage == .arabic ? .arrowRight : .arrowLeft,
                        run: { open(.actions) }
                    ),
                    style: .quiet,
                    showsLabel: false
                )
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, option in
                tile(option, style: option.isSelected ? .selected : index == 0 && !hasSelection ? .suggested : .normal)
            }
            if showsMore {
                tile(
                    Option(
                        id: "more",
                        label: expanded ? l10n.lessActions : l10n.moreActions,
                        icon: expanded || panel == .actions ? nil : .ellipsis,
                        run: { state.actionsExpanded.toggle() }
                    ),
                    style: .quiet,
                    showsLabel: expanded || panel == .actions
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tile(_ option: Option, style: TileStyle, showsLabel: Bool = true) -> some View {
        let color = style == .quiet ? AppColors.textSecondary : AppColors.textPrimary
        let border: Color
        switch style {
        case .selected: border = AppColors.accent
        case .suggested: border = AppColors.accent.opacity(0.6)
        case .normal, .quiet: border = .clear
        }
        return Button(action: option.run) {
            HStack(spacing: 6) {
                if let action = option.action {
                    ExpressiveServiceIconView(action: action, size: 15, color: color)
                } else if let icon = option.icon {
                    LucideIcon(icon: icon, size: 16, color: color)
                } else if let emoji = option.emoji {
                    Text(emoji).font(.system(size: 13))
                }
                if showsLabel {
                    Text(option.label)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(color)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 11)
            .frame(minWidth: 36)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(style == .selected ? AppColors.accent.opacity(0.18) : AppColors.elevated)
            )
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(AuraTileButtonStyle())
        .help(option.label)
        .accessibilityLabel(option.label)
        .accessibilityAddTraits(style == .selected ? .isSelected : [])
    }

    // MARK: - Options

    /// Everything the open panel offers, and the few shown before "More".
    private var options: (all: [Option], best: [Option]) {
        switch panel {
        case .actions:
            let ranked = SmartActionRanker.rank(
                text: String(state.inputText.prefix(512)),
                uiLanguage: settings.uiLanguage,
                enabled: settings.orderedEnabledServices,
                useCounts: settings.actionUseCounts
            )
            let all = ranked.compactMap { item -> Option? in
                guard case .write(let action) = item else { return nil }
                return option(for: action)
            }
            return (all, Array(all.prefix(SmartActionRanker.visibleCount)))
        case .tones:
            let tones = Self.bestTones + WritingTone.allCases.filter { !Self.bestTones.contains($0) }
            let selected = hasAnswer && state.lastWritingAction == .tone ? state.lastTone : nil
            return (
                tones.map { option(for: $0, selected: selected) },
                PopupState.shortList(tones, selected: selected).map { option(for: $0, selected: selected) }
            )
        case .languages:
            let sample = String(state.inputText.prefix(512))
            let languages = SmartLanguageOrder.targets(
                for: sample,
                defaultTarget: settings.defaultTranslateTarget,
                uiLanguage: settings.uiLanguage,
                recent: settings.recentTranslationLanguages,
                pinned: settings.pinnedTranslationLanguages
            )
            let selected = hasAnswer && state.lastActionWasTranslate
                ? state.lastTranslateTarget.resolvedTarget(for: sample)
                : nil
            let swap = Option(
                id: "swap",
                label: l10n.text("تبديل اللغتين", "Swap languages"),
                icon: .replace,
                run: swapLanguages
            )
            let found = query.isEmpty ? languages : languages.filter { $0.matchesSearch(query) }
            return (
                [swap] + found.map { option(for: $0, selected: selected) },
                [swap] + PopupState.shortList(languages, selected: selected).map { option(for: $0, selected: selected) }
            )
        }
    }

    private func option(for action: WritingAction) -> Option {
        Option(
            id: action.rawValue,
            label: settings.displayTitle(for: action),
            action: action,
            isSelected: hasAnswer && state.lastWritingAction == action
        ) {
            guard !isEmpty else {
                showsEmptyHint = true
                return
            }
            switch action {
            case .translate: open(.languages)
            case .tone: open(.tones)
            default:
                settings.recordActionUse(action.rawValue)
                actions.run(action, nil, nil)
            }
        }
    }

    private func option(for tone: WritingTone, selected: WritingTone?) -> Option {
        Option(id: tone.rawValue, label: l10n.title(for: tone), isSelected: tone == selected) {
            settings.recordActionUse(WritingAction.tone.rawValue)
            actions.run(.tone, tone, nil)
        }
    }

    private func option(for language: TranslationLanguage, selected: TranslationLanguage?) -> Option {
        Option(
            id: language.rawValue,
            label: settings.uiLanguage == .arabic ? language.arabicName : language.englishName,
            emoji: language.flagEmoji,
            isSelected: language == selected
        ) {
            settings.recordActionUse(WritingAction.translate.rawValue)
            settings.recordRecentLanguage(language)
            actions.run(.translate, nil, language)
        }
    }

    private func open(_ next: Panel) {
        panel = next
        expanded = false
        query = ""
        tilesHeight = 0
    }

    /// The answer becomes the text, translated back.
    private func swapLanguages() {
        let target = state.lastActionWasTranslate ? state.lastTranslateTarget : settings.defaultTranslateTarget
        let next: TranslationLanguage
        switch target {
        case .arabic: next = .english
        case .english: next = .arabic
        case .auto: next = target.resolvedTarget(for: state.inputText) == .arabic ? .english : .arabic
        default: next = target == settings.defaultTranslateTarget ? .english : settings.defaultTranslateTarget
        }
        let answer = state.outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !answer.isEmpty { state.inputText = answer }
        actions.run(.translate, nil, next)
    }
}
