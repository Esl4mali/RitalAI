import Foundation

/// Identifies creative, render, design, and terminal apps where synthetic keyboard/mouse
/// events (`Cmd+C`, `Cmd+V`, `Cmd+A`, triple-clicks) can disrupt work or execute commands.
public enum ProtectedAppsPolicy {
    public static let protectedBundleIDs: Set<String> = [
        // 3D, VFX, Motion, Video & Design
        "org.blenderfoundation.blender",
        "com.adobe.AfterEffects",
        "com.adobe.aerender",
        "net.maxon.cinema4d",
        "com.autodesk.Maya",
        "com.autodesk.Maya.2024",
        "com.autodesk.Maya.2025",
        "com.autodesk.Maya.2026",
        "com.sidefx.Houdini",
        "com.sidefx.HoudiniFX",
        "com.adobe.PremierePro",
        "com.blackmagic-design.DaVinciResolve",
        "com.figma.Desktop",
        "com.bohemiancoding.sketch3",
        "com.seriflabs.affinitydesigner",
        "com.seriflabs.affinitydesigner2",
        "com.seriflabs.affinityphoto",
        "com.seriflabs.affinityphoto2",
        "com.seriflabs.affinitypublisher",
        "com.seriflabs.affinitypublisher2",
        // Terminals
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp-Preview",
        "com.mitchellh.ghostty",
        "org.alacritty",
        "io.alacritty",
        "net.kovidgoyal.kitty",
        "co.zeit.hyper",
        "com.github.wez.wezterm",
        "org.tabby",
        "com.raphaelamorim.rio"
    ]

    private static let lowercasedProtectedBundleIDs: Set<String> = Set(
        protectedBundleIDs.map { $0.lowercased() }
    )

    private static let protectedBundlePrefixes: [String] = [
        "com.adobe.aftereffects.",
        "com.adobe.premierepro.",
        "com.autodesk.maya.",
        "com.sidefx.houdini",
        "com.seriflabs.affinitydesigner",
        "com.seriflabs.affinityphoto",
        "com.seriflabs.affinitypublisher",
        "org.blenderfoundation.blender",
        "net.maxon.cinema4d",
        "com.blackmagic-design.davinciresolve"
    ]

    public static func shouldAvoidSyntheticInput(bundleIdentifier: String?) -> Bool {
        guard let raw = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return false
        }
        let lower = raw.lowercased()
        if lowercasedProtectedBundleIDs.contains(lower) {
            return true
        }
        return protectedBundlePrefixes.contains { lower.hasPrefix($0) }
    }
}
