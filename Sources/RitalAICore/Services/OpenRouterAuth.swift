import CryptoKit
import Foundation
import Security

/// OpenRouter PKCE (S256) sign-in: https://openrouter.ai/docs/guides/overview/auth/oauth
/// Codes and keys must never be logged.
public enum OpenRouterAuth {
    public struct Session: Sendable, Equatable {
        public let verifier: String
        public let state: String

        public init(verifier: String, state: String) {
            self.verifier = verifier
            self.state = state
        }

        public static func make() throws -> Session {
            Session(verifier: try randomToken(byteCount: 48), state: try randomToken(byteCount: 24))
        }
    }

    public enum AuthError: Error, Equatable {
        case randomUnavailable
        case listenerFailed
        case timedOut
        case invalidCode
        case exchangeFailed(String)
    }

    static func randomToken(byteCount: Int) throws -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        guard SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes) == errSecSuccess else {
            throw AuthError.randomUnavailable
        }
        return base64URL(Data(bytes))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    /// With `callbackPort` the browser returns to the loopback listener. Without it the site shows a code to paste.
    public static func authorizationURL(session: Session, callbackPort: UInt16?) -> URL {
        var items: [(String, String)] = []
        if let callbackPort {
            items.append(("callback_url", "http://localhost:\(callbackPort)/callback"))
        }
        items.append(("code_challenge", challenge(for: session.verifier)))
        items.append(("code_challenge_method", "S256"))
        items.append(("key_label", "RitalAI"))
        if callbackPort != nil {
            items.append(("state", session.state))
        }
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let query = items
            .map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "")" }
            .joined(separator: "&")
        return URL(string: "https://openrouter.ai/auth?\(query)")!
    }

    static func exchangeRequest(code: String, verifier: String) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/auth/keys")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "code": code,
            "code_verifier": verifier,
            "code_challenge_method": "S256"
        ])
        return request
    }

    static func parseKey(_ data: Data) -> String? {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let key = (json?["key"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return nil
        }
        return key
    }

    /// Exchanges the single-use code for the user's API key.
    public static func exchange(code: String, session auth: Session) async throws -> String {
        let clean = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw AuthError.invalidCode }
        let urlSession = URLSession(configuration: .ephemeral)
        defer { urlSession.finishTasksAndInvalidate() }
        let (data, response) = try await urlSession.data(for: exchangeRequest(code: clean, verifier: auth.verifier))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            if status == 400 || status == 403 { throw AuthError.invalidCode }
            throw AuthError.exchangeFailed("HTTP \(status)")
        }
        guard let key = parseKey(data) else { throw AuthError.exchangeFailed("No key in response") }
        return key
    }
}
