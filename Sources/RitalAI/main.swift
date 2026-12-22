import AppKit
import Darwin
import Foundation

signal(SIGPIPE, SIG_IGN)

MainActor.assumeIsolated {
    let args = CommandLine.arguments
    if let flagIdx = args.firstIndex(of: "--export-screenshots"), flagIdx + 1 < args.count {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let outputURL = URL(fileURLWithPath: args[flagIdx + 1], isDirectory: true)
        do {
            try ScreenshotExporter.exportAll(to: outputURL)
            exit(0)
        } catch {
            fputs("Screenshot export failed: \(error)\n", stderr)
            exit(1)
        }
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
