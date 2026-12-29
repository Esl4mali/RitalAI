import React, { useEffect, useRef, useState } from "react";
import { useStrings } from "../lib/i18n";
import {
  openProviderSettings,
  openRouterManualFinish,
  openRouterManualStart,
  openRouterSignIn,
  openRouterSignInCancel,
  toAiError,
} from "../lib/tauri";
import type { AiError, AppLanguage } from "../types/rital";

/** Browser sign-in state shared by the popups and the settings window. */
export function useOpenRouterSignIn() {
  const [waiting, setWaiting] = useState(false);
  const [error, setError] = useState<AiError | null>(null);
  const attempt = useRef(0);

  /** null = failed or cancelled, otherwise whether the key was stored for good. */
  const signIn = async (): Promise<boolean | null> => {
    const id = ++attempt.current;
    setWaiting(true);
    setError(null);
    try {
      const persisted = await openRouterSignIn();
      return id === attempt.current ? persisted : null;
    } catch (err) {
      const e = toAiError(err);
      if (id === attempt.current && e.class !== "cancelled") setError(e);
      return null;
    } finally {
      if (id === attempt.current) setWaiting(false);
    }
  };

  const cancel = () => {
    attempt.current += 1;
    setWaiting(false);
    void openRouterSignInCancel().catch(() => {});
  };

  return { waiting, error, signIn, cancel };
}

export const AiErrorText: React.FC<{ error: AiError; lang: AppLanguage }> = ({ error, lang }) => {
  const t = useStrings(lang);
  return (
    <div role="alert" className="space-y-1.5 text-xs leading-relaxed" style={{ color: "var(--status-danger)" }}>
      <div>{t.ai.errors[error.class]}</div>
      {(error.detail || error.model) && (
        <details className="text-[11px] text-[var(--text-muted)]">
          <summary className="cursor-pointer outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)] rounded">
            {t.ai.details}
          </summary>
          <div dir="auto" className="selectable break-words pt-1">
            {error.model && (
              <div>
                {t.ai.model}: <span dir="ltr">{error.model}</span>
              </div>
            )}
            {error.detail}
          </div>
        </details>
      )}
    </div>
  );
};

interface AiNoticeProps {
  error: AiError;
  lang: AppLanguage;
  accent: string;
  /** Saves the consent and continues the pending action. */
  onAgree: () => void;
  /** Called when the sign-in starts. The returned function continues the pending action if it still applies. */
  prepareResume: () => () => void;
  /** Lets the popup stay open while the browser is in front. */
  onWaitingChange?: (waiting: boolean) => void;
  /** Notifies PopupWindow when the user focuses the manual code field. */
  onTypingChange?: (typing: boolean) => void;
}

/** Shown inside the popup in place of a result: consent question, or an error with a way forward. */
export const AiNotice: React.FC<AiNoticeProps> = ({
  error,
  lang,
  accent,
  onAgree,
  prepareResume,
  onWaitingChange,
  onTypingChange,
}) => {
  const t = useStrings(lang);
  const auth = useOpenRouterSignIn();
  const alive = useRef(true);
  const [manualCode, setManualCode] = useState(false);
  const [codeDraft, setCodeDraft] = useState("");
  const [confirmingCode, setConfirmingCode] = useState(false);
  const [manualError, setManualError] = useState<AiError | null>(null);
  const manualResumeRef = useRef<(() => void) | null>(null);

  const cancelIfWaiting = useRef(() => {});
  cancelIfWaiting.current = () => {
    if (auth.waiting) auth.cancel();
  };
  const onWaitingChangeRef = useRef(onWaitingChange);
  onWaitingChangeRef.current = onWaitingChange;
  const onTypingChangeRef = useRef(onTypingChange);
  onTypingChangeRef.current = onTypingChange;
  // Closing or unmounting this notice cancels any pending sign-in and clears pinned/typing flags.
  useEffect(() => {
    alive.current = true;
    return () => {
      alive.current = false;
      cancelIfWaiting.current();
      onWaitingChangeRef.current?.(false);
      onTypingChangeRef.current?.(false);
    };
  }, []);

  const consent = error.class === "consentRequired";
  const offerSignIn = consent || ["freeExhausted", "freeUnavailable", "imageUnsupported", "missingKey"].includes(error.class);
  const offerSettings = ["imageUnsupported", "missingKey", "badKey", "noCredit", "modelUnavailable"].includes(error.class);

  const startSignIn = async () => {
    const resume = prepareResume();
    setManualError(null);
    setManualCode(false);
    onWaitingChange?.(true);
    const result = await auth.signIn();
    onWaitingChange?.(false);
    if (result !== null && alive.current) resume();
  };

  const startManual = async () => {
    manualResumeRef.current = prepareResume();
    if (auth.waiting) auth.cancel();
    setManualError(null);
    onWaitingChange?.(true);
    try {
      await openRouterManualStart();
      if (alive.current) setManualCode(true);
    } catch (err) {
      if (alive.current) setManualError(toAiError(err));
      onWaitingChange?.(false);
    }
  };

  const finishManual = async () => {
    if (!codeDraft.trim() || confirmingCode) return;
    setConfirmingCode(true);
    setManualError(null);
    try {
      await openRouterManualFinish(codeDraft.trim());
      if (!alive.current) return;
      setManualCode(false);
      setCodeDraft("");
      onTypingChange?.(false);
      onWaitingChange?.(false);
      manualResumeRef.current?.();
    } catch (err) {
      if (alive.current) setManualError(toAiError(err));
    } finally {
      if (alive.current) setConfirmingCode(false);
    }
  };

  const cancelManual = () => {
    setManualCode(false);
    setCodeDraft("");
    setManualError(null);
    onTypingChange?.(false);
    onWaitingChange?.(false);
  };

  const focusRing = "outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";
  const secondary = `obsidian-card px-3 py-1.5 rounded-lg text-xs cursor-pointer ${focusRing}`;
  const linkBtn = `text-[11px] bg-transparent border-0 cursor-pointer hover:underline text-[var(--text-secondary)] ${focusRing} rounded`;

  return (
    <div className="space-y-2.5 p-1">
      {consent ? (
        <div className="text-xs leading-relaxed">{t.ai.consentText}</div>
      ) : (
        <AiErrorText error={error} lang={lang} />
      )}
      {auth.error && <AiErrorText error={auth.error} lang={lang} />}
      {manualError && <AiErrorText error={manualError} lang={lang} />}

      {auth.waiting ? (
        <div className="flex flex-wrap items-center justify-between gap-2 text-xs">
          <span>{t.ai.waitingBrowser}</span>
          <div className="flex items-center gap-2">
            <button type="button" onClick={() => void startManual()} className={linkBtn}>
              {t.ai.useCode}
            </button>
            <button
              type="button"
              onClick={() => {
                auth.cancel();
                onWaitingChange?.(false);
              }}
              className={secondary}
            >
              {t.common.cancel}
            </button>
          </div>
        </div>
      ) : manualCode ? (
        <div className="flex flex-wrap items-center gap-2">
          <input
            dir="ltr"
            value={codeDraft}
            onChange={(e) => setCodeDraft(e.target.value)}
            onFocus={() => onTypingChange?.(true)}
            onBlur={() => onTypingChange?.(false)}
            onKeyDown={(e) => {
              if (e.key === "Enter") {
                e.preventDefault();
                void finishManual();
              }
            }}
            placeholder={t.ai.codePlaceholder}
            aria-label={t.ai.codePlaceholder}
            className={`flex-1 min-w-[140px] obsidian-card rounded-lg px-2.5 py-1.5 text-xs bg-transparent ${focusRing}`}
          />
          <button
            type="button"
            onClick={() => void finishManual()}
            disabled={confirmingCode || !codeDraft.trim()}
            className={`px-3 py-1.5 rounded-lg text-xs font-semibold border-0 cursor-pointer disabled:opacity-60 ${focusRing}`}
            style={{ background: accent, color: "var(--accent-on-primary)" }}
          >
            {t.ai.confirm}
          </button>
          <button type="button" onClick={cancelManual} className={secondary}>
            {t.common.cancel}
          </button>
        </div>
      ) : (
        (offerSignIn || offerSettings) && (
          <div className="flex flex-wrap items-center gap-2">
            {consent && (
              <button
                type="button"
                onClick={onAgree}
                className={`px-3 py-1.5 rounded-lg text-xs font-semibold border-0 cursor-pointer ${focusRing}`}
                style={{ background: accent, color: "var(--accent-on-primary)" }}
              >
                {t.ai.useFree}
              </button>
            )}
            {offerSignIn && (
              <>
                <button type="button" onClick={() => void startSignIn()} className={secondary}>
                  {t.ai.signIn}
                </button>
                <button type="button" onClick={() => void startManual()} className={linkBtn}>
                  {t.ai.useCode}
                </button>
              </>
            )}
            {offerSettings && (
              <button type="button" onClick={() => void openProviderSettings()} className={secondary}>
                {t.common.settings}
              </button>
            )}
          </div>
        )
      )}
    </div>
  );
};
