import type { TranslationLanguage, WritingAction } from "../types/rital";
import { MORE_LANGUAGES } from "./moreLanguages.ts";

export interface LanguageMeta {
  id: TranslationLanguage;
  flag: string;
  ar: string;
  en: string;
  native: string;
  iso: string;
}

export const ALL_LANGUAGES: LanguageMeta[] = [
  { id: "auto", flag: "✨", ar: "تلقائي", en: "Auto", native: "AR ↔ EN", iso: "auto" },
  { id: "arabic", flag: "🇸🇦", ar: "العربية", en: "Arabic", native: "العربية", iso: "ar" },
  { id: "english", flag: "🇬🇧", ar: "الإنجليزية", en: "English", native: "English", iso: "en" },
  { id: "french", flag: "🇫🇷", ar: "الفرنسية", en: "French", native: "Français", iso: "fr" },
  { id: "spanish", flag: "🇪🇸", ar: "الإسبانية", en: "Spanish", native: "Español", iso: "es" },
  { id: "german", flag: "🇩🇪", ar: "الألمانية", en: "German", native: "Deutsch", iso: "de" },
  { id: "turkish", flag: "🇹🇷", ar: "التركية", en: "Turkish", native: "Türkçe", iso: "tr" },
  { id: "italian", flag: "🇮🇹", ar: "الإيطالية", en: "Italian", native: "Italiano", iso: "it" },
  { id: "portuguese", flag: "🇵🇹", ar: "البرتغالية", en: "Portuguese", native: "Português", iso: "pt" },
  { id: "russian", flag: "🇷🇺", ar: "الروسية", en: "Russian", native: "Русский", iso: "ru" },
  { id: "chinese", flag: "🇨🇳", ar: "الصينية", en: "Chinese", native: "简体中文", iso: "zh" },
  { id: "japanese", flag: "🇯🇵", ar: "اليابانية", en: "Japanese", native: "日本語", iso: "ja" },
  { id: "korean", flag: "🇰🇷", ar: "الكورية", en: "Korean", native: "한국어", iso: "ko" },
  { id: "hindi", flag: "🇮🇳", ar: "الهندية", en: "Hindi", native: "हिन्दी", iso: "hi" },
  { id: "urdu", flag: "🇵🇰", ar: "الأردية", en: "Urdu", native: "اردو", iso: "ur" },
  { id: "persian", flag: "🇮🇷", ar: "الفارسية", en: "Persian", native: "فارسی", iso: "fa" },
  { id: "dutch", flag: "🇳🇱", ar: "الهولندية", en: "Dutch", native: "Nederlands", iso: "nl" },
  { id: "indonesian", flag: "🇮🇩", ar: "الإندونيسية", en: "Indonesian", native: "Bahasa Indonesia", iso: "id" },
  { id: "polish", flag: "🇵🇱", ar: "البولندية", en: "Polish", native: "Polski", iso: "pl" },
  { id: "swedish", flag: "🇸🇪", ar: "السويدية", en: "Swedish", native: "Svenska", iso: "sv" },
  { id: "greek", flag: "🇬🇷", ar: "اليونانية", en: "Greek", native: "Ελληνικά", iso: "el" },
  { id: "ukrainian", flag: "🇺🇦", ar: "الأوكرانية", en: "Ukrainian", native: "Українська", iso: "uk" },
  ...MORE_LANGUAGES.map(([iso, ar, en, native]) => ({ id: iso, flag: "🌐", ar, en, native, iso })),
];

export const DEFAULT_PINNED_LANGUAGES: TranslationLanguage[] = [
  "auto",
  "arabic",
  "english",
  "french",
  "spanish",
  "german",
  "turkish",
];

export const ALL_SERVICES: WritingAction[] = [
  "translate",
  "fixGrammar",
  "rewrite",
  "summarize",
  "expand",
  "explain",
  "smartReply",
  "toneChange",
];

const BY_ID = new Map(ALL_LANGUAGES.map((l) => [l.id, l]));

/** A language code as typed ("PT-br" is "pt-BR"), or null when it cannot be one. Matches the check in models.rs. */
export function languageCode(typed: string): string | null {
  const [first, ...rest] = typed.trim().replace(/_/g, "-").split("-");
  if (!/^[a-z]{2,3}$/i.test(first) || rest.length > 2 || rest.some((part) => !/^[a-z0-9]{2,8}$/i.test(part))) return null;
  const region = (part: string) =>
    part.length === 2 ? part.toUpperCase() : part.length === 4 ? part[0].toUpperCase() + part.slice(1).toLowerCase() : part;
  return [first.toLowerCase(), ...rest.map(region)].join("-");
}

export function getLanguageMeta(id: TranslationLanguage): LanguageMeta {
  const known = BY_ID.get(id);
  if (known) return known;
  const code = languageCode(id);
  return code ? { id: code, flag: "🌐", ar: `رمز ${code}`, en: `Code ${code}`, native: code, iso: code } : ALL_LANGUAGES[0];
}

/** The languages among `ids` that a search finds. A code none of them has is offered as it is. */
export function searchLanguages(ids: TranslationLanguage[], query: string): TranslationLanguage[] {
  const q = query.trim().toLowerCase();
  if (!q) return ids;
  const found = ids.filter((id) => {
    const m = getLanguageMeta(id);
    return [m.ar, m.en, m.native, m.iso].some((name) => name.toLowerCase().includes(q));
  });
  // The one whose code was typed comes first: "it" is Italian before it is a part of "Lithuanian".
  const exact = (id: TranslationLanguage) => getLanguageMeta(id).iso.toLowerCase() === q;
  const code = languageCode(query);
  const isKnown = ALL_LANGUAGES.some((l) => l.iso.toLowerCase() === code?.toLowerCase());
  return [...found.filter(exact), ...found.filter((id) => !exact(id)), ...(code && !isKnown && !found.some(exact) ? [code] : [])];
}
