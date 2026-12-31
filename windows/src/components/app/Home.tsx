import React, { useEffect, useRef } from "react";
import { History, Camera, ScanText, Settings } from "lucide-react";
import { VoiceButton } from "../menu/VoiceButton";
import { useUpdateNotice } from "./UpdateNotice";
import { PopupWindow } from "../../windows/PopupWindow";
import { useStrings } from "../../lib/i18n";
import { copyToClipboard, readFromClipboard, startScreenshot, startScreenTranslation } from "../../lib/tauri";
import { fieldDir } from "../../lib/themes";
import type { AppSettings, UpdateCheckResult, WritingAction } from "../../types/rital";

export type Tool = WritingAction | "ask";

/** The start of the app: one large field, and under it everything the short menu offers. */
export const Home: React.FC<{
  settings: AppSettings;
  text: string;
  onText: (text: string) => void;
  onHistory: () => void;
  onSettings: () => void;
  onEnableIcon: () => void;
  onFullPanel: (output: string) => void;
  update: UpdateCheckResult | null;
  updating: boolean;
  updateError: string | null;
  onUpdate: () => void;
}> = ({ settings, text, onText, onHistory, onSettings, onEnableIcon, onFullPanel, update, updating, updateError, onUpdate }) => {
  const ar = settings.uiLanguage === "ar";
  const t = useStrings(settings.uiLanguage);
  const tr = (arabic: string, english: string) => (ar ? arabic : english);
  const field = useRef<HTMLTextAreaElement>(null);
  const notice = useUpdateNotice({ update, installing: updating, error: updateError, onUpdate, ar });

  // Ready to type when the page opens, and when the window comes back to the front.
  useEffect(() => {
    const focus = () => {
      if (document.activeElement === document.body) field.current?.focus();
    };
    focus();
    window.addEventListener("focus", focus);
    return () => window.removeEventListener("focus", focus);
  }, []);

  const headerButton = (label: string, icon: React.ReactNode, onClick: () => void) => (
    <button type="button" aria-label={label} title={label} onClick={onClick} className="app-tap w-11 h-11 rounded-2xl flex items-center justify-center bg-[var(--surface-elevated)]">
      {icon}
    </button>
  );
  const fieldButton = (label: string, onClick: () => void) => (
    <button type="button" onClick={onClick} className="app-tap rounded-lg px-3 py-2 text-[13px] font-bold">
      {label}
    </button>
  );

  return (
    <div className="flex-1 min-h-0 overflow-y-auto p-4 flex flex-col gap-3">
      <div className="flex items-center gap-2">
        <h1 className="m-0 flex-1 text-[28px] font-bold">RitalAI</h1>
        {notice.icon}
        {headerButton(t.common.history, <History size={22} />, onHistory)}
        {headerButton(t.common.settings, <Settings size={22} />, onSettings)}
      </div>

      {notice.card}

      {/* Only worth the room while the icon is off. */}
      {!settings.showFloatingBubble && (
        <div className="shrink-0 rounded-2xl border border-[var(--surface-border)] px-3.5 py-1.5 flex items-center gap-2.5">
          <span className="w-[9px] h-[9px] rounded-full" style={{ background: "var(--status-warning)" }} />
          <span className="flex-1 text-[13px]">{tr("الأيقونة العائمة متوقفة", "The floating icon is off")}</span>
          <button type="button" onClick={onEnableIcon} className="app-tap rounded-lg p-2 text-[14px] font-bold" style={{ color: "#1A73E8" }}>
            {tr("تفعيل", "Enable")}
          </button>
        </div>
      )}

      <div className="shrink-0 rounded-2xl p-2 bg-[var(--surface-elevated)]">
        <textarea
          ref={field}
          rows={6}
          dir={fieldDir(text, t.common.inputPlaceholder)}
          value={text}
          placeholder={t.common.inputPlaceholder}
          aria-label={t.common.inputPlaceholder}
          onChange={(e) => onText(e.target.value)}
          className="block w-full min-h-[140px] max-h-[280px] [field-sizing:content] resize-none border-0 bg-transparent outline-none p-2 text-[15px] selectable text-[var(--text-primary)] placeholder:text-[var(--text-muted)]"
        />
        <div className="flex items-center">
          {fieldButton(tr("لصق", "Paste"), () => {
            void readFromClipboard()
              .then((clip) => {
                if (clip.trim()) onText(clip);
              })
              .catch(() => {});
          })}
          {text && fieldButton(t.common.copy, () => void copyToClipboard(text).catch(() => {}))}
          {text && fieldButton(tr("مسح", "Clear"), () => onText(""))}
          <span className="flex-1" />
          <VoiceButton field={field} label={tr("تحدّث", "Speak")} />
        </div>
      </div>

      <div className="shrink-0 grid grid-cols-2 gap-2">
        {[
          { icon: <Camera size={20} />, label: tr("لقطة شاشة", "Screenshot"), hint: tr("نسخ النص والصورة وترجمتها", "Copy its text, save or translate it"), key: settings.ocrHotkey, run: startScreenshot },
          { icon: <ScanText size={20} />, label: tr("ترجمة الشاشة", "Translate the screen"), hint: tr("الترجمة مكان النص الأصلي", "The translation replaces the text"), key: settings.screenHotkey, run: startScreenTranslation },
        ].map((item) => (
          <button
            key={item.label}
            type="button"
            onClick={() => void item.run().catch(() => {})}
            className="app-tap min-w-0 rounded-2xl px-3.5 py-3 flex flex-col gap-1 text-start bg-[var(--surface-elevated)]"
          >
            <span className="w-full flex items-center justify-between" style={{ color: "var(--accent-text)" }}>
              {item.icon}
              {item.key && (
                <span dir="ltr" className="text-[11px] font-mono text-[var(--text-muted)]">
                  {item.key}
                </span>
              )}
            </span>
            <span className="text-[14px] font-bold">{item.label}</span>
            <span className="text-[12px] text-[var(--text-muted)]">{item.hint}</span>
          </button>
        ))}
      </div>

      <PopupWindow page={{ text, onText, onSettings, onFullPanel }} />
    </div>
  );
};
