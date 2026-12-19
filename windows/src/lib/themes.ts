import { AccentTheme, AppSettings, RGBColor } from "../types/rital";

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
  if (clean.length === 3) {
    return {
      r: parseInt(clean[0] + clean[0], 16) || 34,
      g: parseInt(clean[1] + clean[1], 16) || 211,
      b: parseInt(clean[2] + clean[2], 16) || 238,
    };
  }
  return {
    r: parseInt(clean.slice(0, 2), 16) || 34,
    g: parseInt(clean.slice(2, 4), 16) || 211,
    b: parseInt(clean.slice(4, 6), 16) || 238,
  };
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

export function applyThemeToDocument(settings: AppSettings) {
  const root = document.documentElement;
  const { primary, secondary } = resolveAccentColors(settings);

  root.style.setProperty("--accent-primary", rgbToHex(primary));
  root.style.setProperty("--accent-secondary", rgbToHex(secondary));
  root.style.setProperty("--accent-primary-rgb", `${Math.round(primary.r)}, ${Math.round(primary.g)}, ${Math.round(primary.b)}`);
  root.style.setProperty("--accent-secondary-rgb", `${Math.round(secondary.r)}, ${Math.round(secondary.g)}, ${Math.round(secondary.b)}`);

  const prefersDark = window.matchMedia?.("(prefers-color-scheme: dark)").matches ?? true;
  const isLight = settings.appearanceMode === "light" || (settings.appearanceMode === "system" && !prefersDark);

  root.classList.toggle("theme-light", isLight);
  root.classList.remove("glass-liquid", "glass-glass", "glass-translucent", "glass-solid");
  if (settings.glassStyle === "liquidGlass") root.classList.add("glass-liquid");
  else if (settings.glassStyle === "glass") root.classList.add("glass-glass");
  else if (settings.glassStyle === "translucent") root.classList.add("glass-translucent");
  else root.classList.add("glass-solid");

  root.setAttribute("dir", settings.uiLanguage === "ar" ? "rtl" : "ltr");
  root.setAttribute("lang", settings.uiLanguage);
}

export function isArabicText(text: string): boolean {
  return /[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]/.test(text);
}
