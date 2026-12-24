import Foundation

/// Remembers which keyless entries are rate limited or gone, so `auto` skips them.
public actor AutoFreeRouter {
    public static let shared = AutoFreeRouter()

    static let defaultCooldown: TimeInterval = 60
    static let transientDemoteDuration: TimeInterval = 90

    private var cooldownUntil: [String: Date] = [:]
    private var demotedUntil: [String: Date] = [:]
    private var unavailable: Set<String> = []

    public init() {}

    func candidates(from entries: [ModelCatalog.AutoEntry], now: Date = Date()) -> [ModelCatalog.AutoEntry] {
        let eligible = entries.filter { entry in
            guard !unavailable.contains(entry.id) else { return false }
            guard let until = cooldownUntil[entry.id] else { return true }
            return until <= now
        }
        let healthy = eligible.filter { (demotedUntil[$0.id] ?? .distantPast) <= now }
        let demoted = eligible.filter { (demotedUntil[$0.id] ?? .distantPast) > now }
        return healthy + demoted
    }

    func markRateLimited(_ entry: ModelCatalog.AutoEntry, retryAfter: TimeInterval?, now: Date = Date()) {
        cooldownUntil[entry.id] = now.addingTimeInterval(retryAfter ?? Self.defaultCooldown)
    }

    func markTransientFailure(_ entry: ModelCatalog.AutoEntry, now: Date = Date()) {
        demotedUntil[entry.id] = now.addingTimeInterval(Self.transientDemoteDuration)
    }

    func markUnavailable(_ entries: [ModelCatalog.AutoEntry]) {
        unavailable.formUnion(entries.map(\.id))
    }

    func hasCoolingEntry(in entries: [ModelCatalog.AutoEntry], now: Date = Date()) -> Bool {
        entries.contains { !unavailable.contains($0.id) && (cooldownUntil[$0.id] ?? .distantPast) > now }
    }

    /// The error to show once every entry failed.
    /// - Parameter limitActive: an entry was not tried because it is still waiting out a limit.
    static func exhaustedError(failures: [Error], limitActive: Bool) -> Error {
        let kinds = failures.map { AIErrorClassifier.kind(of: $0) }
        let details = failures.last?.localizedDescription
        if let last = failures.last, kinds.allSatisfy({ $0 == .offline }) { return last }
        if limitActive || kinds.contains(.limitReached) { return AIServiceError.freeLimitReached(details: details) }
        if !kinds.isEmpty && kinds.allSatisfy({ $0 == .timeout }) { return AIServiceError.timedOut }
        // 401, 402 or 403, or nothing left to try this session.
        if kinds.isEmpty || kinds.contains(.badKey) || kinds.contains(.noCredit) {
            return AIServiceError.freeSourceUnavailable(details: details)
        }
        return AIServiceError.freeLimitReached(details: details)
    }

    /// Whether `auto` may move on to the next entry after `error` (only before any visible text).
    static func shouldTryNext(after error: Error) -> Bool {
        if let urlError = error as? URLError {
            return urlError.code != .cancelled && urlError.code != .notConnectedToInternet
        }
        guard let serviceError = error as? AIServiceError else { return false }
        switch serviceError {
        case .timedOut, .emptyResponse, .invalidResponse, .apiError: return true
        case .http(let status, _, _): return [400, 401, 402, 403, 404, 408, 429].contains(status) || (500...599).contains(status)
        case .freeSourceConsentRequired, .freeLimitReached, .freeSourceUnavailable, .freeSourceTextOnly: return false
        }
    }
}
