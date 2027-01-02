import Foundation
import RitalAIRustCore

/// Remembers which keyless entries are rate limited or gone, so `auto` skips them.
public actor AutoFreeRouter {
    public static let shared = AutoFreeRouter()

    private let health = RitalAIRustCore.FreeHealth()

    public init() {}

    func candidates(from entries: [ModelCatalog.AutoEntry], now: Date = Date()) -> [ModelCatalog.AutoEntry] {
        health.order(keys: entries.map(\.id), nowMs: Self.milliseconds(now)).map { entries[Int($0)] }
    }

    /// `status` 0 stands for a network error, a timeout or an error without a code.
    func record(_ entry: ModelCatalog.AutoEntry, status: Int, retryAfter: TimeInterval?, now: Date = Date()) {
        health.record(
            key: entry.id,
            status: Int32(clamping: status),
            retryAfterSecs: retryAfter.map { Int64($0.rounded(.up)) },
            nowMs: Self.milliseconds(now)
        )
    }

    func markRateLimited(_ entry: ModelCatalog.AutoEntry, retryAfter: TimeInterval?, now: Date = Date()) {
        record(entry, status: 429, retryAfter: retryAfter, now: now)
    }

    func markTransientFailure(_ entry: ModelCatalog.AutoEntry, now: Date = Date()) {
        record(entry, status: 0, retryAfter: nil, now: now)
    }

    func markUnavailable(_ entries: [ModelCatalog.AutoEntry]) {
        health.skip(keys: entries.map(\.id))
    }

    /// An entry is still usable this session but is waiting out a limit.
    func hasCoolingEntry(in entries: [ModelCatalog.AutoEntry], now: Date = Date()) -> Bool {
        let nowMs = Self.milliseconds(now)
        return entries.contains {
            health.order(keys: [$0.id], nowMs: nowMs).isEmpty && !health.allSkipped(keys: [$0.id])
        }
    }

    private static func milliseconds(_ date: Date) -> UInt64 {
        UInt64(max(date.timeIntervalSince1970, 0) * 1000)
    }

    /// The error to show once every entry failed.
    /// - Parameter limitActive: an entry was not tried because it is still waiting out a limit.
    static func exhaustedError(failures: [Error], limitActive: Bool) -> Error {
        let details = failures.last?.localizedDescription
        guard let last = failures.last else {
            // Nothing was tried: every entry is either cooling down or dropped for this session.
            return limitActive
                ? AIServiceError.freeLimitReached(details: nil)
                : AIServiceError.freeSourceUnavailable(details: nil)
        }
        let summary = RitalAIRustCore.summarizeFailures(classes: failures.map { coreClass(of: $0) })
        if summary == .offline { return last }
        if limitActive { return AIServiceError.freeLimitReached(details: details) }
        switch summary {
        case .timeout: return AIServiceError.timedOut
        case .badRequest: return last
        case .freeUnavailable: return AIServiceError.freeSourceUnavailable(details: details)
        default: return AIServiceError.freeLimitReached(details: details)
        }
    }

    private static func coreClass(of error: Error) -> RitalAIRustCore.ErrorClass {
        switch AIErrorClassifier.kind(of: error) {
        case .missingKey: return .missingKey
        case .badKey: return .badKey
        case .limitReached: return .rateLimited
        case .noCredit: return .noCredit
        case .modelUnavailable: return .modelUnavailable
        case .timeout: return .timeout
        case .offline: return .offline
        case .serverError: return .server
        case .consentRequired: return .consentRequired
        case .freeLimitReached: return .freeExhausted
        case .freeUnavailable: return .freeUnavailable
        case .freeTextOnly: return .imageUnsupported
        case .other:
            // An error inside a stream without a code is the server's, not the request's.
            if case .apiError? = error as? AIServiceError { return .server }
            return .badRequest
        }
    }

    /// Whether `auto` may move on to the next entry after `error` (only before any visible text).
    static func shouldTryNext(after error: Error) -> Bool {
        if let urlError = error as? URLError {
            return urlError.code != .cancelled && urlError.code != .notConnectedToInternet
        }
        guard let serviceError = error as? AIServiceError else { return false }
        switch serviceError {
        case .timedOut, .emptyResponse, .invalidResponse, .apiError: return true
        case .http(let status, _, _): return RitalAIRustCore.shouldTryNext(status: Int32(clamping: status))
        case .freeSourceConsentRequired, .freeLimitReached, .freeSourceUnavailable, .freeSourceTextOnly: return false
        }
    }
}
