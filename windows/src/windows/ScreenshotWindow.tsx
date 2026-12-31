import React, { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { Camera, Check, Copy, Download, Eye, Languages, Loader2, Sparkles, TextSelect } from "lucide-react";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { getLanguageMeta } from "../lib/languages";
import { autoTarget } from "../lib/popup/menu";
import { screenEngine, textOf, textRows, translateTexts, type ScreenBlock, type TextLine } from "../lib/screen";
import { askAboutSnip, copySnip, copyToClipboard, getLastSnip, onEvent, readSnip, startScreenshot, translateFree } from "../lib/tauri";
import { Patch } from "./ScreenWindow";

/** A line of invisible text, stretched over the same line in the picture so it can be selected. */
const SelectableLine: React.FC<{ line: TextLine; ratio: number }> = ({ line, ratio }) => {
  const ref = useRef<HTMLSpanElement>(null);
  const height = line.h / ratio;
  const width = line.w / ratio;
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    el.style.transform = "none";
    el.style.transform = `scaleX(${width / Math.max(1, el.offsetWidth)})`;
  }, [line.text, width, height]);
  return (
    <span ref={ref} dir="auto" className="shot-text" style={{ left: line.x / ratio, top: line.y / ratio, fontSize: height }}>
      {line.text}
    </span>
  );
};

/** Shows the last screenshot, with its text ready to select, copy and translate. */
export const ScreenshotWindow: React.FC = () => {
  const { settings } = useSyncedSettings();
  const [size, setSize] = useState<{ w: number; h: number } | null>(null);
  const [lines, setLines] = useState<TextLine[]>([]);
  const [blocks, setBlocks] = useState<ScreenBlock[]>([]);
  const [translations, setTranslations] = useState<Record<number, string>>({});
  const [showTranslation, setShowTranslation] = useState(false);
  const [busy, setBusy] = useState<"reading" | "translating" | null>(null);
  const [note, setNote] = useState("");
  const [done, setDone] = useState("");
  const [room, setRoom] = useState({ w: 1, h: 1 });
  const canvas = useRef<HTMLCanvasElement>(null);
  const stage = useRef<HTMLDivElement>(null);
  /** Goes up when earlier work no longer counts. */
  const run = useRef(0);

  const ar = settings.uiLanguage === "ar";
  const tr = (arabic: string, english: string) => (ar ? arabic : english);

  const open = useCallback(async () => {
    const mine = ++run.current;
    setSize(null);
    setLines([]);
    setBlocks([]);
    setTranslations({});
    setShowTranslation(false);
    setNote("");
    setBusy("reading");
    try {
      const picture = await createImageBitmap(await getLastSnip());
      if (run.current !== mine || !canvas.current) return;
      canvas.current.width = picture.width;
      canvas.current.height = picture.height;
      canvas.current.getContext("2d")?.drawImage(picture, 0, 0);
      setSize({ w: picture.width, h: picture.height });
      const found = await readSnip();
      if (run.current !== mine) return;
      setLines(found.lines);
      setBlocks(found.blocks);
    } catch (err) {
      if (run.current === mine) setNote(String(err));
    }
    if (run.current === mine) setBusy(null);
  }, []);

  useEffect(() => {
    // The window is built on first use and may miss the event about its own opening.
    void open();
    const sub = onEvent("rital://shot-open", () => void open());
    return () => void sub.then((stop) => stop());
  }, [open]);

  useEffect(() => {
    if (!stage.current) return;
    const observer = new ResizeObserver(([entry]) => setRoom({ w: entry.contentRect.width, h: entry.contentRect.height }));
    observer.observe(stage.current);
    return () => observer.disconnect();
  }, []);

  const finish = (id: string) => {
    setDone(id);
    window.setTimeout(() => setDone((now) => (now === id ? "" : now)), 1400);
  };

  const attempt = (id: string, work: () => Promise<unknown>) => {
    setNote("");
    void work()
      .then(() => finish(id))
      .catch((err) => setNote(String(err)));
  };

  const copyText = () => {
    const text = window.getSelection()?.toString().trim() || textOf(lines);
    if (!text) return setNote(tr("لا يوجد نص في الصورة", "No text in the picture"));
    attempt("text", () => copyToClipboard(text));
  };

  const save = () =>
    attempt("save", async () => {
      const png = await new Promise<Blob | null>((resolve) => canvas.current?.toBlob(resolve, "image/png"));
      if (!png) throw new Error(tr("تعذر الحفظ", "Could not save"));
      const url = URL.createObjectURL(png);
      const link = document.createElement("a");
      link.href = url;
      const now = new Date();
      const two = (n: number) => String(n).padStart(2, "0");
      link.download = `RitalAI ${now.getFullYear()}-${two(now.getMonth() + 1)}-${two(now.getDate())} ${two(now.getHours())}.${two(now.getMinutes())}.${two(now.getSeconds())}.png`;
      link.click();
      window.setTimeout(() => URL.revokeObjectURL(url), 5000);
    });

  const translate = async () => {
    if (Object.keys(translations).length) return setShowTranslation((on) => !on);
    if (!blocks.length) return setNote(tr("لا يوجد نص للترجمة", "No text to translate"));
    const engine = screenEngine(settings);
    if (!engine) {
      return setNote(tr("ترجمة الصورة تحتاج محركًا سريعًا مثل Google. فعّله من إعدادات الترجمة.", "Translating a picture needs a fast engine such as Google. Turn one on in the translation settings."));
    }
    const mine = ++run.current;
    const wanted = () => run.current === mine;
    const texts = blocks.map((b) => b.text);
    const target = settings.defaultTranslateTarget === "auto" ? autoTarget(settings, texts.join(" ")) : settings.defaultTranslateTarget;
    setNote("");
    setBusy("translating");
    setShowTranslation(true);
    let any = false;
    try {
      await translateTexts(
        texts,
        getLanguageMeta(target).iso,
        (text) => translateFree(text, target, engine, settings.libreTranslateUrl),
        (i, translation) => {
          any = true;
          setTranslations((all) => ({ ...all, [i]: translation }));
        },
        wanted
      );
      if (wanted() && !any) setNote(tr("النص بهذه اللغة بالفعل", "The text is already in this language"));
    } catch (err) {
      if (wanted()) setNote(`${tr("تعذرت ترجمة بعض النصوص", "Some texts could not be translated")}: ${String(err)}`);
    }
    if (!wanted()) return;
    setBusy(null);
    if (!any) setShowTranslation(false);
  };

  // Never larger than the picture itself.
  const ratio = size ? Math.max(window.devicePixelRatio || 1, size.w / Math.max(1, room.w), size.h / Math.max(1, room.h)) : 1;
  const translated = showTranslation && Object.keys(translations).length > 0;

  const button = (id: string, icon: React.ReactNode, label: string, onClick: () => void, disabled = false) => (
    <button
      type="button"
      onClick={onClick}
      disabled={disabled}
      className="app-tap h-9 px-2.5 rounded-lg flex items-center gap-1.5 text-[12px] whitespace-nowrap hover:bg-[var(--surface-elevated)] disabled:opacity-40"
    >
      {done === id ? <Check size={16} /> : icon}
      {label}
    </button>
  );

  return (
    <div dir={ar ? "rtl" : "ltr"} className="w-screen h-screen flex flex-col overflow-hidden bg-[var(--surface-bg)] text-[var(--text-primary)]">
      <div role="toolbar" className="shrink-0 flex flex-wrap items-center gap-0.5 px-2 py-1.5 border-b border-[var(--surface-border)]">
        {button("text", <TextSelect size={16} />, tr("نسخ النص", "Copy Text"), copyText, busy === "reading" || !size)}
        {button("translate", translated ? <Eye size={16} /> : <Languages size={16} />, translated ? tr("الأصل", "Original") : tr("ترجمة", "Translate"), () => void translate(), busy !== null || !size)}
        {button("image", <Copy size={16} />, tr("نسخ الصورة", "Copy Image"), () => attempt("image", copySnip), !size)}
        {button("save", <Download size={16} />, tr("حفظ", "Save"), save, !size)}
        {button("ask", <Sparkles size={16} />, tr("اسأل", "Ask AI"), () => void askAboutSnip(textOf(lines)).catch((err) => setNote(String(err))), busy === "reading" || !size)}
        <span className="flex-1" />
        {busy && <Loader2 size={16} className="animate-spin text-[var(--text-muted)]" />}
        {button("new", <Camera size={16} />, tr("لقطة جديدة", "New"), () => void startScreenshot().catch(() => {}))}
      </div>
      {note && (
        <div role="status" dir="auto" className="shrink-0 px-3 py-2 text-[12.5px] text-[var(--text-muted)]">
          {note}
        </div>
      )}
      <div className="flex-1 min-h-0 p-3.5">
        <div ref={stage} className="w-full h-full flex items-center justify-center">
          <div
            dir="ltr"
            className={`relative overflow-hidden rounded-[6px] ${size ? "shot-in" : "invisible"}`}
            style={size ? { width: size.w / ratio, height: size.h / ratio } : undefined}
          >
            <canvas ref={canvas} className="block w-full h-full" />
            {!translated && textRows(lines).map((row, r) => (
              <React.Fragment key={r}>
                {row.map((line, i) => (
                  <SelectableLine key={i} line={line} ratio={ratio} />
                ))}
                <br />
              </React.Fragment>
            ))}
            {translated &&
              blocks.map((block, i) =>
                translations[i] ? (
                  <Patch key={i} block={block} text={translations[i]} ratio={ratio} onCopy={() => attempt("text", () => copyToClipboard(translations[i]))} />
                ) : null
              )}
          </div>
        </div>
      </div>
    </div>
  );
};
