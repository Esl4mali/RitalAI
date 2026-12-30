import React, { useMemo, useState, useRef } from "react";
import { VoiceButton } from "./menu/VoiceButton";
import { motion, useReducedMotion } from "framer-motion";
import { Check, Pin, Search, X } from "lucide-react";
import { useStrings } from "../lib/i18n";
import { ALL_LANGUAGES, DEFAULT_PINNED_LANGUAGES } from "../lib/languages";
import { MORPH_SNAP, morphTransition } from "../lib/motion";
import type { AppLanguage, TranslationLanguage } from "../types/rital";

interface SmartLanguagePickerProps {
  uiLanguage: AppLanguage;
  selectedLanguage: TranslationLanguage;
  pinnedLanguages: TranslationLanguage[];
  onSelect: (lang: TranslationLanguage) => void;
  onTogglePin: (lang: TranslationLanguage) => void;
  onSearchFocusChange?: (focused: boolean) => void;
  reducedMotion?: boolean;
}

export const SmartLanguagePicker: React.FC<SmartLanguagePickerProps> = ({
  uiLanguage,
  selectedLanguage,
  pinnedLanguages,
  onSelect,
  onTogglePin,
  onSearchFocusChange,
  reducedMotion,
}) => {
  const searchRef = useRef<HTMLInputElement>(null);
  const [query, setQuery] = useState("");
  const prefersReduced = useReducedMotion();
  const reduced = Boolean(reducedMotion ?? prefersReduced);
  const ar = uiLanguage === "ar";
  const t = useStrings(uiLanguage);
  const effectivePinned = pinnedLanguages.length > 0 ? pinnedLanguages : DEFAULT_PINNED_LANGUAGES;
  const focusRing = "outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";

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
    <div className="obsidian-surface rounded-xl p-2 space-y-2 border border-[var(--control-border)] shadow-2xl">
      {/* Search Bar */}
      <div className="flex items-center gap-1.5 rounded-lg px-2 py-1.5 bg-[var(--input-bg)] border border-[var(--control-border)]">
        <Search size={12} className="text-[var(--text-muted)] shrink-0" />
        <input
          ref={searchRef}
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          onFocus={() => onSearchFocusChange?.(true)}
          onBlur={() => onSearchFocusChange?.(false)}
          placeholder={t.common.searchLanguages}
          aria-label={t.common.searchLanguages}
          className={`flex-1 bg-transparent border-0 text-xs text-[var(--text-primary)] placeholder:text-[var(--text-muted)] ${focusRing} rounded`}
        />
        <VoiceButton field={searchRef} label={uiLanguage === "ar" ? "تحدّث" : "Speak"} size={22} />
        {query && (
          <button
            type="button"
            onClick={() => setQuery("")}
            aria-label={t.common.clearSearch}
            className={`text-[var(--text-muted)] hover:text-[var(--text-primary)] bg-transparent border-0 cursor-pointer rounded transition-colors duration-150 ${focusRing}`}
          >
            <X size={12} />
          </button>
        )}
      </div>

      {/* Pinned Chips */}
      {!query.trim() && (
        <div className="space-y-1.5">
          <div className="text-[11px] font-semibold text-[var(--text-muted)] px-1">
            {ar ? "اللغات المثبّتة والمقترحة" : "Pinned & Suggested"}
          </div>
          <div className="flex flex-wrap gap-1.5">
            {effectivePinned.map((id) => {
              const meta = ALL_LANGUAGES.find((l) => l.id === id);
              if (!meta) return null;
              const active = id === selectedLanguage;
              return (
                <button
                  key={id}
                  type="button"
                  onClick={() => onSelect(id)}
                  aria-pressed={active}
                  className={`relative px-2.5 py-1 rounded-full text-[11px] flex items-center gap-1 cursor-pointer border transition-colors duration-150 ${focusRing} ${
                    active
                      ? "border-transparent font-semibold text-[var(--text-primary)]"
                      : "border-[var(--control-border)] bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)] text-[var(--text-secondary)]"
                  }`}
                >
                  {active && (
                    <motion.span
                      layoutId="smart-lang-active-chip"
                      aria-hidden="true"
                      className="pointer-events-none absolute inset-0 rounded-full bg-[var(--control-bg-active)] border border-[var(--accent-text)]"
                      transition={morphTransition(MORPH_SNAP, reduced)}
                    />
                  )}
                  <span className="relative z-10">{meta.flag}</span>
                  <span className="relative z-10">{ar ? meta.ar : meta.en}</span>
                </button>
              );
            })}
          </div>
        </div>
      )}

      {/* All Languages List with Pin/Unpin */}
      <div className="max-h-36 overflow-y-auto space-y-0.5 pe-0.5">
        {filtered.length === 0 ? (
          <div className="text-[11px] text-[var(--text-muted)] text-center py-4">
            {t.common.noResults}
          </div>
        ) : (
          filtered.map((lang) => {
            const active = lang.id === selectedLanguage;
            const pinned = effectivePinned.includes(lang.id);
            const langName = ar ? lang.ar : lang.en;
            return (
              <div
                key={lang.id}
                className={`flex items-center justify-between gap-1 px-2 py-1.5 rounded-lg transition-colors duration-150 ${
                  active ? "bg-[var(--control-bg-active)]" : "hover:bg-[var(--control-bg-hover)]"
                }`}
              >
                <button
                  type="button"
                  onClick={() => onSelect(lang.id)}
                  className={`flex-1 flex items-center gap-2 text-start bg-transparent border-0 cursor-pointer text-[var(--text-primary)] rounded ${focusRing}`}
                >
                  <span className="text-xs">{lang.flag}</span>
                  <div className="min-w-0 flex-1">
                    <div className={`text-xs truncate ${active ? "font-semibold" : ""}`}>{langName}</div>
                    <div className="text-[11px] text-[var(--text-muted)] truncate">{lang.native}</div>
                  </div>
                  {active && <Check size={13} style={{ color: "var(--accent-text)" }} />}
                </button>
                <button
                  type="button"
                  onClick={() => onTogglePin(lang.id)}
                  aria-label={`${pinned ? t.common.unpin : t.common.pin} ${langName}`}
                  aria-pressed={pinned}
                  className={`w-6 h-6 rounded-full flex items-center justify-center bg-transparent border-0 cursor-pointer transition-colors duration-150 ${focusRing} ${
                    pinned ? "" : "text-[var(--text-muted)] hover:text-[var(--text-primary)]"
                  }`}
                  style={pinned ? { color: "var(--accent-text)" } : undefined}
                  title={pinned ? t.common.unpin : t.common.pin}
                >
                  <Pin size={12} className={pinned ? "fill-current" : ""} />
                </button>
              </div>
            );
          })
        )}
      </div>
    </div>
  );
};
