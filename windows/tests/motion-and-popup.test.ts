import { test } from "node:test";
import assert from "node:assert/strict";
import {
  MORPH_EXIT,
  MORPH_EXPAND,
  MORPH_PRESS,
  MORPH_REDUCED,
  MORPH_SNAP,
  MORPH_SURFACE,
  morphTransition,
} from "../src/lib/motion.ts";
import { ALL_SERVICES } from "../src/lib/languages.ts";
import { rankActions } from "../src/lib/popup/core.ts";

test("motion tokens match cross-worker contract and morphTransition respects reducedMotion", () => {
  assert.deepEqual(MORPH_PRESS, { type: "spring", stiffness: 620, damping: 34, mass: 0.8 });
  assert.deepEqual(MORPH_SNAP, { type: "spring", stiffness: 520, damping: 36, mass: 0.85 });
  assert.deepEqual(MORPH_SURFACE, { type: "spring", stiffness: 380, damping: 32, mass: 0.9 });
  assert.deepEqual(MORPH_EXPAND, { type: "spring", stiffness: 320, damping: 30, mass: 0.95 });
  assert.deepEqual(MORPH_EXIT, { duration: 0.14, ease: [0.4, 0, 1, 1] });
  assert.deepEqual(MORPH_REDUCED, { duration: 0.11, ease: "easeOut" });

  assert.equal(morphTransition(MORPH_SURFACE, false), MORPH_SURFACE);
  assert.equal(morphTransition(MORPH_SURFACE, null), MORPH_SURFACE);
  assert.equal(morphTransition(MORPH_SURFACE, undefined), MORPH_SURFACE);
  assert.equal(morphTransition(MORPH_SURFACE, true), MORPH_REDUCED);
});

test("paraphrase is not offered", () => {
  assert.ok(!ALL_SERVICES.includes("paraphrase"), "paraphrase is no longer offered");
  const ranked = rankActions({ text: "أرسلت لك الملف صباح اليوم", uiLanguage: "ar", enabled: ALL_SERVICES });
  assert.ok(!ranked.includes("paraphrase"));
});
