import Testing
@testable import RitalAICore

@Suite("SmartContextDetector")
struct SmartContextDetectorTests {
    @Test func formatsLargeNumbersWithThousandSeparators() {
        let currency = SmartContextDetector.detect(in: "$250", uiLanguage: .english)
        #expect(currency != nil)
        #expect(currency?.formattedResult.contains("12,375 EGP") == true)
        #expect(currency?.inlineChipPreview == "250 USD ≈ 937.5 SAR")

        let bigUSD = SmartContextDetector.detect(in: "10000 USD", uiLanguage: .english)
        #expect(bigUSD?.subtitle.contains("10,000 USD") == true)

        let math = SmartContextDetector.detect(in: "250 * 49.5", uiLanguage: .english)
        #expect(math?.formattedResult == "12,375")
        #expect(math?.inlineChipPreview == "= 12,375")
    }

    @Test func buildsConciseInlineChipPreviewsAcrossKinds() {
        let color = SmartContextDetector.detect(in: "#14B8A6", uiLanguage: .english)
        #expect(color?.inlineChipPreview == "#14B8A6 · rgb(20,184,166)")

        let temp = SmartContextDetector.detect(in: "37°C", uiLanguage: .english)
        #expect(temp?.inlineChipPreview == "37°C = 98.6°F")

        let math = SmartContextDetector.detect(in: "25 * 4", uiLanguage: .english)
        #expect(math?.inlineChipPreview == "= 100")

        let jsonEn = SmartContextDetector.detect(in: "{\"a\":1}", uiLanguage: .english)
        #expect(jsonEn?.inlineChipPreview == "Format JSON")

        let jsonAr = SmartContextDetector.detect(in: "{\"a\":1}", uiLanguage: .arabic)
        #expect(jsonAr?.inlineChipPreview == "تنسيق JSON")
    }

    @Test func avoidsNegativeZeroAndRejectsNonConversions() {
        let zeroMath = SmartContextDetector.detect(in: "-0 * 5", uiLanguage: .english)
        #expect(zeroMath?.formattedResult == "0")

        #expect(SmartContextDetector.detect(in: "42", uiLanguage: .english) == nil)
        #expect(SmartContextDetector.detect(in: "2026-12-26", uiLanguage: .english) == nil)
        #expect(SmartContextDetector.detect(in: "24/7", uiLanguage: .english) == nil)
        #expect(SmartContextDetector.detect(in: "+1-555-123-4567", uiLanguage: .english) == nil)
    }
}
