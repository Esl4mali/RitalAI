import Testing
@testable import RitalAICore

@Suite("ProtectedAppsPolicy")
struct ProtectedAppsPolicyTests {
    @Test func protectsCreativeRenderAndTerminalApps() {
        let blocked = [
            "org.blenderfoundation.blender",
            "com.adobe.AfterEffects",
            "com.adobe.AfterEffects.2025",
            "net.maxon.cinema4d",
            "com.autodesk.Maya.2025",
            "com.sidefx.HoudiniFX",
            "com.adobe.PremierePro.2024",
            "com.blackmagic-design.DaVinciResolve",
            "com.figma.Desktop",
            "com.bohemiancoding.sketch3",
            "com.seriflabs.affinitydesigner2",
            "com.seriflabs.affinityphoto",
            "com.seriflabs.affinitypublisher2",
            "com.apple.Terminal",
            "com.googlecode.iterm2",
            "dev.warp.Warp-Stable",
            "com.mitchellh.ghostty",
            "org.alacritty",
            "net.kovidgoyal.kitty",
            "co.zeit.hyper"
        ]
        for id in blocked {
            #expect(ProtectedAppsPolicy.shouldAvoidSyntheticInput(bundleIdentifier: id), "Expected \(id) to be protected")
        }
        // Case-insensitive matching
        #expect(ProtectedAppsPolicy.shouldAvoidSyntheticInput(bundleIdentifier: "COM.APPLE.TERMINAL"))
    }

    @Test func allowsRegularAppsAndNilOrEmptyBundleIDs() {
        #expect(!ProtectedAppsPolicy.shouldAvoidSyntheticInput(bundleIdentifier: nil))
        #expect(!ProtectedAppsPolicy.shouldAvoidSyntheticInput(bundleIdentifier: ""))
        #expect(!ProtectedAppsPolicy.shouldAvoidSyntheticInput(bundleIdentifier: "   "))
        #expect(!ProtectedAppsPolicy.shouldAvoidSyntheticInput(bundleIdentifier: "com.apple.Safari"))
        #expect(!ProtectedAppsPolicy.shouldAvoidSyntheticInput(bundleIdentifier: "com.apple.Notes"))
        #expect(!ProtectedAppsPolicy.shouldAvoidSyntheticInput(bundleIdentifier: "com.apple.TextEdit"))
    }
}
