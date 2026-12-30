import React, { useState } from "react";
import { CircleArrowDown } from "lucide-react";
import { installUpdate, openExternalUrl } from "../../lib/tauri";
import type { UpdateCheckResult } from "../../types/rital";

const SNOOZE_KEY = "rital.update.snooze";
const SNOOZE_MS = 3 * 24 * 60 * 60 * 1000;

const readSnooze = (): { version?: string; until?: number } => {
  try {
    return JSON.parse(localStorage.getItem(SNOOZE_KEY) ?? "{}") ?? {};
  } catch {
    return {};
  }
};

/** A waiting update on the home page: a mark in the header, and a card that "Not now" puts away. */
export function useUpdateNotice(update: UpdateCheckResult | null, ar: boolean) {
  const [snooze, setSnooze] = useState(readSnooze);
  const [installing, setInstalling] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const tr = (arabic: string, english: string) => (ar ? arabic : english);

  if (!update?.hasUpdate) return { icon: null, card: null };

  const save = (next: { version?: string; until?: number }) => {
    localStorage.setItem(SNOOZE_KEY, JSON.stringify(next));
    setSnooze(next);
  };
  const label = tr(`يتوفر إصدار جديد: v${update.latestVersion}`, `Update available: v${update.latestVersion}`);
  const hidden = snooze.version === update.latestVersion && Date.now() < (snooze.until ?? 0);
  const start = async () => {
    setError(null);
    if (!update.downloadUrl) return void openExternalUrl(update.htmlUrl);
    setInstalling(true);
    try {
      await installUpdate(update.downloadUrl);
    } catch (err) {
      setError(tr(`لم يكتمل التحديث. جرّب التنزيل من صفحة الإصدار. (${String(err)})`, `The update did not finish. Try the release page. (${String(err)})`));
    } finally {
      setInstalling(false);
    }
  };

  const icon = (
    <button type="button" aria-label={label} title={label} onClick={() => save({})} className="app-tap w-11 h-11 rounded-2xl flex items-center justify-center bg-[var(--surface-elevated)]" style={{ color: "var(--accent-text)" }}>
      <CircleArrowDown size={22} />
    </button>
  );

  const card = hidden ? null : (
    <div role="status" className="shrink-0 rounded-2xl border border-[var(--accent-primary)] px-3.5 py-2 flex flex-col gap-1.5">
      <span className="text-[14px] font-bold">{label}</span>
      {error && (
        <span role="alert" className="text-[12px]" style={{ color: "var(--status-warning)" }}>
          {error}{" "}
          <button type="button" onClick={() => void openExternalUrl(update.htmlUrl)} className="underline">
            {tr("صفحة الإصدار", "Release page")}
          </button>
        </span>
      )}
      <div className="flex gap-2">
        <button type="button" disabled={installing} onClick={() => void start()} className="app-tap rounded-lg px-3 py-1.5 text-[13px] font-bold disabled:opacity-60" style={{ background: "var(--accent-primary)", color: "var(--accent-on-primary)" }}>
          {installing ? tr("جارٍ التنزيل...", "Downloading...") : tr("حدّث الآن", "Update now")}
        </button>
        <button type="button" onClick={() => save({ version: update.latestVersion, until: Date.now() + SNOOZE_MS })} className="app-tap rounded-lg px-3 py-1.5 text-[13px] font-bold">
          {tr("ليس الآن", "Not now")}
        </button>
      </div>
    </div>
  );

  return { icon, card };
}
