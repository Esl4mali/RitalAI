import Foundation

public struct RGBColor: Codable, Equatable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }
}

public enum AppearanceMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case system
    case dark
    case light

    public var id: String { rawValue }
}

public enum GlassStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case liquidGlass
    case glass
    case translucent
    case solid

    public var id: String { rawValue }
}

public enum AccentTheme: String, CaseIterable, Codable, Identifiable, Sendable {
    case aura
    case ocean
    case emerald
    case sunset
    case royal
    case graphite
    case pureWhite
    case pureBlack
    case custom

    public var id: String { rawValue }

    public var primaryRGB: RGBColor {
        switch self {
        case .aura: return RGBColor(r: 0.13, g: 0.83, b: 0.93)
        case .ocean: return RGBColor(r: 0.23, g: 0.51, b: 0.96)
        case .emerald: return RGBColor(r: 0.06, g: 0.73, b: 0.51)
        case .sunset: return RGBColor(r: 0.98, g: 0.45, b: 0.09)
        case .royal: return RGBColor(r: 0.55, g: 0.36, b: 0.96)
        case .graphite: return RGBColor(r: 0.58, g: 0.64, b: 0.72)
        case .pureWhite: return RGBColor(r: 0.96, g: 0.97, b: 0.99)
        case .pureBlack: return RGBColor(r: 0.12, g: 0.14, b: 0.18)
        case .custom: return RGBColor(r: 0.13, g: 0.83, b: 0.93)
        }
    }

    public var secondaryRGB: RGBColor {
        switch self {
        case .aura: return RGBColor(r: 0.45, g: 0.40, b: 0.96)
        case .ocean: return RGBColor(r: 0.05, g: 0.65, b: 0.91)
        case .emerald: return RGBColor(r: 0.08, g: 0.72, b: 0.65)
        case .sunset: return RGBColor(r: 0.93, g: 0.28, b: 0.60)
        case .royal: return RGBColor(r: 0.85, g: 0.27, b: 0.94)
        case .graphite: return RGBColor(r: 0.39, g: 0.45, b: 0.55)
        case .pureWhite: return RGBColor(r: 0.80, g: 0.84, b: 0.90)
        case .pureBlack: return RGBColor(r: 0.24, g: 0.28, b: 0.35)
        case .custom: return RGBColor(r: 0.45, g: 0.40, b: 0.96)
        }
    }
}
