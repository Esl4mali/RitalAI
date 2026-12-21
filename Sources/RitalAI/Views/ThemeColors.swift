import AppKit
import RitalAICore
import SwiftUI

public extension AccentTheme {
    var primaryColor: Color {
        let p = primaryRGB
        return Color(red: p.r, green: p.g, blue: p.b)
    }

    var secondaryColor: Color {
        let s = secondaryRGB
        return Color(red: s.r, green: s.g, blue: s.b)
    }

    var gradient: LinearGradient {
        LinearGradient(
            colors: [primaryColor, secondaryColor],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var nsPrimaryColor: NSColor {
        let p = primaryRGB
        return NSColor(calibratedRed: p.r, green: p.g, blue: p.b, alpha: 1.0)
    }
}

public extension SettingsStore {
    var resolvedPrimaryColor: Color {
        let p = resolvedPrimaryRGB
        return Color(red: p.r, green: p.g, blue: p.b)
    }

    var resolvedSecondaryColor: Color {
        let s = resolvedSecondaryRGB
        return Color(red: s.r, green: s.g, blue: s.b)
    }

    var resolvedAccentGradient: LinearGradient {
        LinearGradient(
            colors: [resolvedPrimaryColor, resolvedSecondaryColor],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var resolvedNSPrimaryColor: NSColor {
        let p = resolvedPrimaryRGB
        return NSColor(calibratedRed: p.r, green: p.g, blue: p.b, alpha: 1.0)
    }

    /// High-contrast foreground color for text/icons rendered ON TOP of `resolvedAccentGradient`.
    var accentForegroundOnFill: Color {
        let p = resolvedPrimaryRGB
        let luminance = 0.2126 * p.r + 0.7152 * p.g + 0.0722 * p.b
        return luminance > 0.62 ? Color(red: 0.06, green: 0.08, blue: 0.12) : .white
    }

    var isPureMonochromeLightAccent: Bool {
        accentTheme == .pureWhite
    }
}

public extension AppearanceMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .dark: return NSAppearance(named: .darkAqua)
        case .light: return NSAppearance(named: .aqua)
        }
    }
}

public extension GlassStyle {
    var material: NSVisualEffectView.Material {
        switch self {
        case .liquidGlass: return .hudWindow
        case .glass: return .hudWindow
        case .translucent: return .popover
        case .solid: return .windowBackground
        }
    }

    var isLiquidGlass: Bool {
        self == .liquidGlass
    }
}

/// OLED Obsidian Luxury surface backing adapting cleanly between OLED dark obsidian and crisp light frost.
public struct AuraGlassBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    let style: GlassStyle
    let cornerRadius: CGFloat
    let themePrimary: Color
    let themeSecondary: Color

    public init(
        style: GlassStyle,
        cornerRadius: CGFloat,
        themePrimary: Color,
        themeSecondary: Color
    ) {
        self.style = style
        self.cornerRadius = cornerRadius
        self.themePrimary = themePrimary
        self.themeSecondary = themeSecondary
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isDark = colorScheme == .dark

        ZStack {
            VisualEffectView(material: style.material, blendingMode: .behindWindow)
                .clipShape(shape)

            if style == .solid {
                shape.fill(isDark ? Color(red: 0.035, green: 0.042, blue: 0.058) : Color(red: 0.97, green: 0.975, blue: 0.985))
            } else if style == .liquidGlass {
                shape.fill(
                    isDark
                        ? Color(red: 0.030, green: 0.036, blue: 0.052).opacity(0.84)
                        : Color.white.opacity(0.76)
                )
                shape.fill(
                    LinearGradient(
                        colors: [
                            themePrimary.opacity(isDark ? 0.09 : 0.06),
                            Color.clear,
                            themeSecondary.opacity(isDark ? 0.08 : 0.05)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [Color.white.opacity(isDark ? 0.14 : 0.45), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 18)
                    Spacer()
                }
                .clipShape(shape)
                shape.strokeBorder(Color.white.opacity(isDark ? 0.11 : 0.55), lineWidth: 0.75)
            } else if style == .glass {
                shape.fill(
                    isDark
                        ? Color(red: 0.04, green: 0.05, blue: 0.075).opacity(0.74)
                        : Color.white.opacity(0.62)
                )
            }
        }
    }
}
