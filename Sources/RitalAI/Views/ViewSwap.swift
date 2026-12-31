import SwiftUI

extension AuraMotion {
    /// One view turning into another: the card and both contents move on the same clock.
    static let melt = Animation.timingCurve(0.3, 0.7, 0.1, 1, duration: 0.34)
}

private struct Melt: ViewModifier {
    let scale: CGFloat
    let blur: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .blur(radius: blur)
            .opacity(opacity)
    }
}

extension AnyTransition {
    /// The old view dissolves into the new one: both are there at once, and the blur keeps
    /// their words from being read on top of each other.
    static func melt(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let settled = Melt(scale: 1, blur: 0, opacity: 1)
        return .asymmetric(
            insertion: .modifier(active: Melt(scale: 0.97, blur: 6, opacity: 0), identity: settled),
            removal: .modifier(active: Melt(scale: 1.03, blur: 6, opacity: 0), identity: settled)
        )
        .animation(AuraMotion.melt)
    }
}

/// Which view of a `SwapLayout` this is.
struct SwapKey: LayoutValueKey {
    static let defaultValue = ""
}

/// As large as its current view alone: one that is still fading out takes no room.
struct SwapLayout: Layout {
    let current: String

    private func shown(_ subviews: Subviews) -> LayoutSubview? {
        subviews.first { $0[SwapKey.self] == current } ?? subviews.last
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        shown(subviews)?.sizeThatFits(proposal) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            view.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: proposal.height))
        }
    }
}

/// A flat button that lights up under the pointer and gives a little when pressed.
struct MenuPressStyle: ButtonStyle {
    var cornerRadius: CGFloat = 0

    func makeBody(configuration: Configuration) -> some View {
        Pressable(configuration: configuration, cornerRadius: cornerRadius)
    }

    private struct Pressable: View {
        let configuration: Configuration
        let cornerRadius: CGFloat
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.primary.opacity(configuration.isPressed ? 0.1 : hovering && isEnabled ? 0.06 : 0))
                        .allowsHitTesting(false)
                )
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.14), value: hovering)
                .animation(AuraMotion.morph(AuraMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
        }
    }
}
