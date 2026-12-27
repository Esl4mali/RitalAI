import RitalAICore
import SwiftUI

public struct SmartLanguagePickerView: View {
    @ObservedObject var settings: SettingsStore
    public let selectedLanguage: TranslationLanguage
    @Binding public var searchQuery: String
    public let onSelect: (TranslationLanguage) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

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
        VStack(alignment: .leading, spacing: 6) {
            searchBar

            if !isSearching {
                pinnedStrip
            }

            allLanguagesList
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.ultraThinMaterial))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.16), lineWidth: 0.9)
        )
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField(l10n.searchLanguagesPlaceholder, text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.clear)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    private var pinnedStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(l10n.pinnedLanguagesTitle)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(settings.pinnedTranslationLanguages) { lang in
                        let isSelected = selectedLanguage == lang
                        Button {
                            onSelect(lang)
                        } label: {
                            HStack(spacing: 4) {
                                Text(lang.flagEmoji)
                                    .font(.system(size: 11))
                                Text(l10n.shortLanguageTitle(for: lang))
                                    .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule().fill(isSelected ? themePrimary.opacity(0.24) : Color.primary.opacity(0.065))
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    isSelected ? themePrimary.opacity(0.65) : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.14),
                                    lineWidth: 0.8
                                )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var allLanguagesList: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !isSearching {
                Text(l10n.allLanguagesTitle)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 2)
            }

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(filteredLanguages) { lang in
                        languageRow(lang)
                    }
                }
            }
            .frame(maxHeight: 122)
        }
    }

    private func languageRow(_ lang: TranslationLanguage) -> some View {
        let isSelected = selectedLanguage == lang
        let isPinned = settings.isLanguagePinned(lang)

        return HStack(spacing: 6) {
            Button {
                onSelect(lang)
            } label: {
                HStack(spacing: 7) {
                    Text(lang.flagEmoji)
                        .font(.system(size: 12.5))
                    VStack(alignment: .leading, spacing: 0.5) {
                        Text(l10n.title(for: lang))
                            .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(lang.nativeName)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(themePrimary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(reduceMotion ? .easeOut(duration: 0.12) : AuraMotion.snappy) {
                    settings.togglePinnedLanguage(lang)
                }
            } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isPinned ? themePrimary : Color.secondary.opacity(0.75))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(isPinned ? themePrimary.opacity(0.14) : Color.clear))
            }
            .buttonStyle(.plain)
            .help(isPinned ? l10n.unpinLanguage : l10n.pinLanguage)
            .accessibilityLabel(isPinned ? l10n.unpinLanguage : l10n.pinLanguage)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? themePrimary.opacity(0.12) : Color.clear)
        )
    }
}
