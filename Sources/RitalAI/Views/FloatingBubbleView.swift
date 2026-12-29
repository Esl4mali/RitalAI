import RitalAICore
import SwiftUI

@MainActor
public final class FloatingBubbleViewModel: ObservableObject {
    @Published public var isHovering = false
    @Published public var isTargetingText = false
    @Published public var hasLockedTarget = false
    @Published public var isSleeping = false
    /// When the current hop started; nil while the icon is still.
    @Published public var landStart: Date?
    public init() {}

    var isCollapsed: Bool { isSleeping && !isHovering && !isTargetingText }
}

/// The 46pt circle inside a 48pt window, the same as the Android icon.
public struct FloatingBubbleView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var viewModel: FloatingBubbleViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    public init(settings: SettingsStore, viewModel: FloatingBubbleViewModel) {
        self.settings = settings
        self.viewModel = viewModel
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let surface = isDark ? RitalAICore.RGBColor(r: 21.0 / 255, g: 23.0 / 255, b: 28.0 / 255) : RitalAICore.RGBColor(r: 1, g: 1, b: 1)
        let accent = ThemeColors.accessibleAccent(settings.effectiveIconRGB, isDark: isDark, surface: surface)
        let collapsed = viewModel.isCollapsed
        // Half of the circle slips past the screen edge, which is also the window edge.
        let out: CGFloat = collapsed ? (settings.bubbleEdge == .right ? 24 : -24) : 0

        TimelineView(.animation(paused: viewModel.landStart == nil)) { context in
            ZStack {
                Circle().fill(Color(red: surface.r, green: surface.g, blue: surface.b))
                Circle().strokeBorder(isDark ? Color.white.opacity(42.0 / 255) : Color.black.opacity(32.0 / 255), lineWidth: 1)
                RitalLogoMark(size: 46, primaryColorOverride: accent, bare: true)
            }
            .frame(width: 46, height: 46)
            .scaleEffect(landScale(at: context.date))
        }
        .offset(x: out)
        .animation(reduceMotion ? nil : .timingCurve(0.32, 0.72, 0, 1, duration: 0.45), value: collapsed)
        .frame(width: 48, height: 48)
        .clipped()
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .environment(\.layoutDirection, .leftToRight)
    }

    /// From 0.4 to 1 on the bouncy curve, over the motion setting.
    private func landScale(at date: Date) -> CGFloat {
        guard let start = viewModel.landStart else { return 1 }
        let t = date.timeIntervalSince(start) / settings.motionSeconds
        return t >= 1 ? 1 : 0.4 + 0.6 * Springs.bounce(t)
    }
}
