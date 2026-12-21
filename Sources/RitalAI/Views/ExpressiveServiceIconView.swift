import RitalAICore
import SwiftUI

/// Clean monochrome bilingual "文A" / "Aع" translation glyph matching the rounded tile grid style.
public struct TranslateGlyphIcon: View {
    public var size: CGFloat = 18
    public var color: Color = .primary

    public init(size: CGFloat = 18, color: Color = .primary) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        ZStack {
            Text("ع")
                .font(.system(size: size * 0.78, weight: .bold))
                .foregroundStyle(color)
                .offset(x: -size * 0.24, y: -size * 0.14)
            Text("A")
                .font(.system(size: size * 0.68, weight: .bold, design: .rounded))
                .foregroundStyle(color.opacity(0.92))
                .offset(x: size * 0.25, y: size * 0.18)
        }
        .frame(width: size * 1.15, height: size * 1.05)
        .environment(\.layoutDirection, .leftToRight)
    }
}

public struct ExpressiveServiceIconView: View {
    public let action: WritingAction
    public var size: CGFloat = 18
    public var color: Color = .primary

    public init(action: WritingAction, size: CGFloat = 18, color: Color = .primary) {
        self.action = action
        self.size = size
        self.color = color
    }

    public var body: some View {
        if action == .translate {
            TranslateGlyphIcon(size: size, color: color)
        } else if action == .tone {
            Image(systemName: "paintpalette.fill")
                .symbolRenderingMode(.multicolor)
                .font(.system(size: size, weight: .medium))
        } else if action == .paraphrase {
            Text("“")
                .font(.system(size: size * 1.65, weight: .semibold, design: .serif))
                .foregroundStyle(color)
                .offset(y: size * 0.14)
                .frame(width: size * 1.1, height: size * 1.05)
        } else {
            Image(systemName: action.symbolName)
                .font(.system(size: size * 0.92, weight: .medium))
                .foregroundStyle(color)
        }
    }
}
