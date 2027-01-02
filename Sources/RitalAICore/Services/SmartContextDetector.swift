import Foundation
import RitalAIRustCore

/// Offline smart converter. Detection and conversion live in the shared core.
public enum SmartContextDetector {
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
        let arabic = uiLanguage == .arabic
        guard let found = RitalAIRustCore.detectSmartContextWithRates(
            text: text, uiLanguage: arabic ? "ar" : "en", rates: rates
        ) else { return nil }

        var title = found.title
        var subtitle = found.subtitle
        let symbolName: String
        let kind: SmartContextDetection.Kind
        switch found.kind {
        case .hexColor(let hex, let r, let g, let b, let hslText):
            symbolName = "paintpalette.fill"
            kind = .hexColor(hex: hex, r: r, g: g, b: b, hslText: hslText)
        case .currency(let source, let conversions):
            // The rates are built in, so say that the result is approximate.
            title = arabic ? "تحويل العملة (تقريبي)" : "Currency (Approx.)"
            subtitle = arabic ? "\(source) · أسعار تقريبية" : "\(source) · approx. rates"
            symbolName = "banknote"
            kind = .currency(
                sourceFormatted: source,
                conversions: conversions.map { CurrencyConversionItem(code: $0.code, formatted: $0.formatted) }
            )
        case .unitConversion(let source, let target):
            symbolName = source.contains("°") ? "thermometer.medium" : "ruler"
            kind = .unitConversion(sourceFormatted: source, targetFormatted: target)
        case .mathResult(let expression, let result):
            symbolName = "function"
            kind = .mathResult(expression: expression, result: result)
        case .formattedJson(let pretty):
            symbolName = "curlybraces"
            kind = .formattedJSON(pretty: pretty)
        }
        return SmartContextDetection(
            title: title,
            subtitle: subtitle,
            formattedResult: found.formattedResult,
            symbolName: symbolName,
            kind: kind
        )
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
