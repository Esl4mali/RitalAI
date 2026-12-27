// Popup logic without React or Tauri: ranking, stages and language order. Tested by `npm test`.
import type { AppLanguage, TranslationLanguage, WritingAction } from "../../types/rital";
import { containsMostlyArabic, detectSourceISO } from "./detect.ts";

export const VISIBLE_COUNT = 3;
const LONG_TEXT_CHARS = 160;
const MAX_USAGE_BONUS = 3;
const USES_PER_BONUS = 4;
const MAX_COUNT = 40;

export type SmartAction = WritingAction | "convert";
export type UseCounts = Record<string, number>;

export interface RankContext {
  text: string;
  uiLanguage: AppLanguage;
  /** The user's order, already without disabled tools. */
  enabled: WritingAction[];
  isEditable?: boolean;
  hasConversion?: boolean;
  useCounts?: UseCounts;
}

export function isForeign(text: string, uiLanguage: AppLanguage): boolean {
  if (!/\p{L}/u.test(text)) return false;
  const detected = detectSourceISO(text);
  // One foreign word inside an Arabic sentence doesn't make the sentence foreign.
  if (uiLanguage === "ar") return detected === "fa" || detected === "ur" || !containsMostlyArabic(text);
  return detected !== "en";
}

/** Orders the popup's actions. The first three are the ones shown before "More". */
export function rankActions(context: RankContext): SmartAction[] {
  const { text, enabled, isEditable = false, hasConversion = false, useCounts = {} } = context;
  const foreign = isForeign(text, context.uiLanguage);
  const long = text.trim().length >= LONG_TEXT_CHARS;

  // Decided by the text alone; habits can never move these.
  let strong: WritingAction[] = [];
  if (!hasConversion) {
    if (foreign && isEditable) strong = ["translate", "fixGrammar", "rewrite"];
    else if (foreign) strong = ["translate"];
    else if (isEditable) strong = ["fixGrammar", "rewrite", "translate"];
    else if (long) strong = ["summarize"];
  }
  strong = strong.filter((a) => enabled.includes(a));

  // Correcting text the user can't edit is rarely useful, so reading tools follow a strong signal.
  const hints: WritingAction[] =
    !isEditable && (hasConversion || foreign || long) ? ["translate", "summarize", "explain"] : [];

  /** Frequent tools climb a few places at most. */
  const bonus = (a: string) => Math.min(Math.max(Math.floor((useCounts[a] ?? 0) / USES_PER_BONUS), 0), MAX_USAGE_BONUS);
  const ordered = [...new Set([...hints.filter((a) => enabled.includes(a)), ...enabled])]
    .filter((a) => !strong.includes(a))
    .map((action, index) => ({ action, rank: index - bonus(action) }))
    .sort((a, b) => a.rank - b.rank)
    .map((item) => item.action);

  return [...(hasConversion ? (["convert"] as const) : []), ...strong, ...ordered];
}

/** Counts only: no text, no time, nothing that leaves the device. */
export function recordUse(counts: UseCounts, id: string): UseCounts {
  const next = { ...counts, [id]: (counts[id] ?? 0) + 1 };
  if (next[id] <= MAX_COUNT) return next;
  // Halving keeps old habits from outweighing new ones for ever.
  return Object.fromEntries(
    Object.entries(next)
      .map(([key, value]) => [key, Math.floor(value / 2)] as const)
      .filter(([, value]) => value > 0)
  );
}

export type PopupPanel = "actions" | "languages" | "tones" | "engines" | "ask";
export type PopupResultKind = "none" | "text" | "conversion";

/** What is visible and where Back leads. Text, output and errors live in the component. */
export interface PopupState {
  panel: PopupPanel;
  /** "More" or "…" is open, so the row lists every option instead of the best three. */
  expanded: boolean;
  result: PopupResultKind;
  /** The "…" under a result. */
  tools: boolean;
  /** Opened without text, so the input stays available. */
  hasInput: boolean;
  /** Opened empty and the user chose Ask, so the input is a question. */
  asking: boolean;
  /** The preview of the text was clicked. */
  editing: boolean;
}

export const initialState = (hasInput = false): PopupState => ({
  panel: "actions",
  expanded: false,
  result: "none",
  tools: false,
  hasInput,
  asking: false,
  editing: false,
});

export const showsInput = (s: PopupState) => s.editing || (s.hasInput && s.result === "none");

export const openPanel = (s: PopupState, panel: PopupPanel): PopupState => ({
  ...s,
  panel,
  expanded: false,
  tools: false,
  asking: false,
  editing: false,
});

/** The Back tile in the row: other options, same result. Engines are reached from a translation. */
export const leavePanel = (s: PopupState) => openPanel(s, s.panel === "engines" ? "languages" : "actions");

export const showResult = (s: PopupState, result: PopupResultKind = "text"): PopupState => ({
  ...s,
  result,
  expanded: false,
  tools: false,
  editing: false,
});

/** One stage back, or null when the popup should close. */
export function back(s: PopupState): PopupState | null {
  if (s.tools) return { ...s, tools: false };
  if (s.editing) return { ...s, editing: false };
  if (s.panel === "engines") return leavePanel(s);
  if (s.expanded) return { ...s, expanded: false };
  if (s.result !== "none") return { ...s, result: "none" };
  if (s.asking) return { ...s, asking: false };
  if (s.panel !== "actions") return leavePanel(s);
  return null;
}

/** The best three options, always keeping the selected one in sight. */
export function shortList<T>(all: T[], selected: T | null): T[] {
  const best = all.slice(0, VISIBLE_COUNT);
  if (selected === null || best.includes(selected) || !all.includes(selected)) return best;
  return [...best.slice(0, -1), selected];
}

export interface LanguageInfo {
  id: TranslationLanguage;
  iso: string;
}

export interface TargetsContext {
  text: string;
  defaultTarget: TranslationLanguage;
  recent: TranslationLanguage[];
  pinned: TranslationLanguage[];
  all: LanguageInfo[];
}

/**
 * Targets for the popup row: the chosen default, the opposite of the text, recents, pins, the rest.
 * The language the text is already in goes last, because translating into it does nothing.
 */
export function targetLanguages({ text, defaultTarget, recent, pinned, all }: TargetsContext): TranslationLanguage[] {
  const pair: TranslationLanguage[] = containsMostlyArabic(text) ? ["english", "arabic"] : ["arabic", "english"];
  const ordered = [...new Set([defaultTarget, ...pair, ...recent, ...pinned, ...all.map((l) => l.id)])].filter(
    (id) => id !== "auto"
  );
  const source = /\p{L}/u.test(text) ? detectSourceISO(text) : null;
  const isSource = (id: TranslationLanguage) => all.find((l) => l.id === id)?.iso === source;
  return [...ordered.filter((id) => !isSource(id)), ...ordered.filter(isSource)];
}

export function recordRecent(recent: TranslationLanguage[], used: TranslationLanguage): TranslationLanguage[] {
  if (used === "auto") return recent;
  return [used, ...recent.filter((l) => l !== used)].slice(0, 6);
}

export interface ResumeGate {
  beginRun: () => void;
  bindError: () => number;
  invalidate: (onClearError?: () => void) => void;
  prepareResume: (onResume: () => void, onClearStaleError?: () => void) => () => void;
  currentToken: () => number;
  boundErrorToken: () => number | null;
}

/**
 * Tracks resumable error tokens across text edits and async auth/consent flows.
 * Token is bound when a resumable error occurs (not when the user clicks).
 * Any text edit invalidates the token and clears the stale resumable error.
 */
export function createResumeGate(): ResumeGate {
  let token = 1;
  let errorToken: number | null = null;

  return {
    beginRun() {
      token += 1;
      errorToken = null;
    },
    bindError() {
      errorToken = token;
      return token;
    },
    invalidate(onClearError?: () => void) {
      token += 1;
      if (errorToken !== null) {
        errorToken = null;
        onClearError?.();
      }
    },
    prepareResume(onResume: () => void, onClearStaleError?: () => void) {
      const bound = errorToken;
      return () => {
        if (bound !== null && token === bound && errorToken === bound) {
          errorToken = null;
          onResume();
        } else {
          onClearStaleError?.();
        }
      };
    },
    currentToken() {
      return token;
    },
    boundErrorToken() {
      return errorToken;
    },
  };
}
