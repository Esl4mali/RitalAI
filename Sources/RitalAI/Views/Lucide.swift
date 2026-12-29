import RitalAICore
import SwiftUI

/// The Lucide icons (ISC licence), the same path data as Android's `Lucide.kt`.
/// The last block stands in for the Material icons Android uses there.
enum Lucide: String {
    case languages, wandSparkles, lightbulb, reply, messageCircleQuestion, ellipsis, chevronRight, chevronDown
    case check, copy, globe, server, bookOpen, search, scan, settings, x, arrowUp
    case shortText, fix, expand, mood, edit, paste, apps, extensionPiece, person, calculator
    case stop, refresh, share, replace, volume, mic, pin
    case history, quote, arrowLeft, arrowRight

    var paths: [String] {
        switch self {
        case .languages: return ["m5 8 6 6", "m4 14 6-6 2-3", "M2 5h12", "M7 2h1", "m22 22-5-10-5 10", "M14 18h6"]
        case .wandSparkles: return [
            "m21.64 3.64-1.28-1.28a1.21 1.21 0 0 0-1.72 0L2.36 18.64a1.21 1.21 0 0 0 0 1.72l1.28 1.28a1.2 1.2 0 0 0 1.72 0L21.64 5.36a1.2 1.2 0 0 0 0-1.72",
            "m14 7 3 3", "M5 6v4", "M19 14v4", "M10 2v2", "M7 8H3", "M21 16h-4", "M11 3H9",
        ]
        case .lightbulb: return ["M15 14c.2-1 .7-1.7 1.5-2.5 1-.9 1.5-2.2 1.5-3.5A6 6 0 0 0 6 8c0 1 .2 2.2 1.5 3.5.7.7 1.3 1.5 1.5 2.5", "M9 18h6", "M10 22h4"]
        case .reply: return ["M9 17L4 12 9 7", "M20 18v-2a4 4 0 0 0-4-4H4"]
        case .messageCircleQuestion: return ["M7.9 20A9 9 0 1 0 4 16.1L2 22Z", "M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3", "M12 17h.01"]
        case .ellipsis: return ["M11 12a1 1 0 1 0 2 0a1 1 0 1 0 -2 0", "M18 12a1 1 0 1 0 2 0a1 1 0 1 0 -2 0", "M4 12a1 1 0 1 0 2 0a1 1 0 1 0 -2 0"]
        case .chevronRight: return ["m9 18 6-6-6-6"]
        case .chevronDown: return ["m6 9 6 6 6-6"]
        case .check: return ["M20 6 9 17l-5-5"]
        case .copy: return ["M10 8h10a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2h-10a2 2 0 0 1 -2 -2v-10a2 2 0 0 1 2 -2z", "M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2"]
        case .globe: return ["M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0", "M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20", "M2 12h20"]
        case .server: return [
            "M4 2h16a2 2 0 0 1 2 2v4a2 2 0 0 1 -2 2h-16a2 2 0 0 1 -2 -2v-4a2 2 0 0 1 2 -2z",
            "M4 14h16a2 2 0 0 1 2 2v4a2 2 0 0 1 -2 2h-16a2 2 0 0 1 -2 -2v-4a2 2 0 0 1 2 -2z",
            "M6 6L6.01 6", "M6 18L6.01 18",
        ]
        case .bookOpen: return ["M12 7v14", "M3 18a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h5a4 4 0 0 1 4 4 4 4 0 0 1 4-4h5a1 1 0 0 1 1 1v13a1 1 0 0 1-1 1h-6a3 3 0 0 0-3 3 3 3 0 0 0-3-3z"]
        case .search: return ["M3 11a8 8 0 1 0 16 0a8 8 0 1 0 -16 0", "m21 21-4.3-4.3"]
        case .scan: return ["M3 7V5a2 2 0 0 1 2-2h2", "M17 3h2a2 2 0 0 1 2 2v2", "M21 17v2a2 2 0 0 1-2 2h-2", "M7 21H5a2 2 0 0 1-2-2v-2"]
        case .settings: return [
            "M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z",
            "M9 12a3 3 0 1 0 6 0a3 3 0 1 0 -6 0",
        ]
        case .x: return ["M18 6 6 18", "m6 6 12 12"]
        case .arrowUp: return ["m5 12 7-7 7 7", "M12 19V5"]
        case .shortText: return ["M4 9h16", "M4 15h10"]
        case .fix: return ["M3 21 14 10", "M13 7l4 4", "M19 3v4", "M17 5h4", "M8 3v3", "M6.5 4.5h3"]
        case .expand: return ["M4 4h16", "M4 20h16", "M12 8v8", "m9 10 3-3 3 3", "m9 14 3 3 3-3"]
        case .mood: return ["M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0", "M8 14c1 1.5 2.3 2 4 2c1.7 0 3-.5 4-2", "M9 9h.01", "M15 9h.01"]
        case .edit: return ["M12 20h9", "M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"]
        case .paste: return ["M9 2h6v4H9z", "M9 4H5v18h14V4h-4"]
        case .apps: return ["M4 4h6v6H4z", "M14 4h6v6h-6z", "M4 14h6v6H4z", "M14 14h6v6h-6z"]
        case .extensionPiece: return ["M5 8h4a2.5 2.5 0 1 1 5 0h5v5a2.5 2.5 0 1 0 0 5v3H5z"]
        case .person: return ["M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0", "M9 10a3 3 0 1 0 6 0a3 3 0 1 0 -6 0", "M6.5 19a6 6 0 0 1 11 0"]
        case .calculator: return ["M5 3h14v18H5z", "M8 7h8", "M8 12h.01", "M12 12h.01", "M16 12h.01", "M8 16h.01", "M12 16h.01", "M16 16h.01"]
        case .stop: return ["M6 6h12v12H6z"]
        case .refresh: return ["M20 11a8 8 0 1 0-2.3 6", "M20 4v7h-7"]
        case .share: return ["M15 5a3 3 0 1 0 6 0a3 3 0 1 0 -6 0", "M3 12a3 3 0 1 0 6 0a3 3 0 1 0 -6 0", "M15 19a3 3 0 1 0 6 0a3 3 0 1 0 -6 0", "m8.6 10.5 6.8-4", "m8.6 13.5 6.8 4"]
        case .replace: return ["M4 7h13", "m14 4 3 3-3 3", "M20 17H7", "m10 14-3 3 3 3"]
        case .volume: return ["M4 9h4l5-4v14l-5-4H4z", "M16 9a4 4 0 0 1 0 6", "M19 6a8 8 0 0 1 0 12"]
        case .mic: return ["M9 5a3 3 0 0 1 6 0v7a3 3 0 0 1-6 0z", "M5 11a7 7 0 0 0 14 0", "M12 18v4"]
        case .history: return ["M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8", "M3 3v5h5", "M12 7v5l4 2"]
        case .quote: return [
            "M16 3a2 2 0 0 0-2 2v6a2 2 0 0 0 2 2 1 1 0 0 1 1 1v1a2 2 0 0 1-2 2 1 1 0 0 0-1 1v2a1 1 0 0 0 1 1 6 6 0 0 0 6-6V5a2 2 0 0 0-2-2z",
            "M5 3a2 2 0 0 0-2 2v6a2 2 0 0 0 2 2 1 1 0 0 1 1 1v1a2 2 0 0 1-2 2 1 1 0 0 0-1 1v2a1 1 0 0 0 1 1 6 6 0 0 0 6-6V5a2 2 0 0 0-2-2z",
        ]
        case .arrowLeft: return ["m12 19-7-7 7-7", "M19 12H5"]
        case .arrowRight: return ["M5 12h14", "m12 5 7 7-7 7"]
        case .pin: return ["M9 3h6l-1 7 4 4H6l4-4z", "M12 14v7"]
        }
    }
}

/// A Lucide icon stroked in the given color, 1.6 units wide on a 24 unit box.
struct LucideIcon: View {
    let icon: Lucide
    var size: CGFloat = 18
    var color: Color

    var body: some View {
        LucideShape(paths: icon.paths)
            .stroke(color, style: StrokeStyle(lineWidth: 1.6 * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            // The drawings are not mirrored in Arabic.
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityHidden(true)
    }
}

private struct LucideShape: Shape {
    let paths: [String]

    func path(in rect: CGRect) -> Path {
        var result = Path()
        for data in paths { result.addPath(Path(SVGPath.cgPath(data))) }
        return result.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}
