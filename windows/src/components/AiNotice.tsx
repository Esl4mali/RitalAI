import React, { useEffect, useRef, useState } from "react";
import { useStrings } from "../lib/i18n";
import { openAppWindow, openRouterSignIn, openRouterSignInCancel, toAiError } from "../lib/tauri";
import { AiError, AppLanguage } from "../types/rital";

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
    <div className="space-y-1.5 text-xs leading-relaxed text-rose-300">
      <div>{t.ai.errors[error.class]}</div>
      {(error.detail || error.model) && (
        <details className="text-[11px] text-[var(--text-muted)]">
          <summary className="cursor-pointer">{t.ai.details}</summary>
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
}

/** Shown inside the popup in place of a result: consent question, or an error with a way forward. */
export const AiNotice: React.FC<AiNoticeProps> = ({ error, lang, accent, onAgree, prepareResume, onWaitingChange }) => {
  const t = useStrings(lang);
  const auth = useOpenRouterSignIn();
  const alive = useRef(true);
  const cancelIfWaiting = useRef(() => {});
  cancelIfWaiting.current = () => {
    if (auth.waiting) auth.cancel();
  };
  // Closing the popup removes this notice, and with it the sign-in it started.
  useEffect(() => {
    alive.current = true;
    return () => {
      alive.current = false;
      cancelIfWaiting.current();
    };
  }, []);

  const consent = error.class === "consentRequired";
  const offerSignIn = consent || ["freeExhausted", "freeUnavailable", "missingKey"].includes(error.class);
  const offerSettings = ["missingKey", "badKey", "noCredit", "modelUnavailable"].includes(error.class);

  const startSignIn = async () => {
    const resume = prepareResume();
    onWaitingChange?.(true);
    const result = await auth.signIn();
    onWaitingChange?.(false);
    if (result !== null && alive.current) resume();
  };

  const secondary = "obsidian-card px-3 py-1.5 rounded-lg text-xs cursor-pointer";
  return (
    <div className="space-y-2.5 p-1">
      {consent ? (
        <div className="text-xs leading-relaxed">{t.ai.consentText}</div>
      ) : (
        <AiErrorText error={error} lang={lang} />
      )}
      {auth.error && <AiErrorText error={auth.error} lang={lang} />}
      {auth.waiting ? (
        <div className="flex items-center justify-between gap-2 text-xs">
          <span>{t.ai.waitingBrowser}</span>
          <button type="button" onClick={auth.cancel} className={secondary}>
            {t.common.cancel}
          </button>
        </div>
      ) : (
        (offerSignIn || offerSettings) && (
          <div className="flex flex-wrap gap-2">
            {consent && (
              <button
                type="button"
                onClick={onAgree}
                className="px-3 py-1.5 rounded-lg text-xs font-semibold text-white border-0 cursor-pointer"
                style={{ background: accent }}
              >
                {t.ai.useFree}
              </button>
            )}
            {offerSignIn && (
              <button type="button" onClick={startSignIn} className={secondary}>
                {t.ai.signIn}
              </button>
            )}
            {offerSettings && (
              <button type="button" onClick={() => openAppWindow("settings")} className={secondary}>
                {t.common.settings}
              </button>
            )}
          </div>
        )
      )}
    </div>
  );
};
