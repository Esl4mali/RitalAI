import Foundation

/// Holds the active model catalogue: the embedded copy, or the last good remote copy when newer.
public final class ModelCatalogStore: @unchecked Sendable {
    public static let shared = ModelCatalogStore()

    public static let remoteURL = URL(string: "https://raw.githubusercontent.com/Esl4mali/RitalAI/main/catalog/models.json")!
    static let refreshInterval: TimeInterval = 24 * 3600
    public static let maxBytes = 256 * 1024
    private static let lastRefreshKey = "aura.modelCatalogLastRefresh"

    private let lock = NSLock()
    private let cacheURL: URL?
    private let defaults: UserDefaults
    private var active: ModelCatalog

    public init(cacheURL: URL? = ModelCatalogStore.defaultCacheURL, defaults: UserDefaults? = nil) {
        self.cacheURL = cacheURL
        self.defaults = defaults ?? UserDefaults(suiteName: "com.ritalai.macos") ?? .standard
        var catalog = ModelCatalog.embedded
        if let cacheURL,
           let data = try? Data(contentsOf: cacheURL),
           let cached = Self.accept(data, over: catalog) {
            catalog = cached
        }
        self.active = catalog
    }

    public static var defaultCacheURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("RitalAI", isDirectory: true)
            .appendingPathComponent("models-catalog.json")
    }

    public var current: ModelCatalog {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    /// Returns the decoded catalogue only when it is valid and not older than `existing`.
    static func accept(_ data: Data, over existing: ModelCatalog) -> ModelCatalog? {
        guard data.count <= maxBytes,
              let candidate = ModelCatalog.decode(data),
              candidate.updated >= existing.updated else {
            return nil
        }
        return candidate
    }

    static func isRefreshDue(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        let age = now.timeIntervalSince(last)
        return age < 0 || age >= refreshInterval
    }

    static func readBounded(_ bytes: URLSession.AsyncBytes, maxBytes: Int = maxBytes) async throws -> Data? {
        var data = Data()
        for try await byte in bytes {
            if data.count >= maxBytes {
                bytes.task.cancel()
                return nil
            }
            data.append(byte)
        }
        return data
    }

    /// Background refresh, at most once every 24 h. Any failure keeps the last good copy.
    public func refreshIfNeeded(now: Date = Date(), session: URLSession? = nil) async {
        guard Self.isRefreshDue(last: defaults.object(forKey: Self.lastRefreshKey) as? Date, now: now) else { return }

        var request = URLRequest(url: Self.remoteURL)
        request.timeoutInterval = 5
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let ownedSession: URLSession?
        let activeSession: URLSession
        if let session {
            ownedSession = nil
            activeSession = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 5
            config.timeoutIntervalForResource = 5
            let s = URLSession(configuration: config)
            ownedSession = s
            activeSession = s
        }
        defer { ownedSession?.finishTasksAndInvalidate() }

        // Being offline does not count as an attempt, so the next launch can try again.
        guard let (bytes, response) = try? await activeSession.bytes(for: request),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200 else {
            return
        }
        if http.expectedContentLength > Int64(Self.maxBytes) {
            bytes.task.cancel()
            return
        }
        guard let data = try? await Self.readBounded(bytes, maxBytes: Self.maxBytes) else {
            return
        }
        defaults.set(now, forKey: Self.lastRefreshKey)
        store(data)
    }

    private func store(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard let catalog = Self.accept(data, over: active) else { return }
        active = catalog
        if let cacheURL {
            try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cacheURL, options: .atomic)
        }
    }
}
