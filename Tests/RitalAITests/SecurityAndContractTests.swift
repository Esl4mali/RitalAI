import CryptoKit
import Darwin
import Foundation
import Testing
@testable import RitalAICore

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) private static var captured: [URLRequest] = []

    static func session(handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) -> URLSession {
        lock.lock()
        self.handler = handler
        self.captured = []
        lock.unlock()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return captured
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.captured.append(request)
        let fn = Self.handler
        Self.lock.unlock()

        do {
            guard let fn else { throw URLError(.unknown) }
            let (resp, data) = try fn(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("SecurityAndContract", .serialized)
struct SecurityAndContractTests {

    // MARK: - 1. UpdateService & Ed25519

    @Test func updateServiceParsesDigestAndSigAndRejectsUntrustedURLs() throws {
        let digestHex = String(repeating: "ab", count: 32)
        let releaseJSON = Data("""
        {
          "tag_name": "v1.3.0",
          "name": "RitalAI 1.3.0",
          "body": "Notes",
          "html_url": "https://github.com/Esl4mali/RitalAI/releases/tag/v1.3.0",
          "assets": [
            {
              "name": "RitalAI-v1.3.0.dmg",
              "browser_download_url": "https://github.com/Esl4mali/RitalAI/releases/download/v1.3.0/RitalAI-v1.3.0.dmg",
              "digest": "sha256:\(digestHex)"
            },
            {
              "name": "RitalAI-v1.3.0.dmg.sig",
              "browser_download_url": "https://github.com/Esl4mali/RitalAI/releases/download/v1.3.0/RitalAI-v1.3.0.dmg.sig"
            }
          ]
        }
        """.utf8)

        let info = try UpdateService.parseReleaseJSON(releaseJSON)
        #expect(info.dmgSHA256Digest == digestHex)
        #expect(info.dmgSignatureURL?.absoluteString == "https://github.com/Esl4mali/RitalAI/releases/download/v1.3.0/RitalAI-v1.3.0.dmg.sig")

        // Reject objects.githubusercontent.com as initial download URL
        let cdnURL = URL(string: "https://objects.githubusercontent.com/github-production-release-asset-123/RitalAI.dmg")!
        #expect(!UpdateService.isAllowedDownloadURL(cdnURL))
        #expect(UpdateService.isAllowedRedirectURL(cdnURL))

        // Reject file:// and smb:// html_url
        for badScheme in ["file:///Applications/Evil.app", "smb://evil.local/share"] {
            let badJSON = Data("""
            {"tag_name":"v1.3.0","html_url":"\(badScheme)","assets":[]}
            """.utf8)
            #expect(throws: UpdateError.self) {
                _ = try UpdateService.parseReleaseJSON(badJSON)
            }
        }
    }

    @Test func updateServicePinnedKeyAndEd25519Verification() throws {
        let pinned = try UpdateService.pinnedPublicKey()
        #expect(pinned.rawRepresentation.count == 32)
        #expect(UpdateService.pinnedEd25519PublicKeyBase64 == "/9Wgu0YVr+XQe81uDoHt8ou9AOfqbg0o6P30kTMNb4k=")

        let signingKey = Curve25519.Signing.PrivateKey()
        let pubBase64 = signingKey.publicKey.rawRepresentation.base64EncodedString()
        let digest = Data(SHA256.hash(data: Data("installer-bytes".utf8)))
        let sig = try signingKey.signature(for: digest)
        let sigData = Data((sig.base64EncodedString() + "\n").utf8)

        #expect(UpdateService.verifyEd25519Signature(signatureData: sigData, overDigest32: digest, publicKeyBase64: pubBase64))
        let wrongDigest = Data(SHA256.hash(data: Data("tampered".utf8)))
        #expect(!UpdateService.verifyEd25519Signature(signatureData: sigData, overDigest32: wrongDigest, publicKeyBase64: pubBase64))
        #expect(!UpdateService.verifyEd25519Signature(signatureData: Data("not-base64".utf8), overDigest32: digest, publicKeyBase64: pubBase64))
    }

    // MARK: - 2. DictionaryAndReferenceService

    @Test func extensionRejectsFileAndNonLoopbackHTTPAndEncodesQuery() async throws {
        let session = MockURLProtocol.session { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (resp, Data(#"{"ok":true}"#.utf8))
        }
        let service = DictionaryAndReferenceService(session: session)

        let fileExt = ExternalExtension(name: "BadFile", kind: .jsonAPI, endpoint: "file:///etc/passwd")
        await #expect(throws: Error.self) {
            _ = try await service.executeJSONAPIExtension(fileExt, text: "hello")
        }

        let httpExt = ExternalExtension(name: "BadHTTP", kind: .jsonAPI, endpoint: "http://evil.example/api?q={text}")
        await #expect(throws: Error.self) {
            _ = try await service.executeJSONAPIExtension(httpExt, text: "hello")
        }

        let safeExt = ExternalExtension(name: "Safe", kind: .jsonAPI, endpoint: "https://api.example.com/lookup?q={text}&mode=1")
        _ = try await service.executeJSONAPIExtension(safeExt, text: "a&b=c#d+e")
        let sentURL = try #require(MockURLProtocol.requests.last?.url?.absoluteString)
        #expect(sentURL == "https://api.example.com/lookup?q=a%26b%3Dc%23d%2Be&mode=1")
    }

    @Test func extensionEnforces512KBCap() async {
        let oversized = Data(repeating: 0x41, count: 512 * 1024 + 1)
        let session = MockURLProtocol.session { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (resp, oversized)
        }
        let service = DictionaryAndReferenceService(session: session)
        let safeExt = ExternalExtension(name: "Big", kind: .jsonAPI, endpoint: "https://api.example.com/big")
        await #expect(throws: Error.self) {
            _ = try await service.executeJSONAPIExtension(safeExt, text: "test")
        }
    }

    // MARK: - 3. ModelCatalog & ModelCatalogService

    @Test func modelCatalogRejectsInvalidModelIDs() {
        let invalidIDs = ["", " ", "../v1/files?x=1", "model?foo=bar", "model#frag", "bad model"]
        for bad in invalidIDs {
            let json = Data("""
            {"schema":1,"updated":"2026-12-26","auto":[{"source":"kilo","model":"m1"}],
             "providers":{
               "gemini":{"default":"\(bad)","suggested":[],"retired":[]},
               "openai":{"default":"gpt-6-luna","suggested":[],"retired":[]},
               "anthropic":{"default":"claude-haiku-5-5","suggested":[],"retired":[]},
               "openrouter":{"default":"google/gemma-4-31b-it:free","suggested":[],"retired":[]},
               "deepseek":{"default":"deepseek-flash","suggested":[],"retired":[]},
               "xai":{"default":"grok-4.20-0309-non-reasoning","suggested":[],"retired":[]},
               "groq":{"default":"openai/gpt-oss-20b","suggested":[],"retired":[]},
               "mistral":{"default":"mistral-small-latest","suggested":[],"retired":[]}
             }}
            """.utf8)
            #expect(ModelCatalog.decode(json) == nil, "Expected rejection for model id: \(bad)")
        }
    }

    @Test func modelCatalogServiceAcceptsOSeriesAndSendsOllamaTagsBearerAuth() async throws {
        let oaiData = Data(#"{"data":[{"id":"o5","created":1800000000},{"id":"o3-mini","created":1750000000}]}"#.utf8)
        let parsed = try ModelCatalogService.parseModelsResponse(data: oaiData, provider: .openai)
        #expect(parsed.map(\.id) == ["o5", "o3-mini"])

        let session = MockURLProtocol.session { req in
            if req.url?.path.hasSuffix("/api/tags") == true {
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (resp, Data(#"{"models":[{"name":"qwen3"}]}"#.utf8))
            }
            let resp = HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (resp, Data())
        }
        let models = try await ModelCatalogService.fetchLiveModels(
            provider: .ollama,
            apiKey: "ollama-secret",
            baseURL: "http://localhost:11434/v1",
            session: session
        )
        #expect(models.map(\.id) == ["qwen3"])
        let tagsReq = try #require(MockURLProtocol.requests.last)
        #expect(tagsReq.url?.path == "/api/tags")
        #expect(tagsReq.value(forHTTPHeaderField: "Authorization") == "Bearer ollama-secret")
    }

    // MARK: - 4. SettingsStore

    @MainActor
    @Test func settingsStoreServerBindingRotationFastModelAndSignOut() throws {
        let suite = "ritalai-sec-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(true, forKey: "rital.migratedLegacy")
        let store = SettingsStore(defaults: defaults)

        let emptyCustomProfile = SavedModelProfile(name: "Custom", provider: .custom, modelID: "m1", baseURL: nil)
        #expect(!store.isProfileForCurrentServer(emptyCustomProfile))
        let blankCustomProfile = SavedModelProfile(name: "Custom", provider: .custom, modelID: "m1", baseURL: "   ")
        #expect(!store.isProfileForCurrentServer(blankCustomProfile))

        // keyVersion increments on rotation
        let v0 = store.keyVersion
        store.setAPIKey("sk-test-11111", for: .openai)
        let v1 = store.keyVersion
        #expect(v1 > v0)
        store.setAPIKey("sk-test-22222", for: .openai)
        #expect(store.keyVersion > v1)
        store.setAPIKey("", for: .openai)

        // fastTranslationModel(for:) uses the requested provider, not selectedProvider
        store.selectedProvider = .openai
        store.modelByProvider["openai"] = "gpt-6-luna"
        store.modelByProvider["groq"] = "openai/gpt-oss-120b"
        store.fastTranslationModelByProvider["groq"] = ""
        #expect(store.fastTranslationModel(for: .groq) == "openai/gpt-oss-120b")

        // signOutOfOpenRouter clears keyFromSignIn profiles
        let signInProfile = SavedModelProfile(name: "OR Sign-In", provider: .openrouter, modelID: "google/gemma-4-31b-it:free", keyFromSignIn: true)
        store.saveModelProfile(signInProfile, apiKey: "sk-or-v1-temp")
        store.setAPIKey("sk-or-v1-rotated", for: .openrouter)
        store.signOutOfOpenRouter()
        #expect(!store.savedModels.contains(where: { $0.id == signInProfile.id }))
        #expect(KeychainStore.loadProfileKey(id: signInProfile.id).isEmpty)
        #expect(store.apiKey(for: .openrouter).isEmpty)
    }

    // MARK: - 5. URL Policy, AIRequestBuilder, AutoFreeRouter & SSEParser

    @Test func urlPolicyMatchesContractFixtures() throws {
        let fixturesURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("catalog/contract-fixtures.json")
        let data = try Data(contentsOf: fixturesURL)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let urlPolicy = try #require(json["urlPolicy"] as? [String: Any])
        let allowed = try #require(urlPolicy["allowedServerUrls"] as? [String])
        let rejected = try #require(urlPolicy["rejectedServerUrls"] as? [String])

        for raw in allowed {
            #expect(AIRequestBuilder.isAllowedServerURLString(raw), "Expected allowed URL: \(raw)")
            #expect(throws: Never.self) {
                _ = try AIRequestBuilder.makeStreamingRequest(
                    provider: .custom,
                    model: "m",
                    apiKey: "",
                    baseURL: raw,
                    systemPrompt: "",
                    messages: [ChatMessage(role: .user, text: "hi")]
                )
            }
        }
        for raw in rejected {
            #expect(!AIRequestBuilder.isAllowedServerURLString(raw), "Expected rejected URL: \(raw)")
            #expect(throws: Error.self) {
                _ = try AIRequestBuilder.makeStreamingRequest(
                    provider: .custom,
                    model: "m",
                    apiKey: "key",
                    baseURL: raw,
                    systemPrompt: "",
                    messages: [ChatMessage(role: .user, text: "hi")]
                )
            }
        }
    }

    @Test func geminiModelIDIsPercentEncodedInURL() throws {
        let req = try AIRequestBuilder.makeStreamingRequest(
            provider: .gemini,
            model: "gemini-3.6-flash?bad=1",
            apiKey: "gem-key",
            baseURL: AIProvider.gemini.defaultBaseURL,
            systemPrompt: "",
            messages: [ChatMessage(role: .user, text: "hi")]
        )
        let urlString = try #require(req.url?.absoluteString)
        #expect(!urlString.contains("?bad=1"))
        #expect(urlString.contains("%3Fbad%3D1"))
    }

    @Test func autoFreeRouterAll400Or5xxIsNotFreeLimitReached() {
        let all400 = [AIServiceError.http(status: 400, message: "bad", retryAfter: nil)]
        let all500 = [AIServiceError.http(status: 502, message: "bad gw", retryAfter: nil)]
        #expect(AIErrorClassifier.kind(of: AutoFreeRouter.exhaustedError(failures: all400, limitActive: false)) == .freeUnavailable)
        #expect(AIErrorClassifier.kind(of: AutoFreeRouter.exhaustedError(failures: all500, limitActive: false)) == .freeUnavailable)
    }

    @Test func sseParserGeminiMaxTokensReturnsDone() {
        let line = #"data: {"candidates":[{"finishReason":"MAX_TOKENS"}]}"#
        #expect(SSEParser.parseLine(line, style: .gemini) == .done)
    }

    // MARK: - 6. FreeTranslationService

    @Test func bonjourToEnglishCallsGoogleDirectInsteadOfShortCircuiting() async throws {
        let session = MockURLProtocol.session { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (resp, Data(#"[["Hello","fr"]]"#.utf8))
        }
        let service = FreeTranslationService(session: session)
        let result = try await service.translateWithGoogle(text: "Bonjour", target: .english)
        #expect(result == "Hello")
        #expect(MockURLProtocol.requests.count == 1)
    }

    // MARK: - 7. SmartContextDetector

    @Test func smartContextDetectorRejectsDatesRatiosAndMarksCurrencyApprox() {
        for rejected in ["2026/12/26", "2026-12-26", "24/7", "120/80", "010-1234-5678", "-42"] {
            #expect(SmartContextDetector.detect(in: rejected, uiLanguage: .english) == nil, "Expected nil for: \(rejected)")
        }
        #expect(SmartContextDetector.detect(in: "#22d3ee", uiLanguage: .english) != nil)
        #expect(SmartContextDetector.detect(in: "100 - 20 - 30", uiLanguage: .english)?.formattedResult == "50")
        #expect(SmartContextDetector.detect(in: "{\"a\":1}", uiLanguage: .english) != nil)

        let currency = SmartContextDetector.detect(in: "100 USD", uiLanguage: .english)
        #expect(currency != nil)
        #expect(currency?.title.localizedCaseInsensitiveContains("approx") == true)
    }

    // MARK: - 8. HistoryStore Permissions

    @MainActor
    @Test func historyStoreUses0600Permissions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rital-hist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("history.json")
        let store = HistoryStore(fileURL: fileURL)
        store.add(actionTitle: "Translate", inputText: "Hi", outputText: "مرحبا")

        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect(perms == 0o600)
    }

    @MainActor
    @Test func historyKeepsTheWholeTextAndDeletesOneItem() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rital-hist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("history.json")
        let store = HistoryStore(fileURL: fileURL)
        let long = String(repeating: "a", count: 500)
        store.add(actionTitle: "Translate", inputText: long, outputText: "one")
        store.add(actionTitle: "Translate", inputText: "Hi", outputText: "two")
        let keptInput = store.items.last?.inputPreview
        #expect(keptInput == long)

        let newest = store.items[0].id
        store.delete(newest)
        let reloaded = HistoryStore(fileURL: fileURL).items.map { $0.outputText }
        #expect(reloaded == ["one"])
    }

    // MARK: - 9. LoopbackCallbackServer Host Check & Slow Client Deadline

    @Test func loopbackServerRejectsBadHostAndSurvivesSlowClient() async throws {
        let server = try LoopbackCallbackServer()
        let port = server.port
        async let code = server.waitForCode(expectedState: "s1", timeout: 10, closePageText: "Done")

        // 1. Open a slow client that sends partial headers and stalls -> should timeout within ~2s
        let slowFD = socket(AF_INET, SOCK_STREAM, 0)
        #expect(slowFD >= 0)
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(slowFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        #expect(connected)
        let partial = Array("GET /callback?code=x&state=s1 HTTP/1.1\r\n".utf8)
        _ = partial.withUnsafeBytes { send(slowFD, $0.baseAddress!, $0.count, 0) }
        try await Task.sleep(for: .milliseconds(2300))
        close(slowFD)

        // 2. Host header check unit test
        let badHost = "GET /callback?code=abc&state=s1 HTTP/1.1\r\nHost: evil.example\r\n\r\n"
        #expect(LoopbackCallbackServer.parse(rawRequest: badHost, expectedState: "s1") == .rejected)

        // 3. Valid callback completes after slow client was dropped
        let session = URLSession(configuration: .ephemeral)
        let (_, resp) = try await session.data(from: URL(string: "http://127.0.0.1:\(port)/callback?code=good&state=s1")!)
        #expect((resp as? HTTPURLResponse)?.statusCode == 200)
        #expect(try await code == "good")
    }

    // MARK: - 10. KeychainStore Never Writes Plaintext credentials.json

    @Test func keychainStoreNeverWritesPlaintextCredentialsFile() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let credsPath = appSupport.appendingPathComponent("RitalAI/credentials.json")
        _ = KeychainStore.saveKey("ephemeral-test-key", for: .custom)
        #expect(!FileManager.default.fileExists(atPath: credsPath.path))
        _ = KeychainStore.deleteKey(for: .custom)
    }

    @Test func modelCatalogStoreEnforcesStreaming256KBCap() async {
        let oversized = Data(repeating: 0x20, count: ModelCatalogStore.maxBytes + 128)
        let session = MockURLProtocol.session { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (resp, oversized)
        }
        let suite = "ritalai-cat-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let cacheDir = FileManager.default.temporaryDirectory.appendingPathComponent("rital-cat-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: cacheDir) }
        let cacheFile = cacheDir.appendingPathComponent("models-catalog.json")
        let store = ModelCatalogStore(cacheURL: cacheFile, defaults: defaults)
        await store.refreshIfNeeded(now: Date(), session: session)
        #expect(!FileManager.default.fileExists(atPath: cacheFile.path))
    }

    @Test func loopbackServerCancelWakesWaiterPromptly() async throws {
        let server = try LoopbackCallbackServer()
        let task = Task {
            try await server.waitForCode(expectedState: "s1", timeout: 30, closePageText: "Done")
        }
        try await Task.sleep(for: .milliseconds(80))
        server.cancel()
        await #expect(throws: Error.self) {
            _ = try await task.value
        }
    }

    @Test func dictionaryServiceDefaultSessionBlocksHTTPRedirects() async throws {
        func bindOneShotServer(statusLine: String, headers: String = "") throws -> (fd: Int32, port: UInt16) {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else { throw URLError(.cannotOpenFile) }
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = 0
            addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let ok = withUnsafeMutablePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(fd, $0, len) == 0 && listen(fd, 2) == 0 && getsockname(fd, $0, &len) == 0
                }
            }
            guard ok else {
                close(fd)
                throw URLError(.cannotOpenFile)
            }
            return (fd, UInt16(bigEndian: addr.sin_port))
        }

        let target = try bindOneShotServer(statusLine: "200 OK")
        let redirector = try bindOneShotServer(
            statusLine: "302 Found",
            headers: "Location: http://127.0.0.1:\(target.port)/secret\r\n"
        )
        defer {
            close(redirector.fd)
            close(target.fd)
        }

        let targetHitLock = NSLock()
        nonisolated(unsafe) var targetWasHit = false

        let redirThread = DispatchQueue(label: "test.redir")
        redirThread.async {
            var p = pollfd(fd: redirector.fd, events: Int16(POLLIN), revents: 0)
            if poll(&p, 1, 3000) > 0 {
                let c = accept(redirector.fd, nil, nil)
                if c >= 0 {
                    var buf = [UInt8](repeating: 0, count: 1024)
                    _ = recv(c, &buf, buf.count, 0)
                    let resp = "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:\(target.port)/secret\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    _ = Array(resp.utf8).withUnsafeBytes { send(c, $0.baseAddress!, $0.count, 0) }
                    close(c)
                }
            }
        }

        let targetThread = DispatchQueue(label: "test.target")
        targetThread.async {
            var p = pollfd(fd: target.fd, events: Int16(POLLIN), revents: 0)
            if poll(&p, 1, 1500) > 0 {
                let c = accept(target.fd, nil, nil)
                if c >= 0 {
                    targetHitLock.withLock { targetWasHit = true }
                    let resp = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok"
                    _ = Array(resp.utf8).withUnsafeBytes { send(c, $0.baseAddress!, $0.count, 0) }
                    close(c)
                }
            }
        }

        let service = DictionaryAndReferenceService()
        #expect(service.session.delegate == nil, "Hardcoded Wikipedia/Dictionary session must still allow normal redirects")
        let ext = ExternalExtension(
            name: "Redirector",
            kind: .jsonAPI,
            endpoint: "http://127.0.0.1:\(redirector.port)/start"
        )
        await #expect(throws: Error.self) {
            _ = try await service.executeJSONAPIExtension(ext, text: "test")
        }
        try await Task.sleep(for: .milliseconds(150))
        let hit = targetHitLock.withLock { targetWasHit }
        #expect(!hit, "Redirect target should never be contacted")
    }

    @Test func parseRetryAfterMatchesContractFixtures() throws {
        let fixturesURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("catalog/contract-fixtures.json")
        let data = try Data(contentsOf: fixturesURL)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let retryAfter = try #require(json["retryAfter"] as? [String: Any])

        let numeric = try #require(retryAfter["numeric"] as? [[String: Any]])
        for item in numeric {
            let header = try #require(item["header"] as? String)
            let expected = try #require(item["expectedSeconds"] as? Double)
            #expect(AIErrorClassifier.parseRetryAfter(header) == expected)
        }

        let httpDates = try #require(retryAfter["httpDate"] as? [[String: Any]])
        for item in httpDates {
            let header = try #require(item["header"] as? String)
            let nowEpoch = try #require(item["nowEpoch"] as? Double)
            let expected = try #require(item["expectedSeconds"] as? Double)
            #expect(AIErrorClassifier.parseRetryAfter(header, now: Date(timeIntervalSince1970: nowEpoch)) == expected)
        }

        let invalid = try #require(retryAfter["invalid"] as? [String])
        for bad in invalid {
            #expect(AIErrorClassifier.parseRetryAfter(bad) == nil, "Expected nil for invalid Retry-After: \(bad)")
        }
        #expect(AIErrorClassifier.parseRetryAfter("-5") == nil)
        #expect(AIErrorClassifier.parseRetryAfter("NaN") == nil)
    }
}
