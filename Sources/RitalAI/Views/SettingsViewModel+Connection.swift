import Foundation
import RitalAICore

extension SettingsViewModel {
    /// Tests the selected provider (or an uncommitted pasted key) with the drafts currently on screen.
    func testSelectedProvider(settings: SettingsStore) {
        let pasted = pastedKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pasted.isEmpty {
            testPastedKey(pasted, settings: settings)
            return
        }
        let provider = settings.selectedProvider
        let draft = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let stored = settings.activeAPIKey
        if draft.isEmpty || draft == stored || draft == settings.apiKey(for: provider) {
            runTest(settings: settings, provider: provider, key: stored)
        } else {
            testNewKey(draft, provider: provider, settings: settings)
        }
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
        // Guard against firing premature failed API requests while typing short key prefixes.
        guard key.count >= 16 || AIKeyDetector.isFreeLLMAPIKey(key) else { return }
        keyDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            self?.testPastedKey(key, settings: settings)
        }
    }

    private func testPastedKey(_ key: String, settings: SettingsStore) {
        if AIKeyDetector.isFreeLLMAPIKey(key) {
            guard key.count > "freellmapi-".count else {
                cancelTest()
                showTestError(settings.l10n.keyNotRecognized, details: nil)
                return
            }
            testNewKey(
                key,
                provider: .custom,
                settings: settings,
                server: (AIKeyDetector.freeLLMAPIBaseURL, AIKeyDetector.freeLLMAPIModel)
            )
            return
        }
        guard key.count >= 16 else {
            cancelTest()
            showTestError(settings.l10n.keyNotRecognized, details: nil)
            return
        }
        let provider: AIProvider
        if let detected = AIKeyDetector.provider(for: key) {
            provider = detected
        } else if settings.selectedProvider == .auto || settings.selectedProvider == .ollama {
            cancelTest()
            showAdvanced = true
            showTestError(settings.l10n.keyNotRecognized, details: nil)
            return
        } else {
            provider = settings.selectedProvider
        }
        testNewKey(key, provider: provider, settings: settings)
    }

    /// Tests a key that is not stored yet. Stored settings change only when the key is kept.
    private func testNewKey(
        _ key: String,
        provider: AIProvider,
        settings: SettingsStore,
        server: (baseURL: String, model: String)? = nil
    ) {
        let baseURL = server?.baseURL ?? settings.baseURL(for: provider)
        runTest(settings: settings, provider: provider, key: key, baseURL: baseURL, model: server?.model) { [weak self] in
            if let server {
                settings.customBaseURL = server.baseURL
                settings.modelByProvider[provider.rawValue] = server.model
            }
            settings.useKey(key, for: provider, baseURL: baseURL)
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
        baseURL: String? = nil,
        model: String? = nil,
        keepKey: (() -> Void)? = nil
    ) {
        cancelTest()
        let l10n = settings.l10n
        let baseURL = baseURL ?? settings.baseURL(for: provider)
        let model = model ?? ModelCatalogService.resolveModel(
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
                if result.usedDefaultModel {
                    settings.replaceUnavailableModel(model, with: result.model, for: provider)
                }
                if settings.selectedProvider == provider {
                    self.modelInputDraft = settings.rawModelDraftForSelectedProvider
                }
                self.isTesting = false
                self.testStatusIsError = false
                self.testStatusMessage = result.usedDefaultModel
                    ? l10n.connectionWorkedWithDefault(model: result.model, milliseconds: result.latencyMs)
                    : l10n.connectionWorked(model: result.model, milliseconds: result.latencyMs)
                self.lastTestedResolvedModel = result.model
                self.lastTestedSuccess = provider != .auto
                self.saveModelNicknameDraft = "\(l10n.shortName(for: provider)) · \(result.model)"
                if provider != .auto {
                    self.refreshModels(settings: settings, provider: provider, key: key, baseURL: baseURL, silent: true)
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

    func refreshModels(settings: SettingsStore, provider: AIProvider, key: String, baseURL: String, silent: Bool) {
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
