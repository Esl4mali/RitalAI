import AppKit
import RitalAICore
import SwiftUI

/// The solid palette of the menu and the bar (`menuColors()` on Android).
struct MenuColors {
    let bg: Color
    let line: Color
    let text: Color
    let tile: Color
    let muted: Color
    let chip: Color
    let strong: Color

    static func of(_ scheme: ColorScheme) -> MenuColors {
        scheme == .dark
            ? MenuColors(bg: Color(hex: 0x15171C), line: .white.opacity(0.07), text: Color(hex: 0xE5E7EB),
                         tile: Color(hex: 0xCBD5E1), muted: Color(hex: 0x9CA3AF), chip: Color(hex: 0x23262E), strong: .white)
            : MenuColors(bg: .white, line: .black.opacity(0.08), text: Color(hex: 0x1B1E24),
                         tile: Color(hex: 0x334155), muted: Color(hex: 0x737A86), chip: Color(hex: 0xEDEFF2), strong: Color(hex: 0x1B1E24))
    }
}

extension Color {
    init(hex: Int) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 255) / 255,
            green: Double((hex >> 8) & 255) / 255,
            blue: Double(hex & 255) / 255
        )
    }
}

/// The app's one fixed palette (`RitalTheme.kt`), following light and dark on its own.
enum AppColors {
    static let background = adaptive(0x0E1014, 0xF2F3F5)
    static let surface = adaptive(0x171A20, 0xFFFFFF)
    static let elevated = adaptive(0x23262E, 0xEDEFF2)
    static let accent = adaptive(0xE8EAEE, 0x1B1E24)
    static let onAccent = adaptive(0x15171C, 0xFFFFFF)
    static let success = adaptive(0x10B981, 0x047857)
    static let warning = adaptive(0xF59E0B, 0xB45309)
    static let textPrimary = adaptive(0xE8EAEE, 0x1B1E24)
    static let textSecondary = adaptive(0x868D99, 0x5F6673)
    static let border = Color(nsColor: NSColor(name: nil) { appearance in
        isDark(appearance) ? NSColor(white: 1, alpha: 0.07) : NSColor(white: 0, alpha: 0.06)
    })
    static let link = Color(hex: 0x1A73E8)

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private static func adaptive(_ dark: Int, _ light: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = isDark(appearance) ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255,
                alpha: 1
            )
        })
    }
}

/// The filled button: `accent` behind `onAccent`, readable in both themes.
struct AccentButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(AppColors.onAccent)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(AppColors.accent))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.8 : 1)
    }
}
