import AppKit
import ApplicationServices
import RitalAICore
import SwiftUI

/// The home screen of the main window (`HomeScreen.kt`): one large field, and under it the short menu.
struct HomeView: View {
    @ObservedObject var state: QuickPanelState
    @ObservedObject var settings: SettingsStore
    let actions: PanelActions
    var updater: AppUpdaterManager? = nil

    @FocusState private var editing: Bool
    @State private var trusted = AXIsProcessTrusted()

    private var l10n: L10n { settings.l10n }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                header
                if let updater { UpdateCard(updater: updater, l10n: l10n) }
                if !settings.showFloatingBubble || !trusted { warningRow }
                field
                QuickMenuView(state: state, settings: settings, actions: actions, page: true)
            }
            .padding(16)
        }
        .foregroundStyle(AppColors.textPrimary)
        .onAppear(perform: opened)
        .onChange(of: state.homeVisit) { _, _ in opened() }
        // Access is granted in System Settings, so look again on the way back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = AXIsProcessTrusted()
        }
    }

    private func opened() {
        trusted = AXIsProcessTrusted()
        focusField()
    }

    private func focusField() {
        actions.requestKeyboard()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            editing = true
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("RitalAI")
                .font(.system(size: 28, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let updater { UpdateHeaderButton(updater: updater, l10n: l10n) }
            headerButton(.history, l10n.history, openHistory)
            headerButton(.settings, l10n.settings, actions.openSettingsHome)
        }
    }

    private func headerButton(_ icon: Lucide, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            LucideIcon(icon: icon, size: 22, color: AppColors.textPrimary)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColors.elevated))
        }
        .buttonStyle(AuraTileButtonStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    /// Only worth the room while something is off.
    private var warningRow: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(AppColors.warning)
                .frame(width: 9, height: 9)
            Text(settings.showFloatingBubble
                 ? l10n.text("صلاحية «إمكانية الوصول» غير مفعّلة", "Accessibility access is off")
                 : l10n.text("الأيقونة العائمة متوقفة", "The floating icon is off"))
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button {
                settings.showFloatingBubble = true
                if !trusted { actions.requestAccessibility() }
            } label: {
                Text(l10n.text("تفعيل", "Enable"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppColors.link)
                    .padding(6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AppColors.border, lineWidth: 1))
    }

    private var field: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $state.inputText)
                    .font(.system(size: 15))
                    .scrollContentBackground(.hidden)
                    // With a mouse the system draws a permanent white scroll bar track here.
                    .scrollIndicators(.never)
                    .focused($editing)
                    .environment(\.layoutDirection, state.inputWritingDirection == .rtl ? .rightToLeft : .leftToRight)
                    .frame(height: 130)
                    .accessibilityLabel(l10n.text("النص", "Text"))
                if state.inputText.isEmpty {
                    Text(l10n.text("اكتب أو الصق النص هنا...", "Type or paste text here..."))
                        .font(.system(size: 15))
                        .foregroundStyle(AppColors.textSecondary)
                        .padding(.horizontal, 5)
                        .allowsHitTesting(false)
                }
            }
            HStack(spacing: 4) {
                fieldButton(l10n.paste) {
                    if let clip = QuickPanelController.readSafeClipboardText(), !clip.isEmpty { state.inputText = clip }
                }
                if !state.inputText.isEmpty {
                    fieldButton(state.didCopyInput ? l10n.copied : l10n.copy, actions.copyInput)
                    fieldButton(l10n.clear) { state.inputText = "" }
                }
                Spacer()
                VoiceButton(l10n: l10n, tint: AppColors.textSecondary, focus: focusField)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColors.elevated))
    }

    private func fieldButton(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 13, weight: .bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
        }
        .buttonStyle(AuraTileButtonStyle())
    }

    private func openHistory() {
        actions.resetResult()
        state.clearCapturedImage()
        state.followUpInput = ""
        state.workspaceTool = nil
        state.showTonePicker = false
        state.showLanguagePicker = false
        state.showEngineDropdown = false
        state.showHistory = true
        state.showHome = false
    }
}
