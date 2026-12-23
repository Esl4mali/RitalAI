import AppKit
import RitalAICore
import Foundation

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

    private let service: UpdateService
    private var downloadTask: Task<Void, Never>?

    public init(service: UpdateService = UpdateService()) {
        self.service = service
    }

    public var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "1.1.1"
    }

    public var availableRelease: GitHubReleaseInfo? {
        if case .available(let info) = status { return info }
        return nil
    }

    public func checkForUpdates(silent: Bool = false) {
        if case .checking = status { return }
        if case .downloading = status { return }
        if case .installing = status { return }
        if !silent {
            status = .checking
        }
        Task { @MainActor in
            do {
                let latest = try await service.fetchLatestRelease()
                self.lastCheckedAt = Date()
                if SemVerComparator.isNewer(latest.version, than: self.currentVersion) {
                    self.status = .available(latest)
                } else if !silent {
                    self.status = .upToDate
                }
            } catch {
                if !silent {
                    self.status = .error(error.localizedDescription)
                }
            }
        }
    }

    public func openReleasePage(_ release: GitHubReleaseInfo? = nil) {
        let url = release?.htmlURL ?? URL(string: "https://github.com/Esl4mali/RitalAI/releases/latest")!
        NSWorkspace.shared.open(url)
    }

    public func downloadAndInstall(_ release: GitHubReleaseInfo) {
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
                let tempDMG = FileManager.default.temporaryDirectory
                    .appendingPathComponent("RitalAI-update-\(release.version).dmg")
                try? FileManager.default.removeItem(at: tempDMG)

                // Download off @MainActor using URLSession.download so the UI stays 100% responsive.
                self.status = .downloading(0.25)
                try await Task.detached(priority: .userInitiated) {
                    var req = URLRequest(url: dmgURL)
                    req.setValue("RitalAI", forHTTPHeaderField: "User-Agent")
                    let (downloadedURL, response) = try await URLSession.shared.download(for: req)
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        throw NSError(domain: "AppUpdater", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Download failed (HTTP \(http.statusCode))."])
                    }
                    try? FileManager.default.removeItem(at: tempDMG)
                    try FileManager.default.moveItem(at: downloadedURL, to: tempDMG)
                }.value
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
                try? FileManager.default.removeItem(at: tempDMG)
                NSApp.terminate(nil)
            } catch is CancellationError {
                self.status = .available(release)
            } catch {
                self.status = .error(error.localizedDescription)
            }
        }
    }

    /// Where the running app is installed. Updating in place works for /Applications and for
    /// custom locations (e.g. ~/Applications) instead of always forcing /Applications.
    private nonisolated static func installedAppURL() -> URL {
        let running = Bundle.main.bundleURL
        if running.pathExtension.lowercased() == "app" {
            return running
        }
        return URL(fileURLWithPath: "/Applications/RitalAI.app")
    }

    private nonisolated static func verifyMountAndInstall(dmgPath: String, destAppPath: String) throws {
        let expectedBundleID = "com.ritalai.macos"
        // 1. Verify DMG integrity
        try runProcess("/usr/bin/hdiutil", args: ["verify", dmgPath])

        // 2. Attach DMG silently and parse mount point from plist output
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
        // Copy to staging first so the installed app is never deleted if ditto fails
        try runProcess("/usr/bin/ditto", args: [sourceApp.path, stagedApp.path])

        // Never install a tampered/unsigned app: always verify the code signature and bundle id.
        // Gatekeeper/notarization is additionally required when the installed build itself is
        // notarized; official builds are distributed ad-hoc signed, which spctl always rejects,
        // so requiring spctl unconditionally would make every in-app update fail.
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
        // Drain stdout & stderr concurrently to prevent pipe deadlocks when output exceeds 64KB.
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
