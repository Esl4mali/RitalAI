// Local habits of the popup. Kept in the webview's storage, never sent anywhere.
import type { TranslationLanguage } from "../../types/rital";
import { recordRecent, recordUse, type UseCounts } from "./core";

const COUNTS = "rital.popup.useCounts";
const RECENT = "rital.popup.recentLanguages";

function read<T>(key: string, fallback: T): T {
  try {
    const raw = localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : fallback;
  } catch {
    return fallback;
  }
}

export const loadUseCounts = () => read<UseCounts>(COUNTS, {});
export const countUse = (id: string) => localStorage.setItem(COUNTS, JSON.stringify(recordUse(loadUseCounts(), id)));
export const loadRecentLanguages = () => read<TranslationLanguage[]>(RECENT, []);
export const rememberLanguage = (used: TranslationLanguage) =>
  localStorage.setItem(RECENT, JSON.stringify(recordRecent(loadRecentLanguages(), used)));

export function clearPopupHabits() {
  localStorage.removeItem(COUNTS);
  localStorage.removeItem(RECENT);
}
