import Foundation
import RitalAICore

extension SettingsViewModel {
    /// Tests the selected provider with the drafts currently on screen.
    func testSelectedProvider(settings: SettingsStore) {
        let provider = settings.selectedProvider
        let draft = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = draft.isEmpty ? settings.activeAPIKey : draft
        runTest(settings: settings, provider: provider, key: key)
    }

    func cancelTest() {
        keyDebounceTask?.cancel()
        testConnectionTask?.cancel()
        isTesting = false
    }

    /// Runs the test shortly after typing or pasting stops.
    func scheduleKeyTest(settings: SettingsStore) {
        keyDebounceTask?.cancel()
        keyDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            self?.testSelectedProvider(settings: settings)
        }
    }

    /// "Paste a key": finds the provider, tests the key, then saves and selects it.
    func pastedKeyChanged(settings: SettingsStore) {
        keyDebounceTask?.cancel()
        let key = pastedKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        keyDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            self?.testPastedKey(key, settings: settings)
        }
    }

    private func testPastedKey(_ key: String, settings: SettingsStore) {
        let provider: AIProvider
        if AIKeyDetector.isFreeLLMAPIKey(key) {
            settings.customBaseURL = AIKeyDetector.freeLLMAPIBaseURL
            settings.modelByProvider[AIProvider.custom.rawValue] = AIKeyDetector.freeLLMAPIModel
            provider = .custom
        } else if let detected = AIKeyDetector.provider(for: key) {
            provider = detected
        } else if settings.selectedProvider == .auto || settings.selectedProvider == .ollama {
            cancelTest()
            showAdvanced = true
            showTestError(settings.l10n.keyNotRecognized, details: nil)
            return
        } else {
            provider = settings.selectedProvider
        }
        runTest(settings: settings, provider: provider, key: key) { [weak self] in
            settings.useKey(key, for: provider)
            self?.pastedKeyDraft = ""
            self?.apiKeyDraft = key
        }
    }

    /// Selects the custom provider with the local FreeLLMAPI server.
    func applyFreeLLMAPIPreset(settings: SettingsStore) {
        settings.customBaseURL = AIKeyDetector.freeLLMAPIBaseURL
        settings.modelByProvider[AIProvider.custom.rawValue] = AIKeyDetector.freeLLMAPIModel
        settings.activeSavedModelID = nil
        settings.selectedProvider = .custom
        isSyncingModelDraft = true
        modelInputDraft = AIKeyDetector.freeLLMAPIModel
        Task { @MainActor in
            self.isSyncingModelDraft = false
        }
    }

    /// - Parameter keepKey: called unless the provider rejected the key, so a limit or a network
    ///   problem does not make the user paste it again.
    private func runTest(
        settings: SettingsStore,
        provider: AIProvider,
        key: String,
        keepKey: (() -> Void)? = nil
    ) {
        cancelTest()
        let l10n = settings.l10n
        let baseURL = settings.baseURL(for: provider)
        let model = ModelCatalogService.resolveModel(
            settings.modelByProvider[provider.rawValue] ?? "",
            for: provider,
            live: settings.cachedModelsByProvider[provider.rawValue] ?? []
        )
        let consent = settings.freeSourceConsent

        isTesting = true
        testedProvider = provider
        testStatusMessage = nil
        testErrorDetails = nil
        showTestErrorDetails = false
        lastTestedSuccess = false

        testConnectionTask = Task { [weak self, aiService = self.aiService] in
            do {
                let result = try await aiService.testConnection(
                    provider: provider,
                    model: model,
                    apiKey: key,
                    baseURL: baseURL,
                    freeSourceConsent: consent
                )
                guard !Task.isCancelled, let self else { return }
                keepKey?()
                self.isTesting = false
                self.testStatusIsError = false
                self.testStatusMessage = result.usedDefaultModel
                    ? l10n.connectionWorkedWithDefault(model: result.model, milliseconds: result.latencyMs)
                    : l10n.connectionWorked(model: result.model, milliseconds: result.latencyMs)
                self.lastTestedResolvedModel = result.model
                self.lastTestedSuccess = provider != .auto
                self.saveModelNicknameDraft = "\(l10n.shortName(for: provider)) · \(result.model)"
                if provider != .auto {
                    self.refreshModels(settings: settings, provider: provider, key: key, silent: true)
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                let kind = AIErrorClassifier.kind(of: error, model: model)
                if kind != .badKey { keepKey?() }
                self.isTesting = false
                self.showTestError(l10n.message(for: kind), details: error.localizedDescription)
            }
        }
    }

    private func showTestError(_ message: String, details: String?) {
        testStatusIsError = true
        testStatusMessage = message
        testErrorDetails = details
        lastTestedSuccess = false
    }

    func refreshModels(settings: SettingsStore, provider: AIProvider, key: String, silent: Bool) {
        let baseURL = settings.baseURL(for: provider)
        refreshModelsTask?.cancel()
        isRefreshingModels = true
        if !silent {
            modelRefreshError = nil
        }
        refreshModelsTask = Task { [weak self] in
            do {
                let models = try await ModelCatalogService.fetchLiveModels(provider: provider, apiKey: key, baseURL: baseURL)
                guard !Task.isCancelled else { return }
                self?.isRefreshingModels = false
                if !models.isEmpty {
                    settings.updateCachedModels(models, for: provider)
                    self?.modelRefreshError = nil
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.isRefreshingModels = false
                if !silent {
                    self?.modelRefreshError = settings.l10n.message(for: AIErrorClassifier.kind(of: error))
                }
            }
        }
    }
}
