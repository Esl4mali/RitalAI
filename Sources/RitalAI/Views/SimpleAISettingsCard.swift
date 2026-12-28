import RitalAICore
import SwiftUI

/// The three easy ways to get AI working: free without an account, sign in, or paste a key.
struct SimpleAISettingsCard: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var vm: SettingsViewModel
    @ObservedObject var signIn: OpenRouterSignIn = .shared
    let onRunTest: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var l10n: L10n { settings.l10n }
    private var themePrimary: Color { settings.readableAccent(for: colorScheme) }

    var body: some View {
        LuxurySettingsCard(title: l10n.providerSectionTitle, icon: "cpu", iconColor: themePrimary) {
            automaticRow
            openRouterRow
            pasteKeyRow
            Divider().opacity(0.35)
            testRow
        }
    }

    private var automaticRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            sourceHeader(provider: .auto, title: l10n.automaticFree, hint: l10n.automaticFreeHint) {
                if settings.selectedProvider != .auto {
                    Button(l10n.useModel) { select(.auto) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            if settings.selectedProvider == .auto || settings.freeSourceConsent {
                HStack(spacing: 8) {
                    Text(settings.freeSourceConsent ? l10n.freeSourceAllowed : l10n.freeSourceConsentText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if settings.freeSourceConsent {
                        Button(l10n.revokeConsent) {
                            if settings.selectedProvider == .auto { vm.cancelTest() }
                            settings.freeSourceConsent = false
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 10.5))
                    } else {
                        Button(l10n.useFreeSource) { settings.freeSourceConsent = true }
                            .buttonStyle(AccentButtonStyle())
                            .controlSize(.small)
                    }
                }
            }
        }
        .modifier(SourceRowStyle(isSelected: settings.selectedProvider == .auto, tint: themePrimary))
    }

    private var openRouterRow: some View {
        let isConnected = settings.hasKey(for: .openrouter)
        return VStack(alignment: .leading, spacing: 8) {
            sourceHeader(
                provider: .openrouter,
                title: isConnected ? l10n.signedInWithOpenRouter : l10n.signInWithOpenRouter,
                hint: l10n.signInHint
            ) {
                if isConnected {
                    if settings.selectedProvider != .openrouter {
                        Button(l10n.useModel) { select(.openrouter) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    Button(l10n.signOut) { settings.signOutOfOpenRouter() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                } else if !signIn.isBusy {
                    Button(l10n.signInWithOpenRouter) { signIn.start(settings: settings) }
                        .buttonStyle(AccentButtonStyle())
                        .controlSize(.small)
                }
            }
            if signIn.phase != .idle {
                OpenRouterSignInStatusView(settings: settings)
            }
        }
        .modifier(SourceRowStyle(isSelected: settings.selectedProvider == .openrouter, tint: themePrimary))
    }

    private var pasteKeyRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(l10n.pasteKeyTitle)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if let detected = AIKeyDetector.provider(for: vm.pastedKeyDraft) {
                    Text(l10n.keyDetected(l10n.shortName(for: detected)))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(themePrimary)
                }
            }
            SecureField(l10n.pasteKeyPlaceholder, text: $vm.pastedKeyDraft)
                .textFieldStyle(.roundedBorder)
                .onChange(of: vm.pastedKeyDraft) { _, _ in
                    vm.pastedKeyChanged(settings: settings)
                }
            if let warning = settings.keyStorageWarning {
                Text(warning)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.orange)
            }
        }
        .modifier(SourceRowStyle(isSelected: false, tint: themePrimary))
    }

    private var testRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if vm.isTesting {
                    Button(l10n.cancel) { vm.cancelTest() }
                        .buttonStyle(.bordered)
                    ProgressView().controlSize(.small)
                    Text(l10n.testingConnection)
                        .font(.system(size: 11))
                } else {
                    Button(action: onRunTest) {
                        Label(l10n.testConnection, systemImage: "bolt.horizontal.fill")
                    }
                    .buttonStyle(AccentButtonStyle())
                    .disabled(!canTest)
                    if let message = vm.testStatusMessage {
                        Text(message)
                            .font(.system(size: 11))
                            .foregroundStyle(
                                vm.testStatusIsError
                                    ? (colorScheme == .dark ? Color(red: 1.0, green: 0.50, blue: 0.50) : Color(red: 0.72, green: 0.10, blue: 0.12))
                                    : (colorScheme == .dark ? Color.green : Color(red: 0.05, green: 0.48, blue: 0.22))
                            )
                            .textSelection(.enabled)
                            .lineLimit(2)
                        if vm.testErrorDetails != nil {
                            Button(l10n.errorDetails) { vm.showTestErrorDetails.toggle() }
                                .buttonStyle(.link)
                                .font(.system(size: 10.5))
                        }
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    ProviderBrandIconView(provider: settings.selectedProvider, size: 14)
                    Text(settings.activeModelLabel)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if vm.showTestErrorDetails, let details = vm.testErrorDetails {
                Text(details)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The free source is never contacted before the user agrees, not even for a test.
    private var canTest: Bool {
        if !vm.pastedKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if settings.selectedProvider == .auto { return settings.freeSourceConsent }
        return settings.hasConfiguredActiveKey || !vm.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func select(_ provider: AIProvider) {
        settings.activeSavedModelID = nil
        settings.selectedProvider = provider
    }

    private func sourceHeader<Actions: View>(
        provider: AIProvider,
        title: String,
        hint: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack(spacing: 10) {
            ProviderBrandIconView(provider: provider, size: 24)
            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                    if settings.selectedProvider == provider {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(themePrimary)
                    }
                }
                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            actions()
        }
    }
}

private struct SourceRowStyle: ViewModifier {
    let isSelected: Bool
    let tint: Color
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isSelected ? tint.opacity(0.11) : Color.primary.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isSelected ? tint.opacity(0.48) : Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.12), lineWidth: 0.8))
    }
}
