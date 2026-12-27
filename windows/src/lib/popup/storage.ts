// Local habits of the popup. Kept in the webview's storage, never sent anywhere.
import type { TranslationLanguage } from "../../types/rital";
import { recordRecent, recordUse, type UseCounts } from "./core.ts";

const COUNTS = "rital.popup.useCounts";
const RECENT = "rital.popup.recentLanguages";

function read<T>(key: string, fallback: T): T {
  try {
    if (typeof localStorage === "undefined") return fallback;
    const raw = localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : fallback;
  } catch {
    return fallback;
  }
}

function write(key: string, value: unknown): void {
  try {
    if (typeof localStorage === "undefined") return;
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    // Ignore storage quota or sandbox security errors.
  }
}

export const loadUseCounts = () => read<UseCounts>(COUNTS, {});
export const countUse = (id: string) => write(COUNTS, recordUse(loadUseCounts(), id));
export const loadRecentLanguages = () => read<TranslationLanguage[]>(RECENT, []);
export const rememberLanguage = (used: TranslationLanguage) =>
  write(RECENT, recordRecent(loadRecentLanguages(), used));

export function clearPopupHabits(): void {
  try {
    if (typeof localStorage === "undefined") return;
    localStorage.removeItem(COUNTS);
    localStorage.removeItem(RECENT);
  } catch {
    // Ignore storage security errors.
  }
}
