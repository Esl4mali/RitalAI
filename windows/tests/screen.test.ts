import assert from "node:assert/strict";
import test from "node:test";
import { ALL_LANGUAGES, getLanguageMeta, languageCode, searchLanguages } from "../src/lib/languages.ts";
import { packTexts, rectBetween, screenEngine, textOf, translateTexts } from "../src/lib/screen.ts";

const ids = ALL_LANGUAGES.map((l) => l.id);

test("every language is listed once and its code is one Rust accepts", () => {
  assert.ok(ids.length > 220);
  assert.equal(new Set(ids).size, ids.length);
  assert.equal(new Set(ALL_LANGUAGES.map((l) => l.iso.toLowerCase())).size, ids.length);
  for (const l of ALL_LANGUAGES.slice(1)) {
    assert.equal(languageCode(l.iso), l.iso);
    assert.ok(l.ar && l.en && l.native, l.iso);
  }
});

test("a typed code is tidied, and anything else is refused", () => {
  assert.equal(languageCode(" PT_br "), "pt-BR");
  assert.equal(languageCode("sr-latn-rs"), "sr-Latn-RS");
  for (const bad of ["", "klingon", "b", "bn&q=x", "bn-", "../x", "عربي"]) assert.equal(languageCode(bad), null, bad);
});

test("search finds by name, native name and code, and offers an unknown code", () => {
  assert.equal(searchLanguages(ids, "").length, ids.length);
  assert.deepEqual(searchLanguages(ids, "bengali"), ["bn"]);
  assert.deepEqual(searchLanguages(ids, "বাংলা"), ["bn"]);
  assert.equal(searchLanguages(ids, "it")[0], "italian");
  assert.deepEqual(searchLanguages(ids, "pt-br"), ["pt-BR"]);
  assert.deepEqual(searchLanguages(ids, "zh-tw"), ["zh-TW"]);
  assert.deepEqual(searchLanguages(ids, "klingon"), []);
  assert.deepEqual(getLanguageMeta("pt-BR").iso, "pt-BR");
  assert.equal(getLanguageMeta("???").id, "auto");
});

test("screen text never waits for an AI model", () => {
  assert.equal(screenEngine({ translationEngine: "myMemory", enabledTranslationEngines: ["myMemory"] }), "myMemory");
  assert.equal(screenEngine({ translationEngine: "aiModel", enabledTranslationEngines: ["aiModel", "libreTranslate"] }), "libreTranslate");
  assert.equal(screenEngine({ translationEngine: "aiModel", enabledTranslationEngines: ["aiModel"] }), null);
});

test("a drag in any direction gives the same rectangle, in screen pixels", () => {
  assert.deepEqual(rectBetween(100, 50, 20, 10, 1.5), { x: 30, y: 15, w: 120, h: 60 });
  assert.deepEqual(rectBetween(20, 10, 100, 50, 1.5), { x: 30, y: 15, w: 120, h: 60 });
});

test("a pack holds one script, stays small and skips what is already translated", () => {
  assert.deepEqual(packTexts(["New game", "ニューゲーム", "Load game", "종료"], "ko"), [[0, 2], [1]]);
  // Persian can look Arabic, so it is still sent.
  assert.deepEqual(packTexts(["سلام دنیا"], "ar"), [[0]]);
  assert.equal(packTexts(Array.from({ length: 60 }, () => "Menu"), "ar").length, 3);
  assert.equal(packTexts(["a".repeat(900), "b".repeat(900)], "ar").length, 2);
});

test("texts sent together come back to their own place", async () => {
  const got: Record<number, string> = {};
  const sent: string[] = [];
  const run = (translate: (t: string) => Promise<string>) =>
    translateTexts(["New  game", "Quit", "OK"], "ar", (t) => (sent.push(t), translate(t)), (i, t) => (got[i] = t), () => true);

  await run(async (t) => t.split("\n").map((l) => (l === "OK" ? l : `<${l}>`)).join("\n"));
  assert.deepEqual([sent, got], [["New game\nQuit\nOK"], { 0: "<New game>", 1: "<Quit>" }]);

  // A sentence left as it was is asked for alone; a lone word is taken as a name.
  sent.length = 0;
  await translateTexts(["Hello you", "Mon ami", "Mario"], "ar", async (t) => (sent.push(t), t.includes("\n") ? "<1>\nMon ami\nMario" : `<${t}>`), (i, t) => (got[i] = t), () => true);
  assert.deepEqual([sent.length, got[1]], [2, "<Mon ami>"]);
  delete got[0], delete got[1];

  // Lines that were merged are asked for one by one.
  sent.length = 0;
  await run(async (t) => (t.includes("\n") ? "merged" : `[${t}]`));
  assert.deepEqual([sent.length, got], [4, { 0: "[New game]", 1: "[Quit]", 2: "[OK]" }]);

  await assert.rejects(run(async () => Promise.reject(new Error("offline"))), /offline/);
});

test("nothing is reported once the window moved on", async () => {
  let wanted = true;
  const got: string[] = [];
  await translateTexts(["Hello"], "ar", async (t) => ((wanted = false), `<${t}>`), (_, t) => got.push(t), () => wanted);
  assert.deepEqual(got, []);
});

test("screenshot text is copied row by row, Arabic rows from the right", () => {
  const line = (x: number, y: number, text: string) => ({ x, y, w: 50, h: 16, text });
  assert.equal(textOf([line(200, 11, "42"), line(0, 10, "Total"), line(0, 40, "العالم"), line(200, 41, "مرحبا")]), "Total  42\nمرحبا  العالم");
});
