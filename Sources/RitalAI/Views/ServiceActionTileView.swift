import RitalAICore
import SwiftUI

/// Snappy spring button style for rounded service tiles.
public struct ServiceTilePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.93 : 1.0)
            .brightness(configuration.isPressed ? 0.04 : 0.0)
            .animation(reduceMotion ? .easeOut(duration: 0.08) : AuraMotion.snappy, value: configuration.isPressed)
    }
}

/// Clean elevated dark rounded-square service tile with centered line icon,
/// concise label underneath, staggered spring entrance, and smooth hover motion.
public struct ServiceActionTileView: View {
    public let title: String
    public var writingAction: WritingAction? = nil
    public var systemImage: String = "sparkles"
    public var isMulticolor: Bool = false
    public var isHighlighted: Bool = false
    public var isSmartSuggested: Bool = false
    public var compact: Bool = false
    public var scale: CGFloat = 1.0
    public var index: Int = 0
    public var accentColor: Color = .accentColor
    public let action: () -> Void

    @State private var isHovered: Bool = false
    @State private var hasAppeared: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        title: String,
        writingAction: WritingAction? = nil,
        systemImage: String = "sparkles",
        isMulticolor: Bool = false,
        isHighlighted: Bool = false,
        isSmartSuggested: Bool = false,
        compact: Bool = false,
        scale: CGFloat = 1.0,
        index: Int = 0,
        accentColor: Color = .accentColor,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.writingAction = writingAction
        self.systemImage = systemImage
        self.isMulticolor = isMulticolor
        self.isHighlighted = isHighlighted
        self.isSmartSuggested = isSmartSuggested
        self.compact = compact
        self.scale = scale
        self.index = index
        self.accentColor = accentColor
        self.action = action
    }

    private var tileBackground: Color {
        if isHighlighted {
            return accentColor.opacity(colorScheme == .dark ? 0.24 : 0.16)
        }
        if colorScheme == .dark {
            return isHovered
                ? Color(red: 58.0 / 255.0, green: 60.0 / 255.0, blue: 66.0 / 255.0)
                : Color(red: 43.0 / 255.0, green: 45.0 / 255.0, blue: 49.0 / 255.0)
        } else {
            return isHovered
                ? Color.primary.opacity(0.10)
                : Color.primary.opacity(0.055)
        }
    }

    private var tileBorder: Color {
        if isHighlighted || isSmartSuggested {
            return accentColor.opacity(isHovered ? 0.72 : 0.45)
        }
        if colorScheme == .dark {
            return Color.white.opacity(isHovered ? 0.16 : 0.05)
        }
        return Color.primary.opacity(isHovered ? 0.16 : 0.07)
    }

    private var iconColor: Color {
        if colorScheme == .dark {
            return isHovered || isHighlighted ? Color.white : Color.white.opacity(0.92)
        }
        return isHovered || isHighlighted ? Color.primary : Color.primary.opacity(0.86)
    }

    private var labelColor: Color {
        if colorScheme == .dark {
            return isHovered || isHighlighted ? Color.white : Color.white.opacity(0.60)
        }
        return isHovered || isHighlighted ? Color.primary : Color.secondary
    }

    public var body: some View {
        let clampedScale = min(max(scale, 0.75), 1.35)
        let iconSize: CGFloat = (compact ? 15.5 : 19.0) * clampedScale
        let tileHeight: CGFloat = (compact ? 54.0 : 66.0) * clampedScale
        let cornerRadius: CGFloat = (compact ? 12.0 : 14.0) * clampedScale
        let fontSize: CGFloat = (compact ? 10.0 : 11.0) * clampedScale

        Button(action: action) {
            VStack(spacing: (compact ? 4.5 : 6.0) * clampedScale) {
                Group {
                    if let wa = writingAction {
                        ExpressiveServiceIconView(action: wa, size: iconSize, color: iconColor)
                    } else if isMulticolor {
                        Image(systemName: systemImage)
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: iconSize, weight: .medium))
                    } else {
                        Image(systemName: systemImage)
                            .font(.system(size: iconSize * 0.92, weight: .medium))
                            .foregroundStyle(iconColor)
                    }
                }
                .frame(height: (compact ? 19 : 23) * clampedScale)
                .scaleEffect(isHovered && !reduceMotion ? 1.12 : 1.0)
                .animation(reduceMotion ? .easeOut(duration: 0.10) : AuraMotion.snappy, value: isHovered)

                Text(title)
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .frame(height: tileHeight)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(tileBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(tileBorder, lineWidth: isHighlighted ? 1.1 : 0.7)
            )
            .overlay(alignment: .topTrailing) {
                if isSmartSuggested {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 5.5, height: 5.5)
                        .padding(6)
                }
            }
            .shadow(
                color: Color.black.opacity(isHovered ? 0.24 : 0.0),
                radius: isHovered ? 7 : 0,
                x: 0,
                y: isHovered ? 3 : 0
            )
            .scaleEffect(
                (hasAppeared || reduceMotion)
                    ? (isHovered && !reduceMotion ? 1.035 : 1.0)
                    : 0.91
            )
            .offset(
                y: (hasAppeared || reduceMotion)
                    ? (isHovered && !reduceMotion ? -2.0 : 0.0)
                    : 7.0
            )
            .opacity((hasAppeared || reduceMotion) ? 1.0 : 0.0)
        }
        .buttonStyle(ServiceTilePressStyle())
        .onHover { hovering in
            withAnimation(reduceMotion ? .easeOut(duration: 0.10) : AuraMotion.snappy) {
                isHovered = hovering
            }
        }
        .onAppear {
            guard !hasAppeared else { return }
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.12)) {
                    hasAppeared = true
                }
            } else {
                withAnimation(AuraMotion.snappy.delay(min(Double(index), 10) * 0.025)) {
                    hasAppeared = true
                }
            }
        }
    }
}
