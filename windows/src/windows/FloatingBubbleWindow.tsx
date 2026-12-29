import React, { useCallback, useEffect, useRef, useState } from "react";
import { useReducedMotion } from "framer-motion";
import { LOGO_R_PATH } from "../components/RitalLogo";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { useStrings } from "../lib/i18n";
import { bounce } from "../lib/springs";
import { accessibleAccent, iconColorOf, resolveIsLight } from "../lib/themes";
import { beginBubbleDrag, getSystemReduceMotion, onEvent, showBubbleMenu } from "../lib/tauri";

const IDLE_AFTER_MS = 2200;

/** A four-pointed star of the logo, on its 100x100 canvas. */
function star(cx: number, cy: number, r: number): string {
  const k = r * 0.24;
  return `M${cx} ${cy - r}Q${cx + k} ${cy - k} ${cx + r} ${cy}Q${cx + k} ${cy + k} ${cx} ${cy + r}Q${cx - k} ${cy + k} ${cx - r} ${cy}Q${cx - k} ${cy - k} ${cx} ${cy - r}Z`;
}

const STARS = star(41, 39.5, 3.5) + star(50, 39.5, 4.9) + star(59, 39.5, 3.5);
/** 76% of the 46px circle, drawn at 0.9, as on Android. */
const MARK_SCALE = (46 * 0.76 * 0.9) / 100;

/** The floating icon: a 46px circle in a 48px window that slips half past its edge when idle. */
export const FloatingBubbleWindow: React.FC = () => {
  const { settings } = useSyncedSettings();
  const [collapsed, setCollapsed] = useState(false);
  const [pressed, setPressed] = useState(false);
  /** Off screen while its bar or menu is up. */
  const [away, setAway] = useState(false);
  const [sysReduceMotion, setSysReduceMotion] = useState(false);
  const reducedMotion = Boolean(useReducedMotion()) || sysReduceMotion;
  const t = useStrings(settings.uiLanguage);
  const orb = useRef<HTMLDivElement>(null);

  // The small hop when it becomes a circle again or is put down.
  const land = useCallback(() => {
    setCollapsed(false);
    if (reducedMotion) return;
    const frames = Array.from({ length: 31 }, (_, i) => ({ transform: `scale(${0.4 + 0.6 * bounce(i / 30)})` }));
    orb.current?.animate(frames, { duration: settings.motionSeconds * 1000 });
  }, [reducedMotion, settings.motionSeconds]);
  const landRef = useRef(land);
  landRef.current = land;

  useEffect(() => {
    void getSystemReduceMotion().then(setSysReduceMotion).catch(() => {});
    const subs = [
      onEvent("rital://bubble-land", () => {
        setPressed(false);
        setAway(false);
        landRef.current();
      }),
      onEvent("rital://bubble-released", () => setPressed(false)),
      // It has to come back as a whole circle, so it never tucks itself away unseen.
      onEvent("rital://bubble-away", () => {
        setAway(true);
        setCollapsed(false);
      }),
      onEvent("rital://radial-hidden", () => {
        setAway(false);
        setCollapsed(false);
      }),
    ];
    return () => {
      subs.forEach((sub) => void sub.then((fn) => fn()));
    };
  }, []);

  useEffect(() => {
    if (!settings.hideBubbleWhenIdle) {
      setCollapsed(false);
      return;
    }
    if (pressed || collapsed || away) return;
    const timer = window.setTimeout(() => setCollapsed(true), IDLE_AFTER_MS);
    return () => window.clearTimeout(timer);
  }, [pressed, collapsed, away, settings.hideBubbleWhenIdle]);

  const press = () => {
    const wasHidden = collapsed;
    setPressed(true);
    setCollapsed(false);
    void beginBubbleDrag(wasHidden);
  };

  const isDark = !resolveIsLight(settings);
  const surface = isDark ? { r: 21, g: 23, b: 28 } : { r: 255, g: 255, b: 255 };
  const accent = accessibleAccent(iconColorOf(settings), isDark, surface);
  const out = collapsed ? (settings.bubbleEdge === "right" ? 24 : -24) : 0;

  return (
    // Pinned to the corner the window is placed by, so a wider window never moves it off the edge.
    <div
      dir="ltr"
      className="w-screen h-screen flex items-start justify-start bg-transparent overflow-hidden"
      style={{ opacity: settings.opacity }}
    >
      <button
        type="button"
        aria-label={t.common.floatingBubbleLabel}
        title={t.appTitle}
        onPointerDown={(e) => {
          if (e.button !== 0) return;
          e.preventDefault();
          press();
        }}
        onContextMenu={(e) => {
          e.preventDefault();
          void showBubbleMenu();
        }}
        onKeyDown={(e) => {
          if (e.key !== "Enter" && e.key !== " ") return;
          e.preventDefault();
          press();
        }}
        className="shrink-0 w-[48px] h-[48px] p-0 border-0 bg-transparent cursor-pointer outline-none rounded-full focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]"
        style={{
          transform: `translateX(${out}px)`,
          transition: reducedMotion ? "none" : "transform 450ms cubic-bezier(0.32, 0.72, 0, 1)",
        }}
      >
        <div ref={orb}>
          <svg width="48" height="48" viewBox="-24 -24 48 48" aria-hidden="true">
            <circle r="23" fill={isDark ? "#15171C" : "#FFFFFF"} />
            <circle
              r="22.5"
              fill="none"
              strokeWidth="1"
              stroke={isDark ? "rgba(255,255,255,0.165)" : "rgba(0,0,0,0.125)"}
            />
            <g transform={`scale(${MARK_SCALE}) translate(-50 -50)`} fill={accent}>
              <path d={LOGO_R_PATH} fillRule="evenodd" stroke={accent} strokeWidth="3" strokeLinejoin="round" />
              <path d={STARS} />
            </g>
          </svg>
        </div>
      </button>
    </div>
  );
};
