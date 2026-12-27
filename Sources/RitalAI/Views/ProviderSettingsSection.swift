import AppKit
import RitalAICore
import SwiftUI

struct ProviderAPISettingsView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var vm: SettingsViewModel
    let onRefreshModels: (Bool) -> Void
    let onRunTest: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var l10n: L10n { settings.l10n }
    private var themePrimary: Color { settings.readableAccent(for: colorScheme) }
    private var themeSecondary: Color { settings.readableSecondaryAccent(for: colorScheme) }
    private var themeGradient: LinearGradient { settings.resolvedAccentGradient }

    private var filteredModels: [ModelInfo] {
        let all = settings.availableModels(for: settings.selectedProvider)
        let q = vm.modelInputDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.id.localizedCaseInsensitiveContains(q) || $0.displayName.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            SimpleAISettingsCard(settings: settings, vm: vm, onRunTest: onRunTest)

            Button {
                withAnimation(reduceMotion ? .easeOut(duration: 0.12) : AuraMotion.snappy) { vm.showAdvanced.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: vm.showAdvanced ? "chevron.down" : "chevron.forward")
                        .font(.system(size: 9.5, weight: .bold))
                    Text(l10n.advancedSettings)
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if vm.showAdvanced {
                advancedCards
            }
        }
    }

    private var advancedCards: some View {
        VStack(spacing: 14) {
            // 1. Providers Grid with real vector brand logos + API key + Get API Key ↗
            LuxurySettingsCard(title: l10n.providerLabel, icon: "cpu", iconColor: themePrimary) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                    ForEach(AIProvider.allCases.filter { $0 != .auto }) { provider in
                        let isSelected = settings.selectedProvider == provider
                        Button {
                            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : AuraMotion.snappy) {
                                settings.selectedProvider = provider
                                settings.activeSavedModelID = nil
                            }
                        } label: {
                            HStack(spacing: 7) {
                                ProviderBrandIconView(provider: provider, size: 19)
                                Text(provider.displayName.components(separatedBy: " (").first ?? provider.displayName)
                                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(Color.primary.opacity(isSelected ? 1.0 : 0.84))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 6.5)
                            .padding(.horizontal, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(isSelected ? themePrimary.opacity(0.16) : Color.primary.opacity(0.045))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(isSelected ? themePrimary.opacity(0.58) : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.14), lineWidth: 0.9)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if settings.selectedProvider == .ollama {
                    TextField(l10n.customBaseURLLabel, text: $settings.ollamaBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: settings.ollamaBaseURL) { _, _ in serverChanged() }
                } else if settings.selectedProvider == .custom {
                    TextField(l10n.customBaseURLLabel, text: $settings.customBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: settings.customBaseURL) { _, _ in serverChanged() }
                    Button(l10n.freeLLMAPIPreset) { vm.applyFreeLLMAPIPreset(settings: settings) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                if settings.selectedProvider != .auto {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(l10n.apiKeyLabel)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let urlString = settings.selectedProvider.apiKeyURL, let url = URL(string: urlString) {
                                Button {
                                    NSWorkspace.shared.open(url)
                                } label: {
                                    HStack(spacing: 3) {
                                        Image(systemName: "key.fill")
                                            .font(.system(size: 9))
                                        Text(l10n.getAPIKey)
                                            .font(.system(size: 10.5, weight: .semibold))
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 8.5, weight: .bold))
                                    }
                                    .foregroundStyle(themePrimary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(themePrimary.opacity(0.12)))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack(spacing: 6) {
                            SecureField(l10n.apiKeyPlaceholder, text: $vm.apiKeyDraft)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: vm.apiKeyDraft) { _, newValue in
                                    keyDraftChanged(newValue)
                                }
                            if settings.hasKey(for: settings.selectedProvider) {
                                Button {
                                    vm.cancelTest()
                                    settings.setAPIKey("", for: settings.selectedProvider)
                                    vm.apiKeyDraft = ""
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.red.opacity(0.85))
                                }
                                .buttonStyle(.borderless)
                                .help(l10n.delete)
                                .accessibilityLabel(l10n.delete)
                            }
                        }
                        if let warning = settings.keyStorageWarning {
                            Text(warning)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }

            // 2. Searchable model dropdown (blank means the recommended model)
            if settings.selectedProvider != .auto {
                LuxurySettingsCard(title: l10n.modelLabel, icon: "sparkle.magnifyingglass", iconColor: themeSecondary) {
                    HStack(spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)

                            TextField(l10n.autoBestFreeHint, text: $vm.modelInputDraft)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12, design: vm.modelInputDraft.isEmpty ? .default : .monospaced))
                                .onChange(of: vm.modelInputDraft) { _, newValue in
                                    guard !vm.isSyncingModelDraft,
                                          newValue != settings.rawModelDraftForSelectedProvider else { return }
                                    settings.activeSavedModelID = nil
                                    settings.setActiveModel(newValue.trimmingCharacters(in: .whitespacesAndNewlines))
                                    vm.lastTestedSuccess = false
                                    if !vm.showModelDropdown {
                                        vm.showModelDropdown = true
                                    }
                                }

                            if !vm.modelInputDraft.isEmpty {
                                Button {
                                    vm.modelInputDraft = ""
                                    settings.setActiveModel("")
                                    vm.lastTestedSuccess = false
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(l10n.clear)
                            }

                            Button {
                                withAnimation(reduceMotion ? .easeOut(duration: 0.12) : AuraMotion.snappy) {
                                    vm.showModelDropdown.toggle()
                                }
                            } label: {
                                Image(systemName: vm.showModelDropdown ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 20, height: 20)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(l10n.modelLabel)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(vm.showModelDropdown ? themePrimary.opacity(0.55) : Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.14), lineWidth: 0.9))

                        Button {
                            onRefreshModels(false)
                        } label: {
                            if vm.isRefreshingModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help(l10n.refreshModels)
                        .accessibilityLabel(l10n.refreshModels)
                        .disabled(vm.isRefreshingModels || (!settings.selectedProvider.allowsUnauthenticatedModelList && vm.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    }

                    // Inline status pill when blank
                    HStack(spacing: 8) {
                        if vm.modelInputDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(l10n.autoResolvedModelBadge(settings.activeModel))
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            }
                            .foregroundStyle(themePrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(themePrimary.opacity(0.14)))
                        } else {
                            let models = settings.availableModels(for: settings.selectedProvider)
                            let isLive = settings.hasLiveModels(for: settings.selectedProvider)
                            Text(l10n.modelsUpdatedLabel(count: models.count, isLive: isLive))
                                .font(.system(size: 10.5))
                                .foregroundStyle(isLive ? .green : .secondary)
                        }

                        Spacer()

                        if let err = vm.modelRefreshError {
                            Text(err)
                                .font(.system(size: 10))
                                .foregroundStyle(.red)
                                .lineLimit(1)
                        }
                    }

                    if vm.showModelDropdown {
                        VStack(spacing: 3) {
                            Button {
                                vm.modelInputDraft = ""
                                settings.activeSavedModelID = nil
                                settings.setActiveModel("")
                                vm.showModelDropdown = false
                                vm.lastTestedSuccess = false
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(themePrimary)
                                    Text(l10n.autoBestFreeModel)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(themePrimary)
                                    Spacer()
                                    if vm.modelInputDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(themePrimary)
                                            .font(.system(size: 12))
                                    }
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(themePrimary.opacity(0.12)))
                            }
                            .buttonStyle(.plain)

                            ScrollView {
                                LazyVStack(spacing: 2) {
                                    ForEach(filteredModels) { model in
                                        let isSelected = model.id == vm.modelInputDraft
                                        Button {
                                            vm.modelInputDraft = model.id
                                            settings.activeSavedModelID = nil
                                            settings.setActiveModel(model.id)
                                            vm.showModelDropdown = false
                                            vm.lastTestedSuccess = false
                                        } label: {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 1) {
                                                    Text(model.id)
                                                        .font(.system(size: 11, weight: isSelected ? .semibold : .regular, design: .monospaced))
                                                    if model.displayName != model.id {
                                                        Text(model.displayName)
                                                            .font(.system(size: 9.5))
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }
                                                Spacer()
                                                if model.id.lowercased().hasSuffix(":free") {
                                                    Text("FREE")
                                                        .font(.system(size: 8.5, weight: .bold))
                                                        .foregroundStyle(.green)
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1.5)
                                                        .background(Capsule().fill(Color.green.opacity(0.16)))
                                                }
                                                if isSelected {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .foregroundStyle(themePrimary)
                                                        .font(.system(size: 11.5))
                                                }
                                            }
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4.5)
                                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isSelected ? themePrimary.opacity(0.14) : Color.clear))
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .frame(maxHeight: 150)
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.14), lineWidth: 0.8))
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                    }

                    if vm.lastTestedSuccess {
                        HStack(spacing: 8) {
                            TextField(l10n.modelNicknamePlaceholder, text: $vm.saveModelNicknameDraft)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5))

                            Button {
                                let label = vm.saveModelNicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                let isAuto = vm.modelInputDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                let resolved = vm.lastTestedResolvedModel.isEmpty ? settings.activeModel : vm.lastTestedResolvedModel
                                let customURL: String? = (settings.selectedProvider == .ollama || settings.selectedProvider == .custom)
                                    ? settings.baseURL(for: settings.selectedProvider)
                                    : nil
                                let profile = SavedModelProfile(
                                    name: label.isEmpty ? "\(settings.selectedProvider.displayName.components(separatedBy: " (").first ?? "") · \(resolved)" : label,
                                    provider: settings.selectedProvider,
                                    modelID: resolved,
                                    baseURL: customURL,
                                    isAutoFree: isAuto
                                )
                                settings.saveModelProfile(profile, apiKey: effectiveDraftKey)
                                vm.lastTestedSuccess = false
                                vm.saveModelNicknameDraft = ""
                            } label: {
                                Label(l10n.saveModel, systemImage: "bookmark.fill")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.green)
                        }
                        .padding(9)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.green.opacity(0.10)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.green.opacity(0.32), lineWidth: 0.9))
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                    }
                }

            }

            // 3. Saved Models Library (Add / Use / Edit / Delete)
            LuxurySettingsCard(title: l10n.savedModelsSection, icon: "bookmark.fill", iconColor: Color.green) {
                if settings.savedModels.isEmpty {
                    Text(l10n.noSavedModelsYet)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 7) {
                        ForEach(settings.savedModels) { profile in
                            savedModelRow(profile)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func savedModelRow(_ profile: SavedModelProfile) -> some View {
        let isEditing = vm.editingSavedModelID == profile.id
        let isActive = settings.activeSavedModelID == profile.id

        if isEditing {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    TextField(l10n.modelNicknamePlaceholder, text: $vm.editModelNameDraft)
                        .textFieldStyle(.roundedBorder)
                    TextField(l10n.modelLabel, text: $vm.editModelIDDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }
                if profile.provider == .custom || profile.provider == .ollama {
                    TextField(l10n.customBaseURLLabel, text: $vm.editModelBaseURLDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                }
                SecureField(l10n.apiKeyPlaceholder, text: $vm.editModelKeyDraft)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 8) {
                    Button(l10n.saveChanges) {
                        var updated = profile
                        let newName = vm.editModelNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        let newID = vm.editModelIDDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !newName.isEmpty { updated.name = newName }
                        if !newID.isEmpty {
                            updated.modelID = newID
                            updated.isAutoFree = false
                        }
                        if profile.provider == .custom || profile.provider == .ollama {
                            let newURL = vm.editModelBaseURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            updated.baseURL = newURL.isEmpty ? nil : newURL
                        }
                        let trimmedKey = vm.editModelKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        let existingProfileKey = KeychainStore.loadProfileKey(id: profile.id)
                        if !trimmedKey.isEmpty && trimmedKey != existingProfileKey {
                            updated.keyFromSignIn = false
                        }
                        settings.saveModelProfile(updated, apiKey: vm.editModelKeyDraft)
                        vm.editingSavedModelID = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button(l10n.cancel) {
                        vm.editingSavedModelID = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
        } else {
            HStack(spacing: 10) {
                ProviderBrandIconView(provider: profile.provider, size: 24)
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text(profile.name)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        if profile.isAutoFree {
                            Text(l10n.recommendedBadge)
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.green.opacity(0.16)))
                        }
                    }
                    Text("\(profile.provider.displayName.components(separatedBy: " (").first ?? "") · \(profile.modelID)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()

                if isActive {
                    Text(l10n.activeBadge)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(settings.contrastOnAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(themeGradient))
                } else {
                    Button(l10n.useModel) {
                        vm.isSyncingModelDraft = true
                        settings.activateSavedModel(profile)
                        vm.modelInputDraft = profile.isAutoFree ? "" : profile.modelID
                        vm.apiKeyDraft = settings.activeAPIKey
                        vm.showModelDropdown = false
                        Task { @MainActor in
                            vm.isSyncingModelDraft = false
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button {
                    vm.editingSavedModelID = profile.id
                    vm.editModelNameDraft = profile.name
                    vm.editModelIDDraft = profile.modelID
                    vm.editModelBaseURLDraft = profile.baseURL ?? ""
                    let pKey = KeychainStore.loadProfileKey(id: profile.id)
                    if !pKey.isEmpty {
                        vm.editModelKeyDraft = pKey
                    } else if settings.isProfileForCurrentServer(profile) {
                        vm.editModelKeyDraft = settings.apiKey(for: profile.provider)
                    } else {
                        vm.editModelKeyDraft = ""
                    }
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help(l10n.edit)
                .accessibilityLabel(l10n.edit)

                Button {
                    settings.deleteSavedModel(id: profile.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.red.opacity(0.85))
                }
                .buttonStyle(.borderless)
                .help(l10n.delete)
                .accessibilityLabel(l10n.delete)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isActive ? themePrimary.opacity(0.11) : Color.primary.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isActive ? themePrimary.opacity(0.45) : Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.12), lineWidth: 0.8))
        }
    }

    /// A key belongs to the server it was saved for, so it leaves the field when the address changes.
    private func serverChanged() {
        let stored = settings.activeAPIKey
        guard vm.apiKeyDraft != stored else { return }
        vm.cancelTest()
        vm.apiKeyDraft = stored
    }

    private func keyDraftChanged(_ newValue: String) {
        let provider = settings.selectedProvider
        // Loading the stored key into the field also lands here.
        guard newValue != settings.activeAPIKey, newValue != settings.apiKey(for: provider) else { return }
        if (AIKeyDetector.isFreeLLMAPIKey(newValue) && provider != .custom)
            || (AIKeyDetector.provider(for: newValue).map { $0 != provider && provider != .custom } ?? false) {
            // Do not store it under the wrong provider.
            vm.apiKeyDraft = settings.apiKey(for: provider)
            vm.pastedKeyDraft = newValue
            return
        }
        vm.lastTestedSuccess = false
        if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Keep any stored key intact until the user explicitly removes it.
            vm.cancelTest()
        } else {
            // The stored key stays until this one has been tested.
            vm.scheduleKeyTest(settings: settings)
        }
    }

    private var effectiveDraftKey: String {
        let draft = vm.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return draft.isEmpty ? settings.apiKey(for: settings.selectedProvider) : draft
    }
}
