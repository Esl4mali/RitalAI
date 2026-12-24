import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import RitalAICore

@Suite("OpenRouterAuth")
struct OpenRouterAuthTests {
    @Test func challengeMatchesTheRFC7636Example() {
        #expect(OpenRouterAuth.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func sessionsAreLongAndUnique() throws {
        let first = try OpenRouterAuth.Session.make()
        let second = try OpenRouterAuth.Session.make()
        #expect(first != second)
        #expect(first.verifier.count >= 43)
        #expect(!first.verifier.contains { "+/=".contains($0) })
    }

    @Test func authorizationURLWithAndWithoutCallback() throws {
        let session = OpenRouterAuth.Session(verifier: "verifier", state: "abc")
        let withCallback = OpenRouterAuth.authorizationURL(session: session, callbackPort: 5123).absoluteString
        #expect(withCallback.hasPrefix("https://openrouter.ai/auth?callback_url=http%3A%2F%2Flocalhost%3A5123%2Fcallback&"))
        #expect(withCallback.contains("code_challenge_method=S256"))
        #expect(withCallback.hasSuffix("state=abc"))
        #expect(!withCallback.contains("verifier"))

        let codeOnly = OpenRouterAuth.authorizationURL(session: session, callbackPort: nil).absoluteString
        #expect(!codeOnly.contains("callback_url"))
        #expect(!codeOnly.contains("state="))
    }

    @Test func exchangeRequestAndResponse() throws {
        let request = try OpenRouterAuth.exchangeRequest(code: "c", verifier: "v")
        let data = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: String])
        #expect(body == ["code": "c", "code_verifier": "v", "code_challenge_method": "S256"])
        #expect(OpenRouterAuth.parseKey(Data(#"{"key":"sk-or-v1-x"}"#.utf8)) == "sk-or-v1-x")
        #expect(OpenRouterAuth.parseKey(Data("{}".utf8)) == nil)
    }

    @Test func callbackParsingChecksPathAndState() {
        func parse(_ line: String) -> LoopbackCallbackServer.Callback {
            LoopbackCallbackServer.parse(requestLine: line, expectedState: "s1")
        }
        #expect(parse("GET /callback?code=abc&state=s1 HTTP/1.1") == .code("abc"))
        #expect(parse("GET /callback?code=abc&state=other HTTP/1.1") == .rejected)
        #expect(parse("GET /callback?code=abc HTTP/1.1") == .rejected)
        #expect(parse("GET /favicon.ico HTTP/1.1") == .notFound)
        #expect(parse("POST /callback?code=abc&state=s1 HTTP/1.1") == .notFound)
    }

    @Test func loopbackServerIgnoresAWrongStateThenReturnsTheCode() async throws {
        let server = try LoopbackCallbackServer()
        let base = "http://127.0.0.1:\(server.port)/callback"
        async let code = server.waitForCode(expectedState: "s1", timeout: 10, closePageText: "Done")

        let session = URLSession(configuration: .ephemeral)
        let (_, wrong) = try await session.data(from: URL(string: "\(base)?code=bad&state=nope")!)
        #expect((wrong as? HTTPURLResponse)?.statusCode == 400)
        let (page, right) = try await session.data(from: URL(string: "\(base)?code=good&state=s1")!)
        #expect((right as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(decoding: page, as: UTF8.self).contains("Done"))
        #expect(try await code == "good")
    }
}
