import Foundation

public struct HotKeySpec: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var carbonModifiers: UInt32

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    // Carbon modifier masks (matching Carbon/Events.h)
    public static let cmdMask: UInt32 = 1 << 8      // 256 (cmdKey)
    public static let shiftMask: UInt32 = 1 << 9    // 512 (shiftKey)
    public static let optionMask: UInt32 = 1 << 11  // 2048 (optionKey)
    public static let controlMask: UInt32 = 1 << 12 // 4096 (controlKey)

    /// Default: Option + Space (49)
    public static let defaultQuickPanel = HotKeySpec(keyCode: 49, carbonModifiers: optionMask)
    /// Default: Option + Shift + S (1)
    public static let defaultScreenCapture = HotKeySpec(keyCode: 1, carbonModifiers: optionMask | shiftMask)

    public var displayString: String {
        var parts = ""
        if carbonModifiers & Self.controlMask != 0 { parts += "⌃" }
        if carbonModifiers & Self.optionMask != 0 { parts += "⌥" }
        if carbonModifiers & Self.shiftMask != 0 { parts += "⇧" }
        if carbonModifiers & Self.cmdMask != 0 { parts += "⌘" }
        parts += Self.keyName(for: keyCode)
        return parts
    }

    /// Converts NSEvent.ModifierFlags rawValue bitmask to Carbon modifier bitmask.
    public static func carbonModifiers(fromNSEventFlags rawFlags: UInt) -> UInt32 {
        var carbon: UInt32 = 0
        if rawFlags & (1 << 17) != 0 { carbon |= shiftMask }
        if rawFlags & (1 << 18) != 0 { carbon |= controlMask }
        if rawFlags & (1 << 19) != 0 { carbon |= optionMask }
        if rawFlags & (1 << 20) != 0 { carbon |= cmdMask }
        return carbon
    }

    public static func keyName(for keyCode: UInt32) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 36: return "Return"
        case 37: return "L"
        case 38: return "J"
        case 39: return "'"
        case 40: return "K"
        case 41: return ";"
        case 42: return "\\"
        case 43: return ","
        case 44: return "/"
        case 45: return "N"
        case 46: return "M"
        case 47: return "."
        case 48: return "Tab"
        case 49: return "Space"
        case 50: return "`"
        case 51: return "Delete"
        case 53: return "Esc"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        default: return "Key(\(keyCode))"
        }
    }
}
