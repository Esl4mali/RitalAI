import React, { useEffect, useState } from "react";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { iconColorOf } from "../lib/themes";
import { getSystemReduceMotion, onEvent } from "../lib/tauri";

interface OverlayState {
  dismissHit: boolean;
  target: { x: number; y: number; w: number; h: number; preview: string } | null;
}

const PAD = 6;
const PILL_HEIGHT = 24;
const PILL_GAP = 7;

/**
 * Covers the screen while the floating icon is dragged: the paragraph under the pointer and the X
 * that hides the icon. The window never takes the mouse.
 */
export const OverlayWindow: React.FC = () => {
  const { settings } = useSyncedSettings();
  const [state, setState] = useState<OverlayState>({ dismissHit: false, target: null });
  const [reducedMotion, setReducedMotion] = useState(false);

  useEffect(() => {
    void getSystemReduceMotion().then(setReducedMotion).catch(() => {});
    const sub = onEvent<OverlayState>("rital://bubble-overlay", setState);
    return () => {
      void sub.then((fn) => fn());
    };
  }, []);

  const { r, g, b } = iconColorOf(settings);
  const accent = (alpha: number) => `rgba(${r}, ${g}, ${b}, ${alpha / 255})`;
  const { target, dismissHit } = state;
  const top = target ? target.y - PAD : 0;
  const above = top - PILL_HEIGHT - PILL_GAP > PAD * 3;

  return (
    <div className="fixed inset-0 overflow-hidden pointer-events-none" style={{ background: "transparent" }}>
      {target && (
        <>
          <div
            className="absolute rounded-[12px]"
            style={{
              left: target.x - PAD,
              top,
              width: target.w + PAD * 2,
              height: target.h + PAD * 2,
              background: accent(44),
              boxShadow: `0 0 0 1px ${accent(220)}, inset 0 0 0 1px ${accent(220)}`,
              transition: reducedMotion ? "none" : "all 95ms cubic-bezier(0.2, 0.7, 0.3, 1)",
            }}
          />
          {target.preview && (
            <div
              dir="auto"
              className="absolute whitespace-nowrap overflow-hidden rounded-full text-white font-bold"
              style={{
                left: Math.max(PAD * 2, target.x - PAD),
                top: above ? top - PILL_HEIGHT - PILL_GAP : target.y + target.h + PAD + PILL_GAP,
                height: PILL_HEIGHT,
                lineHeight: `${PILL_HEIGHT - 2}px`,
                maxWidth: `calc(100% - ${PAD * 4}px)`,
                padding: "0 10px",
                fontSize: 11,
                background: "rgba(12, 18, 30, 0.91)",
                border: `1px solid ${accent(175)}`,
              }}
            >
              {target.preview}
            </div>
          )}
        </>
      )}
      <Dismiss hit={dismissHit} />
    </div>
  );
};

const Dismiss: React.FC<{ hit: boolean }> = ({ hit }) => (
  <svg
    width="72"
    height="72"
    viewBox="-36 -36 72 72"
    className="absolute"
    style={{ left: "calc(50% - 36px)", bottom: 42 - 36 }}
  >
    <circle r={hit ? 28 * 1.2 : 28} fill={hit ? "rgb(185, 28, 28)" : "rgba(31, 41, 55, 0.8)"} />
    <path d="M-6 -6L6 6M-6 6L6 -6" stroke="#fff" strokeWidth="1.8" strokeLinecap="round" />
  </svg>
);
