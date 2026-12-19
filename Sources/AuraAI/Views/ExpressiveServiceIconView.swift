import AuraAICore
import SwiftUI

/// Crisp flat "A ↔ ع" vector translation icon representing bilingual translation directly.
public struct TranslateGlyphIcon: View {
    public var size: CGFloat = 14
    public var color: Color = .primary

    public init(size: CGFloat = 14, color: Color = .primary) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        HStack(spacing: max(1.0, size * 0.08)) {
            Text("A")
                .font(.system(size: size * 0.72, weight: .bold, design: .rounded))
                .foregroundStyle(color)
            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: max(6.5, size * 0.42), weight: .bold))
                .foregroundStyle(color.opacity(0.85))
            Text("ع")
                .font(.system(size: size * 0.74, weight: .bold))
                .foregroundStyle(color)
        }
        .fixedSize()
        .environment(\.layoutDirection, .leftToRight)
    }
}

public struct ExpressiveServiceIconView: View {
    public let action: WritingAction
    public var size: CGFloat = 14
    public var color: Color = .primary

    public init(action: WritingAction, size: CGFloat = 14, color: Color = .primary) {
        self.action = action
        self.size = size
        self.color = color
    }

    public var body: some View {
        if action == .translate {
            TranslateGlyphIcon(size: size, color: color)
        } else {
            Image(systemName: action.symbolName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(color)
        }
    }
}
