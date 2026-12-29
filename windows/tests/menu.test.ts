import { test } from "node:test";
import assert from "node:assert/strict";
import { autoTarget, parseReplies } from "../src/lib/popup/menu.ts";

test("auto translation goes between my language and the other one", () => {
  const s = { myLanguage: "arabic" as const, otherLanguage: "english" as const };
  assert.equal(autoTarget(s, "ابعت التقرير بكرة من فضلك"), "english");
  assert.equal(autoTarget(s, "Please send the report tomorrow"), "arabic");
});

test("smart replies are read from the answer, or not at all", () => {
  const replies = parseReplies('```json\n[{"label":"موافق","reply":"تمام"},{"label":"","reply":"x"}]\n```');
  assert.deepEqual(replies, [{ label: "موافق", text: "تمام" }]);
  assert.deepEqual(parseReplies("sorry, I cannot"), []);
  assert.deepEqual(parseReplies("[not json]"), []);
});

