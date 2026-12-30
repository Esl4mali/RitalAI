import AppKit
import CryptoKit
import Foundation
import RitalAICore

@MainActor
public final class AppUpdaterManager: ObservableObject {
    public enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(GitHubReleaseInfo)
        case downloading(Double)
        case installing
        case error(String)
    }

    @Published public var status: Status = .idle
    @Published public var lastCheckedAt: Date?
    /// The newer version found, kept while it downloads or after a failed try so home can still offer it.
    @Published public private(set) var pendingRelease: GitHubReleaseInfo?
    /// "Not now" on the home card: that version stays quiet until this time.
    @Published private var snoozedUntil = UserDefaults.standard.double(forKey: "aura.update.snoozedUntil")

    private static let snoozeSeconds: TimeInterval = 3 * 24 * 60 * 60

    public var showsUpdateCard: Bool {
        guard let pendingRelease else { return false }
        let snoozed = UserDefaults.standard.string(forKey: "aura.update.snoozedVersion") == pendingRelease.version
        return !snoozed || Date().timeIntervalSince1970 >= snoozedUntil
    }

    /// Hides the card for a while; the header icon, the menu and Settings still offer the update.
    public func snooze() {
        guard let pendingRelease else { return }
        UserDefaults.standard.set(pendingRelease.version, forKey: "aura.update.snoozedVersion")
        setSnooze(Date().timeIntervalSince1970 + Self.snoozeSeconds)
    }

    public func showUpdateCard() { setSnooze(0) }

    private func setSnooze(_ until: Double) {
        UserDefaults.standard.set(until, forKey: "aura.update.snoozedUntil")
        snoozedUntil = until
    }

    private let service: UpdateService
    private var downloadTask: Task<Void, Never>?

    public init(service: UpdateService = UpdateService()) {
        self.service = service
    }

    public var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "0.0.0"
    }

    public var availableRelease: GitHubReleaseInfo? {
        if case .available(let info) = status { return info }
        return nil
    }

    private var isUpdating: Bool {
        if case .downloading = status { return true }
        return status == .installing
    }

    public func checkForUpdates(silent: Bool = false) {
        if status == .checking || isUpdating { return }
        if !silent {
            status = .checking
        }
        Task { @MainActor in
            do {
                let latest = try await service.fetchLatestRelease()
                self.lastCheckedAt = Date()
                // "Update now" may have been pressed while this check was waiting.
                if self.isUpdating { return }
                if SemVerComparator.isNewer(latest.version, than: self.currentVersion) {
                    self.pendingRelease = latest
                    self.status = .available(latest)
                } else {
                    self.pendingRelease = nil
                    if !silent {
                        self.status = .upToDate
                    } else if case .available = self.status {
                        self.status = .idle
                    }
                }
            } catch {
                if !silent && !self.isUpdating {
                    self.status = .error(error.localizedDescription)
                }
            }
        }
    }

    public func openReleasePage(_ release: GitHubReleaseInfo? = nil) {
        let fallback = URL(string: "https://github.com/Esl4mali/RitalAI/releases/latest")!
        let url = release?.htmlURL ?? fallback
        guard UpdateService.isAllowedHTMLURL(url) else {
            NSWorkspace.shared.open(fallback)
            return
        }
        NSWorkspace.shared.open(url)
    }

    public func downloadAndInstall(_ release: GitHubReleaseInfo) {
        if isUpdating { return }
        guard let dmgURL = release.dmgDownloadURL,
              UpdateService.isAllowedDownloadURL(dmgURL) else {
            openReleasePage(release)
            return
        }
        downloadTask?.cancel()
        status = .downloading(0.05)

        let destApp = Self.installedAppURL()
        downloadTask = Task { @MainActor in
            do {
                let tempDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("RitalAI-update-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(
                    at: tempDir,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
                defer { try? FileManager.default.removeItem(at: tempDir) }

                let tempDMG = tempDir.appendingPathComponent("RitalAI-update.dmg")

                self.status = .downloading(0.25)
                let computedDigest: Data = try await Task.detached(priority: .userInitiated) {
                    let downloader = StreamingUpdaterDownloader()
                    let digest = try await downloader.downloadDMG(
                        from: dmgURL,
                        to: tempDMG,
                        maxBytes: UpdateService.maxInstallerBytes
                    )

                    if let expectedHex = release.dmgSHA256Digest {
                        let actualHex = UpdateService.hexString(from: digest)
                        guard actualHex == expectedHex else {
                            throw UpdateError.digestMismatch
                        }
                    }

                    // Strict abort rule: if the release publishes a .sig asset, Ed25519 verification is mandatory.
                    if let sigURL = release.dmgSignatureURL {
                        guard UpdateService.isAllowedDownloadURL(sigURL) else {
                            throw UpdateError.untrustedSignature
                        }
                        let sigData = try await downloader.downloadSmallData(
                            from: sigURL,
                            maxBytes: UpdateService.maxSignatureBytes
                        )
                        guard UpdateService.verifyEd25519Signature(signatureData: sigData, overDigest32: digest) else {
                            throw UpdateError.untrustedSignature
                        }
                    }

                    return digest
                }.value

                _ = computedDigest
                try Task.checkCancellation()
                self.status = .downloading(0.95)

                self.status = .installing
                try await Task.detached(priority: .userInitiated) {
                    try Self.verifyMountAndInstall(dmgPath: tempDMG.path, destAppPath: destApp.path)
                }.value

                let relaunch = Process()
                relaunch.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                relaunch.arguments = ["-n", destApp.path]
                try? relaunch.run()
                try? FileManager.default.removeItem(at: tempDir)
                NSApp.terminate(nil)
            } catch is CancellationError {
                self.status = .available(release)
            } catch {
                self.status = .error(error.localizedDescription)
            }
        }
    }

    private nonisolated static func installedAppURL() -> URL {
        let running = Bundle.main.bundleURL
        if running.pathExtension.lowercased() == "app" {
            return running
        }
        return URL(fileURLWithPath: "/Applications/RitalAI.app")
    }

    private nonisolated static func verifyMountAndInstall(dmgPath: String, destAppPath: String) throws {
        let expectedBundleID = "com.ritalai.macos"
        try runProcess("/usr/bin/hdiutil", args: ["verify", dmgPath])

        let plistData = try runProcessOutput("/usr/bin/hdiutil", args: ["attach", dmgPath, "-nobrowse", "-readonly", "-plist"])
        guard let plist = try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]] else {
            throw NSError(domain: "AppUpdater", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not read mounted DMG."])
        }
        guard let mountPoint = entities.compactMap({ $0["mount-point"] as? String }).first else {
            throw NSError(domain: "AppUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "DMG mount point missing."])
        }
        defer {
            _ = try? runProcess("/usr/bin/hdiutil", args: ["detach", mountPoint, "-force"])
        }

        let sourceApp = URL(fileURLWithPath: mountPoint).appendingPathComponent("RitalAI.app")
        let destApp = URL(fileURLWithPath: destAppPath)
        let parentDir = destApp.deletingLastPathComponent()
        let stagedApp = parentDir.appendingPathComponent(".\(destApp.lastPathComponent).new")
        let backupApp = parentDir.appendingPathComponent(".\(destApp.lastPathComponent).bak")
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourceApp.path) else {
            throw NSError(domain: "AppUpdater", code: 3, userInfo: [NSLocalizedDescriptionKey: "RitalAI.app not found inside DMG."])
        }

        try? fm.removeItem(at: stagedApp)
        try? fm.removeItem(at: backupApp)
        try runProcess("/usr/bin/ditto", args: [sourceApp.path, stagedApp.path])

        do {
            try runProcess("/usr/bin/codesign", args: ["--verify", "--deep", "--strict", "--verbose=2", stagedApp.path])
            guard let stagedBundleID = Bundle(url: stagedApp)?.bundleIdentifier,
                  stagedBundleID == expectedBundleID else {
                throw NSError(
                    domain: "AppUpdater",
                    code: 5,
                    userInfo: [NSLocalizedDescriptionKey: "Update bundle identifier mismatch."]
                )
            }
            let installedIsNotarized = fm.fileExists(atPath: destApp.path) &&
                ((try? runProcess("/usr/sbin/spctl", args: ["--assess", "--type", "execute", "--verbose=2", destApp.path])) != nil)
            if installedIsNotarized {
                try runProcess("/usr/sbin/spctl", args: ["--assess", "--type", "execute", "--verbose=2", stagedApp.path])
            }
        } catch {
            try? fm.removeItem(at: stagedApp)
            throw NSError(
                domain: "AppUpdater",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "Update signature verification failed: \(error.localizedDescription)"]
            )
        }

        if fm.fileExists(atPath: destApp.path) {
            try fm.moveItem(at: destApp, to: backupApp)
        }
        do {
            try fm.moveItem(at: stagedApp, to: destApp)
            try? fm.removeItem(at: backupApp)
        } catch {
            if fm.fileExists(atPath: backupApp.path) && !fm.fileExists(atPath: destApp.path) {
                try? fm.moveItem(at: backupApp, to: destApp)
            }
            try? fm.removeItem(at: stagedApp)
            throw error
        }
    }

    private nonisolated static func runProcess(_ path: String, args: [String]) throws {
        _ = try runProcessOutput(path, args: args)
    }

    private nonisolated static func runProcessOutput(_ path: String, args: [String]) throws -> Data {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let out = Pipe()
        let err = Pipe()
        proc.standardOutput = out
        proc.standardError = err
        try proc.run()
        let lock = NSLock()
        var outData = Data()
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let d = out.fileHandleForReading.readDataToEndOfFile()
            lock.lock(); outData = d; lock.unlock()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let d = err.fileHandleForReading.readDataToEndOfFile()
            lock.lock(); errData = d; lock.unlock()
            group.leave()
        }
        proc.waitUntilExit()
        group.wait()
        guard proc.terminationStatus == 0 else {
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Process failed"
            throw NSError(domain: "AppUpdater", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: errText])
        }
        return outData
    }
}

private final class StreamingUpdaterDownloader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var maxBytes: Int = 0
    private var receivedBytes: Int = 0
    private var fileHandle: FileHandle?
    private var hasher = SHA256()
    private var memoryBuffer = Data()
    private var writeToFile = false
    private var continuation: CheckedContinuation<Data, Error>?
    private var completed = false

    func downloadDMG(from url: URL, to destination: URL, maxBytes: Int) async throws -> Data {
        FileManager.default.createFile(atPath: destination.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let fh = try FileHandle(forWritingTo: destination)
        lock.withLock {
            self.maxBytes = maxBytes
            self.receivedBytes = 0
            self.fileHandle = fh
            self.hasher = SHA256()
            self.memoryBuffer = Data()
            self.writeToFile = true
            self.completed = false
        }

        defer { try? fh.close() }
        return try await runRequest(url: url)
    }

    func downloadSmallData(from url: URL, maxBytes: Int) async throws -> Data {
        lock.withLock {
            self.maxBytes = maxBytes
            self.receivedBytes = 0
            self.fileHandle = nil
            self.memoryBuffer = Data()
            self.writeToFile = false
            self.completed = false
        }

        return try await runRequest(url: url)
    }

    private func runRequest(url: URL) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var req = URLRequest(url: url)
        req.setValue("RitalAI", forHTTPHeaderField: "User-Agent")
        let task = session.dataTask(with: req)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                lock.withLock {
                    self.continuation = cont
                }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func finish(with result: Result<Data, Error>) {
        lock.lock()
        guard !completed, let cont = continuation else {
            lock.unlock()
            return
        }
        completed = true
        continuation = nil
        lock.unlock()
        cont.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if let redirectURL = request.url, UpdateService.isAllowedRedirectURL(redirectURL) {
            completionHandler(request)
        } else {
            completionHandler(nil)
            task.cancel()
            finish(with: .failure(UpdateError.insecureURL))
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            finish(with: .failure(UpdateError.invalidResponse))
            return
        }
        guard (200...299).contains(http.statusCode) else {
            completionHandler(.cancel)
            finish(with: .failure(UpdateError.httpError(http.statusCode)))
            return
        }
        if http.expectedContentLength > Int64(maxBytes) {
            completionHandler(.cancel)
            finish(with: .failure(UpdateError.fileTooLarge))
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        receivedBytes += data.count
        let exceeded = receivedBytes > maxBytes
        let isFile = writeToFile
        let fh = fileHandle
        if !exceeded {
            if isFile {
                hasher.update(data: data)
            } else {
                memoryBuffer.append(data)
            }
        }
        lock.unlock()

        if exceeded {
            dataTask.cancel()
            finish(with: .failure(UpdateError.fileTooLarge))
            return
        }

        if isFile, let fh {
            do {
                try fh.write(contentsOf: data)
            } catch {
                dataTask.cancel()
                finish(with: .failure(error))
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(with: .failure(error))
            return
        }
        lock.lock()
        let resultData = writeToFile ? Data(hasher.finalize()) : memoryBuffer
        lock.unlock()
        finish(with: .success(resultData))
    }
}
