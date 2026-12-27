import type { TranslationLanguage, WritingAction } from "../types/rital";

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
  "paraphrase",
  "summarize",
  "expand",
  "explain",
  "smartReply",
  "toneChange",
];

export function getLanguageMeta(id: TranslationLanguage): LanguageMeta {
  return ALL_LANGUAGES.find((l) => l.id === id) ?? ALL_LANGUAGES[0];
}
