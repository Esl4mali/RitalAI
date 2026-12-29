import React, { useRef } from "react";
import { SendHorizontal } from "lucide-react";
import { fieldDir } from "../../lib/themes";
import { VoiceButton } from "./VoiceButton";

/** Text field of the popups and dialogs, with a mic. With `onSend` it also gets a send button. */
export const PopupField: React.FC<{
  value: string;
  onChange: (value: string) => void;
  hint: string;
  speakLabel: string;
  sendLabel?: string;
  rows?: number;
  leadingIcon?: React.ReactNode;
  autoFocus?: boolean;
  onSend?: () => void;
  onEnter?: () => void;
  onFocus?: () => void;
  onBlur?: () => void;
}> = ({ value, onChange, hint, speakLabel, sendLabel, rows = 1, leadingIcon, autoFocus, onSend, onEnter, onFocus, onBlur }) => {
  const field = useRef<HTMLTextAreaElement>(null);
  const canSend = Boolean(value.trim());
  return (
    <div className="popup-field flex items-end gap-0.5 rounded-[10px] ps-2.5 pe-1 py-0.5">
      {leadingIcon && <span className="self-center text-[var(--menu-muted)]">{leadingIcon}</span>}
      <textarea
        ref={field}
        rows={rows}
        dir={fieldDir(value, hint)}
        value={value}
        autoFocus={autoFocus}
        placeholder={hint}
        aria-label={hint}
        onChange={(e) => onChange(e.target.value)}
        onFocus={onFocus}
        onBlur={onBlur}
        onKeyDown={(e) => {
          if (e.key !== "Enter" || e.shiftKey || e.nativeEvent.isComposing || !(onSend || onEnter)) return;
          e.preventDefault();
          if (onEnter) onEnter();
          else if (canSend) onSend?.();
        }}
        className="flex-1 min-w-0 resize-none border-0 bg-transparent outline-none py-1.5 text-[13px] leading-5 text-[var(--menu-text)] placeholder:text-[var(--menu-muted)]"
      />
      <VoiceButton field={field} label={speakLabel} size={30} />
      {onSend && (
        <button
          type="button"
          aria-label={sendLabel}
          title={sendLabel}
          disabled={!canSend}
          onClick={onSend}
          className="menu-tap w-[30px] h-[30px] shrink-0 flex items-center justify-center rounded-full"
          style={{ color: canSend ? "var(--accent-text)" : "var(--menu-muted)", opacity: canSend ? 1 : 0.45 }}
        >
          <SendHorizontal size={16} className="rtl:-scale-x-100" />
        </button>
      )}
    </div>
  );
};
