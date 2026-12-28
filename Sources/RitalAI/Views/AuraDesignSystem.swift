import RitalAICore
import SwiftUI

public enum AuraMotion {
    public static let snappy = Animation.spring(response: 0.22, dampingFraction: 0.88)
    public static let fluid = Animation.spring(response: 0.26, dampingFraction: 0.88)
    public static let gentle = Animation.spring(response: 0.32, dampingFraction: 0.90)
    public static let press = Animation.spring(duration: 0.16, bounce: 0.12)
    public static let surface = Animation.spring(duration: 0.28, bounce: 0.10)
    public static let expand = Animation.spring(duration: 0.32, bounce: 0.06)
    public static let exit = Animation.easeIn(duration: 0.14)
    public static let reduced = Animation.easeOut(duration: 0.11)

    public static func morph(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? reduced : animation
    }
}

public struct RitalLogoMark: View {
    public let size: CGFloat
    public let accentTheme: AccentTheme
    public let primaryColorOverride: Color?
    public let circular: Bool
    /// The mark alone, for surfaces that are already the circle.
    public let bare: Bool
    @Environment(\.colorScheme) private var colorScheme

    public init(size: CGFloat = 24, accentTheme: AccentTheme = .aura, primaryColorOverride: Color? = nil, circular: Bool = false, bare: Bool = false) {
        self.size = size
        self.accentTheme = accentTheme
        self.primaryColorOverride = primaryColorOverride
        self.circular = circular
        self.bare = bare
    }

    private var waveColor: Color {
        primaryColorOverride ?? accentTheme.primaryColor
    }

    public var body: some View {
        let shapeCorner = circular ? size * 0.5 : size * 0.24
        let isLight = colorScheme == .light
        ZStack {
            if !bare {
                RoundedRectangle(cornerRadius: shapeCorner, style: .continuous)
                    .fill(isLight ? Color.white : Color.black)
                    .overlay(
                        RoundedRectangle(cornerRadius: shapeCorner, style: .continuous)
                            .strokeBorder(
                                isLight ? Color.black.opacity(0.14) : Color.white.opacity(0.16),
                                lineWidth: max(0.75, size * 0.025)
                            )
                    )
            }

            Canvas { context, canvasSize in
                let scale = (min(canvasSize.width, canvasSize.height) / 100.0) * (bare ? 0.69 : (circular ? 0.85 : 0.90))
                let ox = (canvasSize.width - 100.0 * scale) * 0.5
                let oy = (canvasSize.height - 100.0 * scale) * 0.5
                @inline(__always) func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: ox + x * scale, y: oy + y * scale)
                }

                // Speech-bubble R outer + inner cutout (even-odd)
                var path = Path()
                path.move(to: pt(21, 83))
                path.addLine(to: pt(21, 31))
                path.addQuadCurve(to: pt(35, 17), control: pt(21, 17))
                path.addLine(to: pt(57, 17))
                path.addArc(
                    center: pt(57, 39.5),
                    radius: 22.5 * scale,
                    startAngle: .degrees(-90),
                    endAngle: .degrees(87),
                    clockwise: false
                )
                path.addCurve(to: pt(79, 74), control1: pt(62, 68), control2: pt(70, 74))
                path.addLine(to: pt(79, 83))
                path.addCurve(to: pt(47.6, 62), control1: pt(66, 83), control2: pt(54, 75))
                path.addLine(to: pt(39.8, 62))
                path.addLine(to: pt(30.5, 70))
                path.addLine(to: pt(30.5, 83))
                path.closeSubpath()

                // Inner speech-bubble counter
                path.move(to: pt(30.5, 57.5))
                path.addLine(to: pt(30.5, 31))
                path.addQuadCurve(to: pt(35, 26.5), control: pt(30.5, 26.5))
                path.addLine(to: pt(56, 26.5))
                path.addArc(
                    center: pt(56, 39.5),
                    radius: 13.0 * scale,
                    startAngle: .degrees(-90),
                    endAngle: .degrees(90),
                    clockwise: false
                )
                path.addLine(to: pt(40.5, 52.5))
                path.addQuadCurve(to: pt(37.8, 53.7), control: pt(39, 52.5))
                path.addLine(to: pt(31.8, 58.5))
                path.addQuadCurve(to: pt(30.5, 57.5), control: pt(30.5, 59.3))
                path.closeSubpath()

                context.fill(path, with: .color(waveColor), style: FillStyle(eoFill: true))
                context.stroke(
                    path,
                    with: .color(waveColor),
                    style: StrokeStyle(lineWidth: 3.0 * scale, lineJoin: .round)
                )

                // 3 AI stars (center slightly larger, compact inside bowl)
                @inline(__always) func drawStar(cx: CGFloat, cy: CGFloat, r: CGFloat) {
                    let k = r * 0.24
                    var star = Path()
                    star.move(to: pt(cx, cy - r))
                    star.addQuadCurve(to: pt(cx + r, cy), control: pt(cx + k, cy - k))
                    star.addQuadCurve(to: pt(cx, cy + r), control: pt(cx + k, cy + k))
                    star.addQuadCurve(to: pt(cx - r, cy), control: pt(cx - k, cy + k))
                    star.addQuadCurve(to: pt(cx, cy - r), control: pt(cx - k, cy - k))
                    star.closeSubpath()
                    context.fill(star, with: .color(waveColor))
                }
                drawStar(cx: 41.0, cy: 39.5, r: 3.5)
                drawStar(cx: 50.0, cy: 39.5, r: 4.9)
                drawStar(cx: 59.0, cy: 39.5, r: 3.5)
            }
        }
        .frame(width: size, height: size)
    }
}

public struct AuraOrbLogo: View {
    public let size: CGFloat
    public let accentTheme: AccentTheme
    public let primaryColorOverride: Color?

    public init(size: CGFloat = 24, accentTheme: AccentTheme = .aura, primaryColorOverride: Color? = nil) {
        self.size = size
        self.accentTheme = accentTheme
        self.primaryColorOverride = primaryColorOverride
    }

    public var body: some View {
        RitalLogoMark(size: size, accentTheme: accentTheme, primaryColorOverride: primaryColorOverride, circular: false)
    }
}

public struct LuxurySettingsCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String?
    let icon: String?
    let iconColor: Color
    let content: Content

    public init(
        title: String? = nil,
        icon: String? = nil,
        iconColor: Color = .accentColor,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.icon = icon
        self.iconColor = iconColor
        self.content = content()
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                HStack(spacing: 8) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(iconColor)
                            .frame(width: 24, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(iconColor.opacity(isDark ? 0.18 : 0.14))
                            )
                    }
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                }
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    isDark
                        ? Color(red: 0.068, green: 0.080, blue: 0.115).opacity(0.84)
                        : Color.primary.opacity(0.04)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDark ? 0.14 : 0.55),
                            Color.primary.opacity(isDark ? 0.08 : 0.14)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.85
                )
        )
    }
}

public struct LuxurySidebarItem: View {
    let title: String
    let icon: String
    let iconGradient: LinearGradient
    let isSelected: Bool
    let isHovered: Bool
    let accentColor: Color
    let onSelect: () -> Void
    let onHover: (Bool) -> Void

    public init(
        title: String,
        icon: String,
        iconGradient: LinearGradient,
        isSelected: Bool,
        isHovered: Bool,
        accentColor: Color,
        onSelect: @escaping () -> Void,
        onHover: @escaping (Bool) -> Void
    ) {
        self.title = title
        self.icon = icon
        self.iconGradient = iconGradient
        self.isSelected = isSelected
        self.isHovered = isHovered
        self.accentColor = accentColor
        self.onSelect = onSelect
        self.onHover = onHover
    }

    public var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(iconGradient)
                        .frame(width: 24, height: 24)
                        .shadow(color: isSelected ? accentColor.opacity(0.32) : Color.black.opacity(0.10), radius: 3, y: 1)
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(Color.primary.opacity(isSelected ? 1.0 : 0.84))
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        isSelected
                            ? accentColor.opacity(0.18)
                            : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isSelected ? accentColor.opacity(0.32) : Color.clear, lineWidth: 0.8)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover(perform: onHover)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

public struct LuxuryToggleRow: View {
    let title: String
    let subtitle: String?
    @Binding var isOn: Bool

    public init(title: String, subtitle: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.subtitle = subtitle
        self._isOn = isOn
    }

    public var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }
}
