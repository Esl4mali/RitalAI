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

  // The bubble stays a full circle while idle: no collapse to a pill, no shrinking hitbox.
  // Rust owns 96x96 sizing & positioning during drag; between drags the window is 56x56.
  useEffect(() => {
    if (dragging) {
      return;
    }
    void resizeBubbleWindow(56, 56, settings.bubbleEdge, settings.bubbleVerticalRatio);
  }, [dragging, settings.bubbleEdge, settings.bubbleVerticalRatio]);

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
          width: targeting ? 44 : 42,
          height: targeting ? 44 : 42,
          x: dragging ? 0 : isRight ? 3 : -3,
          scale: targeting && hasTarget ? 1.05 : 1,
          opacity: hovered || dragging ? 1 : settings.bubbleIdleOpacity,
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
          background: targeting && hasTarget ? "#0A1E1A" : "#0E1420",
          boxShadow: targeting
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
            className="w-[42px] h-[42px] rounded-full overflow-hidden flex items-center justify-center"
          >
            <RitalLogo size={42} circular frameless accentColor={accent} />
          </div>
        )}
      </motion.button>
    </div>
  );
};
