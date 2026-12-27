import Foundation

public enum SmartContextDetector {
    private static let hexRegex = try! NSRegularExpression(pattern: "^#([0-9A-Fa-f]{3}|[0-9A-Fa-f]{6})$")
    private static let tempRegex = try! NSRegularExpression(pattern: "^(-?\\d+(?:\\.\\d+)?)\\s*°?\\s*([CFcf])$")
    private static let unitRegex = try! NSRegularExpression(
        pattern: "^(\\d+(?:\\.\\d+)?)\\s*(miles|mile|mi|km|ft|feet|inch|inches|in|cm|lbs|lb|kg|oz|g)$",
        options: [.caseInsensitive]
    )
    private static let currencySymbolRegex = try! NSRegularExpression(pattern: "^([$€£])\\s*(\\d+(?:,\\d{3})*(?:\\.\\d+)?)$")
    private static let currencyCodeRegex = try! NSRegularExpression(
        pattern: "^(\\d+(?:,\\d{3})*(?:\\.\\d+)?)\\s*(USD|EUR|GBP|SAR|AED|EGP|KWD|TRY)$",
        options: [.caseInsensitive]
    )
    private static let singleNegRegex = try! NSRegularExpression(pattern: "^-\\d+(?:\\.\\d+)?$")
    private static let hyphenDateRegex = try! NSRegularExpression(pattern: "^\\d{2,4}-\\d{1,2}-\\d{2,4}$")
    private static let slashDateRegex = try! NSRegularExpression(pattern: "^\\d{1,4}/\\d{1,2}/\\d{1,4}$")
    private static let bareRatioRegex = try! NSRegularExpression(pattern: "^\\d{1,4}/\\d{1,4}$")
    private static let phoneRegex = try! NSRegularExpression(pattern: "^(?:\\+\\d{1,4}|\\d{2,4})(?:-\\d{2,5}){2,}$")

    /// Baseline USD-referenced exchange rates for instant offline conversion.
    public static let defaultUSDRates: [String: Double] = [
        "USD": 1.0,
        "EUR": 0.92,
        "GBP": 0.79,
        "SAR": 3.75,
        "AED": 3.67,
        "EGP": 49.50,
        "KWD": 0.31,
        "TRY": 35.0
    ]

    public static func detect(
        in text: String,
        uiLanguage: AppLanguage,
        rates: [String: Double] = defaultUSDRates
    ) -> SmartContextDetection? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2500 else { return nil }

        if let color = detectHexColor(trimmed, uiLanguage: uiLanguage) {
            return color
        }
        if let json = detectJSON(trimmed, uiLanguage: uiLanguage) {
            return json
        }
        if let temp = detectTemperature(trimmed, uiLanguage: uiLanguage) {
            return temp
        }
        if let unit = detectUnitConversion(trimmed, uiLanguage: uiLanguage) {
            return unit
        }
        if let curr = detectCurrency(trimmed, uiLanguage: uiLanguage, rates: rates) {
            return curr
        }
        if let math = detectMathExpression(trimmed, uiLanguage: uiLanguage) {
            return math
        }
        return nil
    }

    // MARK: - Hex Color (#RGB / #RRGGBB)
    private static func detectHexColor(_ text: String, uiLanguage: AppLanguage) -> SmartContextDetection? {
        guard let match = hexRegex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else {
            return nil
        }
        let rawHex = (text as NSString).substring(with: match.range(at: 1)).uppercased()
        let fullHex: String
        if rawHex.count == 3 {
            fullHex = rawHex.map { "\($0)\($0)" }.joined()
        } else {
            fullHex = rawHex
        }
        guard let value = UInt32(fullHex, radix: 16) else { return nil }
        let rInt = Int((value >> 16) & 0xFF)
        let gInt = Int((value >> 8) & 0xFF)
        let bInt = Int(value & 0xFF)
        let r = Double(rInt) / 255.0
        let g = Double(gInt) / 255.0
        let b = Double(bInt) / 255.0
        let hsl = rgbToHSL(r: r, g: g, b: b)
        let displayHex = "#\(fullHex)"
        let rgbText = "rgb(\(rInt), \(gInt), \(bInt))"
        let formatted = "\(displayHex)\n\(rgbText)\n\(hsl)"

        return SmartContextDetection(
            title: uiLanguage == .arabic ? "معاينة اللون" : "Color Preview",
            subtitle: rgbText,
            formattedResult: formatted,
            symbolName: "paintpalette.fill",
            kind: .hexColor(hex: displayHex, r: r, g: g, b: b, hslText: hsl)
        )
    }

    private static func rgbToHSL(r: Double, g: Double, b: Double) -> String {
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let delta = maxC - minC
        let l = (maxC + minC) / 2.0
        var h = 0.0
        var s = 0.0
        if delta > 0.0001 {
            s = delta / (1.0 - abs(2.0 * l - 1.0))
            if maxC == r {
                h = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxC == g {
                h = ((b - r) / delta) + 2.0
            } else {
                h = ((r - g) / delta) + 4.0
            }
            h *= 60.0
            if h < 0 { h += 360.0 }
        }
        return "hsl(\(Int(h.rounded())), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
    }

    // MARK: - Pretty JSON
    private static func detectJSON(_ text: String, uiLanguage: AppLanguage) -> SmartContextDetection? {
        guard (text.hasPrefix("{") && text.hasSuffix("}")) || (text.hasPrefix("[") && text.hasSuffix("]")),
              let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let prettyData = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let pretty = String(data: prettyData, encoding: .utf8) else {
            return nil
        }

        return SmartContextDetection(
            title: uiLanguage == .arabic ? "تنسيق JSON" : "Format JSON",
            subtitle: uiLanguage == .arabic ? "بيانات صالحة ومرتّبة" : "Valid prettified JSON",
            formattedResult: pretty,
            symbolName: "curlybraces",
            kind: .formattedJSON(pretty: pretty)
        )
    }

    // MARK: - Temperature (°F ↔ °C)
    private static func detectTemperature(_ text: String, uiLanguage: AppLanguage) -> SmartContextDetection? {
        guard let match = tempRegex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else {
            return nil
        }
        let ns = text as NSString
        guard let val = Double(ns.substring(with: match.range(at: 1))) else { return nil }
        let unit = ns.substring(with: match.range(at: 2)).uppercased()
        let sourceStr: String
        let targetStr: String
        if unit == "F" {
            let c = (val - 32.0) * 5.0 / 9.0
            sourceStr = "\(formatNumber(val))°F"
            targetStr = "\(formatNumber(c))°C"
        } else {
            let f = val * 9.0 / 5.0 + 32.0
            sourceStr = "\(formatNumber(val))°C"
            targetStr = "\(formatNumber(f))°F"
        }
        return SmartContextDetection(
            title: uiLanguage == .arabic ? "تحويل الحرارة" : "Temperature",
            subtitle: "\(sourceStr) = \(targetStr)",
            formattedResult: "\(sourceStr) = \(targetStr)",
            symbolName: "thermometer.medium",
            kind: .unitConversion(sourceFormatted: sourceStr, targetFormatted: targetStr)
        )
    }

    // MARK: - Length & Weight Units
    private static func detectUnitConversion(_ text: String, uiLanguage: AppLanguage) -> SmartContextDetection? {
        guard let match = unitRegex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else {
            return nil
        }
        let ns = text as NSString
        guard let val = Double(ns.substring(with: match.range(at: 1))) else { return nil }
        let unit = ns.substring(with: match.range(at: 2)).lowercased()
        let sourceStr: String
        let targetStr: String
        switch unit {
        case "mi", "mile", "miles":
            sourceStr = "\(formatNumber(val)) mi"
            targetStr = "\(formatNumber(val * 1.60934)) km"
        case "km":
            sourceStr = "\(formatNumber(val)) km"
            targetStr = "\(formatNumber(val / 1.60934)) mi"
        case "ft", "feet":
            sourceStr = "\(formatNumber(val)) ft"
            targetStr = "\(formatNumber(val * 0.3048)) m"
        case "in", "inch", "inches":
            sourceStr = "\(formatNumber(val)) in"
            targetStr = "\(formatNumber(val * 2.54)) cm"
        case "cm":
            sourceStr = "\(formatNumber(val)) cm"
            targetStr = "\(formatNumber(val / 2.54)) in"
        case "lb", "lbs":
            sourceStr = "\(formatNumber(val)) lb"
            targetStr = "\(formatNumber(val * 0.453592)) kg"
        case "kg":
            sourceStr = "\(formatNumber(val)) kg"
            targetStr = "\(formatNumber(val / 0.453592)) lb"
        case "oz":
            sourceStr = "\(formatNumber(val)) oz"
            targetStr = "\(formatNumber(val * 28.3495)) g"
        case "g":
            sourceStr = "\(formatNumber(val)) g"
            targetStr = "\(formatNumber(val / 28.3495)) oz"
        default:
            return nil
        }

        return SmartContextDetection(
            title: uiLanguage == .arabic ? "تحويل الوحدات" : "Unit Conversion",
            subtitle: "\(sourceStr) = \(targetStr)",
            formattedResult: "\(sourceStr) = \(targetStr)",
            symbolName: "ruler",
            kind: .unitConversion(sourceFormatted: sourceStr, targetFormatted: targetStr)
        )
    }

    // MARK: - Currency Conversion
    private static func detectCurrency(
        _ text: String,
        uiLanguage: AppLanguage,
        rates: [String: Double]
    ) -> SmartContextDetection? {
        let ns = text as NSString
        var sourceCode: String?
        var amount: Double?

        // Pattern A: $49.99 / €120 / £50
        if let m = currencySymbolRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            let sym = ns.substring(with: m.range(at: 1))
            let numStr = ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ",", with: "")
            amount = Double(numStr)
            sourceCode = sym == "$" ? "USD" : (sym == "€" ? "EUR" : "GBP")
        }

        // Pattern B: 100 USD / 49.99 SAR
        if sourceCode == nil,
           let m = currencyCodeRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            let numStr = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: "")
            amount = Double(numStr)
            sourceCode = ns.substring(with: m.range(at: 2)).uppercased()
        }

        guard let code = sourceCode, let value = amount, let srcRate = rates[code], srcRate > 0 else {
            return nil
        }

        let usdAmount = value / srcRate
        let targets = ["USD", "SAR", "AED", "EGP", "EUR"].filter { $0 != code }
        let items: [CurrencyConversionItem] = targets.compactMap { target in
            guard let r = rates[target] else { return nil }
            let converted = usdAmount * r
            return CurrencyConversionItem(code: target, formatted: "\(formatNumber(converted)) \(target)")
        }
        guard !items.isEmpty else { return nil }

        let sourceFormatted = "\(formatNumber(value)) \(code)"
        return SmartContextDetection(
            title: uiLanguage == .arabic ? "تحويل العملة (تقريبي)" : "Currency (Approx.)",
            subtitle: uiLanguage == .arabic ? "\(sourceFormatted) · أسعار تقريبية" : "\(sourceFormatted) · approx. rates",
            formattedResult: "\(sourceFormatted)\n\(items.map { $0.formatted }.joined(separator: "\n"))",
            symbolName: "banknote",
            kind: .currency(sourceFormatted: sourceFormatted, conversions: items)
        )
    }

    // MARK: - Safe Arithmetic Math Evaluator (Recursive Descent)
    private static func detectMathExpression(_ text: String, uiLanguage: AppLanguage) -> SmartContextDetection? {
        let normalized = text
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let allowed = CharacterSet(charactersIn: "0123456789+-*/(). ")
        let ops = CharacterSet(charactersIn: "+-*/")
        guard !normalized.isEmpty,
              normalized.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              normalized.unicodeScalars.contains(where: { CharacterSet.decimalDigits.contains($0) }),
              normalized.unicodeScalars.contains(where: { ops.contains($0) }) else {
            return nil
        }
        // Avoid matching single negative numbers, dates (2026-12-26 / 2026/12/26), ratios (24/7, 120/80), or phone numbers
        let trimmedRange = NSRange(text.startIndex..<text.endIndex, in: text)
        if slashDateRegex.firstMatch(in: text, options: [], range: trimmedRange) != nil
            || bareRatioRegex.firstMatch(in: text, options: [], range: trimmedRange) != nil
            || hyphenDateRegex.firstMatch(in: text, options: [], range: trimmedRange) != nil
            || phoneRegex.firstMatch(in: text, options: [], range: trimmedRange) != nil {
            return nil
        }
        let normRange = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
        if singleNegRegex.firstMatch(in: normalized, options: [], range: normRange) != nil {
            return nil
        }

        var parser = MathParser(normalized)
        guard let result = parser.parse(), result.isFinite else { return nil }
        let resultText = formatNumber(result)
        return SmartContextDetection(
            title: uiLanguage == .arabic ? "حساب رياضي" : "Calculator",
            subtitle: "\(text) = \(resultText)",
            formattedResult: resultText,
            symbolName: "function",
            kind: .mathResult(expression: text, result: resultText)
        )
    }

    private struct MathParser {
        private let chars: [Character]
        private var pos: Int = 0
        private var depth: Int = 0
        private let maxDepth: Int = 40

        init(_ input: String) {
            self.chars = Array(input)
        }

        mutating func parse() -> Double? {
            skipSpaces()
            guard let val = parseExpression() else { return nil }
            skipSpaces()
            guard pos == chars.count else { return nil }
            return val
        }

        private mutating func skipSpaces() {
            while pos < chars.count && chars[pos].isWhitespace {
                pos += 1
            }
        }

        private mutating func parseExpression() -> Double? {
            depth += 1
            defer { depth -= 1 }
            guard depth <= maxDepth else { return nil }
            guard var lhs = parseTerm() else { return nil }
            while true {
                skipSpaces()
                guard pos < chars.count else { break }
                let ch = chars[pos]
                if ch == "+" || ch == "-" {
                    pos += 1
                    guard let rhs = parseTerm() else { return nil }
                    lhs = (ch == "+") ? (lhs + rhs) : (lhs - rhs)
                } else {
                    break
                }
            }
            return lhs
        }

        private mutating func parseTerm() -> Double? {
            guard var lhs = parseFactor() else { return nil }
            while true {
                skipSpaces()
                guard pos < chars.count else { break }
                let ch = chars[pos]
                if ch == "*" || ch == "/" {
                    pos += 1
                    guard let rhs = parseFactor() else { return nil }
                    if ch == "/" {
                        guard abs(rhs) > 1e-12 else { return nil }
                        lhs /= rhs
                    } else {
                        lhs *= rhs
                    }
                } else {
                    break
                }
            }
            return lhs
        }

        private mutating func parseFactor() -> Double? {
            depth += 1
            defer { depth -= 1 }
            guard depth <= maxDepth else { return nil }
            skipSpaces()
            guard pos < chars.count else { return nil }
            if chars[pos] == "+" {
                pos += 1
                return parseFactor()
            }
            if chars[pos] == "-" {
                pos += 1
                return parseFactor().map { -$0 }
            }
            if chars[pos] == "(" {
                pos += 1
                guard let inner = parseExpression() else { return nil }
                skipSpaces()
                guard pos < chars.count && chars[pos] == ")" else { return nil }
                pos += 1
                return inner
            }
            return parseNumber()
        }

        private mutating func parseNumber() -> Double? {
            skipSpaces()
            let start = pos
            var hasDot = false
            while pos < chars.count {
                let c = chars[pos]
                if c.isNumber {
                    pos += 1
                } else if c == "." && !hasDot {
                    hasDot = true
                    pos += 1
                } else {
                    break
                }
            }
            guard pos > start else { return nil }
            return Double(String(chars[start..<pos]))
        }
    }

    private static func formatNumber(_ value: Double) -> String {
        let rounded = abs(value.rounded() - value) < 0.005 ? value.rounded() : value
        let normalized = abs(rounded) < 0.0001 ? 0.0 : rounded
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.decimalSeparator = "."
        formatter.maximumFractionDigits = 2
        formatter.minimumFractionDigits = 0
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: NSNumber(value: normalized)) ?? String(format: "%.2f", normalized)
    }
}

public extension SmartContextDetection {
    /// Concise single-line answer suitable for inline action chips (no emoji; pair with `symbolName`).
    var inlineChipPreview: String {
        switch kind {
        case .hexColor(let hex, let r, let g, let b, _):
            let rInt = Int((r * 255.0).rounded())
            let gInt = Int((g * 255.0).rounded())
            let bInt = Int((b * 255.0).rounded())
            return "\(hex) · rgb(\(rInt),\(gInt),\(bInt))"
        case .currency(let sourceFormatted, let conversions):
            if let primary = conversions.first {
                return "\(sourceFormatted) ≈ \(primary.formatted)"
            }
            return sourceFormatted
        case .unitConversion(let sourceFormatted, let targetFormatted):
            return "\(sourceFormatted) = \(targetFormatted)"
        case .mathResult(_, let result):
            return "= \(result)"
        case .formattedJSON:
            return title
        }
    }
}
