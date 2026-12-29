/** The shortcut a key press stands for ("Ctrl+Alt+O"), or null while it is not a usable one. */
export function shortcutOf(e: Pick<KeyboardEvent, "code" | "ctrlKey" | "altKey" | "shiftKey" | "metaKey">): string | null {
  const key = /^(?:Key([A-Z])|Digit([0-9])|(Space)|(F(?:[1-9]|1[0-2])))$/.exec(e.code);
  if (!key || e.metaKey) return null;
  const isFunctionKey = Boolean(key[4]);
  // Plain letters (with or without Shift) belong to typing.
  if (!e.ctrlKey && !e.altKey && !isFunctionKey) return null;
  return [e.ctrlKey && "Ctrl", e.altKey && "Alt", e.shiftKey && "Shift", key[1] ?? key[2] ?? key[3] ?? key[4]]
    .filter(Boolean)
    .join("+");
}
