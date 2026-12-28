import React from "react";
import { Mic } from "lucide-react";
import { startDictation } from "../../lib/tauri";

/**
 * Speak instead of typing. Windows' own dictation bar does the listening, into whatever field
 * has the focus, so the app asks for no microphone permission.
 */
export const VoiceButton: React.FC<{
  field: React.RefObject<HTMLInputElement | HTMLTextAreaElement | null>;
  label: string;
  size?: number;
  className?: string;
  style?: React.CSSProperties;
}> = ({ field, label, size = 30, className = "", style }) => (
  <button
    type="button"
    aria-label={label}
    title={label}
    // The field keeps the focus, so the spoken words land in it.
    onPointerDown={(e) => e.preventDefault()}
    onClick={() => {
      field.current?.focus();
      void startDictation().catch(() => {});
    }}
    className={`menu-tap shrink-0 flex items-center justify-center rounded-full ${className}`}
    style={{ width: size, height: size, color: "var(--menu-muted)", ...style }}
  >
    <Mic size={Math.round(size * 0.53)} />
  </button>
);
