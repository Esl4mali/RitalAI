import AppKit
import Carbon
import Foundation

/// Takes a picture with the screenshot tool built into macOS: drag for a part, Space for a window.
@MainActor
enum ScreenshotService {
    private static var running: Process?

    /// Nil when the user cancelled, or when a screenshot is already being taken.
    static func pick() async throws -> CGImage? {
        guard running == nil else { return nil }
        guard !IsSecureEventInputEnabled() else {
            throw NSError(domain: "RitalAI.Capture", code: -4, userInfo: [
                NSLocalizedDescriptionKey: "Screen capture is disabled while secure input is active."
            ])
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ritalai-\(UUID().uuidString).png")
        // The picture lives in memory only.
        defer { try? FileManager.default.removeItem(at: file) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-o", "-t", "png", file.path]
        running = process
        defer { running = nil }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { _ in continuation.resume() }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
        guard let data = try? Data(contentsOf: file) else { return nil }
        return NSBitmapImageRep(data: data)?.cgImage
    }
}
