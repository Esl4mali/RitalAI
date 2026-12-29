import { test } from "node:test";
import assert from "node:assert/strict";
import { withCopyTile } from "../src/lib/popup/copyTile.ts";
import { shortcutOf } from "../src/lib/shortcut.ts";

const ids = (tiles: { id: string }[]) => tiles.map((t) => t.id).join(" ");
const copy = { id: "copyText" };

test("copy sits next to translate wherever translate is", () => {
  assert.equal(ids(withCopyTile([{ id: "translate" }, { id: "ask" }], copy)), "translate copyText ask");
  assert.equal(ids(withCopyTile([{ id: "ask" }, { id: "translate" }], copy)), "ask translate copyText");
  assert.equal(ids(withCopyTile([{ id: "ask" }], copy)), "copyText ask");
  assert.equal(ids(withCopyTile([{ id: "translate" }], null)), "translate");
});

const press = (code: string, mods = "") => ({
  code,
  ctrlKey: mods.includes("c"),
  altKey: mods.includes("a"),
  shiftKey: mods.includes("s"),
  metaKey: mods.includes("m"),
});

test("a shortcut needs Ctrl or Alt, or a function key", () => {
  assert.equal(shortcutOf(press("KeyO", "as")), "Alt+Shift+O");
  assert.equal(shortcutOf(press("Space", "cs")), "Ctrl+Shift+Space");
  assert.equal(shortcutOf(press("Digit2", "ca")), "Ctrl+Alt+2");
  assert.equal(shortcutOf(press("F9")), "F9");
  assert.equal(shortcutOf(press("KeyO")), null);
  assert.equal(shortcutOf(press("KeyO", "s")), null);
  assert.equal(shortcutOf(press("KeyO", "cm")), null);
  assert.equal(shortcutOf(press("ControlLeft", "c")), null);
});
