import type { AppSettings, TranslationEngine } from "../types/rital";
import { detectSourceISO } from "./popup/detect.ts";

/** A text on the screen, in the pixels of the screen. Colours are red, green, blue. */
export interface ScreenBlock {
  x: number;
  y: number;
  w: number;
  h: number;
  lineHeight: number;
  lines: number;
  text: string;
  ink: [number, number, number];
  paper: [number, number, number];
}

/** A line as it is written, to be selected and copied. */
export interface TextLine {
  x: number;
  y: number;
  w: number;
  h: number;
  text: string;
}

const isArabic = (text: string) => (text.match(/[\u0600-\u06ff]/g)?.length ?? 0) > (text.match(/[a-z]/gi)?.length ?? 0);

/** Lines in reading order: parts at the same height are one row, read from the right when it is Arabic. */
export function textRows(lines: TextLine[]): TextLine[][] {
  const rows: TextLine[][] = [];
  for (const line of [...lines].sort((a, b) => a.y + a.h / 2 - (b.y + b.h / 2))) {
    const row = rows[rows.length - 1];
    const first = row?.[0];
    if (first && Math.abs(first.y + first.h / 2 - (line.y + line.h / 2)) < Math.min(first.h, line.h) / 2) row.push(line);
    else rows.push([line]);
  }
  return rows.map((row) => {
    const rtl = isArabic(row.map((l) => l.text).join(""));
    return row.sort((a, b) => (rtl ? b.x - a.x : a.x - b.x));
  });
}

export const textOf = (lines: TextLine[]) => textRows(lines).map((row) => row.map((l) => l.text).join("  ")).join("\n");

export interface Rect {
  x: number;
  y: number;
  w: number;
  h: number;
}

/** A model would need one slow request for every text, so another enabled engine takes over. Null when there is none. */
export function screenEngine(
  settings: Pick<AppSettings, "translationEngine" | "enabledTranslationEngines">
): TranslationEngine | null {
  if (settings.translationEngine !== "aiModel") return settings.translationEngine;
  return settings.enabledTranslationEngines.find((engine) => engine !== "aiModel") ?? null;
}

/** The rectangle between two corners, in whole screen pixels. */
export function rectBetween(ax: number, ay: number, bx: number, by: number, ratio: number): Rect {
  const [left, right] = [Math.min(ax, bx) * ratio, Math.max(ax, bx) * ratio].map(Math.round);
  const [top, bottom] = [Math.min(ay, by) * ratio, Math.max(ay, by) * ratio].map(Math.round);
  return { x: left, y: top, w: right - left, h: bottom - top };
}

const LATIN = new Set(["en", "fr", "es", "de", "tr", "pt", "it", "nl", "id", "pl", "sv"]);

/** The language of a text by its script. Short Latin texts do not show which language they are. */
const scriptOf = (text: string) => {
  const iso = detectSourceISO(text);
  return LATIN.has(iso) ? "latin" : iso;
};

/** Written in letters no other language shares, so a text in them is surely in that language. */
const ONE_LANGUAGE = new Set(["ko", "el", "th"]);

const MAX_CHARS = 1200;
const MAX_TEXTS = 25;

/**
 * Packs of texts that go to the service together, as positions in `texts`. A pack holds one script,
 * because the service detects a single language for all of it. Texts surely in the target already are left out.
 */
export function packTexts(texts: string[], targetIso: string): number[][] {
  const packs = new Map<string, number[][]>();
  texts.forEach((text, i) => {
    const script = scriptOf(text);
    if (script === targetIso && ONE_LANGUAGE.has(script)) return;
    const list = packs.get(script) ?? packs.set(script, []).get(script)!;
    const last = list[list.length - 1];
    const size = last?.reduce((sum, j) => sum + texts[j].length, 0) ?? 0;
    if (last && last.length < MAX_TEXTS && size + text.length <= MAX_CHARS) last.push(i);
    else list.push([i]);
  });
  return [...packs.values()].flat();
}

/** Translates every text, a few requests at a time, and reports each one as it arrives. */
export async function translateTexts(
  texts: string[],
  targetIso: string,
  translate: (text: string) => Promise<string>,
  onText: (index: number, translation: string) => void,
  wanted: () => boolean
): Promise<void> {
  const lines = texts.map((text) => text.replace(/\s+/g, " ").trim());
  const isNew = (i: number, translation: string) => translation.trim().toLowerCase() !== lines[i].toLowerCase();
  const report = (i: number, translation: string) => {
    const clean = translation.trim();
    if (wanted() && clean && isNew(i, clean)) onText(i, clean);
  };
  const waiting = packTexts(lines, targetIso);
  let failure: unknown = null;
  const work = async () => {
    for (let pack = waiting.shift(); pack && wanted(); pack = waiting.shift()) {
      try {
        const answer = (await translate(pack.map((i) => lines[i]).join("\n"))).split("\n").filter((line) => line.trim());
        if (answer.length === pack.length) {
          pack.forEach((i, at) => report(i, answer[at]));
          // A sentence that came back as it was may be in another language than the rest of its pack.
          const missed = pack.length > 1 ? pack.filter((i, at) => !isNew(i, answer[at]) && lines[i].includes(" ")) : [];
          for (const i of missed) if (wanted()) report(i, await translate(lines[i]));
          continue;
        }
        // The service joined or split lines, so nothing says which one is which.
        for (const i of pack) if (wanted()) report(i, await translate(lines[i]));
      } catch (err) {
        failure ??= err;
      }
    }
  };
  await Promise.all([work(), work(), work()]);
  if (failure !== null) throw failure;
}
