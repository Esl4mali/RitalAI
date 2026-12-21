import RitalAICore
import SwiftUI

struct TranslationEngineIconView: View {
    let engine: TranslationEngine
    var size: CGFloat = 16
    var accentTheme: AccentTheme = .aura

    var body: some View {
        ZStack {
            switch engine {
            case .googleDirect:
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.6)
                    )
                GoogleGVectorIcon()
                    .frame(width: size * 0.72, height: size * 0.72)

            case .appleOnDevice:
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.12, green: 0.56, blue: 0.98), Color(red: 0.06, green: 0.36, blue: 0.86)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "apple.logo")
                    .font(.system(size: size * 0.56, weight: .semibold))
                    .foregroundStyle(Color.white)

            case .myMemory:
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.44, green: 0.36, blue: 0.96), Color(red: 0.28, green: 0.22, blue: 0.78)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "books.vertical.fill")
                    .font(.system(size: size * 0.50, weight: .semibold))
                    .foregroundStyle(Color.white)

            case .libreTranslate:
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.08, green: 0.72, blue: 0.56), Color(red: 0.04, green: 0.52, blue: 0.44)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: size * 0.52, weight: .bold))
                    .foregroundStyle(Color.white)

            case .aiModel:
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(accentTheme.gradient)
                Image(systemName: "sparkles")
                    .font(.system(size: size * 0.54, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(0.10), radius: 1.5, x: 0, y: 1)
    }
}

private struct GoogleGVectorIcon: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let center = CGPoint(x: w / 2, y: h / 2)
            let radius = min(w, h) * 0.39
            let strokeWidth = min(w, h) * 0.21

            let googleRed = Color(red: 0.92, green: 0.26, blue: 0.21)
            let googleYellow = Color(red: 0.98, green: 0.74, blue: 0.02)
            let googleGreen = Color(red: 0.20, green: 0.66, blue: 0.33)
            let googleBlue = Color(red: 0.26, green: 0.52, blue: 0.96)

            // Red top-left to top-right
            var redArc = Path()
            redArc.addArc(center: center, radius: radius, startAngle: .degrees(-148), endAngle: .degrees(-42), clockwise: false)
            context.stroke(redArc, with: .color(googleRed), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .butt))

            // Yellow left side
            var yellowArc = Path()
            yellowArc.addArc(center: center, radius: radius, startAngle: .degrees(142), endAngle: .degrees(-142), clockwise: false)
            context.stroke(yellowArc, with: .color(googleYellow), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .butt))

            // Green bottom-left to bottom-right
            var greenArc = Path()
            greenArc.addArc(center: center, radius: radius, startAngle: .degrees(38), endAngle: .degrees(148), clockwise: false)
            context.stroke(greenArc, with: .color(googleGreen), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .butt))

            // Blue right side + crossbar
            var blueArc = Path()
            blueArc.addArc(center: center, radius: radius, startAngle: .degrees(-4), endAngle: .degrees(44), clockwise: false)
            context.stroke(blueArc, with: .color(googleBlue), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .butt))

            var bar = Path()
            bar.move(to: CGPoint(x: center.x - strokeWidth * 0.08, y: center.y))
            bar.addLine(to: CGPoint(x: center.x + radius + strokeWidth * 0.45, y: center.y))
            context.stroke(bar, with: .color(googleBlue), style: StrokeStyle(lineWidth: strokeWidth * 0.92, lineCap: .butt))
        }
    }
}
