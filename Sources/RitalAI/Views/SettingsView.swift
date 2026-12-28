import AppKit
import RitalAICore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
public final class SettingsViewModel: ObservableObject {
    @Published public var apiKeyDraft: String = ""
    @Published public var isTesting = false
    @Published public var testStatusMessage: String?
    @Published public var testStatusIsError = false
    @Published public var testErrorDetails: String?
    @Published public var showTestErrorDetails = false
    @Published public var pastedKeyDraft: String = ""
    @Published public var showAdvanced = false
    /// The provider the test status belongs to.
    public var testedProvider: AIProvider?
    @Published public var newPromptTitle = ""
    @Published public var newPromptInstruction = ""
    @Published public var editingService: WritingAction? = nil
    @Published public var editServiceTitleDraft: String = ""
    @Published public var editServicePromptDraft: String = ""

    @Published public var modelSearchQuery: String = ""
    @Published public var modelInputDraft: String = ""
    @Published public var showModelDropdown: Bool = false
    @Published public var lastTestedSuccess: Bool = false
    @Published public var lastTestedResolvedModel: String = ""
    @Published public var saveModelNicknameDraft: String = ""
    @Published public var editingSavedModelID: UUID? = nil
    @Published public var editModelNameDraft: String = ""
    @Published public var editModelIDDraft: String = ""
    @Published public var editModelKeyDraft: String = ""
    @Published public var editModelBaseURLDraft: String = ""
    @Published public var isRefreshingModels: Bool = false
    @Published public var modelRefreshError: String?
    @Published public var selectedTab: Int = 0
    @Published public var hoveredTab: Int? = nil

    @Published public var newExtName: String = ""
    @Published public var newExtEndpoint: String = ""
    @Published public var newExtSymbol: String = "puzzlepiece.extension"
    @Published public var newExtKind: ExternalExtension.Kind = .urlTemplate
    @Published public var newExtJsonPath: String = ""
    @Published public var newGlossaryTerm: String = ""
    @Published public var newGlossaryDef: String = ""
    @Published public var extensionNotice: String?

    public let quickPanelHotKeyVM = HotKeyRecorderViewModel()
    public let captureHotKeyVM = HotKeyRecorderViewModel()
    public let aiService = AIService()
    public var isSyncingModelDraft: Bool = false
    public var refreshModelsTask: Task<Void, Never>?
    public var testConnectionTask: Task<Void, Never>?
    public var keyDebounceTask: Task<Void, Never>?

    public init() {}
}

public struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var permissions: PermissionsManager
    @ObservedObject var updater: AppUpdaterManager
    @ObservedObject var vm: SettingsViewModel
    let onHotKeysChanged: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var settingsNS
    @State private var tabTransitionForward = true
    @State private var lastObservedTab = 0

    private var l10n: L10n { settings.l10n }
    private var isRTL: Bool { settings.uiLanguage == .arabic }
    private var themePrimary: Color { settings.readableAccent(for: colorScheme) }
    private var themeSecondary: Color { settings.readableSecondaryAccent(for: colorScheme) }
    private var prominentButtonTint: Color {
        if settings.accentTheme == .pureWhite && colorScheme == .dark {
            return Color(red: 0.72, green: 0.77, blue: 0.85)
        }
        return themePrimary
    }

    public init(
        settings: SettingsStore,
        permissions: PermissionsManager,
        updater: AppUpdaterManager,
        vm: SettingsViewModel,
        onHotKeysChanged: @escaping () -> Void
    ) {
        self.settings = settings
        self.permissions = permissions
        self.updater = updater
        self.vm = vm
        self.onHotKeysChanged = onHotKeysChanged
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        HStack(spacing: 0) {
            sidebarView
                .frame(width: 220)

            Rectangle()
                .fill(isDark ? Color.white.opacity(0.08) : Color.primary.opacity(0.10))
                .frame(width: 1)

            detailPaneView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 720, idealWidth: 780, maxWidth: .infinity, minHeight: 540, idealHeight: 600, maxHeight: .infinity)
        .background(
            ZStack {
                VisualEffectView(material: .underWindowBackground, blendingMode: .behindWindow)
                (isDark
                    ? Color(red: 0.048, green: 0.058, blue: 0.086).opacity(0.88)
                    : Color(red: 0.968, green: 0.974, blue: 0.986).opacity(0.86))
            }
        )
        .tint(prominentButtonTint)
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .onAppear {
            lastObservedTab = vm.selectedTab
            vm.isSyncingModelDraft = true
            if vm.apiKeyDraft.isEmpty {
                vm.apiKeyDraft = settings.activeAPIKey
            }
            vm.modelInputDraft = settings.rawModelDraftForSelectedProvider
            vm.isSyncingModelDraft = false
            permissions.refresh()
            if vm.selectedTab == 3 {
                permissions.startPolling()
            }
            if settings.shouldAutoRefreshModels(for: settings.selectedProvider) {
                refreshModels(silent: true)
            }
        }
        .onChange(of: settings.selectedProvider) { _, newProvider in
            vm.refreshModelsTask?.cancel()
            vm.isRefreshingModels = false
            vm.isSyncingModelDraft = true
            vm.apiKeyDraft = settings.apiKey(for: newProvider)
            vm.modelInputDraft = settings.rawModelDraftForSelectedProvider
            vm.isSyncingModelDraft = false
            vm.showModelDropdown = false
            // Saving a tested key selects its provider: keep that result on screen.
            if vm.testedProvider != newProvider {
                vm.cancelTest()
                vm.testedProvider = nil
                vm.lastTestedSuccess = false
                vm.testStatusMessage = nil
                vm.testErrorDetails = nil
                vm.showTestErrorDetails = false
            }
            vm.modelRefreshError = nil
            vm.modelSearchQuery = ""
            if settings.shouldAutoRefreshModels(for: newProvider) {
                refreshModels(silent: true)
            }
        }
        .onChange(of: vm.selectedTab) { _, newTab in
            tabTransitionForward = newTab >= lastObservedTab
            lastObservedTab = newTab
            if newTab == 3 {
                permissions.refresh()
                permissions.startPolling()
            } else {
                permissions.stopPolling()
            }
        }
        .onDisappear {
            permissions.stopPolling()
        }
    }

    // MARK: - Frosted Sidebar
    private var sidebarView: some View {
        let isDark = colorScheme == .dark
        return ZStack {
            VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
            (isDark
                ? Color(red: 0.036, green: 0.044, blue: 0.068).opacity(0.86)
                : Color(red: 0.942, green: 0.952, blue: 0.974).opacity(0.82))

            VStack(alignment: .leading, spacing: 10) {
                // Brand header clears top-left traffic lights in LTR; stays balanced in RTL
                HStack(spacing: 10) {
                    AuraOrbLogo(size: 32, accentTheme: settings.accentTheme, primaryColorOverride: themePrimary)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("RitalAI")
                            .font(.system(size: 15, weight: .bold))
                        Text(isRTL ? "تطبيق macOS أصلي" : "macOS Native")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.top, isRTL ? 28 : 40)
                .padding(.horizontal, 14)

                VStack(spacing: 4) {
                    sidebarRow(
                        tab: 0,
                        title: l10n.tabAPI,
                        icon: "cpu",
                        colors: [Color(red: 0.31, green: 0.44, blue: 0.98), Color(red: 0.22, green: 0.32, blue: 0.88)]
                    )
                    sidebarRow(
                        tab: 1,
                        title: l10n.tabShortcuts,
                        icon: "globe",
                        colors: [Color(red: 0.08, green: 0.68, blue: 0.86), Color(red: 0.06, green: 0.50, blue: 0.78)]
                    )
                    sidebarRow(
                        tab: 2,
                        title: l10n.tabCustomPrompts,
                        icon: "sparkles.rectangle.stack",
                        colors: [Color(red: 0.58, green: 0.34, blue: 0.96), Color(red: 0.46, green: 0.22, blue: 0.84)]
                    )
                    sidebarRow(
                        tab: 3,
                        title: l10n.tabPermissions,
                        icon: "lock.shield.fill",
                        colors: [
                            permissions.accessibilityGranted && permissions.screenRecordingGranted ? Color(red: 0.10, green: 0.74, blue: 0.48) : Color(red: 0.98, green: 0.56, blue: 0.12),
                            permissions.accessibilityGranted && permissions.screenRecordingGranted ? Color(red: 0.06, green: 0.58, blue: 0.42) : Color(red: 0.92, green: 0.38, blue: 0.12)
                        ]
                    )
                    sidebarRow(
                        tab: 4,
                        title: l10n.tabAppearance,
                        icon: "paintpalette.fill",
                        colors: [themePrimary, themeSecondary]
                    )
                    sidebarRow(
                        tab: 5,
                        title: l10n.tabExtensions,
                        icon: "puzzlepiece.extension.fill",
                        colors: [Color(red: 0.08, green: 0.72, blue: 0.56), Color(red: 0.04, green: 0.54, blue: 0.44)]
                    )
                }
                .padding(.horizontal, 10)

                Spacer()

                // Compact live status badge
                HStack(spacing: 8) {
                    TranslationEngineIconView(engine: settings.translationEngine, size: 19, accentTheme: settings.accentTheme)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(l10n.shortTitle(for: settings.translationEngine))
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                        Text(settings.activeModelLabel)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(isDark ? Color(red: 0.072, green: 0.084, blue: 0.120).opacity(0.88) : Color.primary.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(isDark ? Color.white.opacity(0.11) : Color.primary.opacity(0.14), lineWidth: 0.75))
                .padding(.horizontal, 12)
                .padding(.bottom, 14)
            }
        }
    }

    private func sidebarRow(tab: Int, title: String, icon: String, colors: [Color]) -> some View {
        let isSelected = vm.selectedTab == tab
        let isHovered = vm.hoveredTab == tab
        let isDark = colorScheme == .dark

        return Button {
            guard vm.selectedTab != tab else { return }
            tabTransitionForward = tab > vm.selectedTab
            withAnimation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion)) {
                vm.selectedTab = tab
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 24, height: 24)
                        .shadow(color: isSelected ? themePrimary.opacity(0.32) : Color.black.opacity(0.10), radius: 3, y: 1)
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(Color.primary.opacity(isSelected ? 1.0 : 0.84))
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(themePrimary.opacity(isDark ? 0.18 : 0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(themePrimary.opacity(isDark ? 0.38 : 0.32), lineWidth: 0.9)
                        )
                        .morphMatchedGeometry(id: "sidebarPill", in: settingsNS, reduceMotion: reduceMotion)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                vm.hoveredTab = tab
            } else if vm.hoveredTab == tab {
                vm.hoveredTab = nil
            }
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Detail Content Area
    private var detailPaneView: some View {
        VStack(spacing: 0) {
            // Page Header: clear top-left macOS traffic lights when detail pane is on the left (RTL)
            VStack(alignment: .leading, spacing: 3) {
                Text(currentPageTitle)
                    .font(.system(size: 20, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text(l10n.settingsSubtitle(for: vm.selectedTab))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, isRTL ? 40 : 28)
            .padding(.horizontal, 24)
            .padding(.bottom, 14)

            Rectangle()
                .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.primary.opacity(0.09))
                .frame(height: 1)

            ScrollView {
                Group {
                    switch vm.selectedTab {
                    case 0: apiPage
                    case 1: shortcutsPage
                    case 2: customPromptsPage
                    case 3: permissionsPage
                    case 4: appearancePage
                    case 5: extensionsPage
                    default: apiPage
                    }
                }
                .padding(20)
                .id(vm.selectedTab)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .opacity.combined(with: .offset(y: tabTransitionForward ? 10 : -10)),
                            removal: .opacity.combined(with: .offset(y: tabTransitionForward ? -8 : 8))
                        )
                )
            }
            .clipped()
            .animation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion), value: vm.selectedTab)
        }
    }

    private var currentPageTitle: String {
        switch vm.selectedTab {
        case 0: return l10n.tabAPI
        case 1: return l10n.tabShortcuts
        case 2: return l10n.tabCustomPrompts
        case 3: return l10n.tabPermissions
        case 4: return l10n.tabAppearance
        case 5: return l10n.tabExtensions
        default: return l10n.tabAPI
        }
    }

    // MARK: - Page 0: API & Models
    private var apiPage: some View {
        ProviderAPISettingsView(
            settings: settings,
            vm: vm,
            onRefreshModels: { refreshModels(silent: $0) },
            onRunTest: { vm.testSelectedProvider(settings: settings) }
        )
    }

    // MARK: - Page 1: Shortcuts, Auto-Popup & Translation Services
    private var shortcutsPage: some View {
        VStack(spacing: 10) {
            // Hero Card: Auto-Popup on Text Selection + Radial Menu Size
            LuxurySettingsCard(title: l10n.interactionSectionTitle, icon: "text.cursor", iconColor: themePrimary) {
                LuxuryToggleRow(
                    title: l10n.autoPopupOnSelectionLabel,
                    subtitle: l10n.autoPopupOnSelectionDesc,
                    isOn: $settings.autoPopupOnTextSelection
                )
            }

            LuxurySettingsCard(title: l10n.bubbleSectionTitle, icon: "sparkles", iconColor: themeSecondary) {
                LuxuryToggleRow(title: l10n.showFloatingBubble, isOn: $settings.showFloatingBubble)
                Divider().opacity(0.4)
                LuxuryToggleRow(title: l10n.dragToSelectLabel, isOn: $settings.dragBubbleToSelectText)
                Divider().opacity(0.4)
                LuxuryToggleRow(title: l10n.translateOnDropLabel, isOn: $settings.translateOnDrop)
                Divider().opacity(0.4)
                HStack {
                    Text(l10n.bubbleOpacityLabel)
                        .font(.system(size: 12.5, weight: .medium))
                    Slider(value: $settings.uiOpacity, in: 0.5...1.0, step: 0.05)
                    Text("\(Int((settings.uiOpacity * 100).rounded()))%")
                        .monospacedDigit()
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 40)
                }
            }

            LuxurySettingsCard(title: isRTL ? "اختصارات لوحة المفاتيح" : "Keyboard Shortcuts", icon: "command", iconColor: Color.blue) {
                let duplicateHotKeys = settings.quickPanelHotKey == settings.captureHotKey

                HStack {
                    Text(l10n.quickPanelShortcutLabel)
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    HotKeyRecorderView(
                        spec: Binding(
                            get: { settings.quickPanelHotKey },
                            set: {
                                settings.quickPanelHotKey = $0
                                onHotKeysChanged()
                            }
                        ),
                        l10n: l10n,
                        vm: vm.quickPanelHotKeyVM,
                        accessibilityTitle: l10n.quickPanelShortcutLabel
                    )
                }
                Divider().opacity(0.4)
                HStack {
                    Text(l10n.captureShortcutLabel)
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    HotKeyRecorderView(
                        spec: Binding(
                            get: { settings.captureHotKey },
                            set: {
                                settings.captureHotKey = $0
                                onHotKeysChanged()
                            }
                        ),
                        l10n: l10n,
                        vm: vm.captureHotKeyVM,
                        accessibilityTitle: l10n.captureShortcutLabel
                    )
                }
                if duplicateHotKeys {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                        Text(
                            isRTL
                                ? "الاختصاران متطابقان — اختر اختصاراً مختلفاً لكل إجراء"
                                : "Both shortcuts match — choose a different shortcut for each action"
                        )
                        .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.orange)
                }
                HStack {
                    Spacer()
                    Button(l10n.resetDefaults) {
                        vm.quickPanelHotKeyVM.registrationConflict = false
                        vm.quickPanelHotKeyVM.conflictDisplayString = nil
                        vm.captureHotKeyVM.registrationConflict = false
                        vm.captureHotKeyVM.conflictDisplayString = nil
                        settings.resetHotKeysToDefault()
                        onHotKeysChanged()
                    }
                    .buttonStyle(LiftedSecondaryButtonStyle(accent: themePrimary, reduceMotion: reduceMotion))
                }
            }

            LuxurySettingsCard(title: l10n.translationServicesSection, icon: "globe", iconColor: Color.cyan) {
                HStack {
                    Text(l10n.defaultTranslateLabel)
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Picker("", selection: $settings.defaultTranslateTarget) {
                        ForEach(TranslationLanguage.allCases) { lang in
                            Text(l10n.title(for: lang)).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }

                Divider().opacity(0.4)

                ForEach(TranslationEngine.allCases) { engine in
                    let isEnabled = settings.isTranslationEngineEnabled(engine)
                    let isDefault = settings.translationEngine == engine
                    HStack(spacing: 10) {
                        TranslationEngineIconView(engine: engine, size: 24, accentTheme: settings.accentTheme)
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(l10n.title(for: engine))
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(l10n.subtitle(for: engine, activeModel: settings.activeModelLabel))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if isDefault {
                            Text(l10n.defaultBadge)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(themePrimary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(themePrimary.opacity(0.16)))
                        } else {
                            Button(l10n.setAsDefault) {
                                settings.selectDefaultTranslationEngine(engine)
                            }
                            .buttonStyle(LiftedSecondaryButtonStyle(accent: themePrimary, reduceMotion: reduceMotion))
                        }
                        Toggle(
                            isOn: Binding(
                                get: { settings.isTranslationEngineEnabled(engine) },
                                set: { settings.setTranslationEngine(engine, enabled: $0) }
                            )
                        ) {
                            EmptyView()
                        }
                        .accessibilityLabel(l10n.title(for: engine))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .disabled(isEnabled && settings.activeEnabledTranslationEngines.count <= 1)
                    }
                    .padding(.vertical, 2)
                }

                if settings.isTranslationEngineEnabled(.libreTranslate) {
                    TextField(l10n.libreTranslateURLLabel, text: $settings.libreTranslateURL)
                        .textFieldStyle(.roundedBorder)
                }
            }

            LuxurySettingsCard(title: l10n.systemSectionTitle, icon: "power.circle.fill", iconColor: Color.green) {
                Toggle(
                    isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { next in
                            let applied = LaunchAtLoginService.setEnabled(next)
                            settings.launchAtLogin = applied
                        }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.launchAtLoginTitle)
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(l10n.launchAtLoginDesc)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
    }

    // MARK: - Page 2: Services Customization & Custom Prompts
    private var customPromptsPage: some View {
        VStack(spacing: 10) {
            servicesCustomizationCard

            LuxurySettingsCard(title: l10n.tabCustomPrompts, icon: "sparkles.rectangle.stack", iconColor: Color.purple) {
                if settings.customPrompts.isEmpty {
                    Text(settings.uiLanguage == .arabic ? "لا توجد أوامر مخصّصة بعد — أضف أمراً بالأسفل." : "No custom prompts yet — add one below.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 12)
                } else {
                    ForEach(settings.customPrompts) { prompt in
                        HStack(spacing: 10) {
                            Image(systemName: prompt.symbolName)
                                .foregroundStyle(.purple)
                                .frame(width: 24, height: 24)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.purple.opacity(0.14)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(prompt.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(prompt.instruction)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                settings.customPrompts.removeAll { $0.id == prompt.id }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red.opacity(0.85))
                            }
                            .buttonStyle(.borderless)
                            .help(l10n.delete)
                            .accessibilityLabel("\(l10n.delete) \(prompt.title)")
                        }
                        .padding(.vertical, 3)
                    }
                }
            }

            LuxurySettingsCard(title: l10n.add, icon: "plus.circle.fill", iconColor: themePrimary) {
                TextField(l10n.promptTitlePlaceholder, text: $vm.newPromptTitle)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 8) {
                    TextField(l10n.promptInstructionPlaceholder, text: $vm.newPromptInstruction)
                        .textFieldStyle(.roundedBorder)
                    Button(l10n.add) {
                        let t = vm.newPromptTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        let i = vm.newPromptInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty, !i.isEmpty else { return }
                        settings.customPrompts.append(CustomPrompt(title: t, instruction: i))
                        vm.newPromptTitle = ""
                        vm.newPromptInstruction = ""
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private var servicesCustomizationCard: some View {
        let ordered = settings.orderedAllServices
        return LuxurySettingsCard(title: l10n.servicesSectionTitle, icon: "slider.horizontal.3", iconColor: themePrimary) {
            Text(l10n.servicesSectionSubtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            ForEach(Array(ordered.enumerated()), id: \.element.id) { idx, action in
                serviceCustomizationRow(action, index: idx, totalCount: ordered.count)
            }

            Divider().opacity(0.4)

            HStack(spacing: 10) {
                Text(l10n.useCountsHint)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(l10n.clearUseCounts) {
                    settings.clearActionUseCounts()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(settings.actionUseCounts.isEmpty)
            }
        }
    }

    private func serviceCustomizationRow(_ action: WritingAction, index: Int, totalCount: Int) -> some View {
        let isEnabled = settings.isServiceEnabled(action)
        let isCustomized = settings.isServiceCustomized(action)
        let isEditing = vm.editingService == action

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ExpressiveServiceIconView(action: action, size: 13.5, color: isEnabled ? themePrimary : .secondary)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(settings.displayTitle(for: action))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
                        if isCustomized {
                            Text(l10n.customizedBadge)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(themePrimary)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(themePrimary.opacity(0.14)))
                        }
                    }
                    if let overridePrompt = settings.customPromptOverride(for: action) {
                        Text(overridePrompt)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Button {
                    withAnimation(AuraMotion.morph(AuraMotion.snappy, reduceMotion: reduceMotion)) { settings.moveService(action, offset: -1) }
                } label: {
                    Image(systemName: "chevron.up").font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(.borderless)
                .disabled(index == 0)
                .help(l10n.moveUp)
                .accessibilityLabel(l10n.moveUp)

                Button {
                    withAnimation(AuraMotion.morph(AuraMotion.snappy, reduceMotion: reduceMotion)) { settings.moveService(action, offset: 1) }
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(.borderless)
                .disabled(index == totalCount - 1)
                .help(l10n.moveDown)
                .accessibilityLabel(l10n.moveDown)

                Button {
                    withAnimation(AuraMotion.morph(AuraMotion.expand, reduceMotion: reduceMotion)) {
                        if isEditing {
                            vm.editingService = nil
                        } else {
                            vm.editingService = action
                            vm.editServiceTitleDraft = settings.customServiceTitles[action.rawValue] ?? ""
                            vm.editServicePromptDraft = settings.customServicePrompts[action.rawValue] ?? ""
                        }
                    }
                } label: {
                    Image(systemName: isEditing ? "xmark.circle.fill" : "pencil")
                        .font(.system(size: 12))
                        .foregroundStyle(isEditing ? Color.secondary : themePrimary)
                        .contentTransition(reduceMotion ? ContentTransition.identity : .symbolEffect(.replace))
                }
                .buttonStyle(.borderless)
                .help(l10n.editService)
                .accessibilityLabel(isEditing ? l10n.cancel : l10n.editService)

                Toggle(
                    isOn: Binding(
                        get: { settings.isServiceEnabled(action) },
                        set: { _ in settings.toggleServiceEnabled(action) }
                    )
                ) {
                    EmptyView()
                }
                .accessibilityLabel(settings.displayTitle(for: action))
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(isEnabled && settings.orderedEnabledServices.count <= 1)
            }

            if isEditing {
                VStack(alignment: .leading, spacing: 6) {
                    TextField(l10n.serviceNamePlaceholder, text: $vm.editServiceTitleDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))
                    TextField(l10n.servicePromptPlaceholder, text: $vm.editServicePromptDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))
                    HStack(spacing: 8) {
                        Button(l10n.saveChanges) {
                            settings.saveServiceCustomization(
                                action: action,
                                customTitle: vm.editServiceTitleDraft,
                                customPrompt: vm.editServicePromptDraft
                            )
                            vm.editingService = nil
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button(l10n.resetDefault) {
                            settings.resetServiceCustomization(for: action)
                            vm.editServiceTitleDraft = ""
                            vm.editServicePromptDraft = ""
                            vm.editingService = nil
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Spacer()
                    }
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
                .clipped()
                .geometryGroup()
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 3)
    }

    // MARK: - Page 3: Permissions, Language & Auto-Updates
    private var permissionsPage: some View {
        VStack(spacing: 10) {
            updatesCard

            LuxurySettingsCard(title: l10n.uiLanguageLabel, icon: "globe", iconColor: themePrimary) {
                Picker("", selection: $settings.uiLanguage) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel(l10n.uiLanguageLabel)
            }

            LuxurySettingsCard(title: l10n.accessibilityTitle, icon: "hand.raised.fill", iconColor: permissions.accessibilityGranted ? .green : .orange) {
                permissionCardBody(
                    description: l10n.accessibilityDesc,
                    hint: l10n.accessibilityRegrantHint,
                    granted: permissions.accessibilityGranted,
                    onGrant: { permissions.requestAccessibility() },
                    onOpenSettings: { permissions.openAccessibilitySettings() }
                )
            }

            LuxurySettingsCard(title: l10n.screenRecordingTitle, icon: "record.circle", iconColor: permissions.screenRecordingGranted ? .green : .orange) {
                permissionCardBody(
                    description: l10n.screenRecordingDesc,
                    hint: l10n.screenRecordingRestartHint,
                    granted: permissions.screenRecordingGranted,
                    onGrant: { permissions.requestScreenRecording() },
                    onOpenSettings: { permissions.openScreenRecordingSettings() }
                )
            }

            LuxurySettingsCard {
                HStack(spacing: 8) {
                    Button(l10n.refreshStatus) { permissions.refresh() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(l10n.revealInFinder) { permissions.revealAppInFinder() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Spacer()
                    Button(l10n.restartApp) { permissions.relaunchApp() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                Text(Bundle.main.bundlePath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private var updatesCard: some View {
        LuxurySettingsCard(title: l10n.updatesSectionTitle, icon: "arrow.triangle.2.circlepath.circle.fill", iconColor: Color.cyan) {
            HStack {
                Text(l10n.currentVersionLabel(updater.currentVersion))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    updater.checkForUpdates(silent: false)
                } label: {
                    if case .checking = updater.status {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.small)
                            Text(l10n.checkingUpdates)
                        }
                    } else {
                        Text(l10n.checkForUpdates)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(updater.status == .checking || updater.status == .installing)
            }

            Toggle(l10n.autoCheckUpdatesLabel, isOn: $settings.autoCheckUpdates)
                .toggleStyle(.switch)
                .controlSize(.small)

            updateStatusBanner
        }
    }

    @ViewBuilder
    private var updateStatusBanner: some View {
        switch updater.status {
        case .idle, .checking:
            EmptyView()
        case .upToDate:
            Text(l10n.upToDateStatus)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.green)
        case .available(let release):
            VStack(alignment: .leading, spacing: 6) {
                Text(l10n.updateAvailableTitle(release.version))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(themePrimary)
                if !release.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(String(release.body.prefix(180)))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                HStack(spacing: 8) {
                    Button(l10n.downloadAndInstall) {
                        updater.downloadAndInstall(release)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button(l10n.openReleasePage) {
                        updater.openReleasePage(release)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(themePrimary.opacity(0.10)))
        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(l10n.downloadingUpdate)
                        .font(.system(size: 11.5))
                    Spacer()
                    Text("\(Int(progress * 100))%")
                        .font(.system(size: 11, weight: .bold))
                        .monospacedDigit()
                }
                ProgressView(value: progress)
            }
        case .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(l10n.installingUpdate)
                    .font(.system(size: 11.5))
            }
        case .error(let message):
            HStack {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                Spacer()
                Button(l10n.openReleasePage) {
                    updater.openReleasePage()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func permissionCardBody(
        description: String,
        hint: String,
        granted: Bool,
        onGrant: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(description)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(granted ? l10n.granted : l10n.notGranted)
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill((granted ? Color.green : Color.orange).opacity(0.18)))
                    .foregroundStyle(granted ? .green : .orange)
            }
            if !granted {
                Text(hint)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
            }
            HStack(spacing: 8) {
                if !granted {
                    Button(l10n.grantPermission, action: onGrant)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                Button(l10n.openSystemSettings, action: onOpenSettings)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    // MARK: - Page 4: Appearance & Live Preview Stage
    private var appearancePage: some View {
        VStack(spacing: 10) {
            LuxurySettingsCard(title: l10n.appearanceSectionTitle, icon: "paintpalette.fill", iconColor: themePrimary) {
                Picker("", selection: $settings.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(l10n.title(for: mode)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel(l10n.appearanceModeLabel)

                Divider().opacity(0.4)

                Text(l10n.accentThemeLabel)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                    ForEach(AccentTheme.allCases) { theme in
                        let isSelected = settings.accentTheme == theme
                        let fillStyle: AnyShapeStyle = theme == .custom
                            ? AnyShapeStyle(
                                AngularGradient(
                                    colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .red],
                                    center: .center
                                )
                            )
                            : AnyShapeStyle(theme.gradient)
                        let checkColor: Color = theme == .pureWhite ? .black : .white
                        let swatchColor = theme == .custom ? settings.resolvedPrimaryColor : theme.primaryColor
                        Button {
                            withAnimation(AuraMotion.morph(AuraMotion.snappy, reduceMotion: reduceMotion)) {
                                settings.accentTheme = theme
                            }
                        } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    if isSelected {
                                        Circle()
                                            .strokeBorder(
                                                theme == .pureBlack && colorScheme == .dark
                                                    ? Color.white.opacity(0.88)
                                                    : (theme == .pureWhite && colorScheme == .light ? Color.black.opacity(0.60) : swatchColor.opacity(0.92)),
                                                lineWidth: 2
                                            )
                                            .frame(width: 40, height: 40)
                                            .morphMatchedGeometry(id: "accentRing", in: settingsNS, reduceMotion: reduceMotion)
                                    }
                                    Circle()
                                        .fill(fillStyle)
                                        .frame(width: 30, height: 30)
                                        .overlay(
                                            Circle().strokeBorder(
                                                theme == .pureBlack
                                                    ? Color.white.opacity(0.32)
                                                    : (theme == .pureWhite ? Color.black.opacity(0.22) : Color.white.opacity(0.25)),
                                                lineWidth: 1
                                            )
                                        )
                                        .shadow(color: swatchColor.opacity(isSelected ? 0.42 : 0.12), radius: isSelected ? 6 : 2, y: 2)
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundStyle(checkColor)
                                            .contentTransition(reduceMotion ? ContentTransition.identity : .symbolEffect(.replace))
                                    }
                                }
                                .frame(height: 40)

                                Text(l10n.title(for: theme))
                                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isSelected ? Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.05) : Color.clear)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(l10n.title(for: theme))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }

                if settings.accentTheme == .custom {
                    HStack(spacing: 10) {
                        Image(systemName: "eyedropper.halffull")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(themePrimary)
                        Text(l10n.customColorLabel)
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        ColorPicker(
                            "",
                            selection: Binding(
                                get: { settings.resolvedPrimaryColor },
                                set: { newColor in
                                    if let ns = NSColor(newColor).usingColorSpace(.deviceRGB) {
                                        settings.customAccentRGB = RGBColor(
                                            r: Double(ns.redComponent),
                                            g: Double(ns.greenComponent),
                                            b: Double(ns.blueComponent)
                                        )
                                    }
                                }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
                }

                Divider().opacity(0.4)

                Text(l10n.glassStyleLabel)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Picker("", selection: $settings.glassStyle) {
                    ForEach(GlassStyle.allCases) { style in
                        Text(l10n.title(for: style)).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel(l10n.glassStyleLabel)
            }

            // Live preview of the unified single-row popup
            LuxurySettingsCard(title: l10n.themePreviewTitle, icon: "eye.fill", iconColor: themeSecondary) {
                VStack(spacing: 9) {
                    let previewActions: [WritingAction] = Array(settings.orderedEnabledServices.prefix(SmartActionRanker.visibleCount))

                    HStack(spacing: PopupTokens.space) {
                        ForEach(Array(previewActions.enumerated()), id: \.element.id) { idx, act in
                            HStack(spacing: 5) {
                                ExpressiveServiceIconView(action: act, size: 12.5, color: .primary)
                                Text(settings.displayTitle(for: act))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .frame(minHeight: 30)
                            .background(
                                RoundedRectangle(cornerRadius: PopupTokens.tileRadius, style: .continuous)
                                    .fill(idx == 0 ? themePrimary.opacity(0.18) : Color.primary.opacity(0.06))
                            )
                        }
                        HStack(spacing: 4) {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 11, weight: .semibold))
                            Text(l10n.moreActions)
                                .font(.system(size: 11.5, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 30)
                    }
                    .padding(PopupTokens.padding)
                    .background(
                        AuraGlassBackground(
                            style: settings.glassStyle,
                            cornerRadius: PopupTokens.popupRadius,
                            themePrimary: themePrimary,
                            themeSecondary: themeSecondary
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: PopupTokens.popupRadius, style: .continuous)
                            .strokeBorder(themePrimary.opacity(0.32), lineWidth: 0.9)
                    )

                    // Mini floating result card preview
                    HStack(spacing: 10) {
                        TranslationEngineIconView(engine: settings.translationEngine, size: 18, accentTheme: settings.accentTheme)
                        Text("RitalAI — \(l10n.title(for: settings.glassStyle))")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text(l10n.title(for: .translate))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(settings.contrastOnAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(settings.resolvedAccentGradient))
                    }
                    .padding(12)
                    .background(
                        AuraGlassBackground(
                            style: settings.glassStyle,
                            cornerRadius: 14,
                            themePrimary: themePrimary,
                            themeSecondary: themeSecondary
                        )
                    )
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(themePrimary.opacity(0.32), lineWidth: 0.9))
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [themePrimary.opacity(0.18), themeSecondary.opacity(0.14), Color.black.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
            }
        }
    }

    // MARK: - Page 5: Extensions & Dictionaries
    private var extensionsPage: some View {
        VStack(spacing: 10) {
            LuxurySettingsCard(title: l10n.builtInExtensionsSection, icon: "book.closed.fill", iconColor: themePrimary) {
                ForEach(BuiltInExtensionID.allCases) { extID in
                    HStack(spacing: 10) {
                        Image(systemName: extID.symbolName)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(themePrimary)
                            .frame(width: 26, height: 26)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(themePrimary.opacity(0.13)))
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(l10n.title(for: extID))
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(l10n.subtitle(for: extID))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(
                            isOn: Binding(
                                get: { settings.isBuiltInExtensionEnabled(extID) },
                                set: { settings.setBuiltInExtension(extID, enabled: $0) }
                            )
                        ) {
                            EmptyView()
                        }
                        .accessibilityLabel(l10n.title(for: extID))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
            }

            LuxurySettingsCard(title: l10n.externalExtensionsSection, icon: "puzzlepiece.extension.fill", iconColor: Color.teal) {
                ForEach(settings.externalExtensions) { ext in
                    HStack(spacing: 8) {
                        Image(systemName: ext.symbolName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(themeSecondary)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(ext.name)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(l10n.extKindTitle(for: ext.kind))
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                            }
                            Text(ext.endpoint)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Toggle(
                            l10n.showInDockLabel,
                            isOn: Binding(
                                get: { ext.showInDock },
                                set: { val in
                                    var updated = ext
                                    updated.showInDock = val
                                    settings.updateExternalExtension(updated)
                                }
                            )
                        )
                        .toggleStyle(.checkbox)
                        .controlSize(.small)

                        Toggle(
                            isOn: Binding(
                                get: { ext.isEnabled },
                                set: { val in
                                    var updated = ext
                                    updated.isEnabled = val
                                    settings.updateExternalExtension(updated)
                                }
                            )
                        ) {
                            EmptyView()
                        }
                        .accessibilityLabel(ext.name)
                        .toggleStyle(.switch)
                        .controlSize(.small)

                        Button {
                            settings.removeExternalExtension(id: ext.id)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red.opacity(0.85))
                        }
                        .buttonStyle(.borderless)
                        .help(l10n.delete)
                        .accessibilityLabel("\(l10n.delete) \(ext.name)")
                    }
                    .padding(.vertical, 2)
                }

                Divider().opacity(0.4)

                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        TextField(l10n.extensionNamePlaceholder, text: $vm.newExtName)
                            .textFieldStyle(.roundedBorder)
                        Picker("", selection: $vm.newExtKind) {
                            ForEach(ExternalExtension.Kind.allCases) { kind in
                                Text(l10n.extKindTitle(for: kind)).tag(kind)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 120)
                    }
                    TextField(l10n.extensionEndpointPlaceholder, text: $vm.newExtEndpoint)
                        .textFieldStyle(.roundedBorder)
                    if vm.newExtKind == .jsonAPI {
                        TextField(l10n.extensionJsonPathPlaceholder, text: $vm.newExtJsonPath)
                            .textFieldStyle(.roundedBorder)
                    }
                    HStack(spacing: 8) {
                        Button(l10n.addExtension) {
                            let name = vm.newExtName.trimmingCharacters(in: .whitespacesAndNewlines)
                            let endpoint = vm.newExtEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !name.isEmpty, !endpoint.isEmpty else { return }
                            let jsonPath = vm.newExtJsonPath.trimmingCharacters(in: .whitespacesAndNewlines)
                            settings.addExternalExtension(
                                ExternalExtension(
                                    name: name,
                                    symbolName: vm.newExtSymbol,
                                    kind: vm.newExtKind,
                                    endpoint: endpoint,
                                    jsonResponsePath: jsonPath.isEmpty ? nil : jsonPath,
                                    isEnabled: true,
                                    showInDock: false
                                )
                            )
                            vm.newExtName = ""
                            vm.newExtEndpoint = ""
                            vm.newExtJsonPath = ""
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button(l10n.importExtension) { importExtensionsFile() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                        Button(l10n.exportExtensions) { exportExtensionsFile() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            }

            LuxurySettingsCard(title: l10n.customGlossariesSection, icon: "character.book.closed.fill", iconColor: Color.indigo) {
                HStack {
                    Text(l10n.glossaryCount(settings.customGlossaries.count))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(l10n.importGlossary) { importGlossaryFile() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    if !settings.customGlossaries.isEmpty {
                        Button(l10n.clearGlossary) { settings.clearCustomGlossaries() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .foregroundStyle(.red)
                    }
                }

                HStack(spacing: 6) {
                    TextField(l10n.glossaryTermPlaceholder, text: $vm.newGlossaryTerm)
                        .textFieldStyle(.roundedBorder)
                    TextField(l10n.glossaryDefinitionPlaceholder, text: $vm.newGlossaryDef)
                        .textFieldStyle(.roundedBorder)
                    Button(l10n.addTerm) {
                        let term = vm.newGlossaryTerm.trimmingCharacters(in: .whitespacesAndNewlines)
                        let def = vm.newGlossaryDef.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !term.isEmpty, !def.isEmpty else { return }
                        settings.importCustomGlossaryEntries([CustomGlossaryEntry(term: term, definition: def)])
                        vm.newGlossaryTerm = ""
                        vm.newGlossaryDef = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if let note = vm.extensionNotice {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(themePrimary)
                }
            }
        }
    }

    // MARK: - Actions & Helpers
    private func presentPanel(_ panel: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        if let hostWindow = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: hostWindow, completionHandler: completion)
        } else {
            panel.begin(completionHandler: completion)
        }
    }

    private static func isSafeImportedExtension(_ ext: ExternalExtension) -> Bool {
        let endpoint = ext.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !endpoint.isEmpty else { return false }
        switch ext.kind {
        case .appleShortcut:
            return !endpoint.hasPrefix("-")
        case .urlTemplate:
            let sample = endpoint.replacingOccurrences(of: "{text}", with: "test")
            guard let scheme = URLComponents(string: sample)?.scheme?.lowercased() else { return false }
            return scheme == "https" || scheme == "http"
        case .jsonAPI:
            let sample = endpoint.replacingOccurrences(of: "{text}", with: "test")
            return AIRequestBuilder.isAllowedServerURLString(sample)
        }
    }

    private func importExtensionsFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.json]
        if let auraType = UTType(filenameExtension: "auraext") {
            types.insert(auraType, at: 0)
        }
        panel.allowedContentTypes = types
        presentPanel(panel) { response in
            guard response == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
            let decoded: [ExternalExtension]
            if let list = try? JSONDecoder().decode([ExternalExtension].self, from: data) {
                decoded = list
            } else if let single = try? JSONDecoder().decode(ExternalExtension.self, from: data) {
                decoded = [single]
            } else {
                vm.extensionNotice = isRTL
                    ? "صيغة ملف .auraext غير صالحة."
                    : "Invalid .auraext JSON format."
                return
            }
            var importedCount = 0
            var skippedCount = 0
            for var item in decoded {
                guard Self.isSafeImportedExtension(item) else {
                    skippedCount += 1
                    continue
                }
                item.id = UUID()
                settings.addExternalExtension(item)
                importedCount += 1
            }
            if skippedCount > 0 {
                vm.extensionNotice = isRTL
                    ? "تم استيراد \(importedCount) إضافة وتخطّي \(skippedCount) رابط غير آمن."
                    : "Imported \(importedCount) extension(s); skipped \(skippedCount) unsafe endpoint(s)."
            } else {
                vm.extensionNotice = isRTL
                    ? "تم استيراد \(importedCount) إضافة."
                    : "Imported \(importedCount) extension(s)."
            }
        }
    }

    private func exportExtensionsFile() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "RitalAI-Extensions.auraext"
        var types: [UTType] = [.json]
        if let auraType = UTType(filenameExtension: "auraext") {
            types.insert(auraType, at: 0)
        }
        panel.allowedContentTypes = types
        presentPanel(panel) { response in
            guard response == .OK, let url = panel.url else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(settings.externalExtensions) {
                try? data.write(to: url)
                vm.extensionNotice = isRTL
                    ? "تم تصدير \(settings.externalExtensions.count) إضافة."
                    : "Exported \(settings.externalExtensions.count) extension(s)."
            }
        }
    }

    private func importGlossaryFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json, .commaSeparatedText, .tabSeparatedText]
        presentPanel(panel) { response in
            guard response == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
            do {
                let entries = try GlossaryParser.parse(data: data, fileExtension: url.pathExtension)
                settings.importCustomGlossaryEntries(entries)
                vm.extensionNotice = l10n.glossaryCount(settings.customGlossaries.count)
            } catch {
                vm.extensionNotice = error.localizedDescription
            }
        }
    }

    private var effectiveDraftKey: String {
        let draft = vm.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return draft.isEmpty ? settings.apiKey(for: settings.selectedProvider) : draft
    }

    private func refreshModels(silent: Bool) {
        let provider = settings.selectedProvider
        vm.refreshModels(
            settings: settings,
            provider: provider,
            key: effectiveDraftKey,
            baseURL: settings.baseURL(for: provider),
            silent: silent
        )
    }
}

extension View {
    @ViewBuilder
    func morphMatchedGeometry(id: String, in namespace: Namespace.ID, reduceMotion: Bool) -> some View {
        if reduceMotion {
            self
        } else {
            matchedGeometryEffect(id: id, in: namespace)
        }
    }
}
