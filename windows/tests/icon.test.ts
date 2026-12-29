import { test } from "node:test";
import assert from "node:assert/strict";
import { bounce } from "../src/lib/springs.ts";
import { accessibleAccent, contrastRatio, fieldDir, hexToRgb, iconColorOf } from "../src/lib/themes.ts";

test("the hop overshoots like Android's curve and settles exactly", () => {
  assert.equal(bounce(0), 0);
  assert.equal(bounce(1), 1);
  assert.equal(bounce(12 / 30), 1.125);
  assert.equal(bounce(2), 1);
});

test("the icon follows the accent theme until a color is picked, and stays readable", () => {
  const base = { accentTheme: "custom" as const, customAccentRgb: { r: 1, g: 2, b: 3 } };
  assert.deepEqual(iconColorOf({ ...base, iconColor: "" }), base.customAccentRgb);
  assert.deepEqual(iconColorOf({ ...base, iconColor: "#21d4ed" }), { r: 33, g: 212, b: 237 });
  const dark = { r: 21, g: 23, b: 28 };
  const lifted = accessibleAccent({ r: 10, g: 20, b: 60 }, true, dark);
  assert.ok(contrastRatio(hexToRgb(lifted), dark) >= 4.5);
  assert.equal(accessibleAccent({ r: 33, g: 212, b: 237 }, true, dark).toLowerCase(), "#21d4ed");
});

test("an empty field follows its hint, a filled one follows its text", () => {
  assert.equal(fieldDir("", "اسأل RitalAI عن النص..."), "rtl");
  assert.equal(fieldDir("", "Ask or type anything…"), "ltr");
  assert.equal(fieldDir("hello", "اسأل"), "auto");
});
