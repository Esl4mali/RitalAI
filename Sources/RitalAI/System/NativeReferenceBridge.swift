import AppKit
import Darwin
import RitalAICore
import AVFoundation
import CoreServices
import Foundation

public enum AppleSystemDictionary {
    /// Offline macOS system dictionary lookup (includes Oxford, Arabic-English, etc. installed on the Mac).
    public static func lookup(_ text: String) -> String? {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet.punctuationCharacters)
        guard !cleaned.isEmpty, cleaned.count <= 64 else { return nil }
        let ns = cleaned as NSString
        let range = CFRange(location: 0, length: ns.length)
        guard let cfDef = DCSCopyTextDefinition(nil, cleaned as CFString, range) else {
            return nil
        }
        let result = (cfDef.takeRetainedValue() as String).trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }
}

@MainActor
public final class SpeechManager: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var currentText: String = ""
    private var activeUtteranceID: ObjectIdentifier?
    public var onStateChanged: ((Bool) -> Void)?

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

    public var isSpeaking: Bool {
        synthesizer.isSpeaking
    }

    public func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if synthesizer.isSpeaking {
            let wasSame = (currentText == trimmed)
            activeUtteranceID = nil
            synthesizer.stopSpeaking(at: .immediate)
            currentText = ""
            onStateChanged?(false)
            if wasSame { return }
        }

        let utterance = AVSpeechUtterance(string: trimmed)
        let isArabic = LanguageDetector.containsMostlyArabic(trimmed)
        utterance.voice = AVSpeechSynthesisVoice(language: isArabic ? "ar-SA" : "en-US")
        utterance.rate = 0.50
        utterance.pitchMultiplier = 1.0
        currentText = trimmed
        activeUtteranceID = ObjectIdentifier(utterance)
        onStateChanged?(true)
        synthesizer.speak(utterance)
    }

    public func stop() {
        activeUtteranceID = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        currentText = ""
        onStateChanged?(false)
    }

    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.activeUtteranceID == id else { return }
            self.activeUtteranceID = nil
            self.currentText = ""
            self.onStateChanged?(false)
        }
    }

    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.activeUtteranceID == id else { return }
            self.activeUtteranceID = nil
            self.currentText = ""
            self.onStateChanged?(false)
        }
    }
}

public enum AppleShortcutRunner {
    public static func run(shortcutName: String, inputText: String) async throws -> String {
        let name = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              !name.hasPrefix("-"),
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw NSError(domain: "RitalAI.Shortcut", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid shortcut name."])
        }

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                proc.arguments = ["run", name]

                let stdinPipe = Pipe()
                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                proc.standardInput = stdinPipe
                proc.standardOutput = stdoutPipe
                proc.standardError = stderrPipe

                do {
                    try proc.run()
                    let stdinData = inputText.data(using: .utf8) ?? Data()
                    DispatchQueue.global(qos: .userInitiated).async {
                        if !stdinData.isEmpty {
                            try? stdinPipe.fileHandleForWriting.write(contentsOf: stdinData)
                        }
                        try? stdinPipe.fileHandleForWriting.close()
                    }

                    // Drain stdout and stderr concurrently with lock protection to avoid data races & pipe deadlocks.
                    let ioLock = NSLock()
                    var outData = Data()
                    var errData = Data()
                    var resumed = false
                    let resumeOnce: (Result<String, Error>) -> Void = { result in
                        ioLock.lock()
                        let shouldResume = !resumed
                        resumed = true
                        ioLock.unlock()
                        guard shouldResume else { return }
                        continuation.resume(with: result)
                    }

                    let ioGroup = DispatchGroup()
                    ioGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        let d = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                        ioLock.lock()
                        outData = d
                        ioLock.unlock()
                        ioGroup.leave()
                    }
                    ioGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        let d = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        ioLock.lock()
                        errData = d
                        ioLock.unlock()
                        ioGroup.leave()
                    }

                    let deadline = DispatchTime.now() + 15.0
                    let exitGroup = DispatchGroup()
                    exitGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        proc.waitUntilExit()
                        exitGroup.leave()
                    }
                    if exitGroup.wait(timeout: deadline) == .timedOut {
                        proc.terminate()
                        if exitGroup.wait(timeout: .now() + 1.0) == .timedOut, proc.isRunning {
                            kill(proc.processIdentifier, SIGKILL)
                        }
                        resumeOnce(.failure(NSError(domain: "RitalAI.Shortcut", code: -2, userInfo: [NSLocalizedDescriptionKey: "Shortcut timed out."])))
                        return
                    }
                    _ = ioGroup.wait(timeout: .now() + 2.0)

                    ioLock.lock()
                    let finalOut = outData
                    let finalErr = errData
                    ioLock.unlock()

                    let output = String(data: finalOut, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let errText = String(data: finalErr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                    if proc.terminationStatus == 0 {
                        resumeOnce(.success(output.isEmpty ? "✓" : output))
                    } else {
                        resumeOnce(.failure(NSError(
                            domain: "RitalAI.Shortcut",
                            code: Int(proc.terminationStatus),
                            userInfo: [NSLocalizedDescriptionKey: errText.isEmpty ? "Shortcut failed (\(proc.terminationStatus))." : errText]
                        )))
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
