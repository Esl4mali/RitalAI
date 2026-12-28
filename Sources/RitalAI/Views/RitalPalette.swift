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
