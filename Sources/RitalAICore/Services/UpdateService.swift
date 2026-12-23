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

    public init(
        tagName: String,
        version: String,
        title: String,
        body: String,
        htmlURL: URL,
        dmgDownloadURL: URL?,
        dmgFileName: String?
    ) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.body = body
        self.htmlURL = htmlURL
        self.dmgDownloadURL = dmgDownloadURL
        self.dmgFileName = dmgFileName
    }
}

public enum UpdateError: Error, LocalizedError {
    case invalidURL
    case httpError(Int)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid update URL."
        case .httpError(let code): return "GitHub returned HTTP \(code)."
        case .invalidResponse: return "Invalid release response from GitHub."
        }
    }
}

public final class UpdateService: Sendable {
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

    /// Only HTTPS GitHub release assets (or GitHub's asset CDN) may be downloaded and installed.
    public static func isAllowedDownloadURL(_ url: URL, repository: String = "Esl4mali/RitalAI") -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else {
            return false
        }
        if host == "objects.githubusercontent.com" { return true }
        guard host == "github.com" else { return false }
        let prefix = "/\(repository.lowercased())/releases/download/"
        return url.path.lowercased().hasPrefix(prefix)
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
        guard let htmlURL = URL(string: htmlStr) else {
            throw UpdateError.invalidResponse
        }

        var dmgURL: URL?
        var dmgName: String?
        if let assets = obj["assets"] as? [[String: Any]] {
            for asset in assets {
                if let name = asset["name"] as? String,
                   name.lowercased().hasSuffix(".dmg"),
                   let dlStr = asset["browser_download_url"] as? String,
                   let dl = URL(string: dlStr),
                   isAllowedDownloadURL(dl, repository: fallbackRepo) {
                    dmgName = name
                    dmgURL = dl
                    break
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
            dmgFileName: dmgName
        )
    }
}
