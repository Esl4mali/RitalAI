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
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "1.0.1"
    }

    public var availableRelease: GitHubReleaseInfo? {
        if case .available(let info) = status { return info }
        return nil
    }

    public func checkForUpdates(silent: Bool = false) {
        if case .checking = status { return }
        if case .downloading = status { return }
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
        guard let dmgURL = release.dmgDownloadURL else {
            openReleasePage(release)
            return
        }
        downloadTask?.cancel()
        status = .downloading(0.05)

        downloadTask = Task { @MainActor in
            do {
                let tempDMG = FileManager.default.temporaryDirectory
                    .appendingPathComponent("RitalAI-update-\(release.version).dmg")
                try? FileManager.default.removeItem(at: tempDMG)

                var req = URLRequest(url: dmgURL)
                req.setValue("RitalAI", forHTTPHeaderField: "User-Agent")
                let (bytes, response) = try await URLSession.shared.bytes(for: req)
                let expectedLength = max(1, response.expectedContentLength)

                FileManager.default.createFile(atPath: tempDMG.path, contents: nil)
                let handle = try FileHandle(forWritingTo: tempDMG)
                defer { try? handle.close() }

                var received: Int64 = 0
                var chunk = Data()
                chunk.reserveCapacity(65536)
                var lastReported: Double = 0

                for try await byte in bytes {
                    try Task.checkCancellation()
                    chunk.append(byte)
                    received += 1
                    if chunk.count >= 32768 {
                        handle.write(chunk)
                        chunk.removeAll(keepingCapacity: true)
                        let pct = min(0.95, Double(received) / Double(expectedLength))
                        if pct - lastReported >= 0.03 {
                            lastReported = pct
                            self.status = .downloading(pct)
                        }
                    }
                }
                if !chunk.isEmpty {
                    handle.write(chunk)
                }
                try handle.close()

                self.status = .installing
                try await Task.detached(priority: .userInitiated) {
                    try Self.verifyMountAndInstall(dmgPath: tempDMG.path)
                }.value

                let relaunch = Process()
                relaunch.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                relaunch.arguments = ["-n", "/Applications/RitalAI.app"]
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

    private nonisolated static func verifyMountAndInstall(dmgPath: String) throws {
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
        let destApp = URL(fileURLWithPath: "/Applications/RitalAI.app")
        guard FileManager.default.fileExists(atPath: sourceApp.path) else {
            throw NSError(domain: "AppUpdater", code: 3, userInfo: [NSLocalizedDescriptionKey: "RitalAI.app not found inside DMG."])
        }

        if FileManager.default.fileExists(atPath: destApp.path) {
            try FileManager.default.removeItem(at: destApp)
        }
        try runProcess("/usr/bin/ditto", args: [sourceApp.path, destApp.path])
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
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Process failed"
            throw NSError(domain: "AppUpdater", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: errText])
        }
        return outData
    }
}
