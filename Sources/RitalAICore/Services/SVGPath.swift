import CoreGraphics
import Foundation

/// Reads the SVG path data of the Lucide icons shared with Android (all commands they use: M L H V C Q A Z).
public enum SVGPath {
    public static func cgPath(_ data: String) -> CGPath {
        let path = CGMutablePath()
        var reader = Reader(data)
        var command: Character = "M"
        var point = CGPoint.zero
        var start = CGPoint.zero
        while let next = reader.command(current: command) {
            command = next
            let relative = command.isLowercase
            let base = relative ? point : .zero
            func pair() -> CGPoint {
                let x = reader.number()
                let y = reader.number()
                return CGPoint(x: base.x + x, y: base.y + y)
            }
            switch Character(command.lowercased()) {
            case "m":
                point = pair()
                start = point
                path.move(to: point)
                // Further pairs are line-tos.
                command = relative ? "l" : "L"
            case "l":
                point = pair()
                path.addLine(to: point)
            case "h":
                point.x = base.x + reader.number()
                path.addLine(to: point)
            case "v":
                point.y = base.y + reader.number()
                path.addLine(to: point)
            case "c":
                let c1 = pair()
                let c2 = pair()
                point = pair()
                path.addCurve(to: point, control1: c1, control2: c2)
            case "q":
                let control = pair()
                point = pair()
                path.addQuadCurve(to: point, control: control)
            case "a":
                let rx = reader.number()
                let ry = reader.number()
                let rotation = reader.number()
                let large = reader.flag()
                let sweep = reader.flag()
                let end = pair()
                arc(path, from: point, to: end, rx: rx, ry: ry, rotation: rotation, large: large, sweep: sweep)
                point = end
            case "z":
                path.closeSubpath()
                point = start
            default:
                return path
            }
        }
        return path
    }

    /// The endpoint form of an SVG arc, drawn as cubics of at most a quarter turn each.
    private static func arc(
        _ path: CGMutablePath, from: CGPoint, to: CGPoint,
        rx: CGFloat, ry: CGFloat, rotation: CGFloat, large: Bool, sweep: Bool
    ) {
        var rx = abs(rx)
        var ry = abs(ry)
        guard rx > 0, ry > 0, from != to else {
            path.addLine(to: to)
            return
        }
        let phi = rotation * .pi / 180
        let dx = (from.x - to.x) / 2
        let dy = (from.y - to.y) / 2
        let x = cos(phi) * dx + sin(phi) * dy
        let y = -sin(phi) * dx + cos(phi) * dy
        let scale = (x * x) / (rx * rx) + (y * y) / (ry * ry)
        if scale > 1 {
            rx *= scale.squareRoot()
            ry *= scale.squareRoot()
        }
        let numerator = max(0, rx * rx * ry * ry - rx * rx * y * y - ry * ry * x * x)
        let denominator = rx * rx * y * y + ry * ry * x * x
        let factor = (large == sweep ? -1 : 1) * (numerator / denominator).squareRoot()
        let cx = factor * rx * y / ry
        let cy = -factor * ry * x / rx
        let centre = CGPoint(
            x: cos(phi) * cx - sin(phi) * cy + (from.x + to.x) / 2,
            y: sin(phi) * cx + cos(phi) * cy + (from.y + to.y) / 2
        )
        let startAngle = atan2((y - cy) / ry, (x - cx) / rx)
        var delta = atan2((-y - cy) / ry, (-x - cx) / rx) - startAngle
        if sweep, delta < 0 { delta += 2 * .pi }
        if !sweep, delta > 0 { delta -= 2 * .pi }

        let parts = max(1, Int((abs(delta) / (.pi / 2)).rounded(.up)))
        let step = delta / CGFloat(parts)
        let k = 4 / 3 * tan(step / 4)
        func onEllipse(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
            CGPoint(
                x: centre.x + cos(phi) * rx * u - sin(phi) * ry * v,
                y: centre.y + sin(phi) * rx * u + cos(phi) * ry * v
            )
        }
        for index in 0..<parts {
            let a = startAngle + step * CGFloat(index)
            let b = a + step
            path.addCurve(
                to: index == parts - 1 ? to : onEllipse(cos(b), sin(b)),
                control1: onEllipse(cos(a) - k * sin(a), sin(a) + k * cos(a)),
                control2: onEllipse(cos(b) + k * sin(b), sin(b) - k * cos(b))
            )
        }
    }

    private struct Reader {
        private let characters: [Character]
        private var index = 0

        init(_ data: String) { characters = Array(data) }

        private mutating func skip() {
            while index < characters.count, characters[index] == " " || characters[index] == "," { index += 1 }
        }

        /// The next command letter, the current one repeated, or nil at the end.
        mutating func command(current: Character) -> Character? {
            skip()
            guard index < characters.count else { return nil }
            if characters[index].isLetter {
                defer { index += 1 }
                return characters[index]
            }
            // Numbers cannot follow a close.
            return current.lowercased() == "z" ? nil : current
        }

        mutating func number() -> CGFloat {
            skip()
            var text = ""
            var hasDot = false
            while index < characters.count {
                let c = characters[index]
                if c.isNumber {
                    text.append(c)
                } else if c == ".", !hasDot {
                    hasDot = true
                    text.append(c)
                } else if c == "-" || c == "+", text.isEmpty {
                    text.append(c)
                } else {
                    break
                }
                index += 1
            }
            return CGFloat(Double(text) ?? 0)
        }

        /// Arc flags are a single digit and may touch the next number.
        mutating func flag() -> Bool {
            skip()
            guard index < characters.count else { return false }
            defer { index += 1 }
            return characters[index] == "1"
        }
    }
}

/// A CSS-style cubic bezier easing, solved for the progress at time `t`.
public func cubicBezierEase(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, at t: Double) -> Double {
    if t <= 0 { return 0 }
    if t >= 1 { return 1 }
    func value(_ a: Double, _ b: Double, _ s: Double) -> Double {
        3 * a * s * (1 - s) * (1 - s) + 3 * b * s * s * (1 - s) + s * s * s
    }
    var low = 0.0
    var high = 1.0
    for _ in 0..<30 {
        let mid = (low + high) / 2
        if value(x1, x2, mid) < t { low = mid } else { high = mid }
    }
    return value(y1, y2, (low + high) / 2)
}
