import Combine
import Foundation

public enum BubbleEdge: String, Codable, Sendable {
    case left
    case right
}

@MainActor
public final class SettingsStore: ObservableObject {
    private enum Keys {
        static let selectedProvider = "aura.selectedProvider"
        static let modelByProvider = "aura.modelByProvider"
        static let customBaseURL = "aura.customBaseURL"
        static let ollamaBaseURL = "aura.ollamaBaseURL"
        static let uiLanguage = "aura.uiLanguage"
        static let defaultTranslateTarget = "aura.defaultTranslateTarget"
        static let showFloatingBubble = "aura.showFloatingBubble"
        static let bubbleEdge = "aura.bubbleEdge"
        static let bubbleVerticalRatio = "aura.bubbleVerticalRatio"
        static let uiOpacity = "aura.uiOpacity"
        static let autoTranslate = "aura.autoTranslate"
        static let myLanguage = "aura.myLanguage"
        static let otherLanguage = "aura.otherLanguage"
        static let uiScale = "aura.uiScale"
        static let motionSeconds = "aura.motionSeconds"
        static let hideBubbleWhenIdle = "aura.hideBubbleWhenIdle"
        static let freeModel = "aura.freeModel"
        static let menuItems = "aura.menuItems"
        static let iconColor = "aura.iconColor"
        static let quickPanelHotKey = "aura.quickPanelHotKey"
        static let captureHotKey = "aura.captureHotKey"
        static let customPrompts = "aura.customPrompts"
        static let compactFloatingBarMode = "aura.compactFloatingBarMode"
        static let dragBubbleToSelectText = "aura.dragBubbleToSelectText"
        static let autoPopupOnTextSelection = "aura.autoPopupOnTextSelection"
        static let cachedModelsByProvider = "aura.cachedModelsByProvider.v2"
        static let modelsLastUpdatedByProvider = "aura.modelsLastUpdatedByProvider.v2"
        static let fastTranslationModelByProvider = "aura.fastTranslationModelByProvider"
        static let appearanceMode = "aura.appearanceMode"
        static let accentTheme = "aura.accentTheme"
        static let glassStyle = "aura.glassStyle"
        static let translationEngine = "aura.translationEngine"
        static let enabledTranslationEngines = "aura.enabledTranslationEngines"
        static let libreTranslateURL = "aura.libreTranslateURL"
        static let enabledBuiltInExtensions = "aura.enabledBuiltInExtensions"
        static let externalExtensions = "aura.externalExtensions"
        static let customGlossaries = "aura.customGlossaries"
        static let dockPinnedActions = "aura.dockPinnedActions"
        static let radialPopupScale = "aura.radialPopupScale"
        static let savedModels = "aura.savedModels"
        static let activeSavedModelID = "aura.activeSavedModelID"
        static let customAccentRGB = "aura.customAccentRGB"
        static let pinnedTranslationLanguages = "aura.pinnedTranslationLanguages"
        static let serviceOrder = "aura.serviceOrder"
        static let disabledServices = "aura.disabledServices"
        static let customServiceTitles = "aura.customServiceTitles"
        static let customServicePrompts = "aura.customServicePrompts"
        static let autoCheckUpdates = "aura.autoCheckUpdates"
        static let launchAtLogin = "aura.launchAtLogin"
        static let freeSourceConsent = "aura.freeSourceConsent"
        static let autoProviderMigrated = "aura.autoProviderMigrated"
        static let keyBaseURLByProvider = "aura.keyBaseURLByProvider"
        static let actionUseCounts = "aura.actionUseCounts"
        static let recentTranslationLanguages = "aura.recentTranslationLanguages"
        static let translateOnDrop = "aura.translateOnDrop"
    }

    private let defaults: UserDefaults

    @Published public var selectedProvider: AIProvider {
        didSet { defaults.set(selectedProvider.rawValue, forKey: Keys.selectedProvider) }
    }

    @Published public var modelByProvider: [String: String] {
        didSet { defaults.set(modelByProvider, forKey: Keys.modelByProvider) }
    }

    @Published public var customBaseURL: String {
        didSet { defaults.set(customBaseURL, forKey: Keys.customBaseURL) }
    }

    @Published public var ollamaBaseURL: String {
        didSet { defaults.set(ollamaBaseURL, forKey: Keys.ollamaBaseURL) }
    }

    @Published public var uiLanguage: AppLanguage {
        didSet { defaults.set(uiLanguage.rawValue, forKey: Keys.uiLanguage) }
    }

    @Published public var defaultTranslateTarget: TranslationLanguage {
        didSet { defaults.set(defaultTranslateTarget.rawValue, forKey: Keys.defaultTranslateTarget) }
    }

    @Published public var showFloatingBubble: Bool {
        didSet { defaults.set(showFloatingBubble, forKey: Keys.showFloatingBubble) }
    }

    @Published public var bubbleEdge: BubbleEdge {
        didSet { defaults.set(bubbleEdge.rawValue, forKey: Keys.bubbleEdge) }
    }

    @Published public var bubbleVerticalRatio: Double {
        didSet { defaults.set(bubbleVerticalRatio, forKey: Keys.bubbleVerticalRatio) }
    }

    /// Of the floating icon and its popups: 1 is solid, never below half.
    @Published public var uiOpacity: Double {
        didSet { defaults.set(uiOpacity, forKey: Keys.uiOpacity) }
    }

    /// The menu opens on the translation, my language ⇄ the other one.
    @Published public var autoTranslate: Bool {
        didSet { defaults.set(autoTranslate, forKey: Keys.autoTranslate) }
    }

    @Published public var myLanguage: TranslationLanguage {
        didSet { defaults.set(myLanguage.rawValue, forKey: Keys.myLanguage) }
    }

    @Published public var otherLanguage: TranslationLanguage {
        didSet { defaults.set(otherLanguage.rawValue, forKey: Keys.otherLanguage) }
    }

    /// Menu size in percent.
    @Published public var uiScale: Int {
        didSet { defaults.set(uiScale, forKey: Keys.uiScale) }
    }

    /// Length of the icon motion.
    @Published public var motionSeconds: Double {
        didSet { defaults.set(motionSeconds, forKey: Keys.motionSeconds) }
    }

    @Published public var hideBubbleWhenIdle: Bool {
        didSet { defaults.set(hideBubbleWhenIdle, forKey: Keys.hideBubbleWhenIdle) }
    }

    /// A pinned free model id; blank switches between them by itself.
    @Published public var freeModel: String {
        didSet { defaults.set(freeModel, forKey: Keys.freeModel) }
    }

    /// Grid tiles before "More", at most `MenuItem.limit`.
    @Published public var menuItems: [MenuItem] {
        didSet { defaults.set(menuItems.map(\.rawValue), forKey: Keys.menuItems) }
    }

    /// "#rrggbb" for the floating icon; blank follows the accent theme.
    @Published public var iconColor: String {
        didSet { defaults.set(iconColor, forKey: Keys.iconColor) }
    }

    @Published public var quickPanelHotKey: HotKeySpec {
        didSet { Self.saveCodable(quickPanelHotKey, key: Keys.quickPanelHotKey, defaults: defaults) }
    }

    @Published public var captureHotKey: HotKeySpec {
        didSet { Self.saveCodable(captureHotKey, key: Keys.captureHotKey, defaults: defaults) }
    }

    @Published public var customPrompts: [CustomPrompt] {
        didSet { Self.saveCodable(customPrompts, key: Keys.customPrompts, defaults: defaults) }
    }

    @Published public var compactFloatingBarMode: Bool {
        didSet { defaults.set(compactFloatingBarMode, forKey: Keys.compactFloatingBarMode) }
    }

    @Published public var dragBubbleToSelectText: Bool {
        didSet { defaults.set(dragBubbleToSelectText, forKey: Keys.dragBubbleToSelectText) }
    }

    @Published public var autoPopupOnTextSelection: Bool {
        didSet { defaults.set(autoPopupOnTextSelection, forKey: Keys.autoPopupOnTextSelection) }
    }

    @Published public var cachedModelsByProvider: [String: [ModelInfo]] {
        didSet { Self.saveCodable(cachedModelsByProvider, key: Keys.cachedModelsByProvider, defaults: defaults) }
    }

    @Published public var modelsLastUpdatedByProvider: [String: Date] {
        didSet { Self.saveCodable(modelsLastUpdatedByProvider, key: Keys.modelsLastUpdatedByProvider, defaults: defaults) }
    }

    @Published public var fastTranslationModelByProvider: [String: String] {
        didSet { defaults.set(fastTranslationModelByProvider, forKey: Keys.fastTranslationModelByProvider) }
    }

    @Published public var appearanceMode: AppearanceMode {
        didSet { defaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode) }
    }

    @Published public var accentTheme: AccentTheme {
        didSet { defaults.set(accentTheme.rawValue, forKey: Keys.accentTheme) }
    }

    @Published public var glassStyle: GlassStyle {
        didSet { defaults.set(glassStyle.rawValue, forKey: Keys.glassStyle) }
    }

    @Published public var translationEngine: TranslationEngine {
        didSet { defaults.set(translationEngine.rawValue, forKey: Keys.translationEngine) }
    }

    @Published public var enabledTranslationEngines: [TranslationEngine] {
        didSet { Self.saveCodable(enabledTranslationEngines, key: Keys.enabledTranslationEngines, defaults: defaults) }
    }

    @Published public var libreTranslateURL: String {
        didSet { defaults.set(libreTranslateURL, forKey: Keys.libreTranslateURL) }
    }

    @Published public var enabledBuiltInExtensions: [BuiltInExtensionID] {
        didSet { Self.saveCodable(enabledBuiltInExtensions, key: Keys.enabledBuiltInExtensions, defaults: defaults) }
    }

    @Published public var externalExtensions: [ExternalExtension] {
        didSet { Self.saveCodable(externalExtensions, key: Keys.externalExtensions, defaults: defaults) }
    }

    @Published public var customGlossaries: [CustomGlossaryEntry] {
        didSet { Self.saveCodable(customGlossaries, key: Keys.customGlossaries, defaults: defaults) }
    }

    @Published public var dockPinnedActions: [WritingAction] {
        didSet { Self.saveCodable(dockPinnedActions, key: Keys.dockPinnedActions, defaults: defaults) }
    }

    @Published public var radialPopupScale: Double {
        didSet {
            let clamped = min(max(radialPopupScale, 0.75), 1.35)
            if clamped != radialPopupScale {
                radialPopupScale = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.radialPopupScale)
        }
    }

    @Published public var savedModels: [SavedModelProfile] {
        didSet { Self.saveCodable(savedModels, key: Keys.savedModels, defaults: defaults) }
    }

    @Published public var activeSavedModelID: UUID? {
        didSet {
            if let id = activeSavedModelID {
                defaults.set(id.uuidString, forKey: Keys.activeSavedModelID)
            } else {
                defaults.removeObject(forKey: Keys.activeSavedModelID)
            }
        }
    }

    @Published public var customAccentRGB: RGBColor {
        didSet { Self.saveCodable(customAccentRGB, key: Keys.customAccentRGB, defaults: defaults) }
    }

    @Published public var pinnedTranslationLanguages: [TranslationLanguage] {
        didSet { Self.saveCodable(pinnedTranslationLanguages, key: Keys.pinnedTranslationLanguages, defaults: defaults) }
    }

    @Published public var serviceOrder: [WritingAction] {
        didSet { Self.saveCodable(serviceOrder, key: Keys.serviceOrder, defaults: defaults) }
    }

    @Published public var disabledServices: [WritingAction] {
        didSet { Self.saveCodable(disabledServices, key: Keys.disabledServices, defaults: defaults) }
    }

    @Published public var customServiceTitles: [String: String] {
        didSet { defaults.set(customServiceTitles, forKey: Keys.customServiceTitles) }
    }

    @Published public var customServicePrompts: [String: String] {
        didSet { defaults.set(customServicePrompts, forKey: Keys.customServicePrompts) }
    }

    @Published public var autoCheckUpdates: Bool {
        didSet { defaults.set(autoCheckUpdates, forKey: Keys.autoCheckUpdates) }
    }

    @Published public var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Keys.launchAtLogin) }
    }

    /// The user agreed to send text to the keyless source. Nothing reaches it while this is false.
    @Published public var freeSourceConsent: Bool {
        didSet { defaults.set(freeSourceConsent, forKey: Keys.freeSourceConsent) }
    }

    @Published public var actionUseCounts: [String: Int] {
        didSet { defaults.set(actionUseCounts, forKey: Keys.actionUseCounts) }
    }

    @Published public var recentTranslationLanguages: [TranslationLanguage] {
        didSet { Self.saveCodable(recentTranslationLanguages, key: Keys.recentTranslationLanguages, defaults: defaults) }
    }

    /// Off by default: dropping the bubble only opens the popup without sending text.
    @Published public var translateOnDrop: Bool {
        didSet { defaults.set(translateOnDrop, forKey: Keys.translateOnDrop) }
    }

    /// The server each Custom/Ollama key was saved for. The key is never sent anywhere else.
    private var keyBaseURLByProvider: [String: String] {
        didSet { defaults.set(keyBaseURLByProvider, forKey: Keys.keyBaseURLByProvider) }
    }

    /// Cached in-memory copy of keys so SwiftUI views update cleanly when saved.
    @Published public private(set) var keyVersion: Int = 0

    /// Set when a key could only be stored in the 0600 fallback file because Keychain was unavailable.
    @Published public var keyStorageWarning: String?

    public init(defaults: UserDefaults = UserDefaults(suiteName: "com.ritalai.macos") ?? .standard) {
        self.defaults = defaults
        Self.migrateLegacyDefaultsIfNeeded(into: defaults)

        let savedProfiles = Self.loadCodable([SavedModelProfile].self, key: Keys.savedModels, defaults: defaults) ?? []
        let activeProfile = defaults.string(forKey: Keys.activeSavedModelID)
            .flatMap(UUID.init(uuidString:))
            .flatMap { id in savedProfiles.first { $0.id == id } }
        let storedProvider = defaults.string(forKey: Keys.selectedProvider).flatMap(AIProvider.init(rawValue:))
        let initialProvider = Self.initialProvider(
            stored: storedProvider,
            alreadyMigrated: defaults.bool(forKey: Keys.autoProviderMigrated)
        ) { provider in
            if let activeProfile, activeProfile.provider == provider,
               !KeychainStore.isProfileKeyMissing(id: activeProfile.id) {
                return false
            }
            return KeychainStore.isKeyMissing(for: provider)
        }
        self.selectedProvider = initialProvider
        defaults.set(initialProvider.rawValue, forKey: Keys.selectedProvider)
        defaults.set(true, forKey: Keys.autoProviderMigrated)

        self.modelByProvider = defaults.dictionary(forKey: Keys.modelByProvider) as? [String: String] ?? [:]
        self.customBaseURL = defaults.string(forKey: Keys.customBaseURL) ?? AIProvider.custom.defaultBaseURL
        self.ollamaBaseURL = defaults.string(forKey: Keys.ollamaBaseURL) ?? AIProvider.ollama.defaultBaseURL

        let langRaw = defaults.string(forKey: Keys.uiLanguage) ?? AppLanguage.arabic.rawValue
        self.uiLanguage = AppLanguage(rawValue: langRaw) ?? .arabic

        let transRaw = defaults.string(forKey: Keys.defaultTranslateTarget) ?? TranslationLanguage.auto.rawValue
        self.defaultTranslateTarget = TranslationLanguage(rawValue: transRaw) ?? .auto

        if defaults.object(forKey: Keys.showFloatingBubble) != nil {
            self.showFloatingBubble = defaults.bool(forKey: Keys.showFloatingBubble)
        } else {
            self.showFloatingBubble = true
        }

        let edgeRaw = defaults.string(forKey: Keys.bubbleEdge) ?? BubbleEdge.right.rawValue
        self.bubbleEdge = BubbleEdge(rawValue: edgeRaw) ?? .right

        let ratio = defaults.object(forKey: Keys.bubbleVerticalRatio) as? Double ?? 0.5
        self.bubbleVerticalRatio = min(max(ratio, 0.12), 0.88)

        let opacity = defaults.object(forKey: Keys.uiOpacity) as? Double ?? 1
        self.uiOpacity = min(max(opacity, 0.5), 1)
        self.autoTranslate = defaults.object(forKey: Keys.autoTranslate) as? Bool ?? true
        self.myLanguage = defaults.string(forKey: Keys.myLanguage).flatMap(TranslationLanguage.init(rawValue:)) ?? .arabic
        self.otherLanguage = defaults.string(forKey: Keys.otherLanguage).flatMap(TranslationLanguage.init(rawValue:)) ?? .english
        self.uiScale = min(max(defaults.object(forKey: Keys.uiScale) as? Int ?? 100, 80), 120)
        self.motionSeconds = min(max(defaults.object(forKey: Keys.motionSeconds) as? Double ?? 0.9, 0.5), 1.5)
        self.hideBubbleWhenIdle = defaults.object(forKey: Keys.hideBubbleWhenIdle) as? Bool ?? true
        self.freeModel = defaults.string(forKey: Keys.freeModel) ?? ""
        let savedItems = defaults.stringArray(forKey: Keys.menuItems)?.compactMap(MenuItem.init(rawValue:))
        self.menuItems = savedItems.map { $0 == MenuItem.oldDefaults ? MenuItem.defaults : Array($0.prefix(MenuItem.limit)) }
            ?? MenuItem.defaults
        self.iconColor = defaults.string(forKey: Keys.iconColor) ?? ""

        self.quickPanelHotKey = Self.loadCodable(HotKeySpec.self, key: Keys.quickPanelHotKey, defaults: defaults) ?? .defaultQuickPanel
        self.captureHotKey = Self.loadCodable(HotKeySpec.self, key: Keys.captureHotKey, defaults: defaults) ?? .defaultScreenCapture
        self.customPrompts = Self.loadCodable([CustomPrompt].self, key: Keys.customPrompts, defaults: defaults) ?? Self.defaultCustomPrompts
        self.compactFloatingBarMode = defaults.object(forKey: Keys.compactFloatingBarMode) as? Bool ?? true
        self.dragBubbleToSelectText = defaults.object(forKey: Keys.dragBubbleToSelectText) as? Bool ?? true
        self.autoPopupOnTextSelection = defaults.object(forKey: Keys.autoPopupOnTextSelection) as? Bool ?? true
        self.cachedModelsByProvider = Self.loadCodable([String: [ModelInfo]].self, key: Keys.cachedModelsByProvider, defaults: defaults) ?? [:]
        self.modelsLastUpdatedByProvider = Self.loadCodable([String: Date].self, key: Keys.modelsLastUpdatedByProvider, defaults: defaults) ?? [:]
        self.fastTranslationModelByProvider = defaults.dictionary(forKey: Keys.fastTranslationModelByProvider) as? [String: String] ?? [:]

        let appearanceRaw = defaults.string(forKey: Keys.appearanceMode) ?? AppearanceMode.system.rawValue
        self.appearanceMode = AppearanceMode(rawValue: appearanceRaw) ?? .system

        let accentRaw = defaults.string(forKey: Keys.accentTheme) ?? AccentTheme.aura.rawValue
        self.accentTheme = AccentTheme(rawValue: accentRaw) ?? .aura

        let glassRaw = defaults.string(forKey: Keys.glassStyle) ?? GlassStyle.liquidGlass.rawValue
        self.glassStyle = GlassStyle(rawValue: glassRaw) ?? .liquidGlass

        let loadedEnabled = Self.loadCodable([TranslationEngine].self, key: Keys.enabledTranslationEngines, defaults: defaults)?
            .filter { TranslationEngine.allCases.contains($0) } ?? []
        let resolvedEnabled = loadedEnabled.isEmpty ? TranslationEngine.allCases : loadedEnabled
        self.enabledTranslationEngines = resolvedEnabled

        let engineRaw = defaults.string(forKey: Keys.translationEngine) ?? TranslationEngine.googleDirect.rawValue
        let loadedEngine = TranslationEngine(rawValue: engineRaw) ?? .googleDirect
        self.translationEngine = resolvedEnabled.contains(loadedEngine) ? loadedEngine : (resolvedEnabled.first ?? .googleDirect)

        self.libreTranslateURL = defaults.string(forKey: Keys.libreTranslateURL) ?? "http://localhost:5000"

        let loadedBuiltIn = Self.loadCodable([BuiltInExtensionID].self, key: Keys.enabledBuiltInExtensions, defaults: defaults)
        self.enabledBuiltInExtensions = loadedBuiltIn ?? BuiltInExtensionID.allCases

        let loadedExt = Self.loadCodable([ExternalExtension].self, key: Keys.externalExtensions, defaults: defaults)
        self.externalExtensions = loadedExt ?? ExternalExtension.curatedDefaults

        self.customGlossaries = Self.loadCodable([CustomGlossaryEntry].self, key: Keys.customGlossaries, defaults: defaults) ?? []

        let loadedDock = Self.loadCodable([WritingAction].self, key: Keys.dockPinnedActions, defaults: defaults)
        self.dockPinnedActions = (loadedDock?.isEmpty == false) ? loadedDock! : WritingAction.dockActions

        let rawScale = defaults.object(forKey: Keys.radialPopupScale) as? Double ?? 1.0
        self.radialPopupScale = min(max(rawScale, 0.75), 1.35)

        self.savedModels = savedProfiles
        if let activeIDStr = defaults.string(forKey: Keys.activeSavedModelID) {
            self.activeSavedModelID = UUID(uuidString: activeIDStr)
        } else {
            self.activeSavedModelID = nil
        }
        self.customAccentRGB = Self.loadCodable(RGBColor.self, key: Keys.customAccentRGB, defaults: defaults)
            ?? RGBColor(r: 0.13, g: 0.83, b: 0.93)

        let loadedPinned = Self.loadCodable([TranslationLanguage].self, key: Keys.pinnedTranslationLanguages, defaults: defaults)
        self.pinnedTranslationLanguages = (loadedPinned?.isEmpty == false) ? loadedPinned! : TranslationLanguage.defaultPinned

        let loadedOrder = Self.loadCodable([WritingAction].self, key: Keys.serviceOrder, defaults: defaults) ?? []
        var mergedOrder = loadedOrder.filter { WritingAction.customizableServices.contains($0) }
        for action in WritingAction.customizableServices where !mergedOrder.contains(action) {
            mergedOrder.append(action)
        }
        self.serviceOrder = mergedOrder

        self.disabledServices = Self.loadCodable([WritingAction].self, key: Keys.disabledServices, defaults: defaults) ?? []
        self.customServiceTitles = defaults.dictionary(forKey: Keys.customServiceTitles) as? [String: String] ?? [:]
        self.customServicePrompts = defaults.dictionary(forKey: Keys.customServicePrompts) as? [String: String] ?? [:]
        self.autoCheckUpdates = defaults.object(forKey: Keys.autoCheckUpdates) as? Bool ?? true
        self.launchAtLogin = defaults.object(forKey: Keys.launchAtLogin) as? Bool ?? false
        self.freeSourceConsent = defaults.bool(forKey: Keys.freeSourceConsent)
        self.actionUseCounts = defaults.dictionary(forKey: Keys.actionUseCounts) as? [String: Int] ?? [:]
        self.recentTranslationLanguages = Self.loadCodable([TranslationLanguage].self, key: Keys.recentTranslationLanguages, defaults: defaults) ?? []
        self.translateOnDrop = defaults.bool(forKey: Keys.translateOnDrop)
        self.keyBaseURLByProvider = defaults.dictionary(forKey: Keys.keyBaseURLByProvider) as? [String: String] ?? [:]

        // Keys from older versions belong to the server that was configured with them.
        for provider in AIProvider.allCases where provider.hasUserServer
            && keyBaseURLByProvider[provider.rawValue] == nil
            && !KeychainStore.isKeyMissing(for: provider) {
            keyBaseURLByProvider[provider.rawValue] = Self.normalizedServer(baseURL(for: provider))
        }
        // Observers do not run inside init.
        defaults.set(keyBaseURLByProvider, forKey: Keys.keyBaseURLByProvider)
    }

    /// Two spellings of the same server compare equal; a different scheme, host, port or path does not.
    nonisolated static func normalizedServer(_ url: String) -> String {
        var clean = url.trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasSuffix("/") { clean.removeLast() }
        guard var parts = URLComponents(string: clean) else { return clean }
        parts.scheme = parts.scheme?.lowercased()
        parts.host = parts.host?.lowercased()
        return parts.string ?? clean
    }

    private func isKeyForCurrentServer(_ provider: AIProvider) -> Bool {
        guard provider.hasUserServer else { return true }
        return keyBaseURLByProvider[provider.rawValue] == Self.normalizedServer(baseURL(for: provider))
    }

    public func isProfileForCurrentServer(_ profile: SavedModelProfile) -> Bool {
        guard profile.provider.hasUserServer else { return true }
        guard let url = profile.baseURL?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else {
            return false
        }
        return Self.normalizedServer(url) == Self.normalizedServer(baseURL(for: profile.provider))
    }

    private func bindKey(for provider: AIProvider, to url: String?) {
        guard provider.hasUserServer else { return }
        let clean = url?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        keyBaseURLByProvider[provider.rawValue] = Self.normalizedServer(clean.isEmpty ? baseURL(for: provider) : clean)
    }

    /// Selects `replacement` everywhere the unavailable model is still picked for `provider`.
    public func replaceUnavailableModel(_ unavailable: String, with replacement: String, for provider: AIProvider) {
        if modelByProvider[provider.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) == unavailable {
            modelByProvider[provider.rawValue] = replacement
        }
        if fastTranslationModelByProvider[provider.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) == unavailable {
            fastTranslationModelByProvider[provider.rawValue] = replacement
        }
        if let idx = savedModels.firstIndex(where: { $0.id == activeSavedModelID && $0.provider == provider && $0.modelID == unavailable }) {
            savedModels[idx].modelID = replacement
        }
    }

    /// New installs start on `.auto`. Existing users keep their provider, except one that needs a key and has none.
    nonisolated static func initialProvider(
        stored: AIProvider?,
        alreadyMigrated: Bool,
        isKeyMissing: (AIProvider) -> Bool
    ) -> AIProvider {
        // Versions before `.auto` only stored the provider after a change; their implicit choice was Gemini.
        let current = stored ?? .gemini
        if stored != nil && alreadyMigrated { return current }
        return current.requiresAPIKey && isKeyMissing(current) ? .auto : current
    }

    public func recordActionUse(_ id: String) {
        actionUseCounts = ActionUsage.record(actionUseCounts, id: id)
    }

    public func clearActionUseCounts() {
        actionUseCounts = [:]
    }

    public func recordRecentLanguage(_ language: TranslationLanguage) {
        recentTranslationLanguages = SmartLanguageOrder.recordRecent(recentTranslationLanguages, used: language)
    }

    // MARK: - Pinned Languages
    public func isLanguagePinned(_ language: TranslationLanguage) -> Bool {
        pinnedTranslationLanguages.contains(language)
    }

    public func togglePinnedLanguage(_ language: TranslationLanguage) {
        var current = pinnedTranslationLanguages
        if let idx = current.firstIndex(of: language) {
            guard current.count > 1 else { return }
            current.remove(at: idx)
        } else {
            current.append(language)
        }
        pinnedTranslationLanguages = current
    }

    // MARK: - Service Customization
    public var orderedAllServices: [WritingAction] {
        var order = serviceOrder.filter { WritingAction.customizableServices.contains($0) }
        for action in WritingAction.customizableServices where !order.contains(action) {
            order.append(action)
        }
        return order
    }

    public var orderedEnabledServices: [WritingAction] {
        let enabled = orderedAllServices.filter { isServiceEnabled($0) }
        return enabled.isEmpty ? orderedAllServices : enabled
    }

    public func isServiceEnabled(_ action: WritingAction) -> Bool {
        !disabledServices.contains(action)
    }

    public func toggleServiceEnabled(_ action: WritingAction) {
        var current = disabledServices
        if let idx = current.firstIndex(of: action) {
            current.remove(at: idx)
            disabledServices = current
        } else {
            // Keep at least 1 service enabled
            guard orderedEnabledServices.count > 1 else { return }
            current.append(action)
            disabledServices = current
        }
    }

    public func moveService(_ action: WritingAction, offset: Int) {
        var order = orderedAllServices
        guard let idx = order.firstIndex(of: action) else { return }
        let target = idx + offset
        guard target >= 0 && target < order.count else { return }
        order.swapAt(idx, target)
        serviceOrder = order
    }

    public func displayTitle(for action: WritingAction) -> String {
        let custom = customServiceTitles[action.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return custom.isEmpty ? l10n.title(for: action) : custom
    }

    public func customPromptOverride(for action: WritingAction) -> String? {
        let custom = customServicePrompts[action.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return custom.isEmpty ? nil : custom
    }

    public func isServiceCustomized(_ action: WritingAction) -> Bool {
        let hasTitle = !(customServiceTitles[action.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasPrompt = !(customServicePrompts[action.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return hasTitle || hasPrompt
    }

    public func saveServiceCustomization(action: WritingAction, customTitle: String, customPrompt: String) {
        let cleanTitle = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPrompt = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanTitle.isEmpty {
            customServiceTitles.removeValue(forKey: action.rawValue)
        } else {
            customServiceTitles[action.rawValue] = cleanTitle
        }
        if cleanPrompt.isEmpty {
            customServicePrompts.removeValue(forKey: action.rawValue)
        } else {
            customServicePrompts[action.rawValue] = cleanPrompt
        }
    }

    public func resetServiceCustomization(for action: WritingAction) {
        customServiceTitles.removeValue(forKey: action.rawValue)
        customServicePrompts.removeValue(forKey: action.rawValue)
    }

    public var l10n: L10n { L10n(uiLanguage) }

    public func isBuiltInExtensionEnabled(_ id: BuiltInExtensionID) -> Bool {
        enabledBuiltInExtensions.contains(id)
    }

    public func setBuiltInExtension(_ id: BuiltInExtensionID, enabled: Bool) {
        var current = enabledBuiltInExtensions
        if enabled {
            if !current.contains(id) {
                current.append(id)
            }
        } else {
            current.removeAll { $0 == id }
        }
        enabledBuiltInExtensions = BuiltInExtensionID.allCases.filter { current.contains($0) }
    }

    public var activeDockActions: [WritingAction] {
        let valid = dockPinnedActions.filter { $0 != .askAI && $0 != .visionSearch }
        return valid.isEmpty ? WritingAction.dockActions : valid
    }

    public var activeDockExternalExtensions: [ExternalExtension] {
        externalExtensions.filter { $0.isEnabled && $0.showInDock }
    }

    public func addExternalExtension(_ ext: ExternalExtension) {
        externalExtensions.append(ext)
    }

    public func updateExternalExtension(_ ext: ExternalExtension) {
        if let idx = externalExtensions.firstIndex(where: { $0.id == ext.id }) {
            externalExtensions[idx] = ext
        }
    }

    public func removeExternalExtension(id: UUID) {
        externalExtensions.removeAll { $0.id == id }
    }

    public func importCustomGlossaryEntries(_ entries: [CustomGlossaryEntry]) {
        var merged = customGlossaries
        for entry in entries {
            let key = entry.term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty else { continue }
            if let idx = merged.firstIndex(where: { $0.term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key }) {
                merged[idx] = entry
            } else {
                merged.append(entry)
            }
        }
        customGlossaries = merged
    }

    public func clearCustomGlossaries() {
        customGlossaries = []
    }

    public var activeEnabledTranslationEngines: [TranslationEngine] {
        let enabledSet = Set(enabledTranslationEngines)
        let ordered = TranslationEngine.allCases.filter { enabledSet.contains($0) }
        return ordered.isEmpty ? TranslationEngine.allCases : ordered
    }

    public func isTranslationEngineEnabled(_ engine: TranslationEngine) -> Bool {
        activeEnabledTranslationEngines.contains(engine)
    }

    public func setTranslationEngine(_ engine: TranslationEngine, enabled: Bool) {
        var current = activeEnabledTranslationEngines
        if enabled {
            if !current.contains(engine) {
                current.append(engine)
            }
            let enabledSet = Set(current)
            enabledTranslationEngines = TranslationEngine.allCases.filter { enabledSet.contains($0) }
        } else {
            // Never allow disabling the last remaining translation service.
            guard current.count > 1 else { return }
            current.removeAll { $0 == engine }
            enabledTranslationEngines = current
            if translationEngine == engine, let fallback = current.first {
                translationEngine = fallback
            }
        }
    }

    public func selectDefaultTranslationEngine(_ engine: TranslationEngine) {
        if !isTranslationEngineEnabled(engine) {
            setTranslationEngine(engine, enabled: true)
        }
        translationEngine = engine
    }

    public var activeModel: String {
        resolvedModel(modelByProvider[selectedProvider.rawValue] ?? "", for: selectedProvider)
    }

    /// Text for menus and badges: a model id, or a localized name for the keyless provider.
    public var activeModelLabel: String {
        if let saved = activeSavedModel { return saved.name }
        return selectedProvider == .auto ? l10n.automaticFree : activeModel
    }

    private func resolvedModel(_ picked: String, for provider: AIProvider) -> String {
        ModelCatalogService.resolveModel(picked, for: provider, live: cachedModelsByProvider[provider.rawValue] ?? [])
    }

    public var rawModelDraftForSelectedProvider: String {
        modelByProvider[selectedProvider.rawValue] ?? ""
    }

    public func setActiveModel(_ model: String) {
        modelByProvider[selectedProvider.rawValue] = model
    }

    public var activeSavedModel: SavedModelProfile? {
        guard let id = activeSavedModelID else { return nil }
        return savedModels.first(where: { $0.id == id })
    }

    public func saveModelProfile(_ profile: SavedModelProfile, apiKey: String) {
        if let idx = savedModels.firstIndex(where: { $0.id == profile.id }) {
            savedModels[idx] = profile
        } else {
            savedModels.append(profile)
        }
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanKey.isEmpty {
            let profileSaved = KeychainStore.saveProfileKey(cleanKey, id: profile.id)
            let providerSaved = KeychainStore.saveKey(cleanKey, for: profile.provider)
            bindKey(for: profile.provider, to: profile.baseURL)
            if !profileSaved || !providerSaved {
                keyStorageWarning = "Keychain was unavailable; the key is kept in memory for this session only."
            } else {
                keyStorageWarning = nil
            }
        }
        activeSavedModelID = profile.id
        selectedProvider = profile.provider
        modelByProvider[profile.provider.rawValue] = profile.isAutoFree ? "" : profile.modelID
        if let customURL = profile.baseURL?.trimmingCharacters(in: .whitespacesAndNewlines), !customURL.isEmpty {
            if profile.provider == .ollama {
                ollamaBaseURL = customURL
            } else if profile.provider == .custom {
                customBaseURL = customURL
            }
        }
        keyVersion += 1
    }

    public func activateSavedModel(_ profile: SavedModelProfile) {
        activeSavedModelID = profile.id
        selectedProvider = profile.provider
        modelByProvider[profile.provider.rawValue] = profile.isAutoFree ? "" : profile.modelID
        if let customURL = profile.baseURL?.trimmingCharacters(in: .whitespacesAndNewlines), !customURL.isEmpty {
            if profile.provider == .ollama {
                ollamaBaseURL = customURL
            } else if profile.provider == .custom {
                customBaseURL = customURL
            }
        }
        keyVersion += 1
    }

    public func deleteSavedModel(id: UUID) {
        savedModels.removeAll { $0.id == id }
        KeychainStore.deleteProfileKey(id: id)
        if activeSavedModelID == id {
            activeSavedModelID = nil
        }
        keyVersion += 1
    }

    public var resolvedPrimaryRGB: RGBColor {
        accentTheme == .custom ? customAccentRGB : accentTheme.primaryRGB
    }

    public var resolvedSecondaryRGB: RGBColor {
        guard accentTheme == .custom else { return accentTheme.secondaryRGB }
        let p = customAccentRGB
        // Harmonious subtle shift for custom secondary gradient stop
        return RGBColor(
            r: min(1.0, max(0.0, p.r * 0.72 + 0.22)),
            g: min(1.0, max(0.0, p.g * 0.78 + 0.08)),
            b: min(1.0, max(0.0, p.b * 0.90 + 0.14))
        )
    }

    public func fastTranslationModel(for provider: AIProvider) -> String {
        let override = fastTranslationModelByProvider[provider.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let target = override.isEmpty ? (modelByProvider[provider.rawValue] ?? "") : override
        return resolvedModel(target, for: provider)
    }

    public func setFastTranslationModel(_ model: String, for provider: AIProvider) {
        fastTranslationModelByProvider[provider.rawValue] = model
    }

    public var activeBaseURL: String {
        baseURL(for: selectedProvider)
    }

    public func baseURL(for provider: AIProvider) -> String {
        if provider == .ollama {
            let trimmed = ollamaBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? provider.defaultBaseURL : trimmed
        }
        if provider == .custom {
            let trimmed = customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? provider.defaultBaseURL : trimmed
        }
        return provider.defaultBaseURL
    }

    public func availableModels(for provider: AIProvider) -> [ModelInfo] {
        let catalog = ModelCatalogStore.shared.current
        let cached = (cachedModelsByProvider[provider.rawValue] ?? []).filter { !catalog.isRetired($0.id, provider: provider) }
        if !cached.isEmpty { return cached }
        return provider.suggestedModels.map { ModelInfo(id: $0, displayName: $0) }
    }

    public func hasLiveModels(for provider: AIProvider) -> Bool {
        guard let cached = cachedModelsByProvider[provider.rawValue] else { return false }
        return !cached.isEmpty
    }

    public func updateCachedModels(_ models: [ModelInfo], for provider: AIProvider) {
        guard !models.isEmpty else { return }
        cachedModelsByProvider[provider.rawValue] = models
        modelsLastUpdatedByProvider[provider.rawValue] = Date()
    }

    public func shouldAutoRefreshModels(for provider: AIProvider) -> Bool {
        let hasCreds = provider.allowsUnauthenticatedModelList || !apiKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasCreds else { return false }
        guard let last = modelsLastUpdatedByProvider[provider.rawValue] else { return true }
        return Date().timeIntervalSince(last) > 6 * 3600
    }

    public func apiKey(for provider: AIProvider) -> String {
        isKeyForCurrentServer(provider) ? KeychainStore.loadKey(for: provider) : ""
    }

    public var activeAPIKey: String {
        if let id = activeSavedModelID,
           let profile = savedModels.first(where: { $0.id == id }),
           profile.provider == selectedProvider,
           isProfileForCurrentServer(profile) {
            let pKey = KeychainStore.loadProfileKey(id: id)
            if !pKey.isEmpty { return pKey }
        }
        return apiKey(for: selectedProvider)
    }

    public var hasConfiguredActiveKey: Bool {
        guard selectedProvider.requiresAPIKey else { return true }
        if let profile = activeSavedModel, profile.provider == selectedProvider,
           cachedKeyPresence("profile.\(profile.id.uuidString)", load: { KeychainStore.loadProfileKey(id: profile.id) }) {
            return true
        }
        return hasKey(for: selectedProvider)
    }

    public func hasKey(for provider: AIProvider) -> Bool {
        isKeyForCurrentServer(provider) && cachedKeyPresence(provider.rawValue) { KeychainStore.loadKey(for: provider) }
    }

    private struct KeyPresence {
        let isPresent: Bool
        let version: Int
        let checkedAt: Date
    }

    /// Views ask for key presence on every render, and a Keychain read each time makes scrolling and typing lag.
    /// "Missing" expires quickly because the Keychain can be locked right after login.
    private var keyPresence: [String: KeyPresence] = [:]

    private func cachedKeyPresence(_ account: String, load: () -> String) -> Bool {
        if let cached = keyPresence[account], cached.version == keyVersion,
           cached.isPresent || Date().timeIntervalSince(cached.checkedAt) < 5 {
            return cached.isPresent
        }
        let isPresent = !load().isEmpty
        keyPresence[account] = KeyPresence(isPresent: isPresent, version: keyVersion, checkedAt: Date())
        return isPresent
    }

    /// Stores a signed-in or pasted key and makes its provider the active one.
    /// - Parameter baseURL: the server the key was tested with, for providers with a user-chosen server.
    public func useKey(_ key: String, for provider: AIProvider, baseURL: String? = nil) {
        setAPIKey(key, for: provider)
        bindKey(for: provider, to: baseURL)
        // A saved profile has its own key, which would win over the new one.
        activeSavedModelID = nil
        selectedProvider = provider
    }

    /// Deletes the OpenRouter key, including copies kept by saved models.
    public func signOutOfOpenRouter() {
        let key = apiKey(for: .openrouter)
        var removedProfileIDs: Set<UUID> = []
        for profile in savedModels where profile.provider == .openrouter {
            if profile.keyFromSignIn || (!key.isEmpty && KeychainStore.loadProfileKey(id: profile.id) == key) {
                KeychainStore.deleteProfileKey(id: profile.id)
                if profile.keyFromSignIn {
                    removedProfileIDs.insert(profile.id)
                }
            }
        }
        if !removedProfileIDs.isEmpty {
            savedModels.removeAll { removedProfileIDs.contains($0.id) }
            if let activeID = activeSavedModelID, removedProfileIDs.contains(activeID) {
                activeSavedModelID = nil
            }
        }
        setAPIKey("", for: .openrouter)
        keyVersion += 1
        if selectedProvider == .openrouter && !hasConfiguredActiveKey {
            activeSavedModelID = nil
            selectedProvider = .auto
        }
    }

    public func setAPIKey(_ key: String, for provider: AIProvider) {
        let oldKey = KeychainStore.loadKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            KeychainStore.deleteKey(for: provider)
            keyBaseURLByProvider.removeValue(forKey: provider.rawValue)
            keyStorageWarning = nil
        } else if KeychainStore.saveKey(key, for: provider) {
            keyStorageWarning = nil
        } else {
            keyStorageWarning = "Keychain was unavailable; the key is kept in memory for this session only."
        }
        if !trimmed.isEmpty { bindKey(for: provider, to: nil) }
        if oldKey != trimmed {
            keyVersion += 1
        }
    }

    public func resetHotKeysToDefault() {
        quickPanelHotKey = .defaultQuickPanel
        captureHotKey = .defaultScreenCapture
    }

    private static var defaultCustomPrompts: [CustomPrompt] {
        [
            CustomPrompt(
                title: "نقاط رئيسية",
                symbolName: "list.bullet",
                instruction: "حوّل النص التالي إلى نقاط رئيسية واضحة ومرتّبة بنفس لغة النص."
            ),
            CustomPrompt(
                title: "تبسيط الشرح",
                symbolName: "lightbulb",
                instruction: "اشرح هذا النص أو المفهوم بأسلوب مبسّط وواضح مع مثال سريع إن أمكن."
            )
        ]
    }

    private static func migrateLegacyDefaultsIfNeeded(into defaults: UserDefaults) {
        let migratedFlag = "rital.migratedLegacy"
        guard defaults.object(forKey: migratedFlag) == nil else {
            return
        }
        var copiedAny = false
        for suite in ["com.dabtai.macos", "com.auraai.macos"] {
            guard let legacy = UserDefaults(suiteName: suite) else { continue }
            let legacyDict = legacy.dictionaryRepresentation()
            for (key, value) in legacyDict where key.hasPrefix("aura.") {
                if defaults.object(forKey: key) == nil {
                    defaults.set(value, forKey: key)
                    copiedAny = true
                }
            }
        }
        if copiedAny {
            defaults.set(true, forKey: migratedFlag)
        }
    }

    private static func saveCodable<T: Encodable>(_ value: T, key: String, defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func loadCodable<T: Decodable>(_ type: T.Type, key: String, defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
