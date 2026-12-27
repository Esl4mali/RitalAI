import { test } from "node:test";
import assert from "node:assert/strict";
import {
  back,
  createResumeGate,
  initialState,
  isForeign,
  leavePanel,
  openPanel,
  rankActions,
  recordRecent,
  recordUse,
  shortList,
  showResult,
  showsInput,
  targetLanguages,
  type RankContext,
} from "../src/lib/popup/core.ts";
import { detectSourceISO } from "../src/lib/popup/detect.ts";
import type { WritingAction } from "../src/types/rital";

const services: WritingAction[] = [
  "translate", "fixGrammar", "rewrite", "summarize", "expand", "explain", "smartReply", "toneChange",
];
const arabic = "أرسلت لك الملف صباح اليوم";
const english = "I sent you the file this morning and it has the plan";
const top = (text: string, extra: Partial<RankContext> = {}) =>
  rankActions({ text, uiLanguage: "ar", enabled: services, ...extra }).slice(0, 3);

test("the text decides the first actions", () => {
  assert.deepEqual(top(english), ["translate", "summarize", "explain"]);
  assert.equal(top(arabic, { uiLanguage: "en" })[0], "translate");
  assert.equal(top("این گزارش را بخوانید")[0], "translate");
  assert.deepEqual(top(arabic, { isEditable: true }), ["fixGrammar", "rewrite", "translate"]);
  assert.equal(top(english, { isEditable: true })[0], "translate");
  assert.equal(top(`${arabic} `.repeat(10))[0], "summarize");
  assert.equal(top("#FF8800", { isEditable: true, hasConversion: true })[0], "convert");
});

test("plain text follows the user's order; disabled tools never appear", () => {
  assert.deepEqual(top(arabic, { enabled: ["explain", "toneChange", "rewrite", "translate"] }), [
    "explain", "toneChange", "rewrite",
  ]);
  const enabled = services.filter((a) => a !== "translate");
  const ranked = rankActions({ text: english, uiLanguage: "ar", enabled });
  assert.equal(ranked.length, enabled.length);
  assert.ok(!ranked.includes("translate"));
});

test("habits lift a tool but never past a strong signal", () => {
  const enabled: WritingAction[] = ["translate", "fixGrammar", "rewrite", "toneChange"];
  const useCounts = { toneChange: 40 };
  assert.deepEqual(top(arabic, { enabled, useCounts }), ["translate", "toneChange", "fixGrammar"]);
  assert.equal(top(english, { enabled, useCounts })[0], "translate");
  assert.deepEqual(top(arabic, { enabled, useCounts, isEditable: true }), ["fixGrammar", "rewrite", "translate"]);
});

test("use counts stay bounded", () => {
  let counts: Record<string, number> = { explain: 1 };
  for (let i = 0; i < 500; i++) counts = recordUse(counts, "translate");
  assert.ok(counts.translate <= 40);
  assert.equal(counts.explain, undefined);
});

test("language detection", () => {
  assert.equal(detectSourceISO(english), "en");
  assert.equal(detectSourceISO("Bonjour, je ne sais pas"), "fr");
  assert.equal(detectSourceISO("こんにちは"), "ja");
  assert.equal(isForeign("12:30 !", "ar"), false);
});

test("back steps through every stage and then closes", () => {
  const result = showResult({ ...openPanel(initialState(), "languages"), expanded: true });
  assert.equal(result.expanded, false);
  assert.deepEqual(back({ ...result, tools: true }), result);
  const languages = back(result)!;
  assert.deepEqual(languages, openPanel(initialState(), "languages"));
  assert.deepEqual(back(languages), initialState());
  assert.equal(back(initialState()), null);
  const engines = openPanel(result, "engines");
  assert.equal(back(engines)!.panel, "languages");
  assert.equal(back(engines)!.result, "text");
  assert.equal(leavePanel(leavePanel(engines)).panel, "actions");
});

test("editing and asking show the input until back or a result", () => {
  const editing = { ...showResult(initialState()), editing: true };
  assert.ok(showsInput(editing));
  assert.ok(!showsInput(back(editing)!));
  const answered = showResult({ ...initialState(true), asking: true });
  assert.ok(!showsInput(answered));
  const question = back(answered)!;
  assert.ok(showsInput(question) && question.asking);
  assert.equal(back(back(question)!), null);
});

test("short list keeps the selected option visible", () => {
  const all = ["a", "b", "c", "d"];
  assert.deepEqual(shortList(all, null), ["a", "b", "c"]);
  assert.deepEqual(shortList(all, "d"), ["a", "b", "d"]);
  assert.deepEqual(shortList(all, "x"), ["a", "b", "c"]);
});

test("targets start with the default or the opposite and end with the source", () => {
  const all = [
    { id: "auto", iso: "auto" }, { id: "arabic", iso: "ar" }, { id: "english", iso: "en" },
    { id: "french", iso: "fr" }, { id: "turkish", iso: "tr" },
  ] as const;
  const targets = (text: string, defaultTarget: "auto" | "french" | "arabic" = "auto") =>
    targetLanguages({ text, defaultTarget, recent: ["turkish"], pinned: [], all: [...all] });
  assert.deepEqual(targets(arabic), ["english", "turkish", "french", "arabic"]);
  assert.equal(targets(english)[0], "arabic");
  assert.equal(targets(english, "french")[0], "french");
  assert.equal(targets(arabic, "arabic")[0], "english");
  assert.deepEqual(recordRecent(["english"], "french"), ["french", "english"]);
});

test("resumeToken binds on error and invalidates on text change", () => {
  const gate = createResumeGate();
  let resumed = 0;
  let cleared = 0;

  // Bind when error occurs
  gate.bindError();
  const resumeCallback = gate.prepareResume(
    () => { resumed += 1; },
    () => { cleared += 1; }
  );

  // Changing sourceText / inputText / askInput invalidates token & clears resumable error
  gate.invalidate(() => {
    cleared += 1;
  });
  assert.equal(cleared, 1);

  // Clicking or completing OAuth after text change must NOT re-run the stale request
  resumeCallback();
  assert.equal(resumed, 0);
  assert.equal(cleared, 2);

  // Fresh run + error without text change DOES resume
  gate.beginRun();
  gate.bindError();
  const validResume = gate.prepareResume(
    () => { resumed += 1; },
    () => {}
  );
  validResume();
  assert.equal(resumed, 1);
});
