// Shared motion tokens & pure morph geometry helpers (no DOM/JSX imports so `node --test` can import directly).

export const MORPH_PRESS = { type: "spring" as const, stiffness: 620, damping: 34, mass: 0.8 };
export const MORPH_SNAP = { type: "spring" as const, stiffness: 520, damping: 36, mass: 0.85 };
export const MORPH_SURFACE = { type: "spring" as const, stiffness: 380, damping: 32, mass: 0.9 };
export const MORPH_EXPAND = { type: "spring" as const, stiffness: 320, damping: 30, mass: 0.95 };
export const MORPH_EXIT = { duration: 0.14, ease: [0.4, 0, 1, 1] as const };
export const MORPH_REDUCED = { duration: 0.11, ease: "easeOut" as const };

/** One view turning into another: the card and both contents move on the same clock. */
export const MORPH_MS = 340;
export const MORPH_EASE = "cubic-bezier(0.3, 0.7, 0.1, 1)";

export function morphTransition<T>(transition: T, reducedMotion: boolean | null | undefined) {
  return reducedMotion ? MORPH_REDUCED : transition;
}
