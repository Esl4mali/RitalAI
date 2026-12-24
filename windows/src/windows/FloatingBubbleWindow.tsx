import React, { useEffect, useState } from "react";
import { motion, useReducedMotion } from "framer-motion";
import { Crosshair } from "lucide-react";
import { RitalLogo } from "../components/RitalLogo";
import { applyThemeToDocument, resolveAccentColors, rgbToHex } from "../lib/themes";
import { beginBubbleDrag, DEFAULT_SETTINGS, getSettings, onEvent } from "../lib/tauri";
import { AppSettings } from "../types/rital";

export const FloatingBubbleWindow: React.FC = () => {
  const [settings, setSettings] = useState<AppSettings>(DEFAULT_SETTINGS);
  const [hovered, setHovered] = useState(false);
  const [collapsed, setCollapsed] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [targeting, setTargeting] = useState(false);
  const [hasTarget, setHasTarget] = useState(false);
  const reducedMotion = useReducedMotion();

  useEffect(() => {
    getSettings().then((s) => {
      setSettings(s);
      applyThemeToDocument(s);
    });
    const subs = [
      onEvent<AppSettings>("rital://settings-updated", (s) => {
        setSettings(s);
        applyThemeToDocument(s);
      }),
      onEvent<{ dragging: boolean; targeting: boolean; hasTarget?: boolean }>("rital://bubble-drag-state", (ev) => {
        setDragging(Boolean(ev?.dragging));
        setTargeting(Boolean(ev?.targeting));
        setHasTarget(Boolean(ev?.hasTarget));
      }),
    ];
    return () => {
      subs.forEach((p) => p.then((fn) => fn()));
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

  const accent = rgbToHex(resolveAccentColors(settings).primary);
  const isRight = settings.bubbleEdge === "right";
  const isIdlePill = collapsed && !hovered && !dragging;

  const handlePointerDown = (e: React.PointerEvent) => {
    if (e.button !== 0) return;
    e.preventDefault();
    void beginBubbleDrag();
  };

  return (
    <div
      className="relative w-screen h-screen flex items-center justify-center bg-transparent overflow-hidden"
      onMouseEnter={!isIdlePill ? () => setHovered(true) : undefined}
      onMouseLeave={() => setHovered(false)}
    >
      {isIdlePill && (
        <div
          className={`absolute inset-y-0 ${isRight ? "right-0" : "left-0"} w-[24px] flex items-center justify-center z-10 cursor-pointer`}
          onMouseEnter={() => setHovered(true)}
          onPointerDown={handlePointerDown}
        />
      )}
      <motion.button
        type="button"
        title="RitalAI Translate"
        onPointerDown={handlePointerDown}
        initial={false}
        animate={{
          width: isIdlePill ? 5 : targeting ? 44 : 42,
          height: isIdlePill ? 38 : targeting ? 44 : 42,
          x: dragging ? 0 : isIdlePill ? (isRight ? 44.5 : -44.5) : isRight ? 13 : -13,
          scale: targeting && hasTarget ? 1.05 : 1,
          opacity:
            hovered || dragging
              ? 1
              : isIdlePill
              ? Math.min(settings.bubbleIdleOpacity, 0.56)
              : settings.bubbleIdleOpacity,
        }}
        transition={reducedMotion ? { duration: 0 } : { type: "spring", stiffness: 460, damping: 32 }}
        className={`relative rounded-full flex items-center justify-center overflow-hidden p-0 cursor-grab active:cursor-grabbing border-0 outline-none ${
          dragging ? "edge-pulse" : ""
        }`}
        style={{
          background: isIdlePill
            ? "rgba(15, 23, 42, 0.48)"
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
            className="w-[42px] h-[42px] rounded-full overflow-hidden flex items-center justify-center transition-opacity duration-150"
            style={{ opacity: isIdlePill ? 0 : 1 }}
          >
            <RitalLogo size={42} circular frameless accentColor={accent} />
          </div>
        )}
      </motion.button>
    </div>
  );
};
