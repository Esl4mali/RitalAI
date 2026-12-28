import RitalAICore
import SwiftUI

/// The floating icon itself turned into "ask or write": it starts where the icon is, stretches away
/// from that edge, and folds back into it. Mirrors Android's `AskBar.kt`.
struct AskBarView: View {
    @ObservedObject var state: QuickPanelState
    @ObservedObject var settings: SettingsStore
    let actions: PanelActions

    /// Room past the bar for its overshoot.
    static let overshoot: CGFloat = 36

    var body: some View {
        AskBarBody(state: state, settings: settings, actions: actions, progress: state.menuProgress)
            .padding(QuickPanelController.popupShadowPad)
            // The window keeps its height while the bar folds; centred, the bar would leave the icon's place.
            .frame(maxHeight: .infinity, alignment: .top)
            .environment(\.layoutDirection, .leftToRight)
    }
}

private struct AskBarBody: View, Animatable {
    @ObservedObject var state: QuickPanelState
    @ObservedObject var settings: SettingsStore
    let actions: PanelActions
    /// Runs linearly, 0 the icon and 1 the bar.
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var focused: Bool
    @State private var question = ""
    /// Height of the open bar; the fold starts from it.
    @State private var fullHeight: CGFloat = 46

    private var l10n: L10n { settings.l10n }
    private var colors: MenuColors { .of(colorScheme) }
    private var scale: CGFloat { CGFloat(settings.uiScale) / 100 }
    private func u(_ value: CGFloat) -> CGFloat { value * scale }
    private var opening: Bool { !state.menuClosing }

    /// Progress of one part of the motion that starts at `from` and lasts `length`.
    private func part(_ from: Double, _ length: Double) -> Double {
        min(max((progress - from) / length, 0), 1)
    }

    private func frame(_ values: [Double]) -> Double {
        let at = [0, 0.18, 0.42, 0.66, 1]
        let i = min(max(at.lastIndex { $0 <= progress } ?? 0, 0), at.count - 2)
        return values[i] + (values[i + 1] - values[i]) * min(max((progress - at[i]) / (at[i + 1] - at[i]), 0), 1)
    }

    var body: some View {
        // Width follows the shape, everything else follows the clock.
        let shape = opening ? Springs.bounce(progress) : 1 - cubicBezierEase(0.45, 0, 0.2, 1, at: 1 - progress)
        let full = 276 * scale
        let width = max(46, 46 + (full - 46) * shape)
        let onRight = state.barOnRight
        let direction: LayoutDirection = onRight ? .rightToLeft : .leftToRight
        let outline = RoundedRectangle(cornerRadius: 23, style: .continuous)
        let settled = min(max(shape, 0), 1)
        let foldHeight: CGFloat = 46 + (fullHeight - 46) * CGFloat(settled)
        let iconCentre = UnitPoint(x: CGFloat(onRight ? width - 23 : 23) / CGFloat(width), y: 23 / max(fullHeight, 46))

        VStack(spacing: 0) {
            row(shape: shape, onRight: onRight)
                .frame(width: full)
                .frame(minHeight: 46)
                .environment(\.layoutDirection, direction)
                // Cut from the inner side, so the logo stays on the screen edge.
                .frame(width: width, alignment: onRight ? .trailing : .leading)
            VStack(spacing: 0) { answer }
                .frame(width: full)
                .opacity(opening ? 1 : settled)
                .frame(width: width, alignment: onRight ? .trailing : .leading)
        }
        .frame(width: width)
        .frame(height: opening ? nil : foldHeight, alignment: .top)
        .background(outline.fill(colors.bg))
        .clipShape(outline)
        .overlay(outline.strokeBorder(colors.line, lineWidth: 1))
        .shadow(color: .black.opacity((colorScheme == .dark ? 0.36 : 0.17) * settled), radius: 12, y: 5)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            GeometryReader { geometry in
                Color.clear
                    .onAppear { report(geometry.size.height) }
                    .onChange(of: geometry.size.height) { _, height in report(height) }
            }
        )
        .scaleEffect(
            x: opening && progress < 1 ? frame([1, 0.94, 1.03, 0.99, 1]) : 1,
            y: opening && progress < 1 ? frame([1, 1.1, 0.93, 1.03, 1]) : 1,
            // Around the icon, so it never leaves the screen edge.
            anchor: iconCentre
        )
        // Back to the icon, even when a tall answer near the bottom pushed the window up.
        .offset(y: opening ? 0 : state.barDrop * CGFloat(1 - settled))
        .opacity(settings.uiOpacity)
        .frame(width: full + AskBarView.overshoot, alignment: onRight ? .trailing : .leading)
        .onChange(of: progress >= 1) { _, done in
            if done && opening { focusField() }
        }
    }

    /// The window keeps one width while the bar stretches inside it.
    private func report(_ height: CGFloat) {
        guard opening else { return }
        fullHeight = height
        actions.sizeChanged(CGSize(width: 276 * scale + AskBarView.overshoot, height: height))
    }

    private func focusField() {
        actions.requestKeyboard()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            focused = true
        }
    }

    private func send() {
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

    private func row(shape: Double, onRight: Bool) -> some View {
        let surface = colorScheme == .dark
            ? RitalAICore.RGBColor(r: 21.0 / 255, g: 23.0 / 255, b: 28.0 / 255)
            : RitalAICore.RGBColor(r: 1, g: 1, b: 1)
        let logo = ThemeColors.accessibleAccent(settings.effectiveIconRGB, isDark: colorScheme == .dark, surface: surface)
        let slideSign: CGFloat = onRight ? 1 : -1
        let fieldShown = opening ? part(0.45, 0.5) : shape
        let sendShown = opening ? part(0.65, 0.35) : shape
        let spin = opening ? cubicBezierEase(0.45, 0.05, 0.15, 1, at: progress) : shape

        // The first frame is the 46pt icon's own mark.
        let mark = 1 + (46.0 / 34.0 - 1) * CGFloat(1 - min(max(shape, 0), 1))

        return HStack(spacing: 4) {
            Button(action: actions.close) {
                RitalLogoMark(size: 34, primaryColorOverride: logo, bare: true)
                    .scaleEffect(mark)
                    .rotationEffect(.degrees(-360 * spin))
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.close)

            TextField(l10n.askBarHint, text: $question)
                .textFieldStyle(.plain)
                .font(.system(size: u(13)))
                .foregroundStyle(colors.text)
                .focused($focused)
                .onSubmit(send)
                .simultaneousGesture(TapGesture().onEnded { focusField() })
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .opacity(fieldShown)
                .offset(x: (1 - fieldShown) * 14 * slideSign)

            VoiceButton(l10n: l10n, tint: colors.muted, focus: focusField)
                .opacity(min(max(shape, 0), 1))

            Button {
                if state.isStreaming { actions.stop() } else { send() }
            } label: {
                LucideIcon(
                    icon: state.isStreaming ? .x : .arrowUp,
                    size: 18,
                    color: colorScheme == .dark ? Color(hex: 0x111111) : .white
                )
                .frame(width: 34, height: 34)
                .background(Circle().fill(colorScheme == .dark ? Color(hex: 0xE5E7EB) : Color(hex: 0x1B1E24)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(state.isStreaming ? l10n.stop : l10n.send)
            .scaleEffect(0.4 + 0.6 * (opening ? Springs.bounce(sendShown) : sendShown))
            .opacity(min(max(sendShown, 0), 1))
        }
        .padding(5)
    }

    @ViewBuilder
    private var answer: some View {
        if state.isChoosingSource {
            SourceChoiceCard(state: state, settings: settings, onRequestKeyboard: actions.requestKeyboard)
                .padding(8)
        } else if state.isStreaming && !state.hasOutput {
            ProgressView().controlSize(.small).padding(10)
        } else if state.hasOutput {
            MenuStreamText(stream: state.streamingOutput, colors: colors, scale: scale, maxHeight: u(180)) { text in
                LanguageDetector.writingDirection(for: String(text.prefix(256)), fallback: settings.uiLanguage) == .rtl ? .rightToLeft : .leftToRight
            }
            .padding(.horizontal, 4)
            if !state.isStreaming {
                Button { actions.copySmartValue(state.outputText) } label: {
                    LucideIcon(icon: state.didCopySmartChip ? .check : .copy, size: 16, color: colors.muted)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.copy)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
                .padding(.bottom, 4)
            }
        }
        if let error = state.errorMessage {
            AIErrorCard(
                state: state,
                settings: settings,
                message: error,
                showsSettingsButton: state.errorKind == .missingKey || state.errorKind == .badKey || state.errorKind == .freeTextOnly,
                onOpenSettings: actions.openSettings
            )
            .padding(8)
        }
    }
}
