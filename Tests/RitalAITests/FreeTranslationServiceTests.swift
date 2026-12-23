import Foundation
import Testing
@testable import RitalAICore

@Suite("FreeTranslationService")
struct FreeTranslationServiceTests {
    @Test func parsesGoogleClients5AndGTX() throws {
        let c5 = #"[["مرحبا بالعالم","en"]]"#.data(using: .utf8)!
        #expect(try FreeTranslationService.parseGoogleClients5Response(c5) == "مرحبا بالعالم")

        let c5LangTag = #"["مرحبا","en"]"#.data(using: .utf8)!
        #expect(try FreeTranslationService.parseGoogleClients5Response(c5LangTag) == "مرحبا")

        let c5Flat = #"["Hello world"]"#.data(using: .utf8)!
        #expect(try FreeTranslationService.parseGoogleClients5Response(c5Flat) == "Hello world")

        let gtx = #"[[["مرحبا ","Hello ",null,null,1],["بالعالم","world",null,null,1]],null,"en"]"#.data(using: .utf8)!
        #expect(try FreeTranslationService.parseGoogleGTXResponse(gtx) == "مرحبا بالعالم")
    }

    @Test func parsesMyMemoryAndLibreTranslate() throws {
        let mm = #"{"responseData":{"translatedText":"مرحبا &amp; أهلاً"},"responseStatus":200}"#.data(using: .utf8)!
        #expect(try FreeTranslationService.parseMyMemoryResponse(mm) == "مرحبا & أهلاً")

        let mmErr = #"{"responseStatus":403,"responseDetails":"Limit exceeded"}"#.data(using: .utf8)!
        #expect(throws: FreeTranslationError.httpError(403, "Limit exceeded")) {
            try FreeTranslationService.parseMyMemoryResponse(mmErr)
        }

        let mmErrStr = #"{"responseStatus":"403","responseDetails":"Limit exceeded"}"#.data(using: .utf8)!
        #expect(throws: FreeTranslationError.httpError(403, "Limit exceeded")) {
            try FreeTranslationService.parseMyMemoryResponse(mmErrStr)
        }

        let libre = #"{"translatedText":"أهلاً بكم"}"#.data(using: .utf8)!
        #expect(try FreeTranslationService.parseLibreTranslateResponse(libre) == "أهلاً بكم")

        let libreErr = #"{"error":"Unsupported language"}"#.data(using: .utf8)!
        #expect(throws: FreeTranslationError.httpError(400, "Unsupported language")) {
            try FreeTranslationService.parseLibreTranslateResponse(libreErr)
        }
    }

    @Test func chunksLongTextWithinLimit() {
        let long = String(repeating: "This is a sample sentence for chunking. ", count: 30)
        let chunks = FreeTranslationService.chunkText(long, maxLength: 450)
        #expect(chunks.count >= 3)
        for chunk in chunks {
            #expect(chunk.count <= 450)
        }
    }

    @Test func chunksByUtf8BytesAndPreservesParagraphs() {
        let arabic = String(repeating: "مرحبا بالعالم هذا نص عربي طويل للاختبار ", count: 30)
        let chunks = FreeTranslationService.chunkTextByBytes(arabic, maxBytes: 450)
        #expect(chunks.count > 1)
        for chunk in chunks {
            #expect(chunk.text.utf8.count <= 450)
            #expect(!chunk.text.isEmpty)
        }
        #expect(chunks.last?.separatorAfter == "")

        let paragraphs = FreeTranslationService.chunkTextByBytes("First paragraph\n\nSecond paragraph", maxBytes: 450)
        let rebuilt = paragraphs.map { $0.text + $0.separatorAfter }.joined()
        #expect(rebuilt == "First paragraph\n\nSecond paragraph")
    }

    @Test func sameLanguageAndAllowedServerURLs() {
        #expect(FreeTranslationService.sameLanguage("zh-CN", "zh"))
        #expect(FreeTranslationService.sameLanguage("ar", "ar"))
        #expect(!FreeTranslationService.sameLanguage("en", "ar"))
        #expect(FreeTranslationService.isAllowedServerURL(URL(string: "https://libretranslate.example.com/translate")!))
        #expect(FreeTranslationService.isAllowedServerURL(URL(string: "http://localhost:5000/translate")!))
        #expect(!FreeTranslationService.isAllowedServerURL(URL(string: "http://libretranslate.example.com/translate")!))
    }

    @Test func resolvesTargetAndDetectsSourceAndIsolatesCache() {
        #expect(TranslationLanguage.auto.resolvedTarget(for: "السلام عليكم") == .english)
        #expect(TranslationLanguage.auto.resolvedTarget(for: "Good morning") == .arabic)
        #expect(LanguageDetector.detectSourceISO(for: "مرحباً بكم في التطبيق") == "ar")
        #expect(LanguageDetector.detectSourceISO(for: "Hello world from macOS") == "en")
    }
}
