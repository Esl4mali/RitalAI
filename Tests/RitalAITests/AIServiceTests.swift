import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import RitalAICore

/// Answers requests from a list, so no test reaches a real server.
private final class StubProtocol: URLProtocol, @unchecked Sendable {
    struct Reply {
        var status = 200
        var headers: [String: String] = [:]
        var body = ""
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var replies: [Reply] = []
    nonisolated(unsafe) private static var seen: [URLRequest] = []

    static func session(_ newReplies: [Reply]) -> URLSession {
        lock.lock()
        replies = newReplies
        seen = []
        lock.unlock()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: config)
    }

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return seen
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.seen.append(request)
        let reply = Self.replies.isEmpty ? Reply(status: 500) : Self.replies.removeFirst()
        Self.lock.unlock()
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("AIService", .serialized)
struct AIServiceTests {
    private let hello = "data: {\"choices\":[{\"delta\":{\"content\":\"Hello\"}}]}\n\ndata: [DONE]\n\n"
    private let thinking = "data: {\"choices\":[{\"delta\":{\"reasoning\":\"Hmm\"}}]}\n\n"

    private func run(
        _ replies: [StubProtocol.Reply],
        provider: AIProvider = .auto,
        router: AutoFreeRouter = AutoFreeRouter(),
        consent: Bool = true,
        image: String? = nil,
        isFastTask: Bool = false
    ) async throws -> String {
        let service = AIService(session: StubProtocol.session(replies), router: router, catalogStore: ModelCatalogStore(cacheURL: nil))
        let stream = service.streamCompletion(
            provider: provider,
            model: "gpt-6-luna",
            apiKey: "key",
            baseURL: provider.defaultBaseURL,
            systemPrompt: "",
            messages: [ChatMessage(role: .user, text: "Hi", imageBase64: image)],
            isFastTask: isFastTask,
            freeSourceConsent: consent
        )
        var text = ""
        for try await part in stream { text += part }
        return text
    }

    @Test func nothingIsSentBeforeConsent() async {
        await #expect(throws: AIServiceError.freeSourceConsentRequired) {
            _ = try await run([.init(body: hello)], consent: false)
        }
        #expect(StubProtocol.requests.isEmpty)

        let service = AIService(session: StubProtocol.session([.init(body: hello)]), router: AutoFreeRouter())
        await #expect(throws: AIServiceError.freeSourceConsentRequired) {
            _ = try await service.testConnection(provider: .auto, model: "auto", apiKey: "", baseURL: "")
        }
        #expect(StubProtocol.requests.isEmpty)
    }

    @Test func imagesAreNotSentToTheFreeSource() async {
        await #expect(throws: AIServiceError.freeSourceTextOnly) {
            _ = try await run([.init(body: hello)], image: "AAAA")
        }
        #expect(StubProtocol.requests.isEmpty)
    }

    @Test func movesToTheNextEntryAndRemembersTheLimit() async throws {
        let router = AutoFreeRouter()
        let text = try await run([.init(status: 429, headers: ["Retry-After": "120"]), .init(body: hello)], router: router)
        #expect(text == "Hello")
        #expect(StubProtocol.requests.count == 2)
        #expect(StubProtocol.requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })

        let entries = ModelCatalog.embedded.usableAutoEntries
        #expect(await router.candidates(from: entries) == Array(entries.dropFirst()))
        #expect(await router.candidates(from: entries, now: Date().addingTimeInterval(130)) == entries)
    }

    @Test func reportsTheFreeLimitWhenEveryEntryFails() async throws {
        let count = ModelCatalog.embedded.usableAutoEntries.count
        do {
            _ = try await run(Array(repeating: .init(status: 429), count: count))
            Issue.record("Expected an error")
        } catch {
            #expect(AIErrorClassifier.kind(of: error) == .freeLimitReached)
        }
        #expect(StubProtocol.requests.count == count)
    }

    @Test func retriesOnceWithoutARejectedParameter() async throws {
        let rejected = StubProtocol.Reply(status: 400, body: #"{"error":{"message":"Unsupported parameter: reasoning_effort"}}"#)
        let text = try await run([rejected, .init(body: hello)], provider: .openai, isFastTask: true)
        #expect(text == "Hello")
        #expect(StubProtocol.requests.count == 2)
    }

    @Test func connectionTestAcceptsReasoningAndFallsBackToTheDefaultModel() async throws {
        let missing = StubProtocol.Reply(status: 404, body: #"{"error":{"message":"The model does not exist"}}"#)
        let service = AIService(session: StubProtocol.session([missing, .init(body: thinking)]), catalogStore: ModelCatalogStore(cacheURL: nil))
        let result = try await service.testConnection(
            provider: .openai,
            model: "gone",
            apiKey: "key",
            baseURL: AIProvider.openai.defaultBaseURL
        )
        #expect(result.usedDefaultModel)
        #expect(result.model == ModelCatalog.embedded.models(for: .openai)?.default)
    }

    @Test func classifiesErrors() {
        func kind(_ status: Int, _ message: String = "", model: String? = nil) -> AIErrorKind {
            AIErrorClassifier.kind(status: status, message: message, model: model)
        }
        #expect(kind(401) == .badKey)
        #expect(kind(403) == .badKey)
        #expect(kind(400, "API key not valid") == .badKey)
        #expect(kind(402) == .noCredit)
        #expect(kind(429) == .limitReached)
        #expect(kind(404) == .modelUnavailable)
        #expect(kind(400, "The model `x` has been decommissioned") == .modelUnavailable)
        #expect(kind(400, "Invalid value") == .other)
        #expect(kind(503) == .serverError)
        #expect(AIErrorClassifier.kind(of: URLError(.notConnectedToInternet)) == .offline)
        #expect(AIErrorClassifier.kind(of: URLError(.timedOut)) == .timeout)
        #expect(AIErrorClassifier.kind(of: AIRequestBuilder.BuilderError.missingAPIKey(.openai)) == .missingKey)
    }

    @Test func parsesRetryAfter() {
        #expect(AIErrorClassifier.parseRetryAfter("30") == 30)
        #expect(AIErrorClassifier.parseRetryAfter("9999999") == 24 * 3600)
        #expect(AIErrorClassifier.parseRetryAfter(nil) == nil)
        #expect(AIErrorClassifier.parseRetryAfter("soon") == nil)
        let now = Date(timeIntervalSince1970: 0)
        #expect(AIErrorClassifier.parseRetryAfter("Thu, 01 Jan 1970 00:01:00 GMT", now: now) == 60)
    }
}
