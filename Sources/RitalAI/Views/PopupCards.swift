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
            VStack(alignment: .leading, spacing: 7) {
                dictionaryHeader(dict)
                if let summary = dict.summaryText, !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 12))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, direction( summary))
                } else {
                    ForEach(Array(dict.entries.enumerated()), id: \.offset) { _, entry in
                        dictionaryEntryRow(entry)
                    }
                }
            }
            .padding(9)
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
                .environment(\.layoutDirection, direction( dict.word))
            if let phonetic = dict.phonetic, !phonetic.isEmpty {
                Text(phonetic)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(dict.sourceName)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(accent)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(accent.opacity(0.14)))
        }
    }

    private func dictionaryEntryRow(_ entry: DictionaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            if !entry.partOfSpeech.isEmpty {
                Text(entry.partOfSpeech.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(secondary)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(secondary.opacity(0.13)))
            }
            ForEach(Array(entry.definitions.enumerated()), id: \.offset) { idx, def in
                Text("\(idx + 1). \(def)")
                    .font(.system(size: 12))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .environment(\.layoutDirection, direction( def))
            }
            if let example = entry.examples.first, !example.isEmpty {
                Text("“\(example)”")
                    .font(.system(size: 10.5).italic())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if !entry.synonyms.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        Text(l10n.synonymsLabel + ":")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(entry.synonyms, id: \.self) { syn in
                            Text(syn)
                                .font(.system(size: 9.5, weight: .medium))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.primary.opacity(0.065)))
                        }
                    }
                }
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
    }
}

/// Offline conversion of a colour, unit, currency, sum or JSON.
struct PopupConversionCard: View {
    let detection: SmartContextDetection
    let accent: Color
    @Environment(\.colorScheme) private var colorScheme

    // MARK: - Smart Context Detection Card
    var body: some View {
        let smart = detection
        return VStack(alignment: .leading, spacing: 7) {
            switch smart.kind {
            case .hexColor(let hex, let r, let g, let b, let hslText):
                HStack(spacing: 11) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(red: r, green: g, blue: b))
                        .frame(width: 52, height: 52)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.28 : 0.20), lineWidth: 1))
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(hex).font(.system(size: 14, weight: .bold).monospaced()).textSelection(.enabled)
                        Text(smart.subtitle).font(.system(size: 11).monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        Text(hslText).font(.system(size: 10.5).monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Spacer()
                }
                .environment(\.layoutDirection, .leftToRight)
            case .currency(let source, let conversions):
                VStack(alignment: .leading, spacing: 5) {
                    Text(source).font(.system(size: 13.5, weight: .bold).monospacedDigit())
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                        ForEach(conversions, id: \.code) { item in
                            Text(item.formatted)
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
                        }
                    }
                }
            case .unitConversion(let src, let dst):
                HStack(spacing: 9) {
                    Text(src).font(.system(size: 13.5, weight: .medium)).foregroundStyle(.secondary)
                    Image(systemName: "arrow.forward").font(.system(size: 11.5, weight: .bold)).foregroundStyle(accent)
                    Text(dst).font(.system(size: 15.5, weight: .bold)).textSelection(.enabled)
                    Spacer()
                }
            case .mathResult(let expr, let result):
                VStack(alignment: .leading, spacing: 2) {
                    Text(expr).font(.system(size: 11).monospaced()).foregroundStyle(.secondary)
                    Text("= \(result)").font(.system(size: 19, weight: .bold).monospacedDigit()).textSelection(.enabled)
                }
                .environment(\.layoutDirection, .leftToRight)
            case .formattedJSON(let pretty):
                ScrollView {
                    Text(pretty)
                        .font(.system(size: 10.5).monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 104)
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(accent.opacity(colorScheme == .dark ? 0.28 : 0.35), lineWidth: 0.9))
    }
}
