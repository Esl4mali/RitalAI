import ApplicationServices
import RitalAICore
import SwiftUI

/// The home screen of the main window (`HomeScreen.kt`).
struct HomeView: View {
    @ObservedObject var state: QuickPanelState
    @ObservedObject var settings: SettingsStore
    let actions: PanelActions

    @State private var showHow = false

    private var l10n: L10n { settings.l10n }

    private struct Tool: Identifiable {
        let action: WritingAction?
        let icon: Lucide
        let arabic: String
        let english: String
        var id: String { action?.rawValue ?? "history" }
    }

    private static let tools: [Tool] = [
        Tool(action: .fixGrammar, icon: .fix, arabic: "صحّح الأخطاء الإملائية والنحوية", english: "Find and correct typos and grammar"),
        Tool(action: .translate, icon: .languages, arabic: "ترجم النص للغة تانية", english: "Translate the text into another language"),
        Tool(action: .smartReply, icon: .reply, arabic: "اكتب رد على رسالة", english: "Generate a response to a message"),
        Tool(action: .rewrite, icon: .wandSparkles, arabic: "أعد صياغة النص بأسلوب أفضل", english: "Rewrite text in a better way"),
        Tool(action: .askAI, icon: .messageCircleQuestion, arabic: "اطلب أي حاجة من الذكاء الاصطناعي", english: "Make a request to the AI"),
        Tool(action: .expand, icon: .expand, arabic: "خلّي النص أطول وأكثر تفصيلًا", english: "Make text longer and more detailed"),
        Tool(action: .paraphrase, icon: .quote, arabic: "غيّر تركيب الجمل بنفس المعنى", english: "Change the sentence structure"),
        Tool(action: .summarize, icon: .shortText, arabic: "لخّص نص طويل في سطور", english: "Condense a longer piece of writing"),
        Tool(action: .explain, icon: .lightbulb, arabic: "اشرح النص ببساطة", english: "Explain the text simply"),
        Tool(action: .tone, icon: .mood, arabic: "غيّر نبرة الكلام", english: "Change the tone"),
        Tool(action: nil, icon: .history, arabic: "ارجع للي عملته قبل كده", english: "See what you did before"),
    ]

    var body: some View {
        VStack(spacing: 14) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    header
                    statusCard
                    howItWorks
                    toolGrid
                }
            }
            askBar
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .foregroundStyle(AppColors.textPrimary)
    }

    private var header: some View {
        HStack {
            Text("RitalAI")
                .font(.system(size: 28, weight: .bold))
            Spacer()
            Button(action: actions.openSettingsHome) {
                LucideIcon(icon: .settings, size: 22, color: AppColors.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColors.elevated))
            }
            .buttonStyle(.plain)
            .help(l10n.settings)
            .accessibilityLabel(l10n.settings)
        }
    }

    private var statusCard: some View {
        let trusted = AXIsProcessTrusted()
        let running = settings.showFloatingBubble && trusted
        return VStack(alignment: .leading, spacing: 8) {
            Text(l10n.text("حالة الخدمة", "Service status"))
                .font(.system(size: 13))
                .foregroundStyle(AppColors.textSecondary)
            HStack(spacing: 8) {
                Circle()
                    .fill(running ? AppColors.success : AppColors.warning)
                    .frame(width: 9, height: 9)
                Text(running ? l10n.text("شغالة", "Enabled") : l10n.text("متوقفة", "Disabled"))
                    .font(.system(size: 16, weight: .bold))
            }
            Divider()
            Button {
                if running {
                    settings.showFloatingBubble = false
                } else {
                    settings.showFloatingBubble = true
                    if !trusted { actions.requestAccessibility() }
                }
            } label: {
                Text(running ? l10n.text("إيقاف الأيقونة العائمة", "Turn off the floating icon") : l10n.text("تفعيل", "Enable"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppColors.link)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColors.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AppColors.border, lineWidth: 1))
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                showHow.toggle()
            } label: {
                HStack {
                    Text(l10n.text("إزاي بيشتغل", "How it works"))
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    LucideIcon(icon: showHow ? .chevronDown : .chevronRight, size: 16, color: AppColors.textSecondary)
                        .scaleEffect(x: !showHow && settings.uiLanguage == .arabic ? -1 : 1)
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showHow {
                Text(l10n.text(
                    "١. فعّل الأيقونة العائمة وخدمة إمكانية الوصول.\n٢. اسحب الأيقونة فوق أي فقرة عشان تظهر القايمة.\n٣. اضغط الأيقونة عشان تسأل أو تكتب.\n٤. أو حدد نص واختار RitalAI.",
                    "1. Turn on the floating icon and accessibility access.\n2. Drag the icon over any paragraph to open the menu.\n3. Click the icon to ask or type.\n4. Or select text and choose RitalAI."
                ))
                .font(.system(size: 13))
                .lineSpacing(7)
                .foregroundStyle(AppColors.textSecondary)
                .padding(.bottom, 14)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColors.elevated))
    }

    private var toolGrid: some View {
        let tools = Self.tools.filter { tool in tool.action.map { settings.isServiceEnabled($0) } ?? true }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 3), spacing: 9) {
            ForEach(tools) { tool in
                Button {
                    open(tool.action, history: tool.action == nil)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        LucideIcon(icon: tool.icon, size: 19, color: AppColors.textPrimary)
                        Text(tool.action.map { settings.displayTitle(for: $0) } ?? l10n.history)
                            .font(.system(size: 12.5, weight: .bold))
                            .lineLimit(1)
                        Text(l10n.text(tool.arabic, tool.english))
                            .font(.system(size: 10.5))
                            .foregroundStyle(AppColors.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, minHeight: 104, maxHeight: 104, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColors.elevated))
                    .contentShape(Rectangle())
                }
                .buttonStyle(AuraTileButtonStyle())
            }
        }
    }

    private var askBar: some View {
        Button {
            open(nil, history: false)
        } label: {
            HStack(spacing: 10) {
                LucideIcon(icon: .messageCircleQuestion, size: 24, color: AppColors.textSecondary)
                Text(l10n.text("اسأل الذكاء الاصطناعي", "Chat with AI"))
                    .font(.system(size: 15))
                    .foregroundStyle(AppColors.textSecondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(AppColors.elevated))
            .contentShape(Rectangle())
        }
        .buttonStyle(AuraTileButtonStyle())
    }

    /// Every visit starts from a clean workspace.
    private func open(_ tool: WritingAction?, history: Bool) {
        actions.resetResult()
        state.clearCapturedImage()
        state.inputText = ""
        state.followUpInput = ""
        state.showTonePicker = false
        state.showLanguagePicker = false
        state.showEngineDropdown = false
        state.workspaceTool = tool
        state.showHistory = history
        state.showHome = false
    }
}
