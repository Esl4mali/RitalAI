import { test } from "node:test";
import assert from "node:assert/strict";
import {
  clampPopupScale,
  computeBubbleMorphFrames,
  formatClipboardPreview,
  MORPH_EXIT,
  MORPH_EXPAND,
  MORPH_PRESS,
  MORPH_REDUCED,
  MORPH_SNAP,
  MORPH_SURFACE,
  morphTransition,
  resolveSmartInlinePreview,
} from "../src/lib/motion.ts";
import { ALL_SERVICES } from "../src/lib/languages.ts";
import { useStrings } from "../src/lib/i18n.ts";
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

test("computeBubbleMorphFrames builds interpolatable inset clip-paths and clamps offsets", () => {
  // Right-docked bubble aligned near the right edge of a 340x64 card (14px shadow padding)
  const right = computeBubbleMorphFrames(
    { dx: 312, dy: 25, size: 42 },
    { left: 14, top: 14, width: 340, height: 64 },
    18
  );
  assert.equal(right.collapsed.clipPath, "inset(11px 0px 11px 298px round 21px)");
  assert.equal(right.collapsed.x, 0);
  assert.equal(right.collapsed.y, 0);
  assert.equal(right.expanded.clipPath, "inset(0px 0px 0px 0px round 18px)");
  assert.equal(right.expanded.x, 0);
  assert.equal(right.expanded.y, 0);
  assert.equal(right.expanded.opacity, 1);

  // Bubble positioned slightly outside the card bounds carries bounded residual translation
  const outside = computeBubbleMorphFrames(
    { dx: 520, dy: -80, size: 42 },
    { left: 14, top: 14, width: 300, height: 64 },
    18
  );
  assert.equal(outside.collapsed.x, 48);
  assert.equal(outside.collapsed.y, -48);
  assert.match(outside.collapsed.clipPath, /^inset\(\d+px \d+px \d+px \d+px round \d+px\)$/);
});

test("clampPopupScale bounds radialPopupScale safely", () => {
  assert.equal(clampPopupScale(undefined), 1);
  assert.equal(clampPopupScale(Number.NaN), 1);
  assert.equal(clampPopupScale(0.2), 0.85);
  assert.equal(clampPopupScale(1.0), 1);
  assert.equal(clampPopupScale(1.15), 1.15);
  assert.equal(clampPopupScale(3.0), 1.25);
});

test("formatClipboardPreview collapses whitespace and truncates cleanly", () => {
  assert.equal(formatClipboardPreview("   \n\t  "), "");
  assert.equal(formatClipboardPreview("Hello   world\nfrom   RitalAI", 28), "Hello world from RitalAI");
  const clipped = formatClipboardPreview("This is a very long sentence copied to the clipboard", 20);
  assert.ok(clipped.endsWith("…"));
  assert.ok(Array.from(clipped).length <= 20);
});

test("resolveSmartInlinePreview prefers explicit inlinePreview and falls back per kind", () => {
  assert.equal(
    resolveSmartInlinePreview({
      inlinePreview: "375 SAR",
      formattedResult: "$100 ≈ 375.00 SAR",
      kind: { type: "currency", sourceFormatted: "$100", conversions: [{ code: "SAR", formatted: "375.00 SAR" }] },
    }),
    "375 SAR"
  );
  assert.equal(
    resolveSmartInlinePreview({
      formattedResult: "#22D3EE",
      kind: { type: "hexColor", hex: "#22D3EE" },
    }),
    "#22D3EE"
  );
  assert.equal(
    resolveSmartInlinePreview({
      formattedResult: "100°F = 37.8°C",
      kind: { type: "unitConversion", targetFormatted: "37.8°C" },
    }),
    "37.8°C"
  );
  assert.equal(
    resolveSmartInlinePreview({
      formattedResult: "6 * 7 = 42",
      kind: { type: "mathResult", result: "42" },
    }),
    "= 42"
  );
  assert.equal(
    resolveSmartInlinePreview({
      formattedResult: "{\n  \"ok\": true\n}",
      kind: { type: "formattedJSON", pretty: "{\n  \"ok\": true\n}" },
    }),
    "JSON"
  );
});

test("paraphrase order parity and new popup/panel i18n keys exist in AR and EN", () => {
  const rewriteIdx = ALL_SERVICES.indexOf("rewrite");
  const paraphraseIdx = ALL_SERVICES.indexOf("paraphrase");
  assert.ok(rewriteIdx >= 0 && paraphraseIdx === rewriteIdx + 1, "paraphrase must immediately follow rewrite");

  const ranked = rankActions({ text: "أرسلت لك الملف صباح اليوم", uiLanguage: "ar", enabled: ALL_SERVICES });
  assert.ok(ranked.includes("paraphrase"));

  for (const lang of ["ar", "en"] as const) {
    const t = useStrings(lang);
    for (const key of [
      "collapseToCompact",
      "writingGroup",
      "referenceGroup",
      "extensionsGroup",
      "engineLabel",
      "moreDetails",
    ] as const) {
      assert.ok(t.common[key] && t.common[key].trim().length > 0, `Missing ${lang} t.common.${key}`);
    }
  }
});
