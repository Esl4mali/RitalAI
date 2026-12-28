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
    @Namespace private var providerNS

    private var l10n: L10n { settings.l10n }
    private var themePrimary: Color { settings.readableAccent(for: colorScheme) }
    private var themeSecondary: Color { settings.readableSecondaryAccent(for: colorScheme) }
    private var themeGradient: LinearGradient { settings.resolvedAccentGradient }

    private var trimmedSearchQuery: String {
        vm.modelSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var committedModelDraft: String {
        settings.rawModelDraftForSelectedProvider.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredModels: [ModelInfo] {
        let all = settings.availableModels(for: settings.selectedProvider)
        let q = trimmedSearchQuery
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.id.localizedCaseInsensitiveContains(q) || $0.displayName.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            SimpleAISettingsCard(settings: settings, vm: vm, onRunTest: onRunTest)

            Button {
                withAnimation(AuraMotion.morph(AuraMotion.expand, reduceMotion: reduceMotion)) {
                    vm.showAdvanced.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: vm.showAdvanced ? "chevron.down" : "chevron.forward")
                        .font(.system(size: 11, weight: .bold))
                        .contentTransition(reduceMotion ? ContentTransition.identity : .symbolEffect(.replace))
                    Text(l10n.advancedSettings)
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.advancedSettings)
            .accessibilityValue(vm.showAdvanced ? (settings.uiLanguage == .arabic ? "موسّع" : "Expanded") : (settings.uiLanguage == .arabic ? "مطوي" : "Collapsed"))

            if vm.showAdvanced {
                advancedCards
                    .clipped()
                    .geometryGroup()
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var advancedCards: some View {
        VStack(spacing: 10) {
            // 1. Providers Grid with real vector brand logos + API key + Get API Key ↗
            LuxurySettingsCard(title: l10n.providerLabel, icon: "cpu", iconColor: themePrimary) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 8)], spacing: 8) {
                    ForEach(AIProvider.allCases.filter { $0 != .auto }) { provider in
                        let isSelected = settings.selectedProvider == provider
                        let shortName = provider.displayName.components(separatedBy: " (").first ?? provider.displayName
                        Button {
                            withAnimation(AuraMotion.morph(AuraMotion.snappy, reduceMotion: reduceMotion)) {
                                settings.selectedProvider = provider
                                settings.activeSavedModelID = nil
                            }
                        } label: {
                            HStack(spacing: 7) {
                                ProviderBrandIconView(provider: provider, size: 19)
                                Text(shortName)
                                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(Color.primary.opacity(isSelected ? 1.0 : 0.86))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 7)
                            .padding(.horizontal, 8.5)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(isSelected ? themePrimary.opacity(colorScheme == .dark ? 0.16 : 0.12) : Color.primary.opacity(0.05))
                            )
                            .overlay {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(themePrimary.opacity(0.72), lineWidth: 1.2)
                                        .morphMatchedGeometry(id: "providerRing", in: providerNS, reduceMotion: reduceMotion)
                                } else {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.16), lineWidth: 0.85)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(shortName)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
                        .buttonStyle(LiftedSecondaryButtonStyle(accent: themePrimary, reduceMotion: reduceMotion))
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
                                    HStack(spacing: 3.5) {
                                        Image(systemName: "key.fill")
                                            .font(.system(size: 10))
                                        Text(l10n.getAPIKey)
                                            .font(.system(size: 11, weight: .semibold))
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 9.5, weight: .bold))
                                    }
                                    .foregroundStyle(themePrimary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3.5)
                                    .background(Capsule().fill(themePrimary.opacity(0.14)))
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
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }

            // 2. Searchable model dropdown — search query is decoupled from committed activeModel
            if settings.selectedProvider != .auto {
                LuxurySettingsCard(title: l10n.modelLabel, icon: "sparkle.magnifyingglass", iconColor: themeSecondary) {
                    HStack(spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)

                            TextField(l10n.searchModelsPlaceholder, text: $vm.modelSearchQuery)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12, design: trimmedSearchQuery.isEmpty ? .default : .monospaced))
                                .accessibilityLabel(l10n.searchModelsPlaceholder)
                                .onChange(of: vm.modelSearchQuery) { _, newValue in
                                    if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !vm.showModelDropdown {
                                        withAnimation(AuraMotion.morph(AuraMotion.expand, reduceMotion: reduceMotion)) {
                                            vm.showModelDropdown = true
                                        }
                                    }
                                }
                                .onSubmit {
                                    commitSearchQueryAsCustomModel()
                                }

                            if !vm.modelSearchQuery.isEmpty {
                                Button {
                                    vm.modelSearchQuery = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(l10n.clear)
                            }

                            Button {
                                withAnimation(AuraMotion.morph(AuraMotion.expand, reduceMotion: reduceMotion)) {
                                    vm.showModelDropdown.toggle()
                                }
                            } label: {
                                Image(systemName: vm.showModelDropdown ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.secondary)
                                    .contentTransition(reduceMotion ? ContentTransition.identity : .symbolEffect(.replace))
                                    .frame(width: 22, height: 22)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(l10n.modelLabel)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6.5)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(vm.showModelDropdown ? themePrimary.opacity(0.60) : Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.16), lineWidth: 0.9))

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
                        .buttonStyle(LiftedSecondaryButtonStyle(accent: themePrimary, reduceMotion: reduceMotion))
                        .help(l10n.refreshModels)
                        .accessibilityLabel(l10n.refreshModels)
                        .disabled(vm.isRefreshingModels || (!settings.selectedProvider.allowsUnauthenticatedModelList && vm.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    }

                    // Active committed model badge (unchanged while filtering)
                    HStack(spacing: 8) {
                        if committedModelDraft.isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 11, weight: .bold))
                                Text(l10n.autoResolvedModelBadge(settings.activeModel))
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(themePrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(themePrimary.opacity(0.14)))
                        } else {
                            HStack(spacing: 5) {
                                Text(settings.uiLanguage == .arabic ? "النشط:" : "Active:")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Text(committedModelDraft)
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(themePrimary)
                                    .lineLimit(1)
                                Button {
                                    applySelectedModel("")
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help(l10n.autoBestFreeModel)
                                .accessibilityLabel(l10n.autoBestFreeModel)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(themePrimary.opacity(0.12)))
                        }

                        let models = settings.availableModels(for: settings.selectedProvider)
                        let isLive = settings.hasLiveModels(for: settings.selectedProvider)
                        Text(l10n.modelsUpdatedLabel(count: models.count, isLive: isLive))
                            .font(.system(size: 11))
                            .foregroundStyle(isLive ? (colorScheme == .dark ? Color.green : Color(red: 0.05, green: 0.48, blue: 0.22)) : Color.secondary)
                            .lineLimit(1)

                        Spacer(minLength: 0)

                        if let err = vm.modelRefreshError {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(colorScheme == .dark ? Color(red: 1.0, green: 0.50, blue: 0.50) : Color(red: 0.72, green: 0.10, blue: 0.12))
                                .lineLimit(1)
                        }
                    }

                    if vm.showModelDropdown {
                        VStack(spacing: 4) {
                            // Explicit custom model ID apply row when search query isn't empty
                            if !trimmedSearchQuery.isEmpty && !filteredModels.contains(where: { $0.id == trimmedSearchQuery }) {
                                Button {
                                    commitSearchQueryAsCustomModel()
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "return")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(themePrimary)
                                        Text(
                                            settings.uiLanguage == .arabic
                                                ? "تطبيق كموديل مخصّص: \(trimmedSearchQuery)"
                                                : "Use custom model ID: \(trimmedSearchQuery)"
                                        )
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(themePrimary)
                                        .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(themePrimary.opacity(0.14)))
                                }
                                .buttonStyle(.plain)
                            }

                            Button {
                                applySelectedModel("")
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(themePrimary)
                                    Text(l10n.autoBestFreeModel)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(themePrimary)
                                    Spacer()
                                    if committedModelDraft.isEmpty {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(themePrimary)
                                            .font(.system(size: 12))
                                    }
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(committedModelDraft.isEmpty ? themePrimary.opacity(0.12) : Color.clear))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(committedModelDraft.isEmpty ? .isSelected : [])

                            ScrollView {
                                LazyVStack(spacing: 2) {
                                    ForEach(filteredModels) { model in
                                        let isSelected = model.id == committedModelDraft
                                        Button {
                                            applySelectedModel(model.id)
                                        } label: {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 1.5) {
                                                    Text(model.id)
                                                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular, design: .monospaced))
                                                    if model.displayName != model.id {
                                                        Text(model.displayName)
                                                            .font(.system(size: 11))
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }
                                                Spacer()
                                                if model.id.lowercased().hasSuffix(":free") {
                                                    Text("FREE")
                                                        .font(.system(size: 11, weight: .bold))
                                                        .foregroundStyle(colorScheme == .dark ? Color.green : Color(red: 0.05, green: 0.48, blue: 0.22))
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 1.5)
                                                        .background(Capsule().fill(Color.green.opacity(0.16)))
                                                }
                                                if isSelected {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .foregroundStyle(themePrimary)
                                                        .font(.system(size: 12))
                                                }
                                            }
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isSelected ? themePrimary.opacity(0.14) : Color.clear))
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                                    }
                                }
                            }
                            .frame(maxHeight: 160)
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.14), lineWidth: 0.8))
                        .clipped()
                        .geometryGroup()
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                    }

                    if vm.lastTestedSuccess {
                        HStack(spacing: 8) {
                            TextField(l10n.modelNicknamePlaceholder, text: $vm.saveModelNicknameDraft)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5))

                            Button {
                                let label = vm.saveModelNicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                let isAuto = committedModelDraft.isEmpty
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
                        .clipped()
                        .geometryGroup()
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

    private func commitSearchQueryAsCustomModel() {
        let query = trimmedSearchQuery
        guard !query.isEmpty else { return }
        applySelectedModel(query)
    }

    private func applySelectedModel(_ modelID: String) {
        withAnimation(AuraMotion.morph(AuraMotion.snappy, reduceMotion: reduceMotion)) {
            vm.isSyncingModelDraft = true
            settings.activeSavedModelID = nil
            settings.setActiveModel(modelID)
            vm.modelInputDraft = modelID
            vm.modelSearchQuery = ""
            vm.showModelDropdown = false
            vm.lastTestedSuccess = false
        }
        Task { @MainActor in
            vm.isSyncingModelDraft = false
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
                        .font(.system(size: 11.5, design: .monospaced))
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
                        withAnimation(AuraMotion.morph(AuraMotion.expand, reduceMotion: reduceMotion)) {
                            vm.editingSavedModelID = nil
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button(l10n.cancel) {
                        withAnimation(AuraMotion.morph(AuraMotion.expand, reduceMotion: reduceMotion)) {
                            vm.editingSavedModelID = nil
                        }
                    }
                    .buttonStyle(LiftedSecondaryButtonStyle(accent: themePrimary, reduceMotion: reduceMotion))
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
            .clipped()
            .geometryGroup()
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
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
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(colorScheme == .dark ? Color.green : Color(red: 0.05, green: 0.48, blue: 0.22))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.green.opacity(0.16)))
                        }
                    }
                    Text("\(profile.provider.displayName.components(separatedBy: " (").first ?? "") · \(profile.modelID)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()

                if isActive {
                    Text(l10n.activeBadge)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(settings.contrastOnAccent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(themeGradient))
                } else {
                    Button(l10n.useModel) {
                        withAnimation(AuraMotion.morph(AuraMotion.snappy, reduceMotion: reduceMotion)) {
                            vm.isSyncingModelDraft = true
                            settings.activateSavedModel(profile)
                            vm.modelInputDraft = profile.isAutoFree ? "" : profile.modelID
                            vm.modelSearchQuery = ""
                            vm.apiKeyDraft = settings.activeAPIKey
                            vm.showModelDropdown = false
                        }
                        Task { @MainActor in
                            vm.isSyncingModelDraft = false
                        }
                    }
                    .buttonStyle(LiftedSecondaryButtonStyle(accent: themePrimary, reduceMotion: reduceMotion))
                }

                Button {
                    withAnimation(AuraMotion.morph(AuraMotion.expand, reduceMotion: reduceMotion)) {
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
                    }
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.borderless)
                .help(l10n.edit)
                .accessibilityLabel(l10n.edit)

                Button {
                    settings.deleteSavedModel(id: profile.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.red.opacity(0.85))
                }
                .buttonStyle(.borderless)
                .help(l10n.delete)
                .accessibilityLabel(l10n.delete)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7.5)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isActive ? themePrimary.opacity(0.11) : Color.primary.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isActive ? themePrimary.opacity(0.50) : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.12), lineWidth: 0.85))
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

struct LiftedSecondaryButtonStyle: ButtonStyle {
    let accent: Color
    let reduceMotion: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isDark = colorScheme == .dark
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.65))
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        configuration.isPressed && isEnabled
                            ? accent.opacity(isDark ? 0.24 : 0.16)
                            : Color.primary.opacity(isDark ? 0.12 : 0.08)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        configuration.isPressed && isEnabled
                            ? accent.opacity(0.65)
                            : Color.primary.opacity(isDark ? 0.24 : 0.18),
                        lineWidth: 0.9
                    )
            )
            .scaleEffect(configuration.isPressed && isEnabled && !reduceMotion ? 0.96 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.6)
            .animation(AuraMotion.morph(AuraMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}
