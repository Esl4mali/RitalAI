import AppKit
import AuraAICore
import SwiftUI

private struct MicroDockItem: Identifiable {
    let id: String
    let symbolName: String
    let tooltip: String
    let isSmart: Bool
    let customColor: Color?
    let action: () -> Void
}

public struct DropIconDockView: View {
    @ObservedObject var state: QuickPanelState
    @ObservedObject var settings: SettingsStore

    let onRunAction: (WritingAction, WritingTone?, TranslationLanguage?) -> Void
    let onExpandFullPanel: () -> Void
    let onOpenMoreTools: () -> Void
    let onReturnToIconDock: () -> Void
    let onStopStreaming: () -> Void
    let onReplaceInApp: () -> Void
    let onCopyOutput: () -> Void
    let onRegenerate: () -> Void
    let onSwitchTranslationEngine: (TranslationEngine) -> Void
    let onSwitchTranslationLanguage: (TranslationLanguage) -> Void
    let onRunDictionary: () -> Void
    let onRunWikipedia: () -> Void
    let onShowSmartCard: () -> Void
    let onRunExternalExtension: (ExternalExtension) -> Void
    let onSwitchScope: (TextScope) -> Void
    let onToggleSpeak: (String) -> Void
    let onRequestAccessibility: () -> Void
    let onOpenSettings: () -> Void
    let onClose: () -> Void

    private var l10n: L10n { settings.l10n }
    private var themePrimary: Color { settings.resolvedPrimaryColor }
    private var themeSecondary: Color { settings.resolvedSecondaryColor }
    private var themeGradient: LinearGradient { settings.resolvedAccentGradient }
    private var isResult: Bool { state.presentationStyle == .dropMorphResult }
    private var isMoreTools: Bool { state.presentationStyle == .dropMoreTools }

    private func layoutDirection(for text: String) -> LayoutDirection {
        LanguageDetector.writingDirection(for: text, fallback: settings.uiLanguage) == .rtl ? .rightToLeft : .leftToRight
    }

    private var radialScale: CGFloat {
        CGFloat(min(max(settings.radialPopupScale, 0.75), 1.35))
    }

    private var radialDiscDiameter: CGFloat {
        round(156.0 * radialScale)
    }

    private var orbitalItems: [MicroDockItem] {
        var contextualItem: MicroDockItem
        if let smart = state.smartContextDetection {
            let swatch: Color? = {
                if case .hexColor(_, let r, let g, let b, _) = smart.kind {
                    return Color(red: r, green: g, blue: b)
                }
                return nil
            }()
            contextualItem = MicroDockItem(
                id: "ext.smart",
                symbolName: smart.symbolName,
                tooltip: smart.title,
                isSmart: true,
                customColor: swatch,
                action: onShowSmartCard
            )
        } else if settings.isBuiltInExtensionEnabled(.dictionary) {
            contextualItem = MicroDockItem(
                id: "ext.dictionary",
                symbolName: BuiltInExtensionID.dictionary.symbolName,
                tooltip: l10n.title(for: .dictionary),
                isSmart: false,
                customColor: nil,
                action: onRunDictionary
            )
        } else {
            contextualItem = MicroDockItem(
                id: WritingAction.explain.rawValue,
                symbolName: WritingAction.explain.symbolName,
                tooltip: l10n.title(for: .explain),
                isSmart: false,
                customColor: nil,
                action: { onRunAction(.explain, nil, nil) }
            )
        }

        let orbitCandidates = settings.orderedEnabledServices.filter { $0 != .translate }
        let topThree = Array(orbitCandidates.prefix(3))
        var list = topThree.map { action in
            MicroDockItem(
                id: action.rawValue,
                symbolName: action.symbolName,
                tooltip: settings.displayTitle(for: action),
                isSmart: state.smartSuggestedAction == action,
                customColor: nil,
                action: {
                    if action == .tone {
                        onExpandFullPanel()
                        state.showLanguagePicker = false
                        state.showTonePicker = true
                    } else {
                        onRunAction(action, nil, nil)
                    }
                }
            )
        }
        list.append(contextualItem)
        list.append(
            MicroDockItem(
                id: "expand",
                symbolName: "square.grid.2x2",
                tooltip: l10n.moreToolsTitle,
                isSmart: false,
                customColor: nil,
                action: onOpenMoreTools
            )
        )
        return list
    }

    private var hoveredTooltipContent: (title: String, isSmart: Bool)? {
        guard let hoveredID = state.hoveredDockID else { return nil }
        if hoveredID == "translate" {
            return (l10n.title(for: .translate), state.smartSuggestedAction == .translate)
        }
        guard let item = orbitalItems.first(where: { $0.id == hoveredID }) else { return nil }
        return (item.tooltip, item.isSmart)
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !isResult && !isMoreTools {
                tooltipRow
                    .frame(height: 22)
            }

            morphingShell

            if !isResult && !isMoreTools && state.needsAccessibilityAction {
                accessibilityMicroPill
                    .padding(.top, 4)
            }
        }
        .padding(.top, (isResult || isMoreTools) ? 12 : 4)
        .padding(.horizontal, (isResult || isMoreTools) ? 12 : 14)
        .padding(.bottom, (isResult || isMoreTools) ? 12 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(AuraMotion.fluid, value: state.presentationStyle)
        .animation(AuraMotion.snappy, value: state.showEngineDropdown)
        .animation(AuraMotion.snappy, value: state.showLanguagePicker)
        .animation(AuraMotion.snappy, value: state.isStreaming)
        .animation(AuraMotion.snappy, value: settings.radialPopupScale)
    }

    // MARK: - Slim Floating Micro-Tooltip
    private var tooltipRow: some View {
        Group {
            if let tooltip = hoveredTooltipContent {
                HStack(spacing: 4) {
                    if tooltip.isSmart {
                        Circle()
                            .fill(settings.accentTheme.gradient)
                            .frame(width: 5, height: 5)
                    }
                    Text(tooltip.title)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
                )
                .shadow(color: Color.black.opacity(0.14), radius: 4, y: 2)
                .transition(.opacity.combined(with: .scale(scale: 0.90)).combined(with: .offset(y: 3)))
            } else {
                Color.clear
            }
        }
        .animation(AuraMotion.snappy, value: state.hoveredDockID)
    }

    // MARK: - Unified Morphing Glass Shell (Circular Disc -> More Tools / Result Card)
    private var morphingShell: some View {
        let cornerRadius: CGFloat = (isResult || isMoreTools) ? 16 : (radialDiscDiameter * 0.5)

        return ZStack {
            AuraGlassBackground(
                style: settings.glassStyle,
                cornerRadius: cornerRadius,
                themePrimary: themePrimary,
                themeSecondary: themeSecondary
            )

            if isResult {
                morphedResultContent
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            } else if isMoreTools {
                radialMoreToolsContent
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            } else {
                radialOrbitMenuContent
                    .transition(.opacity.combined(with: .scale(scale: 0.88)))
            }
        }
        .frame(width: (isResult || isMoreTools) ? nil : radialDiscDiameter, height: (isResult || isMoreTools) ? nil : radialDiscDiameter)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(settings.glassStyle == .liquidGlass ? 0.36 : 0.22),
                            themePrimary.opacity(0.36),
                            themeSecondary.opacity(0.18)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        )
        .overlay(
            Group {
                if isResult && state.isStreaming {
                    AuraBorderGlowOverlay(
                        cornerRadius: cornerRadius,
                        themePrimary: themePrimary,
                        themeSecondary: themeSecondary
                    )
                }
            }
        )
        .shadow(color: Color.black.opacity(0.30), radius: (isResult || isMoreTools) ? 12 : 10, x: 0, y: (isResult || isMoreTools) ? 6 : 4)
    }

    // MARK: - Smooth Morphed "More Tools" OLED Card
    private var radialMoreToolsContent: some View {
        let enabledExt = settings.externalExtensions.filter { $0.isEnabled }
        let colorFor: (WritingAction) -> Color = { action in
            switch action {
            case .translate: return themePrimary
            case .fixGrammar: return Color.mint
            case .rewrite: return Color.blue
            case .explain: return Color.yellow
            case .tone: return themePrimary
            case .smartReply: return Color.green
            case .paraphrase: return themeSecondary
            case .summarize: return Color.indigo
            case .expand: return Color.teal
            default: return themePrimary
            }
        }
        let customActionTools: [(id: String, title: String, action: WritingAction?, icon: String, color: Color, run: () -> Void)] =
            settings.orderedEnabledServices
                .filter { $0 != .translate }
                .dropFirst(3)
                .map { action in
                    (
                        action.rawValue,
                        settings.displayTitle(for: action),
                        action,
                        action.symbolName,
                        colorFor(action),
                        {
                            if action == .tone {
                                onExpandFullPanel()
                                state.showLanguagePicker = false
                                state.showTonePicker = true
                            } else {
                                onRunAction(action, nil, nil)
                            }
                        }
                    )
                }
        let tools: [(id: String, title: String, action: WritingAction?, icon: String, color: Color, run: () -> Void)] =
            customActionTools + [
                ("dictionary", l10n.title(for: .dictionary), nil, BuiltInExtensionID.dictionary.symbolName, Color.orange, { onRunDictionary() }),
                ("wikipedia", l10n.title(for: .wikipedia), nil, BuiltInExtensionID.wikipedia.symbolName, Color.cyan, { onRunWikipedia() }),
                ("vision", l10n.title(for: .visionSearch), .visionSearch, WritingAction.visionSearch.symbolName, Color.mint, { onExpandFullPanel() }),
                ("full", l10n.openFullPanelLabel, nil, "arrow.up.left.and.arrow.down.right", themePrimary, { onExpandFullPanel() })
            ]

        return VStack(spacing: 9) {
            HStack(spacing: 7) {
                Button(action: onReturnToIconDock) {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(AuraTileButtonStyle())
                .help(l10n.backToIcons)

                Text(l10n.moreToolsTitle)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                ForEach(tools, id: \.id) { tool in
                    Button(action: tool.run) {
                        VStack(spacing: 5) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(tool.color.opacity(0.14))
                                    .frame(width: 32, height: 32)
                                if let wa = tool.action {
                                    ExpressiveServiceIconView(action: wa, size: 13.5, color: tool.color)
                                } else {
                                    Image(systemName: tool.icon)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(tool.color)
                                }
                            }
                            Text(tool.title)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.90))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7))
                    }
                    .buttonStyle(AuraTileButtonStyle())
                }
            }

            if !settings.customPrompts.isEmpty || !enabledExt.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(settings.customPrompts) { prompt in
                            Button {
                                onExpandFullPanel()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: prompt.symbolName).font(.system(size: 9.5)).foregroundStyle(Color.purple)
                                    Text(prompt.title).font(.system(size: 9.5, weight: .medium)).lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(enabledExt) { ext in
                            Button {
                                onRunExternalExtension(ext)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: ext.symbolName).font(.system(size: 9.5)).foregroundStyle(themePrimary)
                                    Text(ext.name).font(.system(size: 9.5, weight: .medium)).lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(12)
    }

    // MARK: - Circular Radial Orbit Menu
    private var radialOrbitMenuContent: some View {
        let s = radialScale
        let orbitRadius = 52.0 * s
        let centerDiameter = 46.0 * s
        let satelliteDiameter = 32.0 * s
        let angles: [Double] = [-90, -18, 54, 126, 198]
        let items = orbitalItems
        let translateSuggested = state.smartSuggestedAction == .translate
        let isTranslateHovered = state.hoveredDockID == "translate"

        return ZStack {
            // Subtle inner orbit guide ring
            Circle()
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
                .frame(width: orbitRadius * 2, height: orbitRadius * 2)

            // 5 orbital satellites blooming smoothly from center
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let angleRad = angles[index % angles.count] * Double.pi / 180.0
                let targetX = CGFloat(cos(angleRad)) * orbitRadius
                let targetY = CGFloat(sin(angleRad)) * orbitRadius
                radialSatelliteButton(
                    item: item,
                    index: index,
                    diameter: satelliteDiameter,
                    offsetX: targetX,
                    offsetY: targetY
                )
            }

            // Center Core Direct 1-Click Translate Button (expressive A ↔ ع glyph!)
            Button {
                onRunAction(.translate, nil, settings.defaultTranslateTarget)
            } label: {
                VStack(spacing: 2) {
                    TranslateGlyphIcon(
                        size: max(11, round(13.5 * s)),
                        color: (isTranslateHovered || translateSuggested) ? themePrimary : .primary
                    )
                    Text(l10n.title(for: .translate))
                        .font(.system(size: max(7.5, 8.5 * s), weight: .bold))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                }
                .frame(width: centerDiameter, height: centerDiameter)
                .background(
                    Circle()
                        .fill(themePrimary.opacity(isTranslateHovered ? 0.28 : (translateSuggested ? 0.22 : 0.14)))
                )
                .overlay(
                    Circle()
                        .strokeBorder(themePrimary.opacity((isTranslateHovered || translateSuggested) ? 0.72 : 0.36), lineWidth: 1.0)
                )
                .shadow(color: themePrimary.opacity(isTranslateHovered ? 0.35 : 0.14), radius: 5)
            }
            .buttonStyle(.plain)
            .contentShape(Circle())
            .scaleEffect(state.dockRevealed ? (isTranslateHovered ? 1.10 : 1.0) : 0.72)
            .opacity(state.dockRevealed ? 1.0 : 0.0)
            .zIndex(isTranslateHovered ? 10 : 2)
            .onHover { hovering in
                if hovering { state.hoveredDockID = "translate" }
                else if state.hoveredDockID == "translate" { state.hoveredDockID = nil }
            }
            .animation(AuraMotion.snappy, value: state.hoveredDockID)
            .animation(AuraMotion.snappy, value: state.dockRevealed)
        }
        .frame(width: radialDiscDiameter, height: radialDiscDiameter)
    }

    private func radialSatelliteButton(
        item: MicroDockItem,
        index: Int,
        diameter: CGFloat,
        offsetX: CGFloat,
        offsetY: CGFloat
    ) -> some View {
        let isHovered = state.hoveredDockID == item.id
        let iconSize = max(11, diameter * 0.42)

        return Button(action: item.action) {
            ZStack(alignment: .bottom) {
                ZStack {
                    Circle()
                        .fill(
                            isHovered
                                ? themePrimary.opacity(0.24)
                                : (item.isSmart ? themePrimary.opacity(0.16) : Color.primary.opacity(0.065))
                        )
                        .overlay(
                            Circle().strokeBorder(
                                isHovered
                                    ? themePrimary.opacity(0.65)
                                    : (item.isSmart ? themePrimary.opacity(0.45) : Color.white.opacity(0.14)),
                                lineWidth: 0.8
                            )
                        )
                        .frame(width: diameter, height: diameter)

                    if let swatch = item.customColor {
                        Circle()
                            .fill(swatch)
                            .frame(width: iconSize, height: iconSize)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                    } else if item.isSmart {
                        Image(systemName: item.symbolName)
                            .font(.system(size: iconSize, weight: .semibold))
                            .foregroundStyle(themeGradient)
                    } else {
                        Image(systemName: item.symbolName)
                            .font(.system(size: iconSize, weight: .medium))
                            .foregroundStyle(isHovered ? themePrimary : Color.primary.opacity(0.88))
                    }
                }

                if item.isSmart {
                    Circle()
                        .fill(themeGradient)
                        .frame(width: 4, height: 4)
                        .offset(y: 2)
                }
            }
            .frame(width: diameter, height: diameter)
        }
        .buttonStyle(.plain)
        .contentShape(Circle())
        .scaleEffect(state.dockRevealed ? (isHovered ? 1.20 : 1.0) : 0.45)
        .opacity(state.dockRevealed ? 1.0 : 0.0)
        // CRITICAL: offset MUST be applied OUTSIDE the Button label so AppKit hit-testing matches the orbital position!
        .offset(
            x: state.dockRevealed ? offsetX : 0,
            y: state.dockRevealed ? offsetY : 0
        )
        .zIndex(isHovered ? 10 : 1)
        .animation(
            AuraMotion.snappy.delay(state.dockRevealed ? 0 : Double(index) * 0.016),
            value: state.dockRevealed
        )
        .animation(AuraMotion.snappy, value: state.hoveredDockID)
        .onHover { hovering in
            if hovering { state.hoveredDockID = item.id }
            else if state.hoveredDockID == item.id { state.hoveredDockID = nil }
        }
    }

    private var accessibilityMicroPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.orange)
            Text(l10n.accessibilityRequiredForDrop)
                .font(.system(size: 9.5))
                .lineLimit(1)
            Button(l10n.enableNow, action: onRequestAccessibility)
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(Capsule().fill(.ultraThinMaterial))
    }

    // MARK: - Morphed Result Card Content
    private var morphedResultContent: some View {
        let outputDir = layoutDirection(for: state.outputText)
        let availableScopes = state.capturedScopes.availableScopes
        let showOriginal = (state.lastActionWasTranslate || state.dictionaryResult != nil)
            && !state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !state.showingSmartCard

        return VStack(spacing: 7) {
            // Header row
            HStack(spacing: 6) {
                Button(action: onReturnToIconDock) {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.primary.opacity(0.07)))
                }
                .buttonStyle(AuraTileButtonStyle())
                .help(l10n.backToIcons)

                if state.lastActionWasTranslate {
                    let engine = state.activeTranslationEngineUsed ?? settings.translationEngine
                    TranslationEngineIconView(engine: engine, size: 14, accentTheme: settings.accentTheme)
                } else {
                    Image(systemName: state.activeActionIcon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(settings.accentTheme.gradient)
                }

                Text(state.lastActionTitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(.primary.opacity(0.92))

                Spacer()

                if settings.isBuiltInExtensionEnabled(.wikipedia) && state.dictionaryResult != nil && state.activeExtensionID == "dictionary" {
                    Button(action: onRunWikipedia) {
                        Image(systemName: BuiltInExtensionID.wikipedia.symbolName)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .help(l10n.title(for: .wikipedia))
                }

                Button {
                    state.isPinned.toggle()
                } label: {
                    Image(systemName: state.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10))
                        .foregroundStyle(state.isPinned ? themePrimary : Color.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)

                Button(action: onExpandFullPanel) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help(l10n.expandFullPanel)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }

            // Scope switcher shown only when multiple distinct scopes were captured (drag & drop)
            if availableScopes.count > 1 {
                HStack(spacing: 4) {
                    ForEach(availableScopes) { scope in
                        let isSelected = state.capturedScopes.activeScope == scope
                        Button {
                            onSwitchScope(scope)
                        } label: {
                            Text(l10n.title(for: scope))
                                .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .white : .secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(
                                    Capsule().fill(isSelected ? AnyShapeStyle(settings.accentTheme.gradient) : AnyShapeStyle(Color.primary.opacity(0.06)))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
            }

            // Compact original snippet
            if showOriginal && !state.isStreaming {
                let snippet = state.inputText.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                HStack(spacing: 5) {
                    Text(l10n.originalTextLabel + ":")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(snippet)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .environment(\.layoutDirection, layoutDirection(for: snippet))
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.04)))
            }

            // Body
            if let err = state.errorMessage {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.red)
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !settings.hasConfiguredActiveKey && !state.lastActionWasTranslate && state.activeExtensionID == nil {
                        Button(l10n.settings, action: onOpenSettings)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.red.opacity(0.11)))
            } else if state.isStreaming && state.outputText.isEmpty && state.dictionaryResult == nil {
                AuraShimmerLoadingView(
                    statusText: state.lastActionWasTranslate ? l10n.translatingStatus : l10n.processingStatus,
                    themePrimary: themePrimary,
                    themeSecondary: themeSecondary
                )
            } else if state.showingSmartCard, let smart = state.smartContextDetection {
                smartDetectionCard(smart)
            } else if let dict = state.dictionaryResult {
                dictionaryCard(dict)
            } else {
                let estimatedWidth: CGFloat = state.outputText.count > 320 ? 458 : (state.outputText.count > 130 ? 408 : 358)
                let boxHeight = GeometryMath.estimatedResultBoxHeight(
                    text: state.outputText,
                    containerWidth: estimatedWidth,
                    maxLines: 7
                )
                ScrollView {
                    Text(state.outputText)
                        .font(.system(size: 13.5))
                        .lineSpacing(5)
                        .multilineTextAlignment(.leading)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .environment(\.layoutDirection, outputDir)
                }
                .frame(minHeight: 56, idealHeight: boxHeight, maxHeight: 200)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.9))
                .transition(.opacity.combined(with: .offset(y: 4)))
            }

            // Footer row
            HStack(spacing: 6) {
                if state.isStreaming {
                    Circle()
                        .fill(themePrimary)
                        .frame(width: 6, height: 6)
                    Button(l10n.stop, action: onStopStreaming)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Spacer()
                } else {
                    if state.hasSelectionContext && !state.outputText.isEmpty && state.dictionaryResult == nil && !state.showingSmartCard {
                        Button(l10n.replaceInApp, action: onReplaceInApp)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }

                    if !state.outputText.isEmpty {
                        Button(action: onCopyOutput) {
                            HStack(spacing: 4) {
                                Image(systemName: state.didCopyOutput ? "checkmark.circle.fill" : "doc.on.doc")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(state.didCopyOutput ? Color.green : Color.primary)
                                Text(state.didCopyOutput ? l10n.copied : l10n.copy)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(state.didCopyOutput ? Color.green : Color.primary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(state.didCopyOutput ? Color.green.opacity(0.16) : Color.primary.opacity(0.08)))
                            .overlay(Capsule().strokeBorder(state.didCopyOutput ? Color.green.opacity(0.5) : Color.white.opacity(0.12), lineWidth: 0.8))
                            .scaleEffect(state.didCopyOutput ? 1.04 : 1.0)
                            .animation(AuraMotion.snappy, value: state.didCopyOutput)
                        }
                        .buttonStyle(AuraTileButtonStyle())
                    }

                    if settings.isBuiltInExtensionEnabled(.readAloud) {
                        let speakTarget = state.dictionaryResult?.word ?? (state.outputText.isEmpty ? state.inputText : state.outputText)
                        if !speakTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button {
                                onToggleSpeak(speakTarget)
                            } label: {
                                Image(systemName: state.isSpeaking ? "stop.circle.fill" : "speaker.wave.2")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(state.isSpeaking ? themePrimary : Color.primary)
                                    .frame(width: 23, height: 23)
                                    .background(Circle().fill(state.isSpeaking ? themePrimary.opacity(0.18) : Color.primary.opacity(0.07)))
                            }
                            .buttonStyle(AuraTileButtonStyle())
                            .help(state.isSpeaking ? l10n.stopSpeaking : l10n.speakAloud)
                        }
                    }

                    if !state.showingSmartCard && state.dictionaryResult == nil {
                        Button(action: onRegenerate) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 23, height: 23)
                                .background(Circle().fill(Color.primary.opacity(0.07)))
                        }
                        .buttonStyle(AuraTileButtonStyle())
                        .help(l10n.regenerate)
                    }

                    if let urlString = state.dictionaryResult?.externalURL, let url = URL(string: urlString) {
                        Button {
                            NSWorkspace.shared.open(url)
                        } label: {
                            Image(systemName: "safari")
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 23, height: 23)
                                .background(Circle().fill(Color.primary.opacity(0.07)))
                        }
                        .buttonStyle(AuraTileButtonStyle())
                        .help(l10n.openInBrowser)
                    }

                    if state.lastActionWasTranslate {
                        translateLanguagePill
                        translateEnginePill
                    }

                    Spacer()
                }
            }

            if state.lastActionWasTranslate && state.showEngineDropdown {
                engineDropdownCard
            }

            if state.lastActionWasTranslate && state.showLanguagePicker {
                SmartLanguagePickerView(
                    settings: settings,
                    selectedLanguage: state.lastTranslateTarget,
                    searchQuery: $state.languageSearchQuery,
                    onSelect: onSwitchTranslationLanguage
                )
            }
        }
        .padding(11)
    }

    private var translateLanguagePill: some View {
        let lang = state.lastTranslateTarget
        return Button {
            withAnimation(AuraMotion.snappy) {
                state.showEngineDropdown = false
                state.showLanguagePicker.toggle()
            }
        } label: {
            HStack(spacing: 3.5) {
                Text(lang.flagEmoji)
                    .font(.system(size: 11))
                Text(l10n.shortLanguageTitle(for: lang))
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: state.showLanguagePicker ? "chevron.up" : "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(themeSecondary.opacity(state.showLanguagePicker ? 0.26 : 0.14)))
            .overlay(Capsule().strokeBorder(themeSecondary.opacity(state.showLanguagePicker ? 0.55 : 0.22), lineWidth: 0.8))
        }
        .buttonStyle(AuraTileButtonStyle())
        .help(l10n.changeLanguage)
    }

    private var translateEnginePill: some View {
        let currentEngine = state.activeTranslationEngineUsed ?? settings.translationEngine
        return Button {
            withAnimation(AuraMotion.snappy) {
                state.showLanguagePicker = false
                state.showEngineDropdown.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                TranslationEngineIconView(engine: currentEngine, size: 13, accentTheme: settings.accentTheme)
                Text(l10n.shortTitle(for: currentEngine))
                    .font(.system(size: 10, weight: .semibold))
                Image(systemName: state.showEngineDropdown ? "chevron.up" : "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
            }
            .padding(.horizontal, 7.5)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(themePrimary.opacity(state.showEngineDropdown ? 0.24 : 0.14)))
            .overlay(Capsule().strokeBorder(themePrimary.opacity(state.showEngineDropdown ? 0.55 : 0.22), lineWidth: 0.8))
        }
        .buttonStyle(AuraTileButtonStyle())
    }

    // MARK: - Rich Dictionary / Wikipedia Card
    private func dictionaryCard(_ dict: DictionaryResult) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                dictionaryHeader(dict)
                if let summary = dict.summaryText, !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 12))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, layoutDirection(for: summary))
                } else {
                    ForEach(Array(dict.entries.enumerated()), id: \.offset) { _, entry in
                        dictionaryEntryRow(entry)
                    }
                }
            }
            .padding(9)
        }
        .frame(minHeight: 100, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.9))
    }

    private func dictionaryHeader(_ dict: DictionaryResult) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(dict.word)
                .font(.system(size: 15, weight: .bold))
                .textSelection(.enabled)
                .environment(\.layoutDirection, layoutDirection(for: dict.word))
            if let phonetic = dict.phonetic, !phonetic.isEmpty {
                Text(phonetic)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(dict.sourceName)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(themePrimary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(themePrimary.opacity(0.14)))
        }
    }

    private func dictionaryEntryRow(_ entry: DictionaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            if !entry.partOfSpeech.isEmpty {
                Text(entry.partOfSpeech.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(themeSecondary)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(themeSecondary.opacity(0.13)))
            }
            ForEach(Array(entry.definitions.enumerated()), id: \.offset) { idx, def in
                Text("\(idx + 1). \(def)")
                    .font(.system(size: 12))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .environment(\.layoutDirection, layoutDirection(for: def))
            }
            if let example = entry.examples.first, !example.isEmpty {
                Text("“\(example)”")
                    .font(.system(size: 10.5).italic())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if !entry.synonyms.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        Text(l10n.synonymsLabel + ":")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(entry.synonyms, id: \.self) { syn in
                            Text(syn)
                                .font(.system(size: 9.5, weight: .medium))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.primary.opacity(0.065)))
                        }
                    }
                }
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
    }

    // MARK: - Smart Context Detection Card
    private func smartDetectionCard(_ smart: SmartContextDetection) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            switch smart.kind {
            case .hexColor(let hex, let r, let g, let b, let hslText):
                HStack(spacing: 11) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(red: r, green: g, blue: b))
                        .frame(width: 52, height: 52)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(hex).font(.system(size: 14, weight: .bold).monospaced()).textSelection(.enabled)
                        Text(smart.subtitle).font(.system(size: 11).monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        Text(hslText).font(.system(size: 10.5).monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Spacer()
                }
            case .currency(let source, let conversions):
                VStack(alignment: .leading, spacing: 5) {
                    Text(source).font(.system(size: 13.5, weight: .bold).monospacedDigit())
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                        ForEach(conversions, id: \.code) { item in
                            Text(item.formatted)
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
                        }
                    }
                }
            case .unitConversion(let src, let dst):
                HStack(spacing: 9) {
                    Text(src).font(.system(size: 13.5, weight: .medium)).foregroundStyle(.secondary)
                    Image(systemName: "arrow.right").font(.system(size: 11.5, weight: .bold)).foregroundStyle(themePrimary)
                    Text(dst).font(.system(size: 15.5, weight: .bold)).textSelection(.enabled)
                    Spacer()
                }
            case .mathResult(let expr, let result):
                VStack(alignment: .leading, spacing: 2) {
                    Text(expr).font(.system(size: 11).monospaced()).foregroundStyle(.secondary)
                    Text("= \(result)").font(.system(size: 19, weight: .bold).monospacedDigit()).textSelection(.enabled)
                }
            case .formattedJSON(let pretty):
                ScrollView {
                    Text(pretty)
                        .font(.system(size: 10.5).monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 104)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(themePrimary.opacity(0.24), lineWidth: 0.9))
    }

    private var engineDropdownCard: some View {
        let currentEngine = state.activeTranslationEngineUsed ?? settings.translationEngine
        return VStack(spacing: 3.5) {
            ForEach(settings.activeEnabledTranslationEngines) { engine in
                let isSelected = engine == currentEngine
                Button {
                    onSwitchTranslationEngine(engine)
                } label: {
                    HStack(spacing: 8) {
                        TranslationEngineIconView(engine: engine, size: 17, accentTheme: settings.accentTheme)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(l10n.title(for: engine))
                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(.primary)
                            Text(l10n.subtitle(for: engine, activeModel: settings.activeModel))
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12.5))
                                .foregroundStyle(themePrimary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .fill(isSelected ? themePrimary.opacity(0.14) : Color.primary.opacity(0.04))
                    )
                }
                .buttonStyle(AuraTileButtonStyle())
            }
        }
        .padding(5)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8))
        )
        .shadow(color: Color.black.opacity(0.12), radius: 7, x: 0, y: 3)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

private struct AuraBorderGlowOverlay: View {
    let cornerRadius: CGFloat
    let themePrimary: Color
    let themeSecondary: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let angle = (context.date.timeIntervalSinceReferenceDate * 160).truncatingRemainder(dividingBy: 360)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    AngularGradient(
                        gradient: Gradient(colors: [
                            themePrimary.opacity(0.0),
                            themePrimary.opacity(0.85),
                            themeSecondary.opacity(0.95),
                            themePrimary.opacity(0.0)
                        ]),
                        center: .center,
                        angle: .degrees(angle)
                    ),
                    lineWidth: 1.8
                )
                .blur(radius: 0.5)
        }
        .allowsHitTesting(false)
    }
}

private struct AuraShimmerLoadingView: View {
    let statusText: String
    let themePrimary: Color
    let themeSecondary: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let phase = CGFloat((t.truncatingRemainder(dividingBy: 1.35)) / 1.35)
            let pulse = 0.5 + 0.5 * sin(t * 5.2)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(themePrimary)
                        .frame(width: 5.5, height: 5.5)
                        .scaleEffect(0.82 + 0.32 * pulse)
                        .opacity(0.55 + 0.45 * pulse)
                    Text(statusText)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    shimmerBar(widthRatio: 0.90, phase: phase, delay: 0.0)
                    shimmerBar(widthRatio: 0.72, phase: phase, delay: 0.14)
                    shimmerBar(widthRatio: 0.48, phase: phase, delay: 0.28)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(themePrimary.opacity(0.18 + 0.12 * pulse), lineWidth: 0.9))
        }
    }

    private func shimmerBar(widthRatio: CGFloat, phase: CGFloat, delay: CGFloat) -> some View {
        let localPhase = (phase + 1.0 - delay).truncatingRemainder(dividingBy: 1.0)
        return GeometryReader { geo in
            let width = max(22, geo.size.width * widthRatio)
            Capsule()
                .fill(Color.primary.opacity(0.08))
                .overlay(
                    LinearGradient(
                        colors: [
                            Color.clear,
                            themePrimary.opacity(0.32),
                            themeSecondary.opacity(0.38),
                            Color.clear
                        ],
                        startPoint: UnitPoint(x: localPhase * 1.8 - 0.8, y: 0.5),
                        endPoint: UnitPoint(x: localPhase * 1.8, y: 0.5)
                    )
                    .clipShape(Capsule())
                )
                .frame(width: width, height: 7)
        }
        .frame(height: 7)
    }
}
