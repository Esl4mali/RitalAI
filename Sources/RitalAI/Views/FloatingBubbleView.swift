import RitalAICore
import SwiftUI

@MainActor
public final class FloatingBubbleViewModel: ObservableObject {
    @Published public var isHovering = false
    @Published public var isTargetingText = false
    @Published public var hasLockedTarget = false
    public init() {}
}

public struct FloatingBubbleView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var viewModel: FloatingBubbleViewModel

    public init(settings: SettingsStore, viewModel: FloatingBubbleViewModel) {
        self.settings = settings
        self.viewModel = viewModel
    }

    private var themePrimary: Color { settings.resolvedPrimaryColor }

    private var horizontalOffset: CGFloat {
        if viewModel.isTargetingText { return 0 }
        let isRight = settings.bubbleEdge == .right
        if viewModel.isHovering {
            // Fully revealed inside the screen edge
            return isRight ? 10 : -10
        }
        // Half-tucked at the screen edge when idle, peeking cleanly as a semicircle
        return isRight ? 36 : -36
    }

    public var body: some View {
        ZStack {
            if viewModel.isTargetingText && viewModel.hasLockedTarget {
                Circle()
                    .strokeBorder(themePrimary.opacity(0.65), lineWidth: 2.0)
                    .frame(width: 50, height: 50)
                    .scaleEffect(1.06)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }

            if viewModel.isTargetingText {
                Circle()
                    .fill(settings.appearanceMode == .light ? Color.white : Color(red: 14.0 / 255.0, green: 20.0 / 255.0, blue: 32.0 / 255.0))
                    .overlay(
                        Circle()
                            .strokeBorder(themePrimary, lineWidth: viewModel.hasLockedTarget ? 2.6 : 2.0)
                    )
                    .shadow(color: themePrimary.opacity(viewModel.hasLockedTarget ? 0.45 : 0.25), radius: 6, y: 1)

                Image(systemName: "scope")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(themePrimary)
            } else {
                RitalLogoMark(size: 40, accentTheme: settings.accentTheme, primaryColorOverride: themePrimary, circular: true)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                viewModel.isHovering ? themePrimary.opacity(0.92) : themePrimary.opacity(0.38),
                                lineWidth: viewModel.isHovering ? 1.8 : 1.1
                            )
                    )
                    .shadow(color: Color.black.opacity(viewModel.isHovering ? 0.30 : 0.20), radius: viewModel.isHovering ? 6 : 3.5, y: 1.5)
            }
        }
        .frame(width: 40, height: 40)
        .scaleEffect(viewModel.hasLockedTarget ? 1.12 : (viewModel.isTargetingText ? 1.08 : (viewModel.isHovering ? 1.04 : 1.0)))
        .offset(x: horizontalOffset)
        .opacity((viewModel.isHovering || viewModel.isTargetingText) ? 1.0 : settings.bubbleIdleOpacity)
        .animation(AuraMotion.snappy, value: viewModel.isHovering)
        .animation(AuraMotion.snappy, value: viewModel.isTargetingText)
        .animation(AuraMotion.snappy, value: viewModel.hasLockedTarget)
        .animation(AuraMotion.snappy, value: settings.bubbleEdge)
        .frame(width: 76, height: 76)
        .clipped()
        .background(Color.clear)
    }
}
