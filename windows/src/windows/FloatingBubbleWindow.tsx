import React, { useEffect, useState } from "react";
import { motion, useReducedMotion } from "framer-motion";
import { Crosshair } from "lucide-react";
import { RitalLogo } from "../components/RitalLogo";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { useStrings } from "../lib/i18n";
import { resolveAccentColors, rgbToHex } from "../lib/themes";
import { beginBubbleDrag, onEvent, resizeBubbleWindow, setBubbleDraggingState } from "../lib/tauri";

export const FloatingBubbleWindow: React.FC = () => {
  const { settings } = useSyncedSettings();
  const [hovered, setHovered] = useState(false);
  const [collapsed, setCollapsed] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [targeting, setTargeting] = useState(false);
  const [hasTarget, setHasTarget] = useState(false);
  const reducedMotion = useReducedMotion();
  const t = useStrings(settings.uiLanguage);

  useEffect(() => {
    const sub = onEvent<{ dragging: boolean; targeting: boolean; hasTarget?: boolean }>(
      "rital://bubble-drag-state",
      (ev) => {
        const isDragging = Boolean(ev?.dragging);
        setBubbleDraggingState(isDragging);
        setDragging(isDragging);
        setTargeting(Boolean(ev?.targeting));
        setHasTarget(Boolean(ev?.hasTarget));
      }
    );
    return () => {
      void sub.then((fn) => fn());
    };
  }, []);

  useEffect(() => {
    if (hovered || dragging) {
      setCollapsed(false);
      return;
    }
    const timer = window.setTimeout(() => setCollapsed(true), 2200);
    return () => window.clearTimeout(timer);
  }, [hovered, dragging]);

  const isIdlePill = collapsed && !hovered && !dragging;

  // Shrink idle window hitbox to 24x48 so it stops blocking underlying scrollbars;
  // expand to 56x56 on hover when not dragging (Rust owns 96x96 sizing & positioning during drag).
  useEffect(() => {
    if (dragging) {
      return;
    }
    if (!isIdlePill) {
      void resizeBubbleWindow(56, 56, settings.bubbleEdge, settings.bubbleVerticalRatio);
      return;
    }
    const delay = reducedMotion ? 0 : 220;
    const timer = window.setTimeout(() => {
      void resizeBubbleWindow(24, 48, settings.bubbleEdge, settings.bubbleVerticalRatio);
    }, delay);
    return () => window.clearTimeout(timer);
  }, [dragging, isIdlePill, settings.bubbleEdge, settings.bubbleVerticalRatio, reducedMotion]);

  const accent = rgbToHex(resolveAccentColors(settings).primary);
  const isRight = settings.bubbleEdge === "right";

  const handlePointerDown = (e: React.PointerEvent) => {
    if (e.button !== 0) return;
    e.preventDefault();
    void beginBubbleDrag();
  };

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
        initial={false}
        animate={{
          width: isIdlePill ? 5 : targeting ? 44 : 42,
          height: isIdlePill ? 38 : targeting ? 44 : 42,
          x: dragging ? 0 : isIdlePill ? (isRight ? 7 : -7) : isRight ? 3 : -3,
          scale: targeting && hasTarget ? 1.05 : 1,
          opacity:
            hovered || dragging
              ? 1
              : isIdlePill
              ? Math.min(settings.bubbleIdleOpacity, 0.62)
              : settings.bubbleIdleOpacity,
        }}
        transition={
          reducedMotion
            ? { duration: 0 }
            : { duration: 0.24, ease: [0.16, 1, 0.3, 1] }
        }
        className={`relative rounded-full flex items-center justify-center overflow-hidden p-0 cursor-grab active:cursor-grabbing border-0 outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)] ${
          dragging ? "edge-pulse motion-reduce:animate-none" : ""
        }`}
        style={{
          background: isIdlePill
            ? "rgba(15, 23, 42, 0.56)"
            : targeting
            ? hasTarget
              ? "#0A1E1A"
              : "#0E1420"
            : "#0E1420",
          boxShadow: isIdlePill
            ? `0 2px 6px rgba(0,0,0,0.22), inset 0 0 0 1px ${accent}66`
            : targeting
            ? hasTarget
              ? "0 0 16px rgba(16,185,129,0.5), inset 0 0 0 2px #10B981"
              : `0 4px 14px rgba(0,0,0,0.34), inset 0 0 0 2px ${accent}`
            : `0 4px 12px rgba(0,0,0,0.28), inset 0 0 0 1px ${hovered ? `${accent}CC` : "rgba(255,255,255,0.16)"}`,
        }}
      >
        {targeting ? (
          <Crosshair size={20} style={{ color: hasTarget ? "#10B981" : accent }} />
        ) : (
          <div
            className="w-[42px] h-[42px] rounded-full overflow-hidden flex items-center justify-center transition-opacity duration-150 motion-reduce:transition-none"
            style={{ opacity: isIdlePill ? 0 : 1 }}
          >
            <RitalLogo size={42} circular frameless accentColor={accent} />
          </div>
        )}
      </motion.button>
    </div>
  );
};
