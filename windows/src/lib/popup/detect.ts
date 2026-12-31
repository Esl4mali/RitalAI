// Port of the Android LanguageDetector: offline best guess of the source language.

const STOPWORDS: Record<string, string> = {
  fr: "le la les des est et un une pour dans que qui sur avec pas plus vous nous sont mais comme tout cette aux par au du de ce il elle je tu ne se son sa",
  es: "el la los las de del que y en un una por para con no se su es son al lo como más pero sus le ya este esta entre cuando muy sin sobre también hola",
  de: "der die das und ist nicht ein eine mit für auf von zu den dem des im sich auch es werden aus er sie ich du wir ihr aber bei nach wie noch nur oder hallo",
  tr: "ve bir bu için ile de da ne çok daha gibi ama ben sen biz siz var yok olan olarak merhaba nasıl neden şey kadar sonra önce her şu ya ki mi mı",
  pt: "o a os as de do da dos das que e em um uma para com não por se na no nas nos como mais mas seu sua é são olá obrigado você eu ele ela",
  it: "il lo la i gli le di del della che e è un una per con non da in su sono come più ma anche questo questa ciao grazie io tu lui lei noi voi",
  nl: "de het een en van is dat op te voor met niet zijn er maar om ook als aan bij tot je ik hij zij wij jullie hallo dank goedemorgen wat hoe waarom",
  id: "yang dan di itu ini dengan untuk tidak dari dalam akan pada juga saya kamu anda adalah ke bisa ada atau tetapi apa bagaimana terima kasih selamat pagi siang malam",
  pl: "i w nie na z do że się jest to jak ale po co tak za od przez dla oraz czy ten ta te ja ty on ona my wy dzień dobry dziękuję cześć proszę",
  sv: "och i att det som en ett på är av för med till den inte om har de men var jag du han hon vi ni hej tack god morgon vad hur varför",
  en: "the and is are was were this that with for from have has not but you your they will would can what how when where which there their been about into than hello thanks thank good morning please yes no my name",
};

const ARABIC = /[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]/g;

export function containsMostlyArabic(text: string): boolean {
  const arabic = text.match(ARABIC)?.length ?? 0;
  const latin = text.match(/[A-Za-z]/g)?.length ?? 0;
  return arabic > 0 && arabic >= latin;
}

/** Diacritics that add to a language's score. */
const MARKS: [string, RegExp, number][] = [
  ["fr", /[àâçéèêëîïôùûüÿœæ]/, 3],
  ["es", /[ñ¿¡áéíóúü]/, 3],
  ["de", /[äöüß]/, 3],
  ["tr", /[ğışçöü]/, 3],
  ["pt", /[ãõçáéíóúâêôà]/, 3],
  ["it", /[àèéìòù]/, 2],
  ["pl", /[ąćęłńóśźż]/, 4],
  ["sv", /[åäö]/, 2],
  ["nl", /[ĳ]/, 4],
];

function detectLatin(text: string, unsure: string): string {
  const lower = text.toLowerCase();
  const words = lower.split(/[^\p{L}]+/u).filter(Boolean);
  let best = unsure;
  let bestScore = 0;
  for (const [lang, list] of Object.entries(STOPWORDS)) {
    const stops = new Set(list.split(" "));
    let score = words.filter((w) => stops.has(w)).length;
    for (const [marked, pattern, bonus] of MARKS) if (marked === lang && pattern.test(lower)) score += bonus;
    if (lang === "tr" && /[ığş]/.test(lower)) score += 4;
    if (score > bestScore) [best, bestScore] = [lang, score];
  }
  return best;
}

const SCRIPTS: [RegExp, string][] = [
  [/[\u3040-\u30FF\u31F0-\u31FF]/, "ja"],
  [/[\uAC00-\uD7AF]/, "ko"],
  [/[\u4E00-\u9FFF\u3400-\u4DBF]/, "zh"],
  [/[\u0590-\u05FF]/, "he"],
  [/[\u0E00-\u0E7F]/, "th"],
  [/[\u0900-\u097F]/, "hi"],
  [/[\u0370-\u03FF]/, "el"],
];

/** The languages `detectSourceISO` can tell apart. */
export const DETECTED = new Set([...Object.keys(STOPWORDS), ...SCRIPTS.map(([, iso]) => iso), "uk", "ru", "ur", "fa", "ar"]);

/** `unsure` is the answer for Latin text that shows no sign of its language. */
export function detectSourceISO(text: string, unsure = "en"): string {
  const trimmed = text.trim();
  if (!trimmed) return "en";
  for (const [pattern, iso] of SCRIPTS) if (pattern.test(trimmed)) return iso;
  if (/[\u0400-\u04FF]/.test(trimmed)) return /[іїєґІЇЄҐ]/.test(trimmed) ? "uk" : "ru";
  if (trimmed.search(ARABIC) >= 0) {
    if (/[ٹڈڑںھہےۓ]/.test(trimmed)) return "ur";
    return /[پچژگ]/.test(trimmed) ? "fa" : "ar";
  }
  return detectLatin(trimmed, unsure);
}
