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
    @Published public var selectedTab: Int = -1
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
    @State private var unfolded: String?

    private var l10n: L10n { settings.l10n }
    private var isRTL: Bool { settings.uiLanguage == .arabic }
    private var themePrimary: Color { settings.readableAccent(for: colorScheme) }
    private var themeSecondary: Color { settings.readableSecondaryAccent(for: colorScheme) }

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
        VStack(spacing: 0) {
            pageHeader
            ScrollView {
                Group {
                    switch vm.selectedTab {
                    case 0: aiPage
                    case 1: translationPage
                    case 2, 5: menuPage
                    case 3: systemPage
                    case 4: lookPage
                    default: mainPage
                    }
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .id(vm.selectedTab)
            }
        }
        .frame(minWidth: 460, idealWidth: 560, maxWidth: .infinity, minHeight: 540, idealHeight: 620, maxHeight: .infinity)
        .background(AppColors.background)
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .onAppear {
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

    // MARK: - Navigation
    private var pageTitle: String {
        switch vm.selectedTab {
        case 0: return l10n.text("الذكاء الاصطناعي", "AI")
        case 1: return l10n.text("الترجمة", "Translation")
        case 2, 5: return l10n.text("القائمة والأدوات", "Menu and tools")
        case 3: return l10n.text("الأيقونة والنظام", "Icon and system")
        case 4: return l10n.text("الشكل والواجهة", "Look and interface")
        default: return l10n.settings
        }
    }

    private var pageHeader: some View {
        HStack(spacing: 8) {
            if vm.selectedTab >= 0 {
                Button {
                    vm.selectedTab = -1
                } label: {
                    LucideIcon(icon: isRTL ? .arrowRight : .arrowLeft, size: 20, color: AppColors.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.text("رجوع", "Back"))
            }
            Text(pageTitle)
                .font(.system(size: 16, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
        .frame(height: 44)
        .padding(.horizontal, 16)
        // Clears the window's traffic lights.
        .padding(.top, 30)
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

    // MARK: - Icon and system
    private var systemPage: some View {
        VStack(spacing: 10) {
            permissionCards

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
                Picker(l10n.text("حافة الشاشة", "Screen edge"), selection: Binding(
                    get: { settings.bubbleEdge },
                    set: {
                        settings.bubbleEdge = $0
                        NotificationCenter.default.post(name: .floatingIconPlaceChanged, object: nil)
                    }
                )) {
                    Text(l10n.text("يسار", "Left")).tag(BubbleEdge.left)
                    Text(l10n.text("يمين", "Right")).tag(BubbleEdge.right)
                }
                .font(.system(size: 12.5, weight: .medium))
                .pickerStyle(.segmented)
                // Counted from the top; the stored ratio counts from the bottom.
                sliderRow(l10n.text("الارتفاع", "Height"), value: "\(Int(((1 - settings.bubbleVerticalRatio) * 100).rounded()))%") {
                    Slider(value: Binding(
                        get: { 1 - settings.bubbleVerticalRatio },
                        set: {
                            settings.bubbleVerticalRatio = 1 - $0
                            NotificationCenter.default.post(name: .floatingIconPlaceChanged, object: nil)
                        }
                    ), in: 0.12...0.88)
                }
                Divider().opacity(0.4)
                LuxuryToggleRow(title: l10n.dragToSelectLabel, isOn: $settings.dragBubbleToSelectText)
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

            updatesCard
        }
    }

    // MARK: - Translation
    private var translationPage: some View {
        VStack(spacing: 10) {
            translationHeader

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
                        .voiceField(l10n)
                    TextField(l10n.glossaryDefinitionPlaceholder, text: $vm.newGlossaryDef)
                        .textFieldStyle(.roundedBorder)
                        .voiceField(l10n)
                    Button(l10n.addTerm) {
                        let term = vm.newGlossaryTerm.trimmingCharacters(in: .whitespacesAndNewlines)
                        let def = vm.newGlossaryDef.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !term.isEmpty, !def.isEmpty else { return }
                        settings.importCustomGlossaryEntries([CustomGlossaryEntry(term: term, definition: def)])
                        vm.newGlossaryTerm = ""
                        vm.newGlossaryDef = ""
                    }
                    .buttonStyle(AccentButtonStyle())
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

    // MARK: - Page 2: Services Customization & Custom Prompts
    private var menuPage: some View {
        VStack(spacing: 10) {
            menuItemsCard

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
                    .voiceField(l10n)
                HStack(spacing: 8) {
                    TextField(l10n.promptInstructionPlaceholder, text: $vm.newPromptInstruction)
                        .textFieldStyle(.roundedBorder)
                        .voiceField(l10n)
                    Button(l10n.add) {
                        let t = vm.newPromptTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        let i = vm.newPromptInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty, !i.isEmpty else { return }
                        settings.customPrompts.append(CustomPrompt(title: t, instruction: i))
                        vm.newPromptTitle = ""
                        vm.newPromptInstruction = ""
                    }
                    .buttonStyle(AccentButtonStyle())
                }
            }

            extensionCards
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
                        .voiceField(l10n)
                        .font(.system(size: 11.5))
                    TextField(l10n.servicePromptPlaceholder, text: $vm.editServicePromptDraft)
                        .textFieldStyle(.roundedBorder)
                        .voiceField(l10n)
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
                        .buttonStyle(AccentButtonStyle())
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

    // MARK: - Permissions
    private var permissionCards: some View {
        VStack(spacing: 10) {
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
                        .buttonStyle(AccentButtonStyle())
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
                    .buttonStyle(AccentButtonStyle())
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
                if let release = updater.pendingRelease {
                    Button(l10n.downloadAndInstall) { updater.downloadAndInstall(release) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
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
                        .buttonStyle(AccentButtonStyle())
                        .controlSize(.small)
                }
                Button(l10n.openSystemSettings, action: onOpenSettings)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    // MARK: - Page 5: Extensions & Dictionaries
    private var extensionCards: some View {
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
                            .voiceField(l10n)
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
                        .buttonStyle(AccentButtonStyle())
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

    // MARK: - Main page and page headers (`SettingsHome.kt`)
    private var mainPage: some View {
        VStack(spacing: 12) {
            group {
                toggleRow(l10n.text("ترجمة تلقائية", "Auto translate"), isOn: $settings.autoTranslate)
                rowDivider
                toggleRow(l10n.text("الأيقونة العائمة", "Floating icon"), isOn: $settings.showFloatingBubble)
            }
            group {
                navRow(1, l10n.text("الترجمة", "Translation"), l10n.shortTitle(for: settings.translationEngine))
                rowDivider
                navRow(0, l10n.text("الذكاء الاصطناعي", "AI"),
                       settings.selectedProvider == .auto ? l10n.text("مجاني تلقائي", "Free, automatic") : providerName(settings.selectedProvider))
                rowDivider
                navRow(2, l10n.text("القائمة والأدوات", "Menu and tools"), "")
                rowDivider
                navRow(4, l10n.text("الشكل والواجهة", "Look and interface"), l10n.title(for: settings.appearanceMode))
                rowDivider
                navRow(3, l10n.text("الأيقونة والنظام", "Icon and system"), "")
            }
        }
    }

    private var translationHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            caption(l10n.text("تنتقل الترجمة التلقائية بين هاتين اللغتين", "Auto translate switches between them"))
            group {
                unfoldRow("mine", l10n.text("لغتي", "My language"), value: l10n.title(for: settings.myLanguage),
                          options: TranslationLanguage.allCases.filter { $0 != .auto },
                          label: { l10n.title(for: $0) }, selected: settings.myLanguage) { settings.myLanguage = $0 }
                rowDivider
                unfoldRow("other", l10n.text("اللغة الثانية", "Other language"), value: l10n.title(for: settings.otherLanguage),
                          options: TranslationLanguage.allCases.filter { $0 != .auto },
                          label: { l10n.title(for: $0) }, selected: settings.otherLanguage) { settings.otherLanguage = $0 }
            }
            group {
                unfoldRow("engine", l10n.text("المحرك", "Engine"), value: l10n.shortTitle(for: settings.translationEngine),
                          options: TranslationEngine.allCases,
                          label: { l10n.title(for: $0) }, selected: settings.translationEngine) { engine in
                    settings.setTranslationEngine(engine, enabled: true)
                    settings.selectDefaultTranslationEngine(engine)
                }
            }
        }
    }

    private var aiPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            group {
                unfoldRow("provider", l10n.text("المزود", "Provider"), value: providerName(settings.selectedProvider),
                          options: AIProvider.allCases,
                          label: { providerName($0) }, selected: settings.selectedProvider) { provider in
                    settings.selectedProvider = provider
                    settings.activeSavedModelID = nil
                }
            }
            if settings.selectedProvider == .auto {
                freeModels
            }
            apiPage
        }
    }

    private var freeModels: some View {
        let listed = ModelCatalogStore.shared.current.usableAutoEntries.map(\.model)
        let named: [(id: String, name: String, vendor: String)] = [
            ("nvidia/nemotron-3.5-super-vl:free", "Nemotron Super", "nvidia"),
            ("upstage/solar-mini-4-5-free", "Solar Mini", "upstage"),
            ("nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free", "Nemotron Nano", "nvidia"),
        ].filter { listed.contains($0.0) }
        return VStack(alignment: .leading, spacing: 8) {
            caption(l10n.text("الموديل المجاني (دون مفتاح أو تسجيل)", "Free model (no key, no sign-up)"))
            group {
                choiceRow(l10n.text("تلقائي", "Automatic"),
                          note: l10n.text("ينتقل تلقائيًا إلى غيره عند تعطّل أحدها", "Switches by itself if a model fails"),
                          selected: settings.freeModel.isEmpty) { settings.freeModel = "" }
                ForEach(Array(named.enumerated()), id: \.offset) { index, model in
                    rowDivider
                    choiceRow(model.name,
                              note: index == 0 ? model.vendor + " · " + l10n.text("الافتراضي", "default") : model.vendor,
                              selected: settings.freeModel == model.id) { settings.freeModel = model.id }
                }
            }
        }
    }

    private var menuItemsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            caption(l10n.text(
                "بحد أقصى \(MenuItem.limit) (مختار \(settings.menuItems.count)). الباقي تحت \"المزيد\".",
                "Up to \(MenuItem.limit) (\(settings.menuItems.count) picked). The rest are under \"More\"."
            ))
            group {
                ForEach(MenuItem.allCases, id: \.self) { item in
                    let on = settings.menuItems.contains(item)
                    toggleRow(l10n.menuItem(item), isOn: Binding(
                        get: { settings.menuItems.contains(item) },
                        set: { next in
                            if !next {
                                settings.menuItems.removeAll { $0 == item }
                            } else if settings.menuItems.count < MenuItem.limit {
                                settings.menuItems.append(item)
                            }
                        }
                    ))
                    .disabled(!on && settings.menuItems.count >= MenuItem.limit)
                    if item != MenuItem.allCases.last { rowDivider }
                }
            }
        }
    }

    // MARK: - Look and interface
    private static let iconSwatches = ["#21d4ed", "#3b82f5", "#0fba82", "#fa7317", "#8c5cf5"]

    private var iconTint: Color {
        let rgb = settings.effectiveIconRGB
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    /// The custom color is any hue at this saturation and lightness.
    private static func hueHex(_ degrees: Double) -> String {
        // hsl(h, .8, .55) is hsb(h, .7912, .91)
        let color = NSColor(hue: degrees / 360, saturation: 0.7912, brightness: 0.91, alpha: 1)
            .usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02x%02x%02x",
                      Int((color.redComponent * 255).rounded()),
                      Int((color.greenComponent * 255).rounded()),
                      Int((color.blueComponent * 255).rounded()))
    }

    private var iconHue: Double {
        let rgb = settings.effectiveIconRGB
        let color = NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
        return color.hueComponent * 360
    }

    private var lookPage: some View {
        let custom = !settings.iconColor.isEmpty && !Self.iconSwatches.contains(settings.iconColor.lowercased())
        return VStack(alignment: .leading, spacing: 10) {
            caption(l10n.text("لون الأيقونة", "Icon color"))
            group {
                VStack(spacing: 12) {
                    HStack(spacing: 32) {
                        VStack(spacing: 6) {
                            RitalLogoMark(size: 40, primaryColorOverride: iconTint, bare: true)
                                .frame(width: 52, height: 52)
                                .overlay(Circle().strokeBorder(iconTint, lineWidth: 1.5))
                            caption(l10n.text("العائمة", "Floating"))
                        }
                        VStack(spacing: 6) {
                            RitalLogoMark(size: 40, primaryColorOverride: Color(hex: 0x22D3EE), bare: true)
                                .frame(width: 52, height: 52)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black))
                            caption(l10n.text("التطبيق", "App"))
                        }
                    }
                    HStack(spacing: 10) {
                        ForEach(Self.iconSwatches, id: \.self) { hex in
                            swatch(AnyShapeStyle(Color(hex: Int(hex.dropFirst(), radix: 16) ?? 0)),
                                   selected: settings.iconColor.lowercased() == hex, label: hex) {
                                settings.iconColor = hex
                            }
                        }
                        swatch(AnyShapeStyle(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center)),
                               selected: custom, label: l10n.text("لون مخصص", "Custom color")) {
                            settings.iconColor = Self.hueHex(188)
                        }
                    }
                    if custom {
                        Slider(value: Binding(get: { iconHue }, set: { settings.iconColor = Self.hueHex($0) }), in: 0...359)
                            .accessibilityLabel(l10n.text("درجة اللون", "Hue"))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(14)
            }

            group {
                VStack(spacing: 12) {
                    HStack {
                        Text(l10n.text("المظهر", "Theme")).font(.system(size: 14))
                        Spacer()
                        Picker("", selection: $settings.appearanceMode) {
                            ForEach(AppearanceMode.allCases) { mode in
                                Text(l10n.title(for: mode)).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                        .accessibilityLabel(l10n.appearanceModeLabel)
                    }
                    sliderRow(l10n.text("الحجم", "Size"), value: "\(settings.uiScale)%") {
                        Slider(value: Binding(get: { Double(settings.uiScale) }, set: { settings.uiScale = Int($0.rounded()) }),
                               in: 80...120, step: 5)
                    }
                    sliderRow(l10n.text("الحركة", "Motion"), value: String(format: "%.1f", settings.motionSeconds) + l10n.text("ث", "s")) {
                        Slider(value: $settings.motionSeconds, in: 0.5...1.5, step: 0.1)
                    }
                    sliderRow(l10n.text("الشفافية", "Opacity"), value: "\(Int((settings.uiOpacity * 100).rounded()))%") {
                        Slider(value: $settings.uiOpacity, in: 0.5...1.0, step: 0.05)
                    }
                }
                .padding(14)
            }

            caption(l10n.text("الأيقونة العائمة", "Floating icon"))
            group {
                toggleRow(l10n.text("إخفاء نصف الأيقونة عند الخمول", "Hide the icon when idle"), isOn: $settings.hideBubbleWhenIdle)
            }

            caption(l10n.uiLanguageLabel)
            group {
                Picker("", selection: $settings.uiLanguage) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .accessibilityLabel(l10n.uiLanguageLabel)
                .padding(14)
            }
        }
    }

    // MARK: - Rows
    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppColors.surface))
    }

    private var rowDivider: some View {
        AppColors.border.frame(height: 1)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(AppColors.textSecondary)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.system(size: 14))
            Spacer()
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }

    private func rowLabel(_ title: String, _ value: String, chevron: Lucide) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 14))
            Spacer()
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(AppColors.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: 160, alignment: .trailing)
            LucideIcon(icon: chevron, size: 16, color: AppColors.textSecondary)
                .scaleEffect(x: chevron == .chevronRight && isRTL ? -1 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private func navRow(_ tab: Int, _ title: String, _ value: String) -> some View {
        Button {
            unfolded = nil
            vm.selectedTab = tab
        } label: {
            rowLabel(title, value, chevron: .chevronRight)
        }
        .buttonStyle(.plain)
    }

    private func choiceRow(_ title: String, note: String? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14))
                    if let note { caption(note) }
                }
                Spacer()
                if selected { LucideIcon(icon: .check, size: 16, color: AppColors.textPrimary) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func unfoldRow<Option: Hashable>(
        _ id: String,
        _ title: String,
        value: String,
        options: [Option],
        label: @escaping (Option) -> String,
        selected: Option,
        pick: @escaping (Option) -> Void
    ) -> some View {
        Button {
            unfolded = unfolded == id ? nil : id
        } label: {
            rowLabel(title, value, chevron: unfolded == id ? .chevronDown : .chevronRight)
        }
        .buttonStyle(.plain)
        if unfolded == id {
            ForEach(options, id: \.self) { option in
                rowDivider
                choiceRow(label(option), selected: option == selected) {
                    pick(option)
                    unfolded = nil
                }
            }
        }
    }

    private func swatch(_ fill: AnyShapeStyle, selected: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle()
                .fill(fill)
                .frame(width: 34, height: 34)
                .overlay(Circle().strokeBorder(selected ? AppColors.textPrimary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func sliderRow<Control: View>(_ title: String, value: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 14)).frame(width: 70, alignment: .leading)
            control().accessibilityLabel(title)
            Text(value)
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(AppColors.textSecondary)
                .frame(width: 44, alignment: .trailing)
        }
    }

    private func providerName(_ provider: AIProvider) -> String {
        provider.displayName.components(separatedBy: " (").first ?? provider.displayName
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
