import { test } from "node:test";
import assert from "node:assert/strict";
import { ALL_SERVICES } from "../src/lib/languages.ts";
import * as tools from "../src/lib/popup/tools.ts";

const base: tools.ToolSettings = {
  menuItems: tools.DEFAULT_MENU,
  toolOrder: [],
  hiddenTools: [],
  serviceOrder: ALL_SERVICES,
  disabledServices: [],
  enabledBuiltInExtensions: ["dictionary", "wikipedia", "webSearch", "readAloud"],
  customServiceTitles: {},
  customServicePrompts: {},
  customPrompts: [{ id: "p1", title: "Mine", instruction: "do" }],
};
const apply = (s: tools.ToolSettings, patch: Partial<tools.ToolSettings>) => ({ ...s, ...patch });

test("a tool goes to the menu, to More or away, and the menu has a limit", () => {
  assert.deepEqual(tools.toolsIn(base, "more"), ["improve", "lookup", "edit", "fullPanel", "p1"]);
  let s = apply(base, tools.setPlace(base, "p1", "menu"));
  assert.deepEqual(tools.toolsIn(s, "menu"), [...tools.DEFAULT_MENU, "p1"]);
  assert.deepEqual(tools.setPlace(s, "improve", "menu"), {});
  s = apply(s, tools.setPlace(s, "reply", "hidden"));
  assert.deepEqual(tools.toolsIn(s, "hidden"), ["reply"]);
  assert.deepEqual(s.disabledServices, ["smartReply"]);
  s = apply(s, tools.setPlace(s, "reply", "menu"));
  assert.equal(tools.placeOf(s, "reply"), "menu");
});

test("moving swaps with the neighbour in the same place, and the full panel follows", () => {
  const s = apply(base, tools.moveTool(base, "lookup", -1));
  assert.deepEqual(tools.toolsIn(s, "more").slice(0, 2), ["lookup", "improve"]);
  assert.deepEqual(tools.toolsIn(s, "menu"), tools.DEFAULT_MENU);
  assert.deepEqual([...s.serviceOrder].sort(), [...ALL_SERVICES].sort());
  assert.deepEqual(tools.moveTool(base, "translate", -1), {});
});

test("choices hide one by one, but never the last", () => {
  let s = apply(base, tools.setChoice(base, "understand", "summarize", false));
  s = apply(s, tools.setChoice(s, "understand", "bullets", false));
  assert.deepEqual(tools.visibleChoices(s, "understand"), ["explain"]);
  assert.deepEqual(tools.setChoice(s, "understand", "explain", false), {});
  s = apply(s, { disabledServices: ["explain", "summarize"] });
  assert.ok(!tools.shownTools(s, "menu").includes("understand"));
  const noImprove = apply(base, tools.setPlace(base, "improve", "hidden"));
  assert.ok(!tools.isShown(noImprove, "rewrite") && tools.isShown(noImprove, "explain"));
});

test("names and instructions are saved, cleared and reset; own tools stay", () => {
  let s = apply(base, tools.editTool(base, "reply", " Answer ", "be brief"));
  assert.equal(tools.titleOf(s, "reply", "Reply"), "Answer");
  assert.equal(s.customServicePrompts.smartReply, "be brief");
  s = apply(s, tools.editTool(s, "p1", "New", "x"));
  assert.equal(tools.titleOf(s, "p1", ""), "New");
  assert.deepEqual(tools.editTool(s, "p1", "", "x"), {});
  s = apply(s, tools.resetTools(s));
  assert.equal(tools.titleOf(s, "reply", "Reply"), "Reply");
  assert.ok(tools.toolIds(s).includes("p1"));
  s = apply(s, tools.deleteTool(s, "p1"));
  assert.ok(!tools.toolIds(s).includes("p1"));
});
