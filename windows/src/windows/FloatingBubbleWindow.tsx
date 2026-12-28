import React, { useEffect, useState } from "react";
import { motion, useReducedMotion } from "framer-motion";
import { Crosshair } from "lucide-react";
import { RitalLogo } from "../components/RitalLogo";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { useStrings } from "../lib/i18n";
import { MORPH_PRESS, MORPH_REDUCED, MORPH_SNAP, morphTransition } from "../lib/motion";
import { resolveAccentColors, resolveIsLight, rgbToHex } from "../lib/themes";
import { beginBubbleDrag, getSystemReduceMotion, onEvent } from "../lib/tauri";

export const FloatingBubbleWindow: React.FC = () => {
  const { settings } = useSyncedSettings();
  const [hovered, setHovered] = useState(false);
  const [focused, setFocused] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [targeting, setTargeting] = useState(false);
  const [hasTarget, setHasTarget] = useState(false);
  const [sleeping, setSleeping] = useState(false);
  const [sysReduceMotion, setSysReduceMotion] = useState(false);
  const cssReducedMotion = Boolean(useReducedMotion());
  const reducedMotion = cssReducedMotion || sysReduceMotion;
  const t = useStrings(settings.uiLanguage);

  const isActive = hovered || focused || dragging || targeting;

  useEffect(() => {
    if (isActive) {
      setSleeping(false);
      return;
    }
    const timer = window.setTimeout(() => {
      setSleeping(true);
    }, 2200);
    return () => {
      window.clearTimeout(timer);
    };
  }, [isActive]);

  useEffect(() => {
    void getSystemReduceMotion().then(setSysReduceMotion).catch(() => {});
    const sub = onEvent<{ dragging: boolean; targeting: boolean; hasTarget?: boolean }>(
      "rital://bubble-drag-state",
      (ev) => {
        setDragging(Boolean(ev?.dragging));
        setTargeting(Boolean(ev?.targeting));
        setHasTarget(Boolean(ev?.hasTarget));
      }
    );
    return () => {
      void sub.then((fn) => fn());
    };
  }, []);

  const accent = rgbToHex(resolveAccentColors(settings).primary);
  const isRight = settings.bubbleEdge === "right";
  const isLight = resolveIsLight(settings);

  const handlePointerDown = (e: React.PointerEvent) => {
    if (e.button !== 0) return;
    e.preventDefault();
    void beginBubbleDrag();
  };

  const handleKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === "Enter" || e.key === " ") {
      e.preventDefault();
      void beginBubbleDrag();
    }
  };

  const idleBg = isLight ? "#FFFFFF" : "#0E1420";
  const idleShadow = isLight
    ? `0 4px 14px rgba(15,23,42,0.18), inset 0 0 0 1.5px ${hovered ? accent : "rgba(15,23,42,0.14)"}`
    : `0 4px 12px rgba(0,0,0,0.32), inset 0 0 0 1px ${hovered ? `${accent}CC` : "rgba(255,255,255,0.16)"}`;

  const targetingShadow = hasTarget
    ? "0 0 16px rgba(16,185,129,0.48), inset 0 0 0 2px #10B981"
    : isLight
    ? `0 6px 18px rgba(15,23,42,0.20), inset 0 0 0 2px ${accent}`
    : `0 4px 14px rgba(0,0,0,0.34), inset 0 0 0 2px ${accent}`;

  const isSleeping = sleeping && !isActive;

  return (
    <div
      className="relative w-screen h-screen flex items-center justify-center bg-transparent overflow-hidden"
      onMouseEnter={() => setHovered(true)}
      onMouseLeave={() => setHovered(false)}
    >
      <motion.button
        type="button"
        aria-label={t.common.floatingBubbleLabel}
        title={t.appTitle}
        onPointerDown={handlePointerDown}
        onKeyDown={handleKeyDown}
        onFocus={() => setFocused(true)}
        onBlur={() => setFocused(false)}
        initial={false}
        animate={{
          x: dragging ? 0 : isSleeping ? (isRight ? 8 : -8) : isRight ? 3 : -3,
          scale: reducedMotion
            ? 1
            : targeting
            ? hasTarget
              ? 1.09
              : 1.05
            : hovered
            ? 1.04
            : isSleeping
            ? 30 / 42
            : 1,
          opacity: isActive ? 1 : isSleeping ? Math.min(settings.bubbleIdleOpacity, 0.68) : settings.bubbleIdleOpacity,
        }}
        whileTap={reducedMotion ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
        transition={
          reducedMotion
            ? MORPH_REDUCED
            : isSleeping
            ? morphTransition({ ...MORPH_SNAP, duration: 0.24 }, false)
            : morphTransition({ ...MORPH_SNAP, duration: 0.17 }, false)
        }
        className={`relative w-[42px] h-[42px] rounded-full flex items-center justify-center overflow-hidden p-0 cursor-grab active:cursor-grabbing border-0 outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)] ${
          dragging && !reducedMotion ? "edge-pulse motion-reduce:animate-none" : ""
        }`}
        style={{
          background: targeting && hasTarget ? "#0A1E1A" : idleBg,
          boxShadow: targeting ? targetingShadow : idleShadow,
        }}
      >
        {targeting ? (
          <Crosshair size={20} style={{ color: hasTarget ? "#10B981" : accent }} />
        ) : (
          <div className="w-[42px] h-[42px] rounded-full overflow-hidden flex items-center justify-center">
            <RitalLogo size={42} circular frameless accentColor={accent} />
          </div>
        )}
      </motion.button>
    </div>
  );
};
