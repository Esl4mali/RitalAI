import AppKit
import RitalAICore
import SwiftUI

/// Past answers (`HistoryScreen.kt`): search, copy, delete, or open one again.
struct HistoryListView: View {
    @ObservedObject var history: HistoryStore
    @ObservedObject var settings: SettingsStore
    let onPick: (HistoryItem) -> Void

    @State private var query = ""
    @State private var confirmsClear = false

    private var l10n: L10n { settings.l10n }

    private var shown: [HistoryItem] {
        let wanted = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return history.items }
        return history.items.filter { item in
            [item.actionTitle, item.inputPreview, item.outputText].contains { $0.localizedCaseInsensitiveContains(wanted) }
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    LucideIcon(icon: .search, size: 15, color: AppColors.textSecondary)
                    TextField(l10n.searchShort, text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .voiceField(l10n)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AppColors.border, lineWidth: 1))

                if !history.items.isEmpty {
                    // A second click clears, so nothing is lost by accident.
                    Button {
                        if confirmsClear { history.clear() }
                        confirmsClear.toggle()
                    } label: {
                        Text(confirmsClear ? l10n.text("اضغط مرة أخرى للمسح", "Click again to clear") : l10n.clearHistory)
                            .font(.system(size: 12, weight: confirmsClear ? .bold : .regular))
                            .foregroundStyle(.red)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if shown.isEmpty {
                Spacer()
                Text(l10n.noHistoryYet)
                    .font(.system(size: 13))
                    .foregroundStyle(AppColors.textSecondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(shown) { item in
                            row(item)
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func row(_ item: HistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(item.actionTitle)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(AppColors.accent)
                    .lineLimit(1)
                Spacer()
                Text(item.timestamp, format: .dateTime.day().month().hour().minute())
                    .font(.system(size: 11))
                    .foregroundStyle(AppColors.textSecondary)
                Button {
                    TextSelectionService.forgetLateCopy()
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.outputText, forType: .string)
                } label: {
                    LucideIcon(icon: .copy, size: 14, color: AppColors.textSecondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(AuraTileButtonStyle())
                .help(l10n.copy)
                .accessibilityLabel(l10n.copy)
                Button {
                    history.delete(item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(AuraTileButtonStyle())
                .help(l10n.delete)
                .accessibilityLabel(l10n.delete)
            }
            Button {
                onPick(item)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if !item.inputPreview.isEmpty {
                        line(item.inputPreview, size: 12, color: AppColors.textSecondary, limit: 2)
                    }
                    line(item.outputText, size: 12.5, color: AppColors.textPrimary, limit: 3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColors.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AppColors.border, lineWidth: 1))
    }

    private func line(_ text: String, size: CGFloat, color: Color, limit: Int) -> some View {
        let isRTL = LanguageDetector.writingDirection(for: String(text.prefix(256)), fallback: settings.uiLanguage) == .rtl
        // Two lines never need the whole text.
        return Text(String(text.prefix(600)))
            .font(.system(size: size))
            .foregroundStyle(color)
            .lineLimit(limit)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
    }
}
