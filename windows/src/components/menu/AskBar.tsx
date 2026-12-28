import React, { useEffect, useRef, useState } from "react";
import { ArrowUp, Copy, Check, X } from "lucide-react";
import { RitalLogo } from "../RitalLogo";
import { BOUNCE_EASING } from "../../lib/springs";
import { VoiceButton } from "./VoiceButton";
import { Working } from "./parts";

const CLOSE_EASING = "cubic-bezier(0.45, 0, 0.2, 1)";

/** The squash of the opening, sampled for Web Animations. */
const SQUASH: Keyframe[] = [
  { offset: 0, transform: "scale(1, 1)" },
  { offset: 0.18, transform: "scale(0.94, 1.1)" },
  { offset: 0.42, transform: "scale(1.03, 0.93)" },
  { offset: 0.66, transform: "scale(0.99, 1.03)" },
  { offset: 1, transform: "scale(1, 1)" },
];

/**
 * The floating icon itself turned into "ask or write": it starts where the icon is, stretches away
 * from that edge, and folds back into it.
 */
export const AskBar: React.FC<{
  onRight: boolean;
  width: number;
  motionSeconds: number;
  reducedMotion: boolean;
  closing: boolean;
  accent: string;
  answer: string;
  loading: boolean;
  /** Consent question or error, shown under the bar. */
  notice: React.ReactNode;
  labels: { hint: string; speak: string; send: string; stop: string; copy: string; close: string };
  onSend: (question: string) => void;
  onStop: () => void;
  onCopy: () => void;
  copied: boolean;
  onClose: () => void;
  onFocus: () => void;
}> = (props) => {
  const { onRight, width, motionSeconds, reducedMotion, closing, answer, loading, labels } = props;
  const [question, setQuestion] = useState("");
  const card = useRef<HTMLDivElement>(null);
  const logo = useRef<HTMLButtonElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const duration = motionSeconds * 1000;

  useEffect(() => {
    field.current?.focus();
    if (reducedMotion) return;
    card.current?.animate([{ width: "46px" }, { width: `${width}px` }], { duration, easing: BOUNCE_EASING });
    card.current?.animate(SQUASH, { duration });
    logo.current?.animate([{ transform: "rotate(0deg)" }, { transform: `rotate(${onRight ? -360 : 360}deg)` }], {
      duration,
      easing: "cubic-bezier(0.45, 0.05, 0.15, 1)",
    });
    // Runs once: the bar is mounted anew for each opening.
  }, []);

  useEffect(() => {
    if (!closing || reducedMotion) return;
    card.current?.animate([{ width: `${width}px` }, { width: "46px" }], {
      duration: duration * 0.7,
      easing: CLOSE_EASING,
      fill: "forwards",
    });
  }, [closing]);

  const send = () => {
    const q = question.trim();
    if (!q) return;
    props.onSend(q);
    setQuestion("");
  };

  // Parts of the row arrive on their own slice of the opening.
  const arrive = (from: number, length: number, frame: string): React.CSSProperties =>
    reducedMotion
      ? {}
      : { animation: `${frame} ${length * duration}ms ${BOUNCE_EASING} ${from * duration}ms backwards` };

  return (
    <div
      ref={card}
      className="menu-card overflow-hidden rounded-[23px]"
      style={{
        width,
        transformOrigin: onRight ? "100% 50%" : "0% 50%",
        alignSelf: onRight ? "flex-end" : "flex-start",
      }}
    >
      {/* The row keeps its full width while the card grows over it. */}
      <div
        dir={onRight ? "rtl" : "ltr"}
        className="flex items-center gap-1 p-[5px] min-h-[46px]"
        style={{ width: width - 2 }}
      >
        <button
          ref={logo}
          type="button"
          aria-label={labels.close}
          title={labels.close}
          onClick={props.onClose}
          className="menu-tap w-9 h-9 shrink-0 flex items-center justify-center rounded-full p-0"
        >
          <RitalLogo size={34} frameless circular accentColor={props.accent} />
        </button>
        <input
          ref={field}
          dir="auto"
          value={question}
          placeholder={labels.hint}
          aria-label={labels.hint}
          onFocus={props.onFocus}
          onChange={(e) => setQuestion(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter" && !e.nativeEvent.isComposing) send();
          }}
          className="flex-1 min-w-0 border-0 bg-transparent outline-none px-2.5 py-1.5 text-[13px] text-[var(--menu-text)] placeholder:text-[var(--menu-muted)]"
          style={arrive(0.45, 0.5, onRight ? "bar-in-right" : "bar-in-left")}
        />
        <VoiceButton
          field={field}
          label={labels.speak}
          style={reducedMotion ? undefined : { animation: `tile-show ${duration}ms linear backwards` }}
        />
        <button
          type="button"
          aria-label={loading ? labels.stop : labels.send}
          title={loading ? labels.stop : labels.send}
          onClick={loading ? props.onStop : send}
          className="bar-send w-[34px] h-[34px] shrink-0 flex items-center justify-center rounded-full"
          style={arrive(0.65, 0.35, "bar-pop")}
        >
          {loading ? <X size={18} /> : <ArrowUp size={18} />}
        </button>
      </div>

      {!closing && (
        <>
          {props.notice ? (
            <div className="p-2">{props.notice}</div>
          ) : loading && !answer ? (
            <Working />
          ) : answer ? (
            <>
              <div
                dir="auto"
                className="max-h-[180px] overflow-y-auto whitespace-pre-wrap break-words px-4 py-1.5 text-[13px] leading-[22px] selectable"
              >
                {answer}
              </div>
              {!loading && (
                <button
                  type="button"
                  aria-label={labels.copy}
                  title={labels.copy}
                  onClick={props.onCopy}
                  className="menu-tap ms-2 mb-1 w-8 h-8 flex items-center justify-center rounded-full text-[var(--menu-muted)]"
                >
                  {props.copied ? <Check size={16} /> : <Copy size={16} />}
                </button>
              )}
            </>
          ) : null}
        </>
      )}
    </div>
  );
};

