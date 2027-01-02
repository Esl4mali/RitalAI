import Foundation

public struct ConnectionTestResult: Equatable, Sendable {
    public let model: String
    public let latencyMs: Int
    /// The picked model was unavailable, so the provider's default was used instead.
    public let usedDefaultModel: Bool
}

public final class AIService: Sendable {
    static let firstTokenLimit: Duration = .seconds(25)
    static let localFirstTokenLimit: Duration = .seconds(120)
    static let autoFirstTokenLimit: Duration = .seconds(7)
    static let connectLimit: Duration = .seconds(8)
    static let chunkLimit: Duration = .seconds(30)
    static let connectionTestLimit: Duration = .seconds(8)

    private final class RedirectBlockerDelegate: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            // Never forward API keys or payloads across HTTP redirects.
            completionHandler(nil)
        }
    }

    private let session: URLSession
    private let router: AutoFreeRouter
    private let catalogStore: ModelCatalogStore
    private let redirectDelegate: RedirectBlockerDelegate?

    public init(
        session: URLSession? = nil,
        router: AutoFreeRouter = .shared,
        catalogStore: ModelCatalogStore = .shared
    ) {
        self.router = router
        self.catalogStore = catalogStore
        if let session {
            self.session = session
            self.redirectDelegate = nil
        } else {
            let config = URLSessionConfiguration.default
            config.networkServiceType = .responsiveData
            config.waitsForConnectivity = false
            config.httpMaximumConnectionsPerHost = 6
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            let delegate = RedirectBlockerDelegate()
            self.redirectDelegate = delegate
            self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        }
    }

    /// - Parameter freeSourceConsent: whether the user agreed to the keyless source. Without it `.auto` sends nothing.
    public func streamCompletion(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
        systemPrompt: String,
        messages: [ChatMessage],
        isFastTask: Bool = false,
        freeSourceConsent: Bool = false,
        freeModel: String = ""
    ) -> AsyncThrowingStream<String, Error> {
        var call = Call(
            provider: provider,
            model: model,
            apiKey: apiKey,
            baseURL: baseURL,
            systemPrompt: systemPrompt,
            messages: messages,
            isFastTask: isFastTask
        )
        call.freeModel = freeModel
        let request = call
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    _ = try await self.perform(request, freeSourceConsent: freeSourceConsent) { token in
                        if case .content(let text) = token {
                            continuation.yield(text)
                        }
                        return true
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    /// Sends one tiny streaming request and stops at the first sign of life. Limited to 8 s overall.
    public func testConnection(
        provider: AIProvider,
        model: String,
        apiKey: String,
        baseURL: String,
        freeSourceConsent: Bool = false
    ) async throws -> ConnectionTestResult {
        let call = Call(
            provider: provider,
            model: model,
            apiKey: apiKey,
            baseURL: baseURL,
            systemPrompt: "",
            messages: [ChatMessage(role: .user, text: "Reply with OK.")],
            isFastTask: true
        )
        return try await Self.withDeadline({ Self.connectionTestLimit - $0 }) {
            do {
                return try await self.probe(call, freeSourceConsent: freeSourceConsent, usedDefaultModel: false)
            } catch {
                guard AIErrorClassifier.kind(of: error, model: model) == .modelUnavailable,
                      let fallback = self.catalogStore.current.models(for: provider)?.default,
                      fallback != model else {
                    throw error
                }
                var retry = call
                retry.model = fallback
                return try await self.probe(retry, freeSourceConsent: freeSourceConsent, usedDefaultModel: true)
            }
        }
    }

    private func probe(_ call: Call, freeSourceConsent: Bool, usedDefaultModel: Bool) async throws -> ConnectionTestResult {
        let clock = ContinuousClock()
        let start = clock.now
        let outcome = try await perform(call, freeSourceConsent: freeSourceConsent, isProbe: true) { _ in false }
        guard outcome.sawToken else { throw AIServiceError.emptyResponse }
        let elapsed = start.duration(to: clock.now).components
        let milliseconds = Int(elapsed.seconds) * 1000 + Int(elapsed.attoseconds / 1_000_000_000_000_000)
        return ConnectionTestResult(model: outcome.model, latencyMs: max(1, milliseconds), usedDefaultModel: usedDefaultModel)
    }

    // MARK: - Requests

    private struct Call: Sendable {
        var provider: AIProvider
        var model: String
        var apiKey: String
        var baseURL: String
        var systemPrompt: String
        var messages: [ChatMessage]
        var isFastTask: Bool
        var reasoningEffort: String?
        /// For `.auto`: the only free model to use; blank or unlisted means all of them.
        var freeModel = ""
    }

    enum Token: Sendable {
        case content(String)
        case reasoning
    }

    private struct Outcome: Sendable {
        let model: String
        let sawToken: Bool
    }

    /// Returns false to stop reading.
    private typealias TokenHandler = @Sendable (Token) -> Bool

    private func perform(
        _ call: Call,
        freeSourceConsent: Bool,
        isProbe: Bool = false,
        onToken: @escaping TokenHandler
    ) async throws -> Outcome {
        if call.provider == .auto {
            return try await performAuto(call, freeSourceConsent: freeSourceConsent, isProbe: isProbe, onToken: onToken)
        }
        let progress = StreamProgress()
        try await performSingle(
            call,
            firstTokenLimit: call.provider.isLocalServer(baseURL: call.baseURL) ? Self.localFirstTokenLimit : Self.firstTokenLimit,
            progress: progress,
            onToken: onToken
        )
        return Outcome(model: call.model, sawToken: progress.sawToken)
    }

    /// Tries the keyless entries in order. Moves on only while nothing has been shown.
    private func performAuto(
        _ call: Call,
        freeSourceConsent: Bool,
        isProbe: Bool = false,
        onToken: @escaping TokenHandler
    ) async throws -> Outcome {
        guard freeSourceConsent else { throw AIServiceError.freeSourceConsentRequired }
        guard !call.messages.contains(where: { !($0.imageBase64 ?? "").isEmpty }) else {
            throw AIServiceError.freeSourceTextOnly
        }

        // A 400 can also mean "this text is too long", so an entry is only dropped once another one
        // accepts the same request.
        var rejected: [ModelCatalog.AutoEntry] = []
        var failures: [Error] = []
        let all = catalogStore.current.usableAutoEntries
        let pinned = all.filter { $0.model == call.freeModel }
        let entries = pinned.isEmpty ? all : pinned
        let limitActive = await router.hasCoolingEntry(in: entries)
        for entry in await router.candidates(from: entries) {
            guard let source = entry.autoSource else { continue }
            try Task.checkCancellation()
            var attempt = call
            attempt.model = entry.model
            attempt.apiKey = ""
            attempt.baseURL = source.baseURL
            attempt.reasoningEffort = entry.reasoningEffort
            let progress = StreamProgress()
            do {
                try await performSingle(
                    attempt,
                    firstTokenLimit: Self.autoFirstTokenLimit,
                    requireVisibleContent: !isProbe,
                    progress: progress,
                    onToken: onToken
                )
                guard progress.sawContent || (isProbe && progress.stoppedEarly) else { throw AIServiceError.emptyResponse }
                await router.markUnavailable(rejected)
                return Outcome(model: entry.model, sawToken: true)
            } catch {
                guard !progress.sawContent, AutoFreeRouter.shouldTryNext(after: error) else { throw error }
                if let serviceError = error as? AIServiceError {
                    switch serviceError {
                    case .http(let status, _, let retryAfter):
                        // A 400 may be the text's fault, so it counts only if another entry accepts it.
                        if status == 400 { rejected.append(entry) }
                        await router.record(entry, status: status, retryAfter: retryAfter)
                    case .timedOut, .emptyResponse, .invalidResponse, .apiError:
                        await router.markTransientFailure(entry)
                    default:
                        break
                    }
                }
                failures.append(error)
            }
        }
        throw AutoFreeRouter.exhaustedError(failures: failures, limitActive: limitActive)
    }

    /// One request, repeated once without the optional tuning parameters when the model rejects them.
    private func performSingle(
        _ call: Call,
        firstTokenLimit: Duration,
        requireVisibleContent: Bool = false,
        progress: StreamProgress,
        onToken: @escaping TokenHandler
    ) async throws {
        do {
            try await read(call, omitTuning: false, firstTokenLimit: firstTokenLimit, requireVisibleContent: requireVisibleContent, progress: progress, onToken: onToken)
        } catch where (call.isFastTask || call.reasoningEffort != nil) && AIErrorClassifier.namesTuningParameter(error) {
            try await read(call, omitTuning: true, firstTokenLimit: firstTokenLimit, requireVisibleContent: requireVisibleContent, progress: progress, onToken: onToken)
        }
    }

    private func read(
        _ call: Call,
        omitTuning: Bool,
        firstTokenLimit: Duration,
        requireVisibleContent: Bool = false,
        progress: StreamProgress,
        onToken: @escaping TokenHandler
    ) async throws {
        let request = try AIRequestBuilder.makeStreamingRequest(
            provider: call.provider,
            model: call.model,
            apiKey: call.apiKey,
            baseURL: call.baseURL,
            systemPrompt: call.systemPrompt,
            messages: call.messages,
            stream: true,
            isFastTask: call.isFastTask,
            omitTuning: omitTuning,
            reasoningEffort: call.reasoningEffort
        )
        let style = call.provider.sseStyle

        try await Self.withDeadline({ elapsed in
            let started = requireVisibleContent ? progress.sawContent : progress.sawToken
            if started, let last = progress.lastActivity {
                return Self.chunkLimit - last.duration(to: ContinuousClock.now)
            }
            if !progress.connected {
                let effectiveConnect = min(Self.connectLimit, firstTokenLimit)
                return effectiveConnect - elapsed
            }
            return firstTokenLimit - elapsed
        }) {
            let (bytes, response) = try await self.session.bytes(for: request)
            progress.markConnected()
            guard let http = response as? HTTPURLResponse else {
                throw AIServiceError.invalidResponse
            }
            guard (200...299).contains(http.statusCode) else {
                var errorData = Data()
                for try await byte in bytes {
                    errorData.append(byte)
                    if errorData.count > 8192 { break }
                }
                throw AIServiceError.http(
                    status: http.statusCode,
                    message: SSEParser.extractErrorMessage(from: errorData, statusCode: http.statusCode),
                    retryAfter: AIErrorClassifier.parseRetryAfter(http.value(forHTTPHeaderField: "Retry-After"))
                )
            }

            for try await line in bytes.lines {
                try Task.checkCancellation()
                let token: Token
                let parsed = SSEParser.parse(line, style: style)
                switch parsed.result {
                case .delta(let text): token = .content(text)
                case .reasoning: token = .reasoning
                case .done: return
                case .error(let message):
                    // A numbered error is handled like the same HTTP status.
                    guard parsed.code > 0 else { throw AIServiceError.apiError(message) }
                    throw AIServiceError.http(status: parsed.code, message: "HTTP \(parsed.code): \(message)", retryAfter: nil)
                case .ignore: continue
                }
                progress.record(token)
                if !onToken(token) {
                    progress.stopEarly()
                    bytes.task.cancel()
                    return
                }
            }
        }
    }

    /// Runs `operation` and throws `.timedOut` once `remaining(elapsed)` reaches zero. Re-evaluated after each wait.
    private static func withDeadline<T: Sendable>(
        _ remaining: @escaping @Sendable (Duration) -> Duration,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let start = ContinuousClock.now
        return try await withThrowingTaskGroup(of: T?.self) { group in
            defer { group.cancelAll() }
            group.addTask { try await operation() }
            group.addTask {
                while true {
                    let left = remaining(start.duration(to: ContinuousClock.now))
                    guard left > .zero else { throw AIServiceError.timedOut }
                    try await Task.sleep(for: left)
                }
            }
            guard let first = try await group.next(), let value = first else {
                throw CancellationError()
            }
            return value
        }
    }
}

/// Shared between the reader and its watchdog.
private final class StreamProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var activity: ContinuousClock.Instant?
    private var didConnect = false
    private var content = false
    private var stopped = false

    func markConnected() {
        lock.lock()
        didConnect = true
        lock.unlock()
    }

    var connected: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didConnect
    }

    func record(_ token: AIService.Token) {
        lock.lock()
        defer { lock.unlock() }
        didConnect = true
        activity = ContinuousClock.now
        if case .content = token { content = true }
    }

    func stopEarly() {
        lock.lock()
        stopped = true
        lock.unlock()
    }

    var lastActivity: ContinuousClock.Instant? {
        lock.lock()
        defer { lock.unlock() }
        return activity
    }

    var sawToken: Bool { lastActivity != nil }

    var sawContent: Bool {
        lock.lock()
        defer { lock.unlock() }
        return content
    }

    var stoppedEarly: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }
}
