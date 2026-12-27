import RitalAICore
import SwiftUI

@MainActor
public final class FloatingBubbleViewModel: ObservableObject {
    @Published public var isHovering = false
    @Published public var isCollapsedToEdge = false
    @Published public var isTargetingText = false
    @Published public var hasLockedTarget = false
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
    private var isCollapsed: Bool {
        viewModel.isCollapsedToEdge && !viewModel.isHovering && !viewModel.isTargetingText
    }

    private var horizontalOffset: CGFloat {
        if viewModel.isTargetingText { return 0 }
        let isRight = settings.bubbleEdge == .right
        if isCollapsed {
            // Slim 5x36 edge handle flush 1px inside the screen edge
            return isRight ? 34.5 : -34.5
        }
        // Fully revealed inside the screen edge
        return isRight ? 10 : -10
    }

    public var body: some View {
        let isLight = colorScheme == .light
        let reticleFill = isLight ? Color.white : Color(red: 14.0 / 255.0, green: 20.0 / 255.0, blue: 32.0 / 255.0)
        let collapsedFill = isLight
            ? Color(red: 71.0 / 255.0, green: 85.0 / 255.0, blue: 105.0 / 255.0).opacity(0.55)
            : Color(red: 148.0 / 255.0, green: 163.0 / 255.0, blue: 184.0 / 255.0).opacity(0.45)

        ZStack {
            if viewModel.isTargetingText && viewModel.hasLockedTarget {
                Circle()
                    .strokeBorder(readableAccent.opacity(0.72), lineWidth: 2.0)
                    .frame(width: 50, height: 50)
                    .scaleEffect(reduceMotion ? 1.0 : 1.06)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.85)))
            }

            if viewModel.isTargetingText {
                Circle()
                    .fill(reticleFill)
                    .overlay(
                        Circle()
                            .strokeBorder(readableAccent, lineWidth: viewModel.hasLockedTarget ? 2.6 : 2.0)
                    )
                    .shadow(color: readableAccent.opacity(viewModel.hasLockedTarget ? 0.45 : 0.25), radius: 6, y: 1)

                Image(systemName: "scope")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(readableAccent)
            } else {
                ZStack {
                    Capsule(style: .continuous)
                        .fill(
                            isCollapsed
                                ? collapsedFill
                                : Color(red: 14.0 / 255.0, green: 20.0 / 255.0, blue: 32.0 / 255.0)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    isCollapsed
                                        ? readableAccent.opacity(0.55)
                                        : (viewModel.isHovering ? readableAccent.opacity(0.92) : readableAccent.opacity(0.42)),
                                    lineWidth: isCollapsed ? 0.7 : (viewModel.isHovering ? 1.8 : 1.1)
                                )
                        )
                        .shadow(
                            color: Color.black.opacity(isCollapsed ? 0.16 : (viewModel.isHovering ? 0.30 : 0.20)),
                            radius: isCollapsed ? 2 : (viewModel.isHovering ? 6 : 3.5),
                            y: isCollapsed ? 0.5 : 1.5
                        )

                    RitalLogoMark(size: 40, accentTheme: settings.accentTheme, primaryColorOverride: themePrimary, circular: true)
                        .opacity(isCollapsed ? 0 : 1)
                        .scaleEffect(isCollapsed && !reduceMotion ? 0.25 : 1)
                }
                .frame(width: isCollapsed ? 5 : 40, height: isCollapsed ? 36 : 40)
            }
        }
        .frame(width: 40, height: 40)
        .scaleEffect(reduceMotion ? 1.0 : (viewModel.hasLockedTarget ? 1.12 : (viewModel.isTargetingText ? 1.08 : (viewModel.isHovering ? 1.04 : 1.0))))
        .offset(x: horizontalOffset)
        .opacity((viewModel.isHovering || viewModel.isTargetingText) ? 1.0 : (isCollapsed ? min(settings.bubbleIdleOpacity, 0.58) : settings.bubbleIdleOpacity))
        .animation(reduceMotion ? .easeOut(duration: 0.12) : AuraMotion.snappy, value: viewModel.isHovering)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : AuraMotion.snappy, value: viewModel.isCollapsedToEdge)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : AuraMotion.snappy, value: viewModel.isTargetingText)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : AuraMotion.snappy, value: viewModel.hasLockedTarget)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : AuraMotion.snappy, value: settings.bubbleEdge)
        .frame(width: 76, height: 76)
        .background(Color.clear)
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .environment(\.layoutDirection, .leftToRight)
    }
}
