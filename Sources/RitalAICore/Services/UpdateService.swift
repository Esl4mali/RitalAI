import CryptoKit
import Foundation

public enum SemVerComparator {
    public static func parse(_ raw: String) -> [Int] {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        if let dashIdx = cleaned.firstIndex(of: "-") {
            cleaned = String(cleaned[..<dashIdx])
        }
        if let plusIdx = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plusIdx])
        }
        let parts = cleaned.split(separator: ".").map { Int($0) ?? 0 }
        return parts.isEmpty ? [0] : parts
    }

    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = parse(candidate)
        let b = parse(current)
        let count = max(a.count, b.count)
        for idx in 0..<count {
            let av = idx < a.count ? a[idx] : 0
            let bv = idx < b.count ? b[idx] : 0
            if av != bv {
                return av > bv
            }
        }
        return false
    }
}

public struct GitHubReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: String
    public let title: String
    public let body: String
    public let htmlURL: URL
    public let dmgDownloadURL: URL?
    public let dmgFileName: String?
    public let dmgSHA256Digest: String?
    public let dmgSignatureURL: URL?

    public init(
        tagName: String,
        version: String,
        title: String,
        body: String,
        htmlURL: URL,
        dmgDownloadURL: URL?,
        dmgFileName: String?,
        dmgSHA256Digest: String? = nil,
        dmgSignatureURL: URL? = nil
    ) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.body = body
        self.htmlURL = htmlURL
        self.dmgDownloadURL = dmgDownloadURL
        self.dmgFileName = dmgFileName
        self.dmgSHA256Digest = dmgSHA256Digest
        self.dmgSignatureURL = dmgSignatureURL
    }
}

public enum UpdateError: Error, LocalizedError, Equatable {
    case invalidURL
    case insecureURL
    case httpError(Int)
    case invalidResponse
    case fileTooLarge
    case digestMismatch
    case untrustedSignature

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid update URL."
        case .insecureURL: return "Untrusted update URL or redirect."
        case .httpError(let code): return "GitHub returned HTTP \(code)."
        case .invalidResponse: return "Invalid release response from GitHub."
        case .fileTooLarge: return "Update download exceeded the maximum allowed size."
        case .digestMismatch: return "Update SHA-256 verification failed."
        case .untrustedSignature: return "Update Ed25519 signature verification failed."
        }
    }
}

public final class UpdateService: Sendable {
    public static let pinnedEd25519PublicKeyBase64 = "/9Wgu0YVr+XQe81uDoHt8ou9AOfqbg0o6P30kTMNb4k="
    public static let maxSignatureBytes = 4096
    public static let maxInstallerBytes = 200 * 1024 * 1024

    public let repository: String
    private let session: URLSession

    public init(repository: String = "Esl4mali/RitalAI", session: URLSession = .shared) {
        self.repository = repository
        self.session = session
    }

    public func fetchLatestRelease() async throws -> GitHubReleaseInfo {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            throw UpdateError.invalidURL
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("RitalAI", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw UpdateError.httpError(http.statusCode)
        }
        return try Self.parseReleaseJSON(data, fallbackRepo: repository)
    }

    /// Only HTTPS release asset URLs under `github.com/<repository>/releases/download/` are allowed as initial download URLs.
    public static func isAllowedDownloadURL(_ url: URL, repository: String = "Esl4mali/RitalAI") -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.user == nil,
              url.password == nil,
              !url.absoluteString.contains("\\"),
              let host = url.host?.lowercased(),
              host == "github.com" else {
            return false
        }
        let path = url.path
        guard !path.contains("..") else { return false }
        let prefix = "/\(repository.lowercased())/releases/download/"
        return path.lowercased().hasPrefix(prefix)
    }

    /// Redirects during download are restricted to HTTPS on GitHub release hosts or GitHub's release asset CDN.
    public static func isAllowedRedirectURL(_ url: URL, repository: String = "Esl4mali/RitalAI") -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.user == nil,
              url.password == nil,
              !url.absoluteString.contains("\\"),
              let host = url.host?.lowercased() else {
            return false
        }
        if host == "objects.githubusercontent.com" || host == "release-assets.githubusercontent.com" {
            return true
        }
        return isAllowedDownloadURL(url, repository: repository)
    }

    public static func isAllowedHTMLURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.user == nil,
              url.password == nil,
              !url.absoluteString.contains("\\"),
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com" || host.hasSuffix(".github.com")
    }

    public static func parseReleaseJSON(_ data: Data, fallbackRepo: String = "Esl4mali/RitalAI") throws -> GitHubReleaseInfo {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String else {
            throw UpdateError.invalidResponse
        }
        let version = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        let title = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "RitalAI \(tag)"
        let body = (obj["body"] as? String) ?? ""
        let htmlStr = (obj["html_url"] as? String) ?? "https://github.com/\(fallbackRepo)/releases/latest"
        guard let htmlURL = URL(string: htmlStr), isAllowedHTMLURL(htmlURL) else {
            throw UpdateError.invalidResponse
        }

        var dmgURL: URL?
        var dmgName: String?
        var dmgDigest: String?
        var dmgSigURL: URL?

        if let assets = obj["assets"] as? [[String: Any]] {
            for asset in assets {
                if let name = asset["name"] as? String,
                   name.lowercased().hasSuffix(".dmg"),
                   let dlStr = asset["browser_download_url"] as? String,
                   let dl = URL(string: dlStr),
                   isAllowedDownloadURL(dl, repository: fallbackRepo) {
                    dmgName = name
                    dmgURL = dl
                    if let rawDigest = asset["digest"] as? String {
                        dmgDigest = parseSHA256Digest(rawDigest)
                    }
                    break
                }
            }

            if let dmgName {
                let expectedSigName = "\(dmgName.lowercased()).sig"
                for asset in assets {
                    if let name = asset["name"] as? String,
                       name.lowercased() == expectedSigName,
                       let dlStr = asset["browser_download_url"] as? String,
                       let dl = URL(string: dlStr),
                       isAllowedDownloadURL(dl, repository: fallbackRepo) {
                        dmgSigURL = dl
                        break
                    }
                }
            }
        }

        return GitHubReleaseInfo(
            tagName: tag,
            version: version,
            title: title,
            body: body,
            htmlURL: htmlURL,
            dmgDownloadURL: dmgURL,
            dmgFileName: dmgName,
            dmgSHA256Digest: dmgDigest,
            dmgSignatureURL: dmgSigURL
        )
    }

    public static func parseSHA256Digest(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.hasPrefix("sha256:") else { return nil }
        let hex = String(trimmed.dropFirst(7))
        guard hex.count == 64,
              hex.unicodeScalars.allSatisfy({ ($0.value >= 48 && $0.value <= 57) || ($0.value >= 97 && $0.value <= 102) }) else {
            return nil
        }
        return hex
    }

    public static func pinnedPublicKey(base64: String = pinnedEd25519PublicKeyBase64) throws -> Curve25519.Signing.PublicKey {
        let cleaned = base64.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw = Data(base64Encoded: cleaned), raw.count == 32 else {
            throw UpdateError.untrustedSignature
        }
        return try Curve25519.Signing.PublicKey(rawRepresentation: raw)
    }

    public static func verifyEd25519Signature(
        signatureData: Data,
        overDigest32 digest: Data,
        publicKeyBase64: String = pinnedEd25519PublicKeyBase64
    ) -> Bool {
        guard digest.count == 32,
              signatureData.count <= maxSignatureBytes,
              let sigString = String(data: signatureData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              let sigBytes = Data(base64Encoded: sigString),
              sigBytes.count == 64,
              let pubKey = try? pinnedPublicKey(base64: publicKeyBase64) else {
            return false
        }
        return pubKey.isValidSignature(sigBytes, for: digest)
    }

    public static func sha256Digest(ofFileAt url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return Data(hasher.finalize())
    }

    public static func hexString(from data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
