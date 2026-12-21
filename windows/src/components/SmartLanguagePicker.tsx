import React, { useMemo, useState } from "react";
import { Check, Pin, Search, X } from "lucide-react";
import { ALL_LANGUAGES, DEFAULT_PINNED_LANGUAGES } from "../lib/languages";
import { AppLanguage, TranslationLanguage } from "../types/rital";

interface SmartLanguagePickerProps {
  uiLanguage: AppLanguage;
  selectedLanguage: TranslationLanguage;
  pinnedLanguages: TranslationLanguage[];
  onSelect: (lang: TranslationLanguage) => void;
  onTogglePin: (lang: TranslationLanguage) => void;
  onSearchFocusChange?: (focused: boolean) => void;
}

export const SmartLanguagePicker: React.FC<SmartLanguagePickerProps> = ({
  uiLanguage,
  selectedLanguage,
  pinnedLanguages,
  onSelect,
  onTogglePin,
  onSearchFocusChange,
}) => {
  const [query, setQuery] = useState("");
  const ar = uiLanguage === "ar";
  const effectivePinned = pinnedLanguages.length > 0 ? pinnedLanguages : DEFAULT_PINNED_LANGUAGES;

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return ALL_LANGUAGES;
    return ALL_LANGUAGES.filter(
      (l) =>
        l.ar.toLowerCase().includes(q) ||
        l.en.toLowerCase().includes(q) ||
        l.native.toLowerCase().includes(q) ||
        l.iso.toLowerCase().includes(q)
    );
  }, [query]);

  return (
    <div className="obsidian-surface rounded-xl p-2 space-y-2 border border-[var(--surface-border)] shadow-2xl">
      {/* Search Bar */}
      <div className="flex items-center gap-1.5 obsidian-card rounded-lg px-2 py-1">
        <Search size={12} className="text-[var(--text-muted)]" />
        <input
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          onFocus={() => onSearchFocusChange?.(true)}
          onBlur={() => onSearchFocusChange?.(false)}
          placeholder={ar ? "ابحث عن لغة..." : "Search languages..."}
          className="flex-1 bg-transparent border-0 outline-none text-[11px] text-[var(--text-primary)] placeholder:text-[var(--text-muted)]"
        />
        {query && (
          <button
            type="button"
            onClick={() => setQuery("")}
            className="text-[var(--text-muted)] bg-transparent border-0 cursor-pointer"
          >
            <X size={11} />
          </button>
        )}
      </div>

      {/* Pinned Chips */}
      {!query.trim() && (
        <div className="space-y-1">
          <div className="text-[10px] font-semibold text-[var(--text-muted)] px-1">
            {ar ? "اللغات المثبّتة والمقترحة" : "Pinned & Suggested"}
          </div>
          <div className="flex flex-wrap gap-1">
            {effectivePinned.map((id) => {
              const meta = ALL_LANGUAGES.find((l) => l.id === id);
              if (!meta) return null;
              const active = id === selectedLanguage;
              return (
                <button
                  key={id}
                  type="button"
                  onClick={() => onSelect(id)}
                  className={`px-2 py-1 rounded-full text-[10px] flex items-center gap-1 cursor-pointer border transition ${
                    active
                      ? "border-[var(--accent-primary)] bg-white/15 font-bold"
                      : "border-[var(--surface-border)] bg-white/5 hover:bg-white/10"
                  }`}
                >
                  <span>{meta.flag}</span>
                  <span>{ar ? meta.ar : meta.en}</span>
                </button>
              );
            })}
          </div>
        </div>
      )}

      {/* All Languages List with Pin/Unpin */}
      <div className="max-h-36 overflow-y-auto space-y-0.5 pe-0.5">
        {filtered.map((lang) => {
          const active = lang.id === selectedLanguage;
          const pinned = effectivePinned.includes(lang.id);
          return (
            <div
              key={lang.id}
              className={`flex items-center justify-between gap-1 px-2 py-1 rounded-lg ${
                active ? "bg-white/12" : "hover:bg-white/7"
              }`}
            >
              <button
                type="button"
                onClick={() => onSelect(lang.id)}
                className="flex-1 flex items-center gap-2 text-start bg-transparent border-0 cursor-pointer text-[var(--text-primary)]"
              >
                <span className="text-xs">{lang.flag}</span>
                <div className="min-w-0 flex-1">
                  <div className={`text-[11px] truncate ${active ? "font-bold" : ""}`}>
                    {ar ? lang.ar : lang.en}
                  </div>
                  <div className="text-[9px] text-[var(--text-muted)] truncate">{lang.native}</div>
                </div>
                {active && <Check size={12} className="text-[var(--accent-primary)]" />}
              </button>
              <button
                type="button"
                onClick={() => onTogglePin(lang.id)}
                className={`w-6 h-6 rounded-full flex items-center justify-center bg-transparent border-0 cursor-pointer ${
                  pinned ? "text-[var(--accent-primary)]" : "text-[var(--text-muted)] hover:text-white"
                }`}
                title={pinned ? (ar ? "إلغاء التثبيت" : "Unpin") : ar ? "تثبيت اللغة" : "Pin"}
              >
                <Pin size={11} className={pinned ? "fill-current" : ""} />
              </button>
            </div>
          );
        })}
      </div>
    </div>
  );
};
