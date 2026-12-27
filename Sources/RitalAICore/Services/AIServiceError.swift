import Foundation

public enum AIServiceError: Error, LocalizedError, Equatable {
    case invalidResponse
    case emptyResponse
    case timedOut
    /// An error reported inside a stream that had already started.
    case apiError(String)
    case http(status: Int, message: String, retryAfter: TimeInterval?)
    /// The keyless source was asked for before the user agreed to it.
    case freeSourceConsentRequired
    /// Every free entry failed or is cooling down. `details` is the last raw error.
    case freeLimitReached(details: String?)
    /// The free source refused every request. There is no key, so this is never a wrong key.
    case freeSourceUnavailable(details: String?)
    case freeSourceTextOnly

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Invalid server response."
        case .emptyResponse: return "The model returned an empty response."
        case .timedOut: return "The request timed out."
        case .apiError(let msg): return msg
        case .http(_, let message, _): return message
        case .freeSourceConsentRequired: return "The free source needs your approval first."
        case .freeLimitReached(let details): return details ?? "Free limit reached."
        case .freeSourceUnavailable(let details): return details ?? "The free source is unavailable."
        case .freeSourceTextOnly: return "The free source supports text only."
        }
    }
}

/// User-facing error classes. `L10n.message(for:)` has the ar/en text for each.
public enum AIErrorKind: String, CaseIterable, Sendable {
    case missingKey
    case badKey
    case limitReached
    case noCredit
    case modelUnavailable
    case timeout
    case offline
    case serverError
    case consentRequired
    case freeLimitReached
    case freeUnavailable
    case freeTextOnly
    case other

    /// Errors that signing in with OpenRouter would solve.
    public var offersSignIn: Bool {
        self == .freeLimitReached || self == .freeUnavailable || self == .freeTextOnly || self == .consentRequired
    }
}

public enum AIErrorClassifier {
    public static func kind(of error: Error, model: String? = nil) -> AIErrorKind {
        if let builderError = error as? AIRequestBuilder.BuilderError {
            if case .missingAPIKey = builderError { return .missingKey }
            return .other
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut: return .timeout
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed,
                 .cannotConnectToHost, .dataNotAllowed, .internationalRoamingOff:
                return .offline
            default: return .other
            }
        }
        guard let serviceError = error as? AIServiceError else { return .other }
        switch serviceError {
        case .timedOut: return .timeout
        case .freeSourceConsentRequired: return .consentRequired
        case .freeLimitReached: return .freeLimitReached
        case .freeSourceUnavailable: return .freeUnavailable
        case .freeSourceTextOnly: return .freeTextOnly
        case .http(let status, let message, _): return kind(status: status, message: message, model: model)
        case .apiError(let message): return namesModelProblem(message, model: model) ? .modelUnavailable : .other
        case .invalidResponse, .emptyResponse: return .serverError
        }
    }

    public static func kind(status: Int, message: String, model: String? = nil) -> AIErrorKind {
        switch status {
        case 401, 403: return .badKey
        case 402: return .noCredit
        case 404: return .modelUnavailable
        case 408: return .timeout
        case 429: return .limitReached
        case 400:
            // Gemini reports a wrong key as 400 "API key not valid".
            if message.localizedCaseInsensitiveContains("api key") { return .badKey }
            return namesModelProblem(message, model: model) ? .modelUnavailable : .other
        case 500...599: return .serverError
        default: return .other
        }
    }

    private static func namesModelProblem(_ message: String, model: String?) -> Bool {
        let lower = message.lowercased()
        if lower.contains("model_not_found") || lower.contains("model not found") || lower.contains("not a valid model") {
            return true
        }
        let namesModel = lower.contains("model") || (model.map { !$0.isEmpty && lower.contains($0.lowercased()) } ?? false)
        let unavailable = ["not found", "does not exist", "not exist", "decommissioned", "deprecated", "no longer",
                           "unknown model", "invalid model", "not available", "unavailable", "retired"]
            .contains { lower.contains($0) }
        return namesModel && unavailable
    }

    /// True for a 400 that rejects one of the optional tuning parameters we send.
    static func namesTuningParameter(_ error: Error) -> Bool {
        guard case .http(400, let message, _)? = error as? AIServiceError else { return false }
        return ["thinking", "reasoning", "temperature"].contains { message.localizedCaseInsensitiveContains($0) }
    }

    /// Parses `Retry-After` (seconds or an HTTP date), clamped to 24 h.
    static func parseRetryAfter(_ value: String?, now: Date = Date()) -> TimeInterval? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let seconds: TimeInterval
        if let number = Double(raw) {
            guard number.isFinite, number >= 0 else { return nil }
            seconds = number
        } else {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "GMT")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            guard let date = formatter.date(from: raw) else { return nil }
            seconds = date.timeIntervalSince(now)
        }
        return min(max(seconds, 0), 24 * 3600)
    }
}
