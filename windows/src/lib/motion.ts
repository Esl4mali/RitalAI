// Shared motion tokens & pure morph geometry helpers (no DOM/JSX imports so `node --test` can import directly).

export const MORPH_PRESS = { type: "spring" as const, stiffness: 620, damping: 34, mass: 0.8 };
export const MORPH_SNAP = { type: "spring" as const, stiffness: 520, damping: 36, mass: 0.85 };
export const MORPH_SURFACE = { type: "spring" as const, stiffness: 380, damping: 32, mass: 0.9 };
export const MORPH_EXPAND = { type: "spring" as const, stiffness: 320, damping: 30, mass: 0.95 };
export const MORPH_EXIT = { duration: 0.14, ease: [0.4, 0, 1, 1] as const };
export const MORPH_REDUCED = { duration: 0.11, ease: "easeOut" as const };

export function morphTransition<T>(transition: T, reducedMotion: boolean | null | undefined) {
  return reducedMotion ? MORPH_REDUCED : transition;
}

export interface BubbleMorphOrigin {
  dx: number;
  dy: number;
  size: number;
}

export interface CardBox {
  left: number;
  top: number;
  width: number;
  height: number;
}

export interface MorphKeyframe {
  clipPath: string;
  x: number;
  y: number;
  opacity: number;
}

function clamp(value: number, min: number, max: number): number {
  if (max < min) return min;
  return Math.max(min, Math.min(max, value));
}

/**
 * Computes GPU-composited clip-path + residual translation for unfolding/folding a popup card
 * directly out of the 42x42 floating bubble orb without squashing or resizing the OS HWND.
 * Both `collapsed` and `expanded` share the exact 4-value `inset(... round ...)` syntax so
 * Framer Motion interpolates smoothly on the compositor thread.
 */
export function computeBubbleMorphFrames(
  origin: BubbleMorphOrigin,
  card: CardBox,
  cardRadius = 18
): { collapsed: MorphKeyframe; expanded: MorphKeyframe } {
  const width = Math.max(42, Math.round(card.width));
  const height = Math.max(42, Math.round(card.height));
  const orb = clamp(Math.round(origin.size || 42), 24, Math.min(width, height));

  const relX = origin.dx - card.left;
  const relY = origin.dy - card.top;

  const insetLeft = Math.round(clamp(relX, 0, Math.max(0, width - orb)));
  const insetTop = Math.round(clamp(relY, 0, Math.max(0, height - orb)));
  const insetRight = Math.max(0, width - insetLeft - orb);
  const insetBottom = Math.max(0, height - insetTop - orb);

  // Any offset beyond the card's bounds is carried by GPU translate (clamped so it never flies offscreen).
  const residualX = Math.round(clamp(relX - insetLeft, -48, 48));
  const residualY = Math.round(clamp(relY - insetTop, -48, 48));
  const pillRadius = Math.round(orb / 2);

  return {
    collapsed: {
      clipPath: `inset(${insetTop}px ${insetRight}px ${insetBottom}px ${insetLeft}px round ${pillRadius}px)`,
      x: residualX,
      y: residualY,
      opacity: 0.92,
    },
    expanded: {
      clipPath: `inset(0px 0px 0px 0px round ${cardRadius}px)`,
      x: 0,
      y: 0,
      opacity: 1,
    },
  };
}

/** Clamps `radialPopupScale` from settings to a safe visual range. */
export function clampPopupScale(scale: number | null | undefined): number {
  if (typeof scale !== "number" || !Number.isFinite(scale)) return 1;
  return Math.round(clamp(scale, 0.85, 1.25) * 100) / 100;
}

/** Builds a clean single-line preview for the empty-popup Paste chip. */
export function formatClipboardPreview(raw: string, maxChars = 28): string {
  const singleLine = raw.replace(/\s+/g, " ").trim();
  if (!singleLine) return "";
  const chars = Array.from(singleLine);
  if (chars.length <= maxChars) return singleLine;
  return `${chars.slice(0, Math.max(1, maxChars - 1)).join("").trimEnd()}…`;
}

export interface SmartPreviewSource {
  inlinePreview?: string;
  formattedResult: string;
  kind:
    | { type: "hexColor"; hex: string }
    | { type: "currency"; sourceFormatted: string; conversions: { code: string; formatted: string }[] }
    | { type: "unitConversion"; targetFormatted: string }
    | { type: "mathResult"; result: string }
    | { type: "formattedJSON"; pretty: string };
}

/** Resolves a concise zero-click inline preview label for a smart converter detection. */
export function resolveSmartInlinePreview(ctx: SmartPreviewSource): string {
  const explicit = ctx.inlinePreview?.trim();
  if (explicit) return explicit;
  switch (ctx.kind.type) {
    case "hexColor":
      return ctx.kind.hex;
    case "currency":
      return ctx.kind.conversions[0]?.formatted || ctx.kind.sourceFormatted;
    case "unitConversion":
      return ctx.kind.targetFormatted;
    case "mathResult":
      return `= ${ctx.kind.result}`;
    case "formattedJSON":
      return "JSON";
  }
}
