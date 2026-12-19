import React, { useEffect, useRef, useState } from "react";
import { motion } from "framer-motion";
import { getCurrentWebviewWindow } from "@tauri-apps/api/webviewWindow";
import { RitalLogo } from "../components/RitalLogo";
import { applyThemeToDocument, rgbToHex, resolveAccentColors } from "../lib/themes";
import {
  captureParagraphAtCursor,
  DEFAULT_SETTINGS,
  getSettings,
  isTauriRuntime,
  onEvent,
  openAppWindow,
} from "../lib/tauri";
import { AppSettings } from "../types/rital";

export const FloatingBubbleWindow: React.FC = () => {
  const [settings, setSettings] = useState<AppSettings>(DEFAULT_SETTINGS);
  const [hovered, setHovered] = useState(false);
  const [dragging, setDragging] = useState(false);
  const pointerDownPos = useRef<{ x: number; y: number } | null>(null);

  useEffect(() => {
    getSettings().then((s) => {
      setSettings(s);
      applyThemeToDocument(s);
    });
    const unlistenPromise = onEvent<AppSettings>("rital://settings-updated", (s) => {
      setSettings(s);
      applyThemeToDocument(s);
    });
    return () => {
      unlistenPromise.then((fn) => fn());
    };
  }, []);

  const accent = rgbToHex(resolveAccentColors(settings).primary);
  const isRight = settings.bubbleEdge === "right";
  const hiddenShift = isRight ? 26 : -26;
  const revealedShift = isRight ? 4 : -4;

  const handlePointerDown = (e: React.PointerEvent) => {
    pointerDownPos.current = { x: e.screenX, y: e.screenY };
    setDragging(false);
  };

  const handlePointerMove = async (e: React.PointerEvent) => {
    if (!pointerDownPos.current || e.buttons !== 1) return;
    const dx = e.screenX - pointerDownPos.current.x;
    const dy = e.screenY - pointerDownPos.current.y;
    if (Math.hypot(dx, dy) > 6 && !dragging) {
      setDragging(true);
      if (isTauriRuntime() && !settings.dragBubbleToSelectText) {
        await getCurrentWebviewWindow().startDragging();
      }
    }
  };

  const handlePointerUp = async (e: React.PointerEvent) => {
    const start = pointerDownPos.current;
    pointerDownPos.current = null;
    if (!start) return;
    const dist = Math.hypot(e.screenX - start.x, e.screenY - start.y);
    if (dist < 6) {
      await openAppWindow("quick");
    } else if (settings.dragBubbleToSelectText) {
      await captureParagraphAtCursor(Math.round(e.screenX), Math.round(e.screenY));
    }
    setDragging(false);
  };

  return (
    <div
      className="w-screen h-screen flex items-center justify-center bg-transparent overflow-hidden"
      onMouseEnter={() => setHovered(true)}
      onMouseLeave={() => setHovered(false)}
    >
      <motion.button
        type="button"
        title="RitalAI — للترجمة"
        onPointerDown={handlePointerDown}
        onPointerMove={handlePointerMove}
        onPointerUp={handlePointerUp}
        initial={false}
        animate={{
          x: hovered || dragging ? revealedShift : hiddenShift,
          scale: dragging ? 1.12 : hovered ? 1.04 : 0.96,
          opacity: hovered || dragging ? 1 : settings.bubbleIdleOpacity,
        }}
        transition={{ type: "spring", stiffness: 420, damping: 28 }}
        className={`relative w-[52px] h-[52px] rounded-full flex items-center justify-center cursor-pointer border-0 bg-transparent outline-none focus:outline-none ${
          dragging ? "edge-pulse" : ""
        }`}
        style={{
          filter: hovered
            ? `drop-shadow(0 8px 18px rgba(0,0,0,0.45)) drop-shadow(0 0 10px ${accent}55)`
            : "drop-shadow(0 5px 12px rgba(0,0,0,0.38))",
        }}
      >
        <RitalLogo size={46} circular accentColor={accent} />
      </motion.button>
    </div>
  );
};
