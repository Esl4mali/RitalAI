import { test } from "node:test";
import assert from "node:assert/strict";
import { hexToRgb } from "../src/lib/themes.ts";
import { useStrings } from "../src/lib/i18n.ts";
import { ALL_LANGUAGES } from "../src/lib/languages.ts";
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

test("i18n covers the named languages, all 11 WritingTone values", () => {
  const named = ALL_LANGUAGES.slice(0, 22);
  assert.ok(named.every((l) => l.flag !== "🌐"));

  for (const uiLang of ["ar", "en"] as const) {
    const t = useStrings(uiLang);
    assert.ok(t.actions.paraphrase && t.actions.paraphrase.trim().length > 0);
    for (const langMeta of named) {
      const label = t.languages[langMeta.id as keyof typeof t.languages];
      assert.ok(label && label.trim().length > 0, `Missing ${uiLang} label for language ${langMeta.id}`);
    }
    for (const tone of EXPECTED_TONES) {
      const label = t.tones[tone];
      assert.ok(label && label.trim().length > 0, `Missing ${uiLang} label for tone ${tone}`);
    }
  }
});
