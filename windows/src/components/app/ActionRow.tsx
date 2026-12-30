import React, { useEffect, useRef, useState } from "react";
import { ArrowLeft, ArrowLeftRight } from "lucide-react";
import { MicField } from "./ui";
import { ExpressiveServiceIcon } from "../ExpressiveServiceIcon";
import { useStrings } from "../../lib/i18n";
import { ALL_LANGUAGES, getLanguageMeta } from "../../lib/languages";
import { rankActions, shortList, targetLanguages, VISIBLE_COUNT } from "../../lib/popup/core";
import { loadRecentLanguages, loadUseCounts } from "../../lib/popup/storage";
import type { AppSettings, TranslationLanguage, WritingAction, WritingTone } from "../../types/rital";

/** Android's widths: under them the tiles lose their icons and "More" becomes "⋯". */
const WIDTH_FOR_ICONS = 390;
const WIDTH_FOR_MORE_LABEL = 300;
const BEST_TONES: WritingTone[] = ["formal", "friendly", "concise"];

interface Option {
  id: string;
  label: string;
  onClick: () => void;
  selected?: boolean;
  icon?: React.ReactNode;
  emoji?: string;
}

/** The ranked row of the "Chat with AI" page: the best three, "More", and the language and tone panels. */
export const ActionRow: React.FC<{
  settings: AppSettings;
  text: string;
  services: WritingAction[];
  tones: WritingTone[];
  activeAction: WritingAction | null;
  activeTone: WritingTone;
  activeLang: TranslationLanguage;
  reducedMotion: boolean;
  onRun: (action: WritingAction) => void;
  onTone: (tone: WritingTone) => void;
  onLanguage: (lang: TranslationLanguage) => void;
  onSwap: () => void;
  onExpandedChange?: (expanded: boolean) => void;
}> = ({ settings, text, services, tones, activeAction, activeTone, activeLang, reducedMotion, onRun, onTone, onLanguage, onSwap, onExpandedChange }) => {
  const ar = settings.uiLanguage === "ar";
  const t = useStrings(settings.uiLanguage);
  const [panel, setPanel] = useState<"actions" | "languages" | "tones">("actions");
  const [expanded, setExpanded] = useState(false);
  useEffect(() => onExpandedChange?.(expanded), [expanded]);
  const [query, setQuery] = useState("");
  const [emptyHint, setEmptyHint] = useState(false);
  const box = useRef<HTMLDivElement | null>(null);
  const [width, setWidth] = useState(0);
  const empty = !text.trim();

  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const observer = new ResizeObserver(([entry]) => setWidth(entry.contentRect.width));
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  useEffect(() => {
    if (!empty) setEmptyHint(false);
    else {
      setPanel("actions");
      setExpanded(false);
    }
  }, [empty]);

  const open = (next: "actions" | "languages" | "tones") => {
    setPanel(next);
    setExpanded(false);
    setQuery("");
  };

  const actionOption = (action: WritingAction): Option => ({
    id: action,
    label: settings.customServiceTitles?.[action]?.trim() || t.actions[action],
    icon: <ExpressiveServiceIcon id={action} size={18} />,
    selected: activeAction === action,
    onClick: () => {
      if (empty) return setEmptyHint(true);
      if (action === "translate") return open("languages");
      if (action === "toneChange") return open("tones");
      onRun(action);
    },
  });

  let all: Option[];
  let best: Option[];
  let matches = 1;
  if (panel === "actions") {
    const ranked = rankActions({ text: text.slice(0, 512), uiLanguage: settings.uiLanguage, enabled: services, useCounts: loadUseCounts() });
    all = ranked.filter((a): a is WritingAction => a !== "convert").map(actionOption);
    best = all.slice(0, VISIBLE_COUNT);
  } else if (panel === "tones") {
    const ordered = [...BEST_TONES, ...tones.filter((tone) => !BEST_TONES.includes(tone))];
    const selected = activeAction === "toneChange" ? activeTone : null;
    const option = (tone: WritingTone): Option => ({ id: tone, label: t.tones[tone], selected: tone === selected, onClick: () => onTone(tone) });
    all = ordered.map(option);
    best = shortList(ordered, selected).map(option);
  } else {
    const languages = targetLanguages({
      text: text.slice(0, 512),
      defaultTarget: settings.defaultTranslateTarget,
      recent: loadRecentLanguages(),
      pinned: settings.pinnedTranslationLanguages,
      all: ALL_LANGUAGES,
    });
    const selected = activeAction === "translate" && activeLang !== "auto" ? activeLang : null;
    const option = (id: TranslationLanguage): Option => {
      const meta = getLanguageMeta(id);
      return { id, label: ar ? meta.ar : meta.en, emoji: meta.flag, selected: id === selected, onClick: () => onLanguage(id) };
    };
    const q = query.trim().toLowerCase();
    const found = languages.filter((id) => {
      const meta = getLanguageMeta(id);
      return !q || [meta.ar, meta.en, meta.native, meta.iso].some((s) => s.toLowerCase().includes(q));
    });
    matches = found.length;
    const swap: Option = {
      id: "swap",
      label: ar ? "تبديل اللغتين" : "Swap languages",
      icon: <ArrowLeftRight size={18} />,
      onClick: () => (empty ? setEmptyHint(true) : onSwap()),
    };
    all = [swap, ...found.map(option)];
    best = [swap, ...shortList(languages, selected).map(option)];
  }

  const shown = expanded ? all : best;
  const showsIcons = expanded || width >= WIDTH_FOR_ICONS;
  const hasSelection = shown.some((o) => o.selected);
  const moreLabel = expanded ? t.actions.less : t.actions.more;

  const tile = (option: Option, style: "normal" | "suggested" | "selected" | "quiet", order: number, textOnly?: string | null) => {
    const content = textOnly === undefined ? option.label : textOnly;
    return (
      <button
        key={`${panel}-${option.id}`}
        type="button"
        aria-label={option.label}
        aria-pressed={style === "selected" || undefined}
        title={option.label}
        onClick={option.onClick}
        className="app-tap min-w-11 h-11 max-w-full rounded-[10px] border flex items-center justify-center gap-2 px-[11px] text-[13.5px] font-medium"
        style={{
          background: style === "selected" ? "color-mix(in srgb, var(--accent-primary) 18%, transparent)" : "var(--surface-elevated)",
          borderColor:
            style === "selected"
              ? "var(--accent-primary)"
              : style === "suggested"
              ? "color-mix(in srgb, var(--accent-primary) 60%, transparent)"
              : "transparent",
          color: style === "quiet" ? "var(--text-muted)" : "var(--text-primary)",
          animation: reducedMotion ? undefined : `tile-show 180ms linear ${Math.min(order, 8) * 30}ms backwards`,
        }}
      >
        {option.icon && (showsIcons || content === null) && <span className="inline-flex shrink-0">{option.icon}</span>}
        {option.emoji && showsIcons && <span aria-hidden="true">{option.emoji}</span>}
        {content !== null && <span className="truncate">{content}</span>}
      </button>
    );
  };

  return (
    <div ref={box} className="shrink-0 space-y-2">
      {panel === "languages" && expanded && (
        <MicField
          value={query}
          onChange={setQuery}
          hint={t.common.searchLanguages}
          speakLabel={ar ? "تحدّث" : "Speak"}
        />
      )}
      <div className="flex flex-wrap gap-2">
        {panel !== "actions" &&
          tile({ id: "back", label: t.common.back, icon: <ArrowLeft size={18} className="rtl:-scale-x-100" />, onClick: () => open("actions") }, "quiet", 0, null)}
        {shown.map((option, i) => tile(option, option.selected ? "selected" : i === 0 && !hasSelection ? "suggested" : "normal", i))}
        {(all.length > best.length || expanded) &&
          tile(
            { id: "more", label: moreLabel, onClick: () => setExpanded((v) => !v) },
            "quiet",
            shown.length,
            expanded || (panel === "actions" && width >= WIDTH_FOR_MORE_LABEL) ? moreLabel : "⋯",
          )}
      </div>
      {matches === 0 && <div className="text-[13px] text-[var(--text-muted)]">{t.common.noResults}</div>}
      {emptyHint && <div role="status" className="text-[12px] text-[var(--text-muted)]">{ar ? "اكتب أو الصق نصًا أولًا." : "Type or paste some text first."}</div>}
    </div>
  );
};
