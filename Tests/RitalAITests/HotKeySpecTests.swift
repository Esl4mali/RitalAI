import Testing
@testable import RitalAICore

@Suite("HotKeySpec")
struct HotKeySpecTests {
    @Test func defaultDisplayStrings() {
        #expect(HotKeySpec.defaultQuickPanel.displayString == "⌥Space")
        #expect(HotKeySpec.defaultScreenCapture.displayString == "⌥⇧S")
    }

    @Test func nsEventFlagsConversion() {
        let flags: UInt = (1 << 19) | (1 << 20) // option + command
        let carbon = HotKeySpec.carbonModifiers(fromNSEventFlags: flags)
        #expect(carbon == HotKeySpec.optionMask | HotKeySpec.cmdMask)
    }
}
