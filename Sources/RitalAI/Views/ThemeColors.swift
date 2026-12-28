import AppKit
import RitalAICore
import SwiftUI

public enum ThemeColors {
    private static let darkSurface = RitalAICore.RGBColor(r: 0.045, g: 0.055, b: 0.080)
    private static let lightSurface = RitalAICore.RGBColor(r: 0.965, g: 0.970, b: 0.980)
    private static let darkText = RitalAICore.RGBColor(r: 0.06, g: 0.08, b: 0.12)
    private static let lightText = RitalAICore.RGBColor(r: 1.0, g: 1.0, b: 1.0)

    /// WCAG 2.1 relative luminance for sRGB channels in [0, 1].
    public static func relativeLuminance(_ rgb: RitalAICore.RGBColor) -> Double {
        func linearize(_ c: Double) -> Double {
            let clamped = min(max(c, 0.0), 1.0)
            return clamped <= 0.04045 ? (clamped / 12.92) : pow((clamped + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(rgb.r) + 0.7152 * linearize(rgb.g) + 0.0722 * linearize(rgb.b)
    }

    /// WCAG 2.1 contrast ratio in [1, 21].
    public static func contrastRatio(_ a: RitalAICore.RGBColor, _ b: RitalAICore.RGBColor) -> Double {
        let la = relativeLuminance(a)
        let lb = relativeLuminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// High-contrast foreground color for text/icons rendered ON TOP of `accent`.
    public static func contrastOnAccent(_ accent: RitalAICore.RGBColor) -> Color {
        let darkContrast = contrastRatio(accent, darkText)
        let lightContrast = contrastRatio(accent, lightText)
        if darkContrast >= lightContrast {
            return Color(red: darkText.r, green: darkText.g, blue: darkText.b)
        }
        return .white
    }

    /// The icon color, moved just far enough towards white or navy to read on `surface` (as on Android).
    public static func accessibleAccent(_ raw: RitalAICore.RGBColor, isDark: Bool, surface: RitalAICore.RGBColor) -> Color {
        var best = raw
        if contrastRatio(raw, surface) < 4.5 {
            let pole = isDark ? lightText : RitalAICore.RGBColor(r: 2.0 / 255, g: 6.0 / 255, b: 23.0 / 255)
            var low = 0.0
            var high = 1.0
            best = pole
            for _ in 0..<16 {
                let mid = (low + high) * 0.5
                let candidate = RitalAICore.RGBColor(
                    r: raw.r + (pole.r - raw.r) * mid,
                    g: raw.g + (pole.g - raw.g) * mid,
                    b: raw.b + (pole.b - raw.b) * mid
                )
                if contrastRatio(candidate, surface) >= 4.5 {
                    best = candidate
                    high = mid
                } else {
                    low = mid
                }
            }
        }
        return Color(red: best.r, green: best.g, blue: best.b)
    }

    /// Returns a WCAG-AA (>= 4.5:1) readable accent color for text, icons, and strokes against `colorScheme`.
    public static func readableAccent(
        _ rgb: RitalAICore.RGBColor,
        for colorScheme: ColorScheme,
        theme: AccentTheme? = nil
    ) -> Color {
        if theme == .pureWhite && colorScheme == .light {
            return Color(red: 0.16, green: 0.19, blue: 0.25)
        }
        if theme == .pureBlack && colorScheme == .dark {
            return Color(red: 0.84, green: 0.87, blue: 0.93)
        }

        let targetContrast = 4.6
        if colorScheme == .light {
            let bg = lightSurface
            if contrastRatio(rgb, bg) >= targetContrast {
                return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
            }
            var factor = 0.92
            var candidate = rgb
            while factor >= 0.05 {
                candidate = RitalAICore.RGBColor(r: rgb.r * factor, g: rgb.g * factor, b: rgb.b * factor)
                if contrastRatio(candidate, bg) >= targetContrast {
                    break
                }
                factor -= 0.04
            }
            return Color(red: candidate.r, green: candidate.g, blue: candidate.b)
        } else {
            let bg = darkSurface
            if contrastRatio(rgb, bg) >= targetContrast {
                return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
            }
            var t = 0.08
            var candidate = rgb
            while t <= 1.0 {
                candidate = RitalAICore.RGBColor(
                    r: rgb.r + (0.94 - rgb.r) * t,
                    g: rgb.g + (0.96 - rgb.g) * t,
                    b: rgb.b + (0.99 - rgb.b) * t
                )
                if contrastRatio(candidate, bg) >= targetContrast {
                    break
                }
                t += 0.05
            }
            return Color(red: candidate.r, green: candidate.g, blue: candidate.b)
        }
    }
}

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
    var contrastOnAccent: Color {
        ThemeColors.contrastOnAccent(resolvedPrimaryRGB)
    }

    var accentForegroundOnFill: Color {
        contrastOnAccent
    }

    func readableAccent(for colorScheme: ColorScheme) -> Color {
        ThemeColors.readableAccent(resolvedPrimaryRGB, for: colorScheme, theme: accentTheme)
    }

    func readableSecondaryAccent(for colorScheme: ColorScheme) -> Color {
        ThemeColors.readableAccent(resolvedSecondaryRGB, for: colorScheme, theme: accentTheme)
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
                        : Color.white.opacity(0.82)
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
                shape.strokeBorder(
                    isDark ? Color.white.opacity(0.11) : Color.primary.opacity(0.12),
                    lineWidth: 0.8
                )
            } else if style == .glass {
                shape.fill(
                    isDark
                        ? Color(red: 0.04, green: 0.05, blue: 0.075).opacity(0.74)
                        : Color.white.opacity(0.70)
                )
            }
        }
    }
}
