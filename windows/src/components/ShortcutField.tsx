import React, { useState } from "react";
import { shortcutOf } from "../lib/shortcut";

/** A shortcut the user sets by pressing it. Backspace turns it off, Escape keeps the old one. */
export const ShortcutField: React.FC<{
  label: string;
  value: string;
  ar: boolean;
  onChange: (value: string) => void;
}> = ({ label, value, ar, onChange }) => {
  const [recording, setRecording] = useState(false);
  return (
    <div className="space-y-1">
      <div className="text-[11px] text-[var(--text-muted)]">{label}</div>
      <button
        type="button"
        aria-label={`${label}: ${value || (ar ? "بدون" : "Off")}`}
        aria-pressed={recording}
        onClick={() => setRecording(true)}
        onBlur={() => setRecording(false)}
        onKeyDown={(e) => {
          if (!recording || e.key === "Tab") return;
          e.preventDefault();
          e.stopPropagation();
          if (e.key === "Escape") return setRecording(false);
          const next = e.key === "Backspace" || e.key === "Delete" ? "" : shortcutOf(e.nativeEvent);
          if (next === null) return;
          setRecording(false);
          if (next !== value) onChange(next);
        }}
        // A button fires its click when Space is released.
        onKeyUp={(e) => e.key === " " && e.preventDefault()}
        className="w-full min-h-8 obsidian-card rounded-lg px-2.5 py-1.5 text-xs font-mono text-start bg-[var(--surface-bg)] text-[var(--text-primary)] outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]"
      >
        {recording ? (
          <span className="font-sans">{ar ? "اضغط الاختصار الجديد…" : "Press the new shortcut…"}</span>
        ) : (
          <span dir="ltr">{value || (ar ? "بدون" : "Off")}</span>
        )}
      </button>
    </div>
  );
};
