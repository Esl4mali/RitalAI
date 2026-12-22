import React, { useEffect, useState } from "react";
import { motion } from "framer-motion";
import { Crosshair } from "lucide-react";
import { RitalLogo } from "../components/RitalLogo";
import { applyThemeToDocument, resolveAccentColors, rgbToHex } from "../lib/themes";
import { beginBubbleDrag, DEFAULT_SETTINGS, getSettings, onEvent } from "../lib/tauri";
import { AppSettings } from "../types/rital";

export const FloatingBubbleWindow: React.FC = () => {
  const [settings, setSettings] = useState<AppSettings>(DEFAULT_SETTINGS);
  const [hovered, setHovered] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [targeting, setTargeting] = useState(false);
  const [hasTarget, setHasTarget] = useState(false);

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

  const accent = rgbToHex(resolveAccentColors(settings).primary);
  const isRight = settings.bubbleEdge === "right";
  const hiddenShift = isRight ? 18 : -18;

  const handlePointerDown = (e: React.PointerEvent) => {
    if (e.button !== 0) return;
    e.preventDefault();
    void beginBubbleDrag();
  };

  return (
    <div
      className="w-screen h-screen flex items-center justify-center bg-transparent overflow-hidden"
      onMouseEnter={() => setHovered(true)}
      onMouseLeave={() => setHovered(false)}
    >
      <motion.button
        type="button"
        title="RitalAI Translate"
        onPointerDown={handlePointerDown}
        initial={false}
        animate={{
          x: hovered || dragging ? 0 : hiddenShift,
          scale: dragging ? 1.12 : hovered ? 1.05 : 0.96,
          opacity: hovered || dragging ? 1 : settings.bubbleIdleOpacity,
        }}
        transition={{ type: "spring", stiffness: 420, damping: 28 }}
        className={`relative w-[54px] h-[54px] rounded-full flex items-center justify-center cursor-grab active:cursor-grabbing border-0 bg-transparent outline-none ${
          dragging ? "edge-pulse" : ""
        }`}
        style={{
          filter: hovered || dragging
            ? `drop-shadow(0 8px 18px rgba(0,0,0,0.45)) drop-shadow(0 0 10px ${accent}66)`
            : "drop-shadow(0 5px 12px rgba(0,0,0,0.38))",
        }}
      >
        {targeting ? (
          <div
            className="w-[46px] h-[46px] rounded-full flex items-center justify-center transition-all duration-150"
            style={{
              background: hasTarget ? "#0A1E1A" : "#0E1420",
              border: `2.5px solid ${hasTarget ? "#10B981" : accent}`,
              color: hasTarget ? "#10B981" : accent,
              boxShadow: hasTarget ? "0 0 22px rgba(16,185,129,0.55)" : `0 0 18px ${accent}66`,
              transform: hasTarget ? "scale(1.08)" : "scale(1)",
            }}
          >
            <Crosshair size={20} />
          </div>
        ) : (
          <RitalLogo size={46} circular accentColor={accent} />
        )}
      </motion.button>
    </div>
  );
};
