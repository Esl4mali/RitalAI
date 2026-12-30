import React, { useEffect, useState } from "react";
import { Copy, Search, Trash2 } from "lucide-react";
import { MicField } from "./ui";
import { useStrings } from "../../lib/i18n";
import { clearHistory, copyToClipboard, deleteHistoryItem, getHistory } from "../../lib/tauri";
import type { AppSettings, HistoryItem } from "../../types/rital";

export const HistoryScreen: React.FC<{ settings: AppSettings; onPick: (item: HistoryItem) => void }> = ({
  settings,
  onPick,
}) => {
  const ar = settings.uiLanguage === "ar";
  const t = useStrings(settings.uiLanguage);
  const [items, setItems] = useState<HistoryItem[]>([]);
  const [query, setQuery] = useState("");
  const [confirming, setConfirming] = useState(false);
  const load = () => void getHistory().then(setItems).catch(() => {});
  useEffect(load, []);

  const q = query.trim().toLowerCase();
  const shown = q
    ? items.filter((i) => [i.actionTitle, i.inputPreview, i.outputText].some((s) => s.toLowerCase().includes(q)))
    : items;

  return (
    <div className="flex-1 min-h-0 overflow-y-auto p-4 flex flex-col gap-3">
      <div className="flex items-center justify-between">
        <h1 className="m-0 text-[22px] font-bold">{t.common.history}</h1>
        {items.length > 0 && (
          <button
            type="button"
            onClick={() => {
              if (!confirming) return setConfirming(true);
              setConfirming(false);
              void clearHistory().then(load);
            }}
            onBlur={() => setConfirming(false)}
            className="app-tap text-[12px] rounded-lg px-2 py-1"
            style={{ color: "var(--status-danger)" }}
          >
            {confirming ? (ar ? "اضغط مرة أخرى للمسح" : "Click again to clear") : t.common.clearHistory}
          </button>
        )}
      </div>
      <div className="flex items-center gap-2">
        <Search size={16} className="shrink-0 text-[var(--text-muted)]" />
        <MicField
          value={query}
          onChange={setQuery}
          hint={ar ? "ابحث في السجل..." : "Search history..."}
          speakLabel={ar ? "تحدّث" : "Speak"}
          className="flex-1 rounded-[14px]"
        />
      </div>
      {shown.length === 0 && <div className="py-10 text-center text-[13px] text-[var(--text-muted)]">{t.common.emptyHistory}</div>}
      {shown.map((item) => (
        <div key={item.id} className="app-card rounded-2xl p-3 space-y-1.5 shrink-0">
          <div className="flex items-center gap-1">
            <span className="flex-1 text-[11.5px] font-bold" style={{ color: "var(--accent-text)" }}>{item.actionTitle}</span>
            <button type="button" aria-label={t.common.copy} title={t.common.copy} onClick={() => void copyToClipboard(item.outputText)} className="app-tap w-7 h-7 rounded-lg flex items-center justify-center">
              <Copy size={14} />
            </button>
            <button type="button" aria-label={t.common.delete} title={t.common.delete} onClick={() => void deleteHistoryItem(item.id).then(load)} className="app-tap w-7 h-7 rounded-lg flex items-center justify-center" style={{ color: "var(--status-danger)" }}>
              <Trash2 size={14} />
            </button>
          </div>
          <button type="button" onClick={() => onPick(item)} className="app-tap w-full text-start space-y-1">
            <div dir="auto" className="text-[12.5px] text-[var(--text-muted)] line-clamp-2">{item.inputPreview}</div>
            <div dir="auto" className="text-[13.5px] line-clamp-3">{item.outputText}</div>
          </button>
        </div>
      ))}
    </div>
  );
};
