import AppKit
import Foundation
import RitalAICore

/// Runs the OpenRouter browser sign-in for both the popup and Settings.
@MainActor
final class OpenRouterSignIn: ObservableObject {
    static let shared = OpenRouterSignIn()

    enum Phase: Equatable {
        case idle
        case waitingForBrowser
        case enteringCode
        case finishing
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published var codeDraft: String = ""

    private var session: OpenRouterAuth.Session?
    private var task: Task<Void, Never>?
    private var onSuccess: (() -> Void)?

    var isBusy: Bool {
        switch phase {
        case .waitingForBrowser, .enteringCode, .finishing: return true
        case .idle, .failed: return false
        }
    }

    func start(settings: SettingsStore, onSuccess: (() -> Void)? = nil) {
        cancel()
        self.onSuccess = onSuccess
        let l10n = settings.l10n
        do {
            let session = try OpenRouterAuth.Session.make()
            self.session = session
            guard let server = try? LoopbackCallbackServer() else {
                openCodePage()
                return
            }
            phase = .waitingForBrowser
            NSWorkspace.shared.open(OpenRouterAuth.authorizationURL(session: session, callbackPort: server.port))
            task = Task { [weak self] in
                do {
                    let code = try await server.waitForCode(expectedState: session.state, closePageText: l10n.signInClosePage)
                    guard !Task.isCancelled else { return }
                    await self?.finish(code: code, session: session, settings: settings)
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.fail(error, l10n: l10n)
                }
            }
        } catch {
            fail(error, l10n: l10n)
        }
    }

    /// Fallback without the local listener: the site shows a code to paste.
    func switchToCode(settings: SettingsStore) {
        task?.cancel()
        task = nil
        do {
            // A new verifier, so the first browser page can no longer finish this sign-in.
            session = try OpenRouterAuth.Session.make()
            openCodePage()
        } catch {
            fail(error, l10n: settings.l10n)
        }
    }

    func submitCode(settings: SettingsStore) {
        let code = codeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let session, !code.isEmpty, phase == .enteringCode else { return }
        task = Task { [weak self] in
            await self?.finish(code: code, session: session, settings: settings)
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        session = nil
        onSuccess = nil
        codeDraft = ""
        phase = .idle
    }

    private func openCodePage() {
        guard let session else { return }
        codeDraft = ""
        phase = .enteringCode
        NSWorkspace.shared.open(OpenRouterAuth.authorizationURL(session: session, callbackPort: nil))
    }

    private func finish(code: String, session: OpenRouterAuth.Session, settings: SettingsStore) async {
        phase = .finishing
        do {
            let key = try await OpenRouterAuth.exchange(code: code, session: session)
            guard !Task.isCancelled else { return }
            settings.useKey(key, for: .openrouter)
            let done = onSuccess
            cancel()
            done?()
        } catch {
            guard !Task.isCancelled else { return }
            fail(error, l10n: settings.l10n)
        }
    }

    private func fail(_ error: Error, l10n: L10n) {
        let message: String
        switch error {
        case OpenRouterAuth.AuthError.timedOut: message = l10n.signInTimedOut
        case OpenRouterAuth.AuthError.invalidCode: message = l10n.signInInvalidCode
        case is URLError: message = l10n.message(for: AIErrorClassifier.kind(of: error))
        default: message = l10n.signInFailed
        }
        cancel()
        phase = .failed(message)
    }
}
