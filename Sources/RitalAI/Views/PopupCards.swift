import AppKit
import RitalAICore
import SwiftUI

/// Dictionary and Wikipedia answers inside the popup.
struct PopupDictionaryCard: View {
    let result: DictionaryResult
    let l10n: L10n
    let accent: Color
    let secondary: Color
    let direction: (String) -> LayoutDirection
    @Environment(\.colorScheme) private var colorScheme

    // MARK: - Rich Dictionary / Wikipedia Card
    var body: some View {
        let dict = result
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                dictionaryHeader(dict)
                if let summary = dict.summaryText, !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 12.5))
                        .lineSpacing(4.5)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, direction(summary))
                } else {
                    ForEach(Array(dict.entries.enumerated()), id: \.offset) { _, entry in
                        dictionaryEntryRow(entry)
                    }
                }
            }
            .padding(10)
        }
        .frame(height: 210)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.14), lineWidth: 0.9))
    }

    private func dictionaryHeader(_ dict: DictionaryResult) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(dict.word)
                .font(.system(size: 15, weight: .bold))
                .textSelection(.enabled)
                .environment(\.layoutDirection, direction(dict.word))
            if let phonetic = dict.phonetic, !phonetic.isEmpty {
                Text(phonetic)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(dict.sourceName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(accent)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(accent.opacity(0.14)))
        }
    }

    private func dictionaryEntryRow(_ entry: DictionaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !entry.partOfSpeech.isEmpty {
                Text(entry.partOfSpeech.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(secondary)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(secondary.opacity(0.13)))
            }
            ForEach(Array(entry.definitions.enumerated()), id: \.offset) { idx, def in
                Text("\(idx + 1). \(def)")
                    .font(.system(size: 12.5))
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
                    .environment(\.layoutDirection, direction(def))
            }
            if let example = entry.examples.first, !example.isEmpty {
                Text("“\(example)”")
                    .font(.system(size: 11.5).italic())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if !entry.synonyms.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        Text(l10n.synonymsLabel + ":")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(entry.synonyms, id: \.self) { syn in
                            Text(syn)
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.065)))
                        }
                    }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
    }
}

/// Offline conversion of a colour, unit, currency, sum or JSON with 1-tap copy per item.
struct PopupConversionCard: View {
    let detection: SmartContextDetection
    let accent: Color

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copiedKey: String? = nil
    @State private var hoveredKey: String? = nil
    @State private var copyResetTask: Task<Void, Never>? = nil

    private var copiedTint: Color {
        colorScheme == .dark ? Color.green : Color(red: 0.05, green: 0.48, blue: 0.22)
    }

    private func copyValue(_ value: String, key: String) {
        TextSelectionService.forgetLateCopy()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        withAnimation(AuraMotion.morph(AuraMotion.press, reduceMotion: reduceMotion)) {
            copiedKey = key
        }
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(AuraMotion.morph(AuraMotion.press, reduceMotion: reduceMotion)) {
                if copiedKey == key {
                    copiedKey = nil
                }
            }
        }
    }

    private func copyableChip(key: String, text: String, valueToCopy: String, monospaced: Bool = false, prominent: Bool = false) -> some View {
        let isCopied = copiedKey == key
        let isHovered = hoveredKey == key
        return Button {
            copyValue(valueToCopy, key: key)
        } label: {
            HStack(spacing: 6) {
                Text(text)
                    .font(
                        monospaced
                            ? .system(size: prominent ? 14 : 11.5, weight: prominent ? .bold : .medium).monospaced()
                            : .system(size: prominent ? 15 : 12, weight: prominent ? .bold : .semibold).monospacedDigit()
                    )
                    .foregroundStyle(isCopied ? copiedTint : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isCopied ? copiedTint : (isHovered ? accent : Color.secondary.opacity(0.7)))
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isCopied
                            ? Color.green.opacity(colorScheme == .dark ? 0.16 : 0.12)
                            : Color.primary.opacity(isHovered ? 0.10 : 0.06)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isCopied ? Color.green.opacity(0.45) : (isHovered ? accent.opacity(0.38) : Color.clear),
                        lineWidth: 0.9
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(AuraTileButtonStyle())
        .onHover { hovering in
            if hovering {
                hoveredKey = key
            } else if hoveredKey == key {
                hoveredKey = nil
            }
        }
        .accessibilityLabel(text)
    }

    // MARK: - Smart Context Detection Card
    var body: some View {
        let smart = detection
        return VStack(alignment: .leading, spacing: 7) {
            switch smart.kind {
            case .hexColor(let hex, let r, let g, let b, let hslText):
                HStack(spacing: 11) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(red: r, green: g, blue: b))
                        .frame(width: 56, height: 56)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.28 : 0.20), lineWidth: 1))
                    VStack(alignment: .leading, spacing: 4) {
                        copyableChip(key: "hex", text: hex, valueToCopy: hex, monospaced: true, prominent: true)
                        copyableChip(key: "rgb", text: smart.subtitle, valueToCopy: smart.subtitle, monospaced: true)
                        copyableChip(key: "hsl", text: hslText, valueToCopy: hslText, monospaced: true)
                    }
                }
                .environment(\.layoutDirection, .leftToRight)

            case .currency(let source, let conversions):
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(source)
                            .font(.system(size: 13.5, weight: .bold).monospacedDigit())
                        Spacer()
                        Text(smart.title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(conversions, id: \.code) { item in
                            copyableChip(key: "cur.\(item.code)", text: item.formatted, valueToCopy: item.formatted)
                        }
                    }
                }

            case .unitConversion(let src, let dst):
                HStack(spacing: 8) {
                    Text(src)
                        .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: "arrow.forward")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(accent)
                    copyableChip(key: "unit", text: dst, valueToCopy: dst, prominent: true)
                }

            case .mathResult(let expr, let result):
                VStack(alignment: .leading, spacing: 5) {
                    Text(expr)
                        .font(.system(size: 11.5).monospaced())
                        .foregroundStyle(.secondary)
                    copyableChip(key: "math", text: "= \(result)", valueToCopy: result, prominent: true)
                }
                .environment(\.layoutDirection, .leftToRight)

            case .formattedJSON(let pretty):
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(smart.subtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            copyValue(pretty, key: "json")
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: copiedKey == "json" ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 11, weight: .semibold))
                                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                                Text(copiedKey == "json" ? "✓" : "JSON")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(copiedKey == "json" ? copiedTint : accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill((copiedKey == "json" ? Color.green : accent).opacity(0.14)))
                        }
                        .buttonStyle(AuraTileButtonStyle())
                    }
                    ScrollView {
                        Text(pretty)
                            .font(.system(size: 11).monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 108)
                    .environment(\.layoutDirection, .leftToRight)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(accent.opacity(colorScheme == .dark ? 0.28 : 0.35), lineWidth: 0.9))
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }
    }
}
