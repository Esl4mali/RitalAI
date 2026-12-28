import RitalAICore
import SwiftUI

public struct SmartLanguagePickerView: View {
    @ObservedObject var settings: SettingsStore
    public let selectedLanguage: TranslationLanguage
    @Binding public var searchQuery: String
    public let onSelect: (TranslationLanguage) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var langNS

    private var l10n: L10n { settings.l10n }
    private var themePrimary: Color { settings.readableAccent(for: colorScheme) }

    public init(
        settings: SettingsStore,
        selectedLanguage: TranslationLanguage,
        searchQuery: Binding<String>,
        onSelect: @escaping (TranslationLanguage) -> Void
    ) {
        self.settings = settings
        self.selectedLanguage = selectedLanguage
        self._searchQuery = searchQuery
        self.onSelect = onSelect
    }

    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var filteredLanguages: [TranslationLanguage] {
        TranslationLanguage.allCases.filter { $0.matchesSearch(searchQuery) }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            searchBar

            if !isSearching {
                pinnedStrip
                    .clipped()
                    .geometryGroup()
                    .transition(.opacity)
            }

            allLanguagesList
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.ultraThinMaterial))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.16), lineWidth: 0.9)
        )
        .animation(AuraMotion.morph(AuraMotion.reduced, reduceMotion: reduceMotion), value: isSearching)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField(l10n.searchLanguagesPlaceholder, text: $searchQuery)
                    .voiceField(l10n)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .accessibilityLabel(l10n.searchLanguagesPlaceholder)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.clear)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5.5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    private var pinnedStrip: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(l10n.pinnedLanguagesTitle)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(settings.pinnedTranslationLanguages) { lang in
                        let isSelected = selectedLanguage == lang
                        Button {
                            withAnimation(AuraMotion.morph(AuraMotion.snappy, reduceMotion: reduceMotion)) {
                                onSelect(lang)
                            }
                        } label: {
                            HStack(spacing: 4.5) {
                                Text(lang.flagEmoji)
                                    .font(.system(size: 12))
                                Text(l10n.shortLanguageTitle(for: lang))
                                    .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(themePrimary.opacity(colorScheme == .dark ? 0.24 : 0.18))
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(themePrimary.opacity(0.70), lineWidth: 0.9)
                                        )
                                        .morphMatchedGeometry(id: "pinnedLangChip", in: langNS, reduceMotion: reduceMotion)
                                } else {
                                    Capsule()
                                        .fill(Color.primary.opacity(0.065))
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.16), lineWidth: 0.8)
                                        )
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(l10n.title(for: lang))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var allLanguagesList: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !isSearching {
                Text(l10n.allLanguagesTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 2)
            }

            if filteredLanguages.isEmpty {
                Text(l10n.noLanguageMatch)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 14)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredLanguages) { lang in
                            languageRow(lang)
                        }
                    }
                }
                .frame(maxHeight: 132)
            }
        }
    }

    private func languageRow(_ lang: TranslationLanguage) -> some View {
        let isSelected = selectedLanguage == lang
        let isPinned = settings.isLanguagePinned(lang)

        return HStack(spacing: 6) {
            Button {
                withAnimation(AuraMotion.morph(AuraMotion.snappy, reduceMotion: reduceMotion)) {
                    onSelect(lang)
                }
            } label: {
                HStack(spacing: 7) {
                    Text(lang.flagEmoji)
                        .font(.system(size: 13))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l10n.title(for: lang))
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(lang.nativeName)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(themePrimary)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .opacity))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(l10n.title(for: lang)) — \(lang.nativeName)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            Button {
                withAnimation(AuraMotion.morph(AuraMotion.snappy, reduceMotion: reduceMotion)) {
                    settings.togglePinnedLanguage(lang)
                }
            } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isPinned ? themePrimary : Color.secondary.opacity(0.80))
                    .contentTransition(reduceMotion ? ContentTransition.identity : .symbolEffect(.replace))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(isPinned ? themePrimary.opacity(0.14) : Color.clear))
            }
            .buttonStyle(.plain)
            .help(isPinned ? l10n.unpinLanguage : l10n.pinLanguage)
            .accessibilityLabel("\(isPinned ? l10n.unpinLanguage : l10n.pinLanguage) \(l10n.title(for: lang))")
            .accessibilityAddTraits(isPinned ? .isSelected : [])
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(themePrimary.opacity(0.14))
                    .morphMatchedGeometry(id: "selectedLangRow", in: langNS, reduceMotion: reduceMotion)
            }
        }
    }
}
