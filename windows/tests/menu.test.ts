import { test } from "node:test";
import assert from "node:assert/strict";
import { autoTarget, firstLookup, parseReplies, plainText } from "../src/lib/popup/menu.ts";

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

test("replies written with labels instead of JSON never show the labels", () => {
  const two = [
    { label: "موافقة", text: "تمام، هبعته." },
    { label: "اعتذار", text: "آسف، مش هقدر." },
  ];
  for (const answer of [
    "**Label:** موافقة\n**Reply:** تمام، هبعته.\n\n**Label:** اعتذار\n**Reply:** آسف، مش هقدر.",
    "1. **Label:** موافقة **Reply:** تمام، هبعته.\n2. **Label:** اعتذار **Reply:** آسف، مش هقدر.",
    "### Option 1\n**Label**: موافقة\n**Reply**: \"تمام، هبعته.\"\n\n### Option 2\n**Label**: اعتذار\n**Reply**: \"آسف، مش هقدر.\"",
    "Label: موافقة\nReply: تمام، هبعته.\nLabel: اعتذار\nReply: آسف، مش هقدر.",
    "**Label: موافقة**\nتمام، هبعته.\n\n**Label: اعتذار**\nآسف، مش هقدر.",
    "**موافقة:** تمام، هبعته.\n\n**اعتذار:** آسف، مش هقدر.",
    '{"label":"موافقة","reply":"تمام، هبعته."}\n{"label":"اعتذار","reply":"آسف، مش هقدر."}',
    '[{"label":"موافقة","reply":"تمام، هبعته."},{"label":"اعتذار","reply":"آسف، مش هقدر."},{"label":"طلب',
  ]) assert.deepEqual(parseReplies(answer), two, answer);
  assert.deepEqual(parseReplies("**Reply 1:** Sure.\n**Reply 2:** No."), [{ label: "1", text: "Sure." }, { label: "2", text: "No." }]);
});

test("Markdown marks are dropped from answers, but not from code or marked text", () => {
  assert.equal(plainText("## Title\n* **One:** a\n* two * 3"), "Title\n• One: a\n• two * 3");
  assert.equal(plainText("```\n# x\n```"), "```\n# x\n```");
  assert.equal(plainText("**hi**", "**أهلا**"), "**hi**");
  assert.equal(plainText("2**3**2"), "2**3**2");
  assert.equal(plainText("an *important* word, و*كلمة* and ***both***"), "an important word, وكلمة and both");
  assert.equal(plainText("5*3*2 and 2 * 3 * 4 and *.txt"), "5*3*2 and 2 * 3 * 4 and *.txt");
  assert.equal(plainText("See [the site](https://a.com/x_(y))."), "See the site (https://a.com/x_(y)).");
});

test("a reply does not start by naming someone", () => {
  assert.equal(parseReplies('[{"label":"a","reply":"@Ahmed @سارة، تمام me@x.com"}]')[0].text, "تمام me@x.com");
});

test("a word opens the dictionary and a longer text Wikipedia, when they are on", () => {
  const all = ["dictionary", "wikipedia", "webSearch"];
  assert.equal(firstLookup(all, " word "), 0);
  assert.equal(firstLookup(all, "two words"), 1);
  assert.equal(firstLookup(["dictionary", "webSearch"], "two words"), 0);
});

test("auto translation knows my language even when the detector does not", () => {
  const to = (myLanguage: string, otherLanguage: string, text: string) => autoTarget({ myLanguage, otherLanguage }, text);
  assert.equal(to("bn", "english", "শুভ সকাল"), "english");
  assert.equal(to("bn", "english", "Good morning"), "bn");
  assert.equal(to("vi", "english", "Chào buổi sáng, bạn của tôi"), "english");
  assert.equal(to("vi", "english", "Where is the water?"), "vi");
  assert.equal(to("vi", "arabic", "صباح الخير"), "vi");
  assert.equal(to("zh-TW", "english", "早上好"), "english");
  assert.equal(to("pt-BR", "english", "Você não está em casa"), "english");
});
