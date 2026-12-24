import RitalAICore
import SwiftUI

public struct ProviderBrandIconView: View {
    public let provider: AIProvider
    public var size: CGFloat = 20

    public init(provider: AIProvider, size: CGFloat = 20) {
        self.provider = provider
        self.size = size
    }

    public var body: some View {
        let radius = size * 0.28
        ZStack {
            switch provider {
            case .auto:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.10, green: 0.72, blue: 0.62), Color(red: 0.16, green: 0.50, blue: 0.95)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "sparkles")
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)

            case .gemini:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.16, green: 0.45, blue: 0.98), Color(red: 0.56, green: 0.34, blue: 0.96)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                FourPointStarShape()
                    .fill(Color.white)
                    .frame(width: size * 0.56, height: size * 0.56)

            case .openai:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color(red: 0.06, green: 0.07, blue: 0.09))
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7))
                Canvas { context, sz in
                    let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
                    let r = sz.width * 0.22
                    let petalW = sz.width * 0.18
                    let petalH = sz.height * 0.32
                    for i in 0..<6 {
                        var ctx = context
                        ctx.translateBy(x: c.x, y: c.y)
                        ctx.rotate(by: .degrees(Double(i) * 60))
                        let rect = CGRect(x: -petalW / 2, y: -r - petalH * 0.25, width: petalW, height: petalH)
                        let p = Path(roundedRect: rect, cornerRadius: petalW / 2)
                        ctx.stroke(p, with: .color(.white), lineWidth: max(0.8, sz.width * 0.065))
                    }
                }
                .frame(width: size * 0.78, height: size * 0.78)

            case .anthropic:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color(red: 0.85, green: 0.47, blue: 0.34))
                Canvas { context, sz in
                    let w = sz.width
                    let h = sz.height
                    var path = Path()
                    path.move(to: CGPoint(x: w * 0.20, y: h * 0.82))
                    path.addLine(to: CGPoint(x: w * 0.46, y: h * 0.18))
                    path.addLine(to: CGPoint(x: w * 0.54, y: h * 0.18))
                    path.addLine(to: CGPoint(x: w * 0.80, y: h * 0.82))
                    path.addLine(to: CGPoint(x: w * 0.68, y: h * 0.82))
                    path.addLine(to: CGPoint(x: w * 0.60, y: h * 0.60))
                    path.addLine(to: CGPoint(x: w * 0.40, y: h * 0.60))
                    path.addLine(to: CGPoint(x: w * 0.32, y: h * 0.82))
                    path.closeSubpath()
                    context.fill(path, with: .color(.white))
                }
                .frame(width: size * 0.82, height: size * 0.82)

            case .openrouter:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.39, green: 0.40, blue: 0.95), Color(red: 0.22, green: 0.74, blue: 0.97)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: size * 0.50, weight: .bold))
                    .foregroundStyle(.white)

            case .deepseek:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.24, green: 0.42, blue: 0.98), Color(red: 0.12, green: 0.28, blue: 0.82)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Text("D")
                    .font(.system(size: size * 0.58, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .overlay(
                        Circle()
                            .fill(Color(red: 0.45, green: 0.90, blue: 1.0))
                            .frame(width: max(2.5, size * 0.16), height: max(2.5, size * 0.16))
                            .offset(x: size * 0.18, y: -size * 0.18)
                    )

            case .xai:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.black)
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.7))
                Canvas { context, sz in
                    let w = sz.width
                    let h = sz.height
                    var s1 = Path()
                    s1.move(to: CGPoint(x: w * 0.22, y: h * 0.20))
                    s1.addLine(to: CGPoint(x: w * 0.78, y: h * 0.80))
                    context.stroke(s1, with: .color(.white), style: StrokeStyle(lineWidth: max(1.4, w * 0.14), lineCap: .square))

                    var s2 = Path()
                    s2.move(to: CGPoint(x: w * 0.74, y: h * 0.22))
                    s2.addLine(to: CGPoint(x: w * 0.24, y: h * 0.80))
                    context.stroke(s2, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: max(1.0, w * 0.08), lineCap: .square))
                }
                .frame(width: size * 0.72, height: size * 0.72)

            case .groq:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color(red: 0.96, green: 0.31, blue: 0.19))
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.50, weight: .bold))
                    .foregroundStyle(.white)

            case .mistral:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.99, green: 0.65, blue: 0.12), Color(red: 0.94, green: 0.30, blue: 0.14)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                Text("M")
                    .font(.system(size: size * 0.54, weight: .black, design: .rounded))
                    .foregroundStyle(.white)

            case .ollama:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.black.opacity(0.14), lineWidth: 0.7))
                Image(systemName: "desktopcomputer")
                    .font(.system(size: size * 0.48, weight: .bold))
                    .foregroundStyle(Color(red: 0.10, green: 0.12, blue: 0.16))

            case .custom:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.22, green: 0.26, blue: 0.34), Color(red: 0.12, green: 0.14, blue: 0.19)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7))
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: size * 0.48, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(0.18), radius: 1.5, y: 0.8)
    }
}

private struct FourPointStarShape: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) * 0.5
        let ir = r * 0.26
        var p = Path()
        for i in 0..<8 {
            let a = Double(i) * (Double.pi / 4.0) - (Double.pi / 2.0)
            let rad = (i % 2 == 0) ? r : ir
            let pt = CGPoint(x: c.x + CGFloat(cos(a)) * rad, y: c.y + CGFloat(sin(a)) * rad)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}
