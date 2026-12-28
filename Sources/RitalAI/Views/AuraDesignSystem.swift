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
    @Environment(\.colorScheme) private var colorScheme

    public init(size: CGFloat = 24, accentTheme: AccentTheme = .aura, primaryColorOverride: Color? = nil, circular: Bool = false) {
        self.size = size
        self.accentTheme = accentTheme
        self.primaryColorOverride = primaryColorOverride
        self.circular = circular
    }

    private var waveColor: Color {
        primaryColorOverride ?? accentTheme.primaryColor
    }

    public var body: some View {
        let shapeCorner = circular ? size * 0.5 : size * 0.24
        let isLight = colorScheme == .light
        ZStack {
            RoundedRectangle(cornerRadius: shapeCorner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 18.0 / 255.0, green: 25.0 / 255.0, blue: 40.0 / 255.0),
                            Color(red: 12.0 / 255.0, green: 17.0 / 255.0, blue: 28.0 / 255.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: shapeCorner, style: .continuous)
                        .strokeBorder(
                            isLight ? Color.black.opacity(0.20) : Color.white.opacity(0.14),
                            lineWidth: max(0.75, size * 0.025)
                        )
                )

            Canvas { context, canvasSize in
                let scale = min(canvasSize.width, canvasSize.height) / 100.0
                let ox = (canvasSize.width - 100.0 * scale) * 0.5
                let oy = (canvasSize.height - 100.0 * scale) * 0.5
                @inline(__always) func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: ox + x * scale, y: oy + y * scale)
                }
                @inline(__always) func drawFacet(_ points: [(CGFloat, CGFloat)], overlay: Color) {
                    guard let first = points.first else { return }
                    var path = Path()
                    path.move(to: pt(first.0, first.1))
                    for p in points.dropFirst() {
                        path.addLine(to: pt(p.0, p.1))
                    }
                    path.closeSubpath()
                    context.fill(path, with: .color(waveColor))
                    context.fill(path, with: .color(overlay))
                }

                // Back right return
                drawFacet([(58, 29), (70, 29), (70, 54), (58, 49)], overlay: Color.black.opacity(0.30))
                // Tucked lower fold
                drawFacet([(41, 53), (58, 44), (70, 54), (49, 62)], overlay: Color.black.opacity(0.42))
                // Front top ribbon
                drawFacet([(24, 27), (38, 16), (64, 16), (70, 29), (38, 29)], overlay: Color.white.opacity(0.22))
                // Front left stem
                drawFacet([(24, 27), (38, 16), (38, 84), (24, 84)], overlay: Color.black.opacity(0.06))
                // Front diagonal leg
                drawFacet([(41, 53), (52, 46), (78, 84), (61, 84)], overlay: Color.white.opacity(0.12))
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
        VStack(alignment: .leading, spacing: 12) {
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
        .padding(16)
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
            HStack(spacing: 10) {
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
            .padding(.vertical, 6.5)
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
