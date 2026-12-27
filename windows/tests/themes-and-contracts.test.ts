import { test } from "node:test";
import assert from "node:assert/strict";
import {
  ACCENT_THEMES,
  contrastForeground,
  contrastRatio,
  hexToRgb,
  readableAccent,
} from "../src/lib/themes.ts";
import { useStrings } from "../src/lib/i18n.ts";
import { ALL_LANGUAGES, ALL_SERVICES } from "../src/lib/languages.ts";
import {
  clearPopupHabits,
  countUse,
  loadRecentLanguages,
  loadUseCounts,
  rememberLanguage,
} from "../src/lib/popup/storage.ts";
import type { WritingTone } from "../src/types/rital.ts";

const EXPECTED_TONES: WritingTone[] = [
  "formal",
  "professional",
  "friendly",
  "casual",
  "engaging",
  "confident",
  "concise",
  "humorous",
  "compassionate",
  "romantic",
  "sarcastic",
];

test("hexToRgb preserves zero channels (#FF0000, #000000, #000)", () => {
  assert.deepEqual(hexToRgb("#FF0000"), { r: 255, g: 0, b: 0 });
  assert.deepEqual(hexToRgb("#000000"), { r: 0, g: 0, b: 0 });
  assert.deepEqual(hexToRgb("#000"), { r: 0, g: 0, b: 0 });
  assert.deepEqual(hexToRgb("#0f8"), { r: 0, g: 255, b: 136 });
});

test("WCAG contrast solver handles pureWhite, pureBlack, and Light mode accents", () => {
  const pureWhite = ACCENT_THEMES.find((t) => t.id === "pureWhite")!.primary;
  const pureBlack = ACCENT_THEMES.find((t) => t.id === "pureBlack")!.primary;
  const aura = ACCENT_THEMES.find((t) => t.id === "aura")!.primary;

  assert.equal(contrastForeground(pureWhite), "#0f172a");
  assert.equal(contrastForeground(pureBlack), "#ffffff");

  const lightSurface = { r: 248, g: 250, b: 252 };
  const darkSurface = { r: 11, g: 15, b: 25 };

  const readableAuraLight = hexToRgb(readableAccent(aura, true));
  const readableWhiteLight = hexToRgb(readableAccent(pureWhite, true));
  const readableBlackDark = hexToRgb(readableAccent(pureBlack, false));

  assert.ok(
    contrastRatio(readableAuraLight, lightSurface) >= 4.5,
    `Expected >= 4.5:1 for aura in light mode, got ${contrastRatio(readableAuraLight, lightSurface)}`
  );
  assert.ok(
    contrastRatio(readableWhiteLight, lightSurface) >= 4.5,
    `Expected >= 4.5:1 for pureWhite in light mode, got ${contrastRatio(readableWhiteLight, lightSurface)}`
  );
  assert.ok(
    contrastRatio(readableBlackDark, darkSurface) >= 4.5,
    `Expected >= 4.5:1 for pureBlack in dark mode, got ${contrastRatio(readableBlackDark, darkSurface)}`
  );
});

test("storage.ts handles throwing localStorage safely via try/catch", () => {
  const original = Object.getOwnPropertyDescriptor(globalThis, "localStorage");
  const throwingStorage = {
    getItem() {
      throw new Error("SecurityError");
    },
    setItem() {
      throw new Error("QuotaExceededError");
    },
    removeItem() {
      throw new Error("SecurityError");
    },
    clear() {},
    key() {
      return null;
    },
    length: 0,
  };
  Object.defineProperty(globalThis, "localStorage", {
    value: throwingStorage,
    configurable: true,
    writable: true,
  });

  try {
    assert.deepEqual(loadUseCounts(), {});
    assert.doesNotThrow(() => countUse("translate"));
    assert.deepEqual(loadRecentLanguages(), []);
    assert.doesNotThrow(() => rememberLanguage("french"));
    assert.doesNotThrow(() => clearPopupHabits());
  } finally {
    if (original) {
      Object.defineProperty(globalThis, "localStorage", original);
    } else {
      delete (globalThis as Record<string, unknown>).localStorage;
    }
  }
});

test("i18n covers all 22 languages, all 11 WritingTone values, and paraphrase", () => {
  assert.equal(ALL_LANGUAGES.length, 22);
  assert.ok(ALL_SERVICES.includes("paraphrase"));

  for (const uiLang of ["ar", "en"] as const) {
    const t = useStrings(uiLang);
    assert.ok(t.actions.paraphrase && t.actions.paraphrase.trim().length > 0);
    for (const langMeta of ALL_LANGUAGES) {
      const label = t.languages[langMeta.id];
      assert.ok(label && label.trim().length > 0, `Missing ${uiLang} label for language ${langMeta.id}`);
    }
    for (const tone of EXPECTED_TONES) {
      const label = t.tones[tone];
      assert.ok(label && label.trim().length > 0, `Missing ${uiLang} label for tone ${tone}`);
    }
  }
});
