import Foundation

/// Remembers which keyless entries are rate limited or gone, so `auto` skips them.
public actor AutoFreeRouter {
    public static let shared = AutoFreeRouter()

    static let defaultCooldown: TimeInterval = 60

    private var cooldownUntil: [String: Date] = [:]
    private var unavailable: Set<String> = []

    public init() {}

    func candidates(from entries: [ModelCatalog.AutoEntry], now: Date = Date()) -> [ModelCatalog.AutoEntry] {
        entries.filter { entry in
            guard !unavailable.contains(entry.id) else { return false }
            guard let until = cooldownUntil[entry.id] else { return true }
            return until <= now
        }
    }

    func markRateLimited(_ entry: ModelCatalog.AutoEntry, retryAfter: TimeInterval?, now: Date = Date()) {
        cooldownUntil[entry.id] = now.addingTimeInterval(retryAfter ?? Self.defaultCooldown)
    }

    func markUnavailable(_ entries: [ModelCatalog.AutoEntry]) {
        unavailable.formUnion(entries.map(\.id))
    }

    /// Whether `auto` may move on to the next entry after `error` (only before any visible text).
    static func shouldTryNext(after error: Error) -> Bool {
        if let urlError = error as? URLError {
            return urlError.code != .cancelled && urlError.code != .notConnectedToInternet
        }
        guard let serviceError = error as? AIServiceError else { return false }
        switch serviceError {
        case .timedOut, .emptyResponse, .invalidResponse, .apiError: return true
        case .http(let status, _, _): return [400, 404, 408, 429].contains(status) || (500...599).contains(status)
        case .freeSourceConsentRequired, .freeLimitReached, .freeSourceTextOnly: return false
        }
    }
}
