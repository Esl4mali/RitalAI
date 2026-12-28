import type { AccentTheme, AppSettings, RGBColor } from "../types/rital";

export interface ThemePalette {
  id: AccentTheme;
  labelAr: string;
  labelEn: string;
  primary: RGBColor;
  secondary: RGBColor;
}

export const ACCENT_THEMES: ThemePalette[] = [
  { id: "aura", labelAr: "أورا", labelEn: "Aura", primary: { r: 34, g: 211, b: 238 }, secondary: { r: 99, g: 102, b: 241 } },
  { id: "ocean", labelAr: "محيط", labelEn: "Ocean", primary: { r: 59, g: 130, b: 246 }, secondary: { r: 14, g: 165, b: 233 } },
  { id: "emerald", labelAr: "زمرد", labelEn: "Emerald", primary: { r: 16, g: 185, b: 129 }, secondary: { r: 20, g: 184, b: 166 } },
  { id: "sunset", labelAr: "غروب", labelEn: "Sunset", primary: { r: 249, g: 115, b: 22 }, secondary: { r: 236, g: 72, b: 153 } },
  { id: "royal", labelAr: "ملكي", labelEn: "Royal", primary: { r: 139, g: 92, b: 246 }, secondary: { r: 217, g: 70, b: 239 } },
  { id: "graphite", labelAr: "جرافيت", labelEn: "Graphite", primary: { r: 148, g: 163, b: 184 }, secondary: { r: 100, g: 116, b: 139 } },
  { id: "pureWhite", labelAr: "أبيض نقي", labelEn: "Pure White", primary: { r: 245, g: 247, b: 252 }, secondary: { r: 203, g: 213, b: 225 } },
  { id: "pureBlack", labelAr: "أسود نقي", labelEn: "Pure Black", primary: { r: 31, g: 36, b: 46 }, secondary: { r: 61, g: 71, b: 89 } },
  { id: "custom", labelAr: "لون مخصّص", labelEn: "Custom", primary: { r: 34, g: 211, b: 238 }, secondary: { r: 99, g: 102, b: 241 } },
];

export function rgbToHex(rgb: RGBColor): string {
  const toHex = (n: number) => Math.max(0, Math.min(255, Math.round(n))).toString(16).padStart(2, "0");
  return `#${toHex(rgb.r)}${toHex(rgb.g)}${toHex(rgb.b)}`;
}

export function hexToRgb(hex: string): RGBColor {
  const clean = hex.replace("#", "").trim();
  if (/^[0-9a-fA-F]{3}$/.test(clean)) {
    return {
      r: parseInt(clean[0] + clean[0], 16),
      g: parseInt(clean[1] + clean[1], 16),
      b: parseInt(clean[2] + clean[2], 16),
    };
  }
  if (/^[0-9a-fA-F]{6}$/.test(clean)) {
    return {
      r: parseInt(clean.slice(0, 2), 16),
      g: parseInt(clean.slice(2, 4), 16),
      b: parseInt(clean.slice(4, 6), 16),
    };
  }
  return { r: 34, g: 211, b: 238 };
}

export function relativeLuminance(rgb: RGBColor): number {
  const channel = (v: number) => {
    const s = Math.max(0, Math.min(255, v)) / 255;
    return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
  };
  return 0.2126 * channel(rgb.r) + 0.7152 * channel(rgb.g) + 0.0722 * channel(rgb.b);
}

export function contrastRatio(a: RGBColor, b: RGBColor): number {
  const la = relativeLuminance(a);
  const lb = relativeLuminance(b);
  const lighter = Math.max(la, lb);
  const darker = Math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

const DARK_TEXT_RGB: RGBColor = { r: 15, g: 23, b: 42 };
const LIGHT_TEXT_RGB: RGBColor = { r: 255, g: 255, b: 255 };

export function contrastForeground(bg: RGBColor): "#0f172a" | "#ffffff" {
  return contrastRatio(bg, DARK_TEXT_RGB) >= contrastRatio(bg, LIGHT_TEXT_RGB) ? "#0f172a" : "#ffffff";
}

export function gradientForeground(primary: RGBColor, secondary: RGBColor): "#0f172a" | "#ffffff" {
  const darkMin = Math.min(contrastRatio(primary, DARK_TEXT_RGB), contrastRatio(secondary, DARK_TEXT_RGB));
  const lightMin = Math.min(contrastRatio(primary, LIGHT_TEXT_RGB), contrastRatio(secondary, LIGHT_TEXT_RGB));
  return darkMin >= lightMin ? "#0f172a" : "#ffffff";
}

function mixRgb(a: RGBColor, b: RGBColor, t: number): RGBColor {
  return {
    r: Math.round(a.r + (b.r - a.r) * t),
    g: Math.round(a.g + (b.g - a.g) * t),
    b: Math.round(a.b + (b.b - a.b) * t),
  };
}

/**
 * Ensures an accent color used as foreground text, icon, or active control border
 * reaches WCAG AA (>= 4.5:1) against both outer and elevated card surfaces
 * in Light and Dark modes (including pureWhite on Light and pureBlack on Dark).
 */
export function readableAccent(rgb: RGBColor, isLight: boolean): string {
  const outerSurface: RGBColor = isLight ? { r: 248, g: 250, b: 252 } : { r: 11, g: 15, b: 25 };
  const cardSurface: RGBColor = isLight ? { r: 228, g: 233, b: 242 } : { r: 36, g: 41, b: 53 };
  const minContrast = (c: RGBColor) =>
    Math.min(contrastRatio(c, outerSurface), contrastRatio(c, cardSurface));
  if (minContrast(rgb) >= 4.5) return rgbToHex(rgb);
  const target = isLight ? DARK_TEXT_RGB : LIGHT_TEXT_RGB;
  for (let step = 1; step <= 100; step++) {
    const candidate = mixRgb(rgb, target, step / 100);
    if (minContrast(candidate) >= 4.55) {
      return rgbToHex(candidate);
    }
  }
  return isLight ? "#0f172a" : "#ffffff";
}

/** The icon's color: the picked one, or the accent theme while nothing is picked. */
export function iconColorOf(
  settings: Pick<AppSettings, "iconColor" | "accentTheme" | "customAccentRgb">
): RGBColor {
  return /^#[0-9a-f]{6}$/i.test(settings.iconColor ?? "")
    ? hexToRgb(settings.iconColor)
    : resolveAccentColors(settings).primary;
}

/** Android's `accessibleAccent`: the color, moved towards white or ink until it reads on the surface. */
export function accessibleAccent(color: RGBColor, isDark: boolean, surface: RGBColor): string {
  if (contrastRatio(color, surface) >= 4.5) return rgbToHex(color);
  const pole: RGBColor = isDark ? { r: 255, g: 255, b: 255 } : { r: 2, g: 6, b: 23 };
  let low = 0;
  let high = 1;
  let best = pole;
  for (let i = 0; i < 16; i++) {
    const mid = (low + high) / 2;
    const candidate = mixRgb(color, pole, mid);
    if (contrastRatio(candidate, surface) >= 4.5) {
      best = candidate;
      high = mid;
    } else {
      low = mid;
    }
  }
  return rgbToHex(best);
}

function suppressTransitionsBriefly(root: HTMLElement) {
  if (typeof document === "undefined" || !document.head) return;
  const style = document.createElement("style");
  style.textContent = "*,*::before,*::after{transition-duration:0.001ms !important;}";
  document.head.appendChild(style);
  void window.getComputedStyle(root).color;
  window.requestAnimationFrame(() => {
    window.requestAnimationFrame(() => {
      style.remove();
    });
  });
}

export function resolveAccentColors(settings: Pick<AppSettings, "accentTheme" | "customAccentRgb">) {
  if (settings.accentTheme === "custom") {
    const p = settings.customAccentRgb;
    const s = {
      r: Math.min(255, Math.round(p.r * 0.78 + 38)),
      g: Math.min(255, Math.round(p.g * 0.72 + 42)),
      b: Math.min(255, Math.round(p.b * 0.85 + 32)),
    };
    return { primary: p, secondary: s };
  }
  const found = ACCENT_THEMES.find((t) => t.id === settings.accentTheme) ?? ACCENT_THEMES[0];
  return { primary: found.primary, secondary: found.secondary };
}

export function resolveIsLight(settings: Pick<AppSettings, "appearanceMode">): boolean {
  const prefersDark = typeof window !== "undefined"
    ? window.matchMedia?.("(prefers-color-scheme: dark)").matches ?? true
    : true;
  return settings.appearanceMode === "light" || (settings.appearanceMode === "system" && !prefersDark);
}

export function applyThemeToDocument(settings: AppSettings, titleOverride?: string) {
  if (typeof document === "undefined") return;
  const root = document.documentElement;
  const { primary, secondary } = resolveAccentColors(settings);
  const isLight = resolveIsLight(settings);

  root.style.setProperty("--accent-primary", rgbToHex(primary));
  root.style.setProperty("--accent-secondary", rgbToHex(secondary));
  root.style.setProperty("--accent-primary-rgb", `${Math.round(primary.r)}, ${Math.round(primary.g)}, ${Math.round(primary.b)}`);
  root.style.setProperty("--accent-secondary-rgb", `${Math.round(secondary.r)}, ${Math.round(secondary.g)}, ${Math.round(secondary.b)}`);
  root.style.setProperty("--accent-on-primary", gradientForeground(primary, secondary));
  root.style.setProperty("--accent-text", readableAccent(primary, isLight));

  const wasLight = root.classList.contains("theme-light");
  if (root.dataset.themeReady === "1" && wasLight !== isLight) {
    suppressTransitionsBriefly(root);
  }
  root.classList.toggle("theme-light", isLight);
  root.dataset.themeReady = "1";
  root.classList.remove("glass-liquid", "glass-glass", "glass-translucent", "glass-solid");
  if (settings.glassStyle === "liquidGlass") root.classList.add("glass-liquid");
  else if (settings.glassStyle === "glass") root.classList.add("glass-glass");
  else if (settings.glassStyle === "translucent") root.classList.add("glass-translucent");
  else root.classList.add("glass-solid");

  root.setAttribute("dir", settings.uiLanguage === "ar" ? "rtl" : "ltr");
  root.setAttribute("lang", settings.uiLanguage);

  if (titleOverride) {
    document.title = titleOverride;
  } else {
    document.title = settings.uiLanguage === "ar" ? "RitalAI — للترجمة" : "RitalAI — Translation";
  }
}

export function subscribeSystemTheme(
  getLatestSettings: () => AppSettings,
  getTitle?: () => string | undefined
): () => void {
  if (typeof window === "undefined" || !window.matchMedia) return () => {};
  const mql = window.matchMedia("(prefers-color-scheme: dark)");
  const handler = () => {
    const s = getLatestSettings();
    if (s.appearanceMode === "system") {
      applyThemeToDocument(s, getTitle?.());
    }
  };
  if (typeof mql.addEventListener === "function") {
    mql.addEventListener("change", handler);
    return () => mql.removeEventListener("change", handler);
  }
  return () => {};
}

export function isArabicText(text: string): boolean {
  return /[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]/.test(text);
}
