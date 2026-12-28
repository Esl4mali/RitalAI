import RitalAICore
import SwiftUI

@MainActor
public final class FloatingBubbleViewModel: ObservableObject {
    @Published public var isHovering = false
    @Published public var isTargetingText = false
    @Published public var hasLockedTarget = false
    @Published public var isSleeping = false
    public init() {}
}

public struct FloatingBubbleView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var viewModel: FloatingBubbleViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    public init(settings: SettingsStore, viewModel: FloatingBubbleViewModel) {
        self.settings = settings
        self.viewModel = viewModel
    }

    private var themePrimary: Color { settings.resolvedPrimaryColor }
    private var readableAccent: Color { settings.readableAccent(for: colorScheme) }
    private var isEffectivelySleeping: Bool {
        viewModel.isSleeping && !viewModel.isHovering && !viewModel.isTargetingText
    }

    // Android-style smart sleep: smoothly tuck into a crisp 30×30 mini-orb hugging the screen edge, keeping D1 mark legible.
    private var horizontalOffset: CGFloat {
        if viewModel.isTargetingText { return 0 }
        let edgeOffset: CGFloat = isEffectivelySleeping ? 16 : 10
        return settings.bubbleEdge == .right ? edgeOffset : -edgeOffset
    }

    public var body: some View {
        let isLight = colorScheme == .light
        let sleeping = isEffectivelySleeping
        let orbSize: CGFloat = sleeping ? 30 : 40
        let logoSize: CGFloat = sleeping ? 28 : 38
        let reticleFill = isLight ? Color.white : Color(red: 14.0 / 255.0, green: 20.0 / 255.0, blue: 32.0 / 255.0)
        let orbRingOpacity: Double = viewModel.isHovering ? (isLight ? 0.95 : 0.92) : (isLight ? 0.55 : 0.44)
        let restOpacity: Double = sleeping ? min(settings.bubbleIdleOpacity, 0.68) : settings.bubbleIdleOpacity

        ZStack {
            if viewModel.isTargetingText && viewModel.hasLockedTarget {
                Circle()
                    .strokeBorder(readableAccent.opacity(0.76), lineWidth: 2.0)
                    .frame(width: 50, height: 50)
                    .scaleEffect(reduceMotion ? 1.0 : 1.06)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.86)))
            }

            if viewModel.isTargetingText {
                Circle()
                    .fill(reticleFill)
                    .overlay(
                        Circle()
                            .strokeBorder(readableAccent, lineWidth: viewModel.hasLockedTarget ? 2.5 : 1.8)
                    )
                    .shadow(
                        color: isLight
                            ? Color.black.opacity(viewModel.hasLockedTarget ? 0.22 : 0.14)
                            : readableAccent.opacity(viewModel.hasLockedTarget ? 0.42 : 0.22),
                        radius: 7,
                        y: 2
                    )

                Image(systemName: "scope")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(readableAccent)
            } else {
                ZStack {
                    Circle()
                        .fill(Color(red: 14.0 / 255.0, green: 20.0 / 255.0, blue: 32.0 / 255.0))
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    isLight && !viewModel.isHovering
                                        ? Color.white.opacity(0.82)
                                        : readableAccent.opacity(orbRingOpacity),
                                    lineWidth: viewModel.isHovering ? 1.8 : 1.25
                                )
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    Color.black.opacity(isLight ? 0.16 : 0.0),
                                    lineWidth: isLight ? 0.6 : 0
                                )
                        )
                        .shadow(
                            color: Color.black.opacity(
                                isLight
                                    ? (viewModel.isHovering ? 0.28 : 0.20)
                                    : (viewModel.isHovering ? 0.36 : 0.24)
                            ),
                            radius: viewModel.isHovering ? 8 : 5,
                            y: 2.5
                        )

                    RitalLogoMark(size: logoSize, accentTheme: settings.accentTheme, primaryColorOverride: themePrimary, circular: true)
                }
                .frame(width: orbSize, height: orbSize)
            }
        }
        .frame(width: 40, height: 40)
        .scaleEffect(reduceMotion ? 1.0 : (viewModel.hasLockedTarget ? 1.10 : (viewModel.isTargetingText ? 1.06 : (viewModel.isHovering ? 1.04 : 1.0))))
        .offset(x: horizontalOffset)
        .opacity((viewModel.isHovering || viewModel.isTargetingText) ? 1.0 : restOpacity)
        .animation(AuraMotion.morph(AuraMotion.press, reduceMotion: reduceMotion), value: viewModel.isHovering)
        .animation(AuraMotion.morph(Animation.easeOut(duration: 0.17), reduceMotion: reduceMotion), value: viewModel.isSleeping)
        .animation(AuraMotion.morph(AuraMotion.snappy, reduceMotion: reduceMotion), value: viewModel.isTargetingText)
        .animation(AuraMotion.morph(AuraMotion.press, reduceMotion: reduceMotion), value: viewModel.hasLockedTarget)
        .animation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion), value: settings.bubbleEdge)
        .frame(width: 76, height: 76)
        .background(Color.clear)
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .environment(\.layoutDirection, .leftToRight)
    }
}
