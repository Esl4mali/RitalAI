import AppKit
import RitalAICore
import SwiftUI

/// Progress of the OpenRouter sign-in: waiting, pasting a code, or an error.
struct OpenRouterSignInStatusView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var signIn: OpenRouterSignIn = .shared
    var onRequestKeyboard: () -> Void = {}
    @FocusState private var isCodeFieldFocused: Bool

    private var l10n: L10n { settings.l10n }

    var body: some View {
        switch signIn.phase {
        case .idle:
            EmptyView()
        case .waitingForBrowser:
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text(l10n.signInWaiting)
                    .font(.system(size: 11))
                Spacer(minLength: 0)
                Button(l10n.signInUseCode) { signIn.switchToCode(settings: settings) }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5))
                Button(l10n.cancel) { signIn.cancel() }
                    .controlSize(.small)
            }
        case .enteringCode:
            HStack(spacing: 7) {
                TextField(l10n.signInCodePlaceholder, text: $signIn.codeDraft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
                    .focused($isCodeFieldFocused)
                    .simultaneousGesture(
                        TapGesture().onEnded {
                            onRequestKeyboard()
                            NSApp.activate(ignoringOtherApps: true)
                            isCodeFieldFocused = true
                        }
                    )
                    .onSubmit { signIn.submitCode(settings: settings) }
                Button(l10n.add) { signIn.submitCode(settings: settings) }
                    .buttonStyle(AccentButtonStyle())
                    .controlSize(.small)
                    .disabled(signIn.codeDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(l10n.cancel) { signIn.cancel() }
                    .controlSize(.small)
            }
        case .finishing:
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text(l10n.signInFinishing)
                    .font(.system(size: 11))
                Spacer(minLength: 0)
            }
        case .failed(let message):
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Inline choice on the first AI action. Nothing is sent before the user picks.
struct SourceChoiceCard: View {
    @ObservedObject var state: QuickPanelState
    @ObservedObject var settings: SettingsStore
    @ObservedObject var signIn: OpenRouterSignIn = .shared
    var onRequestKeyboard: () -> Void = {}
    @Environment(\.colorScheme) private var colorScheme

    private var l10n: L10n { settings.l10n }

    var body: some View {
        // Already agreed: the card is only here to show the sign-in started from an error.
        let offersFreeSource = !settings.freeSourceConsent && state.capturedImageBase64 == nil
        VStack(alignment: .leading, spacing: 8) {
            Text(offersFreeSource ? l10n.freeSourceConsentTitle : l10n.signInWithOpenRouter)
                .font(.system(size: 12.5, weight: .semibold))
            Text(offersFreeSource ? l10n.freeSourceConsentText : l10n.signInHint)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if signIn.isBusy {
                OpenRouterSignInStatusView(settings: settings, onRequestKeyboard: onRequestKeyboard)
            } else {
                HStack(spacing: 8) {
                    if offersFreeSource {
                        Button(l10n.useFreeSource) { state.onUseFreeSource?() }
                            .buttonStyle(AccentButtonStyle())
                    }
                    Button(l10n.signInWithOpenRouter) { state.onSignIn?() }
                        .buttonStyle(.bordered)
                }
                .controlSize(.small)
                OpenRouterSignInStatusView(settings: settings, onRequestKeyboard: onRequestKeyboard)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.14), lineWidth: 0.9))
    }
}

/// Localized error with the raw text behind "Details".
struct AIErrorCard: View {
    @ObservedObject var state: QuickPanelState
    @ObservedObject var settings: SettingsStore
    let message: String
    let showsSettingsButton: Bool
    let onOpenSettings: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var l10n: L10n { settings.l10n }
    private var errorTextColor: Color {
        colorScheme == .dark ? Color(red: 1.0, green: 0.50, blue: 0.50) : Color(red: 0.72, green: 0.10, blue: 0.12)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11.5))
                Text(message)
                    .font(.system(size: 11.5))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if showsSettingsButton {
                    Button(l10n.settings, action: onOpenSettings)
                        .buttonStyle(AccentButtonStyle())
                        .controlSize(.mini)
                }
            }
            .foregroundStyle(errorTextColor)

            if state.errorDetails != nil || state.errorKind?.offersSignIn == true {
                HStack(spacing: 8) {
                    if state.errorKind?.offersSignIn == true {
                        Button(l10n.signInWithOpenRouter) { state.onSignIn?() }
                            .buttonStyle(AccentButtonStyle())
                            .controlSize(.small)
                    }
                    if state.errorDetails != nil {
                        Button(l10n.errorDetails) { state.showErrorDetails.toggle() }
                            .buttonStyle(.link)
                            .font(.system(size: 10.5))
                    }
                    Spacer(minLength: 0)
                }
            }

            if state.showErrorDetails, let details = state.errorDetails {
                ScrollView {
                    Text(details)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 56)
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.red.opacity(colorScheme == .dark ? 0.13 : 0.10)))
    }
}
