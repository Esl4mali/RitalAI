import type { AppSettings, CustomPrompt } from "../../types/rital";
import { ALL_SERVICES } from "../languages.ts";

/** Where a tool of the menu is shown. */
export type Place = "menu" | "more" | "hidden";

export type ToolSettings = Pick<
  AppSettings,
  | "menuItems"
  | "toolOrder"
  | "hiddenTools"
  | "serviceOrder"
  | "disabledServices"
  | "enabledBuiltInExtensions"
  | "customServiceTitles"
  | "customServicePrompts"
  | "customPrompts"
>;
type Patch = Partial<ToolSettings>;

export const MENU_LIMIT = 5;
export const DEFAULT_MENU = ["translate", "understand", "reply", "ask"];
const BUILT_IN = ["translate", "improve", "understand", "reply", "ask", "lookup", "edit", "fullPanel"];
const CHOICES: Record<string, string[]> = {
  improve: ["fixGrammar", "rewrite", "shorter", "expand", "toneChange"],
  understand: ["explain", "summarize", "bullets"],
  lookup: ["dictionary", "wikipedia", "webSearch"],
};

/** The name a tool's own settings are saved under; the full panel shares them. */
export const keyOf = (id: string): string => (id === "reply" ? "smartReply" : id);

const isService = (id: string) => (ALL_SERVICES as string[]).includes(keyOf(id));
const isLookup = (id: string) => CHOICES.lookup.includes(id);
const without = <T extends string>(list: T[], id: string): T[] => list.filter((x) => x !== id);

export const choicesOf = (id: string): string[] => CHOICES[id] ?? [];
export const hasInstruction = (id: string): boolean => isService(id) || id === "shorter" || id === "bullets";
export const customPrompt = (s: ToolSettings, id: string): CustomPrompt | undefined => s.customPrompts.find((p) => p.id === id);
export const titleOf = (s: ToolSettings, id: string, standard: string): string =>
  customPrompt(s, id)?.title ?? (s.customServiceTitles?.[keyOf(id)]?.trim() || standard);

export function isOff(s: ToolSettings, id: string): boolean {
  if (isService(id)) return (s.disabledServices as string[]).includes(keyOf(id));
  if (isLookup(id)) return !(s.enabledBuiltInExtensions as string[]).includes(id);
  return (s.hiddenTools ?? []).includes(id);
}

function setOff(s: ToolSettings, id: string, off: boolean): Patch {
  const key = keyOf(id);
  const put = <T extends string>(list: T[], on: boolean) => (on ? [...without(list, key), key as T] : without(list, key));
  if (isService(id)) return { disabledServices: put(s.disabledServices, off) };
  if (isLookup(id)) return { enabledBuiltInExtensions: put(s.enabledBuiltInExtensions, !off) };
  return { hiddenTools: put(s.hiddenTools ?? [], off) };
}

/** Every tool in the user's order; new ones come last. */
export function toolIds(s: ToolSettings): string[] {
  const known = [...BUILT_IN, ...s.customPrompts.map((p) => p.id)];
  return [...new Set([...(s.toolOrder ?? []), ...s.menuItems, ...known])].filter((id) => known.includes(id));
}

export function placeOf(s: ToolSettings, id: string): Place {
  if (isOff(s, id)) return "hidden";
  return s.menuItems.includes(id) ? "menu" : "more";
}

export const toolsIn = (s: ToolSettings, place: Place): string[] => toolIds(s).filter((id) => placeOf(s, id) === place);

export const visibleChoices = (s: ToolSettings, id: string): string[] => choicesOf(id).filter((choice) => !isOff(s, choice));

/** What the menu draws: a tool with nothing left inside is not worth a tile. */
export const shownTools = (s: ToolSettings, place: Place): string[] =>
  toolsIn(s, place).filter((id) => !choicesOf(id).length || visibleChoices(s, id).length > 0);

/** The full panel leaves out what is hidden here, by itself or with the tool that holds it. */
export const isShown = (s: ToolSettings, id: string): boolean =>
  !isOff(s, id) && !Object.keys(CHOICES).some((tool) => CHOICES[tool].includes(id) && isOff(s, tool));

export function setPlace(s: ToolSettings, id: string, place: Place): Patch {
  if (place === "menu" && placeOf(s, id) !== "menu" && toolsIn(s, "menu").length >= MENU_LIMIT) return {};
  const others = without(s.menuItems, id);
  return { ...setOff(s, id, place === "hidden"), menuItems: place === "menu" ? [...others, id] : others };
}

/** One step up (-1) or down (1) among the tools of the same place. */
export function moveTool(s: ToolSettings, id: string, step: number): Patch {
  const group = toolsIn(s, placeOf(s, id));
  const other = group[group.indexOf(id) + step];
  if (!other) return {};
  const order = toolIds(s).map((x) => (x === id ? other : x === other ? id : x));
  const services = order.flatMap((x) => [x, ...choicesOf(x)]).filter(isService).map(keyOf) as ToolSettings["serviceOrder"];
  return { toolOrder: order, serviceOrder: [...new Set([...services, ...s.serviceOrder])] };
}

/** The last choice of a tool stays; hide the tool itself instead. */
export function setChoice(s: ToolSettings, tool: string, choice: string, on: boolean): Patch {
  if (!on && visibleChoices(s, tool).every((x) => x === choice)) return {};
  return setOff(s, choice, !on);
}

export function editTool(s: ToolSettings, id: string, title: string, instruction: string): Patch {
  const [name, text] = [title.trim(), instruction.trim()];
  if (customPrompt(s, id)) {
    if (!name || !text) return {};
    return { customPrompts: s.customPrompts.map((p) => (p.id === id ? { ...p, title: name, instruction: text } : p)) };
  }
  const put = (map: Record<string, string>, value: string) => {
    const next = { ...map };
    if (value) next[keyOf(id)] = value;
    else delete next[keyOf(id)];
    return next;
  };
  return {
    customServiceTitles: put(s.customServiceTitles, name),
    ...(hasInstruction(id) ? { customServicePrompts: put(s.customServicePrompts, text) } : {}),
  };
}

export const deleteTool = (s: ToolSettings, id: string): Patch => ({
  customPrompts: s.customPrompts.filter((p) => p.id !== id),
  menuItems: without(s.menuItems, id),
  toolOrder: without(s.toolOrder ?? [], id),
  hiddenTools: without(s.hiddenTools ?? [], id),
});

/** Back to how the app came. The user's own tools stay, under "More". */
export const resetTools = (s: ToolSettings): Patch => ({
  menuItems: DEFAULT_MENU,
  toolOrder: [],
  hiddenTools: [],
  serviceOrder: ALL_SERVICES,
  disabledServices: [],
  enabledBuiltInExtensions: [...new Set([...s.enabledBuiltInExtensions, "dictionary", "wikipedia", "webSearch"] as const)],
  customServiceTitles: {},
  customServicePrompts: {},
});
