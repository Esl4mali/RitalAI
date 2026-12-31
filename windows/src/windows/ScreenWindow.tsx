import React, { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { Check, Copy, Eye, EyeOff, X } from "lucide-react";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { useStrings } from "../lib/i18n";
import { ALL_LANGUAGES, DEFAULT_PINNED_LANGUAGES, getLanguageMeta } from "../lib/languages";
import { autoTarget } from "../lib/popup/menu";
import { rectBetween, screenEngine, translateTexts, type Rect, type ScreenBlock } from "../lib/screen";
import { closeScreenTranslation, copyToClipboard, getScreenSession, onEvent, readScreenText, translateFree } from "../lib/tauri";
import type { TranslationLanguage } from "../types/rital";

type Phase = "pick" | "reading" | "translating" | "done";

const MIN_FONT = 9;
const DRAG_FROM = 6;
const rgb = (c: [number, number, number]) => `rgb(${c.join(",")})`;

/** The translation, painted over the original in its own colours and as large as its place allows. */
export const Patch: React.FC<{ block: ScreenBlock; text: string; ratio: number; onCopy: () => void }> = ({ block, text, ratio, onCopy }) => {
  const label = useRef<HTMLSpanElement>(null);
  const line = block.lineHeight / ratio;
  const pad = Math.max(2, line * 0.18);
  const width = block.w / ratio + pad * 2;
  const height = block.h / ratio + pad * 2;
  const oneLine = block.lines === 1;

  useLayoutEffect(() => {
    const el = label.current;
    if (!el) return;
    const fits = (size: number) => {
      el.style.fontSize = `${size}px`;
      return oneLine ? el.offsetWidth <= width * 1.2 : el.offsetHeight <= height && el.offsetWidth <= width;
    };
    let [low, high] = [MIN_FONT, Math.max(MIN_FONT, line)];
    if (fits(high)) return;
    for (let i = 0; i < 7; i++) {
      const middle = (low + high) / 2;
      if (fits(middle)) low = middle;
      else high = middle;
    }
    fits(low);
  }, [text, width, height, line, oneLine]);

  return (
    <button
      type="button"
      dir="auto"
      title={block.text}
      onClick={onCopy}
      className="absolute flex items-center border-0 p-0 m-0 cursor-pointer text-start"
      style={{
        left: block.x / ratio - pad,
        top: block.y / ratio - pad,
        minWidth: width,
        maxWidth: oneLine ? undefined : width,
        minHeight: height,
        background: rgb(block.paper),
        color: rgb(block.ink),
        borderRadius: 3,
      }}
    >
      <span
        ref={label}
        className={oneLine ? "whitespace-nowrap" : "break-words"}
        style={{ lineHeight: 1.2, paddingInline: pad, maxWidth: oneLine ? undefined : width, fontFamily: "'Segoe UI', sans-serif" }}
      >
        {text}
      </span>
    </button>
  );
};

/** Covers one screen: the user picks a part of it, and the translation appears over the original text. */
export const ScreenWindow: React.FC = () => {
  const { settings } = useSyncedSettings();
  const [session, setSession] = useState(0);
  const [phase, setPhase] = useState<Phase>("pick");
  const [drag, setDrag] = useState<{ ax: number; ay: number; bx: number; by: number } | null>(null);
  const [area, setArea] = useState<Rect | null>(null);
  const [blocks, setBlocks] = useState<ScreenBlock[]>([]);
  const [translations, setTranslations] = useState<Record<number, string>>({});
  const [target, setTarget] = useState<TranslationLanguage>("auto");
  const [showOriginal, setShowOriginal] = useState(false);
  const [note, setNote] = useState("");
  const [copied, setCopied] = useState(false);
  const [ratio, setRatio] = useState(window.devicePixelRatio || 1);
  /** The language chosen last, also while the text is still being read. */
  const targetNow = useRef<TranslationLanguage>("auto");
  targetNow.current = target;
  /** Goes up when earlier work no longer counts. */
  const run = useRef(0);

  const ar = settings.uiLanguage === "ar";
  const t = useStrings(settings.uiLanguage);
  const tr = (arabic: string, english: string) => (ar ? arabic : english);

  const open = useCallback((id: number, error: string | null = null) => {
    run.current += 1;
    setSession(id);
    setPhase(error ? "done" : "pick");
    setDrag(null);
    setArea(null);
    setBlocks([]);
    setTranslations({});
    setShowOriginal(false);
    setNote(error ?? "");
    setRatio(window.devicePixelRatio || 1);
  }, []);

  useEffect(() => {
    const load = () => void getScreenSession().then(([id, error]) => open(id, error)).catch(() => {});
    // The window is built on first use and may miss the event about its own opening.
    load();
    const sub = onEvent<number>("rital://screen-open", (id) => (id ? load() : open(0)));
    const measure = () => setRatio(window.devicePixelRatio || 1);
    window.addEventListener("resize", measure);
    return () => {
      void sub.then((stop) => stop());
      window.removeEventListener("resize", measure);
    };
  }, [open]);

  useEffect(() => setTarget(settings.defaultTranslateTarget), [settings.defaultTranslateTarget]);

  const close = () => {
    run.current += 1;
    void closeScreenTranslation().catch(() => {});
  };

  const translate = async (found: ScreenBlock[], to: TranslationLanguage) => {
    const mine = ++run.current;
    const wanted = () => run.current === mine;
    const engine = screenEngine(settings);
    if (!engine) {
      setPhase("done");
      setNote(tr("ترجمة الشاشة تحتاج محركًا سريعًا مثل Google. فعّله من إعدادات الترجمة.", "Screen translation needs a fast engine such as Google. Turn one on in the translation settings."));
      return;
    }
    setPhase("translating");
    setTranslations({});
    setShowOriginal(false);
    setNote("");
    const texts = found.map((b) => b.text);
    const language = to === "auto" ? autoTarget(settings, texts.join(" ")) : to;
    try {
      await translateTexts(
        texts,
        getLanguageMeta(language).iso,
        (text) => translateFree(text, language, engine, settings.libreTranslateUrl),
        (i, translation) => setTranslations((all) => ({ ...all, [i]: translation })),
        wanted
      );
    } catch (err) {
      if (wanted()) setNote(`${tr("تعذرت ترجمة بعض النصوص", "Some texts could not be translated")}: ${String(err)}`);
    }
    if (wanted()) setPhase("done");
  };

  const read = async (rect: Rect) => {
    const mine = ++run.current;
    setRatio(window.devicePixelRatio || 1);
    setArea(rect);
    setBlocks([]);
    setTranslations({});
    setNote("");
    setPhase("reading");
    try {
      const found = await readScreenText(session, rect);
      if (run.current !== mine) return;
      setBlocks(found);
      if (found.length) return void translate(found, targetNow.current);
      setNote(
        tr(
          "لم أجد نصًا. إن كانت لغته غير مثبتة في Windows فأضفها من إعدادات اللغة.",
          "No text found. If its language is not installed in Windows, add it in the language settings."
        )
      );
    } catch (err) {
      if (run.current !== mine) return;
      setNote(String(err));
    }
    setPhase("done");
  };

  const readAll = () => void read(rectBetween(0, 0, window.innerWidth, window.innerHeight, window.devicePixelRatio || 1));

  const onKey = useRef<(e: KeyboardEvent) => void>(() => {});
  onKey.current = (e) => {
    if (e.key === "Escape") close();
    else if (e.key === "Enter" && phase === "pick" && session) readAll();
  };
  useEffect(() => {
    const listener = (e: KeyboardEvent) => onKey.current(e);
    window.addEventListener("keydown", listener);
    return () => window.removeEventListener("keydown", listener);
  }, []);

  const release = (e: React.PointerEvent) => {
    if (!drag) return;
    setDrag(null);
    const moved = Math.max(Math.abs(e.clientX - drag.ax), Math.abs(e.clientY - drag.ay)) >= DRAG_FROM;
    if (moved) return void read(rectBetween(drag.ax, drag.ay, e.clientX, e.clientY, window.devicePixelRatio || 1));
    // A plain click takes the whole screen first, and leaves once there is something to leave.
    if (phase === "pick") readAll();
    else close();
  };

  const copy = (text: string) => {
    void copyToClipboard(text)
      .then(() => {
        setCopied(true);
        window.setTimeout(() => setCopied(false), 1200);
      })
      .catch(() => {});
  };

  if (!session && !note) return null;

  const outline = drag ? rectBetween(drag.ax, drag.ay, drag.bx, drag.by, 1) : null;
  const picked = area && { x: area.x / ratio, y: area.y / ratio, w: area.w / ratio, h: area.h / ratio };
  const frame = outline ?? picked;
  const dim = phase === "pick" || drag !== null;
  // The bar moves down when the picked part is under it.
  const barBelow = Boolean(picked && picked.y < 72 && picked.h < window.innerHeight - 160);
  const pinned = settings.pinnedTranslationLanguages.length ? settings.pinnedTranslationLanguages : DEFAULT_PINNED_LANGUAGES;
  const first = [...new Set<TranslationLanguage>(["auto", target, settings.myLanguage, settings.otherLanguage, ...pinned])];
  const name = (id: TranslationLanguage) => (id === "auto" ? tr("تلقائي", "Automatic") : ar ? getLanguageMeta(id).ar : getLanguageMeta(id).en);
  const translated = blocks.map((_, i) => translations[i]).filter(Boolean);
  const status =
    phase === "pick"
      ? tr("اسحب لتحديد جزء، أو انقر لترجمة الشاشة كلها", "Drag over a part, or click to translate the whole screen")
      : phase === "reading"
      ? tr("أقرأ النص…", "Reading the text…")
      : phase === "translating"
      ? tr("أترجم…", "Translating…")
      : note || (translated.length ? "" : tr("النص بهذه اللغة بالفعل", "The text is already in this language"));
  const engine = screenEngine(settings);
  const button = "app-tap h-9 min-w-9 px-2 rounded-lg flex items-center justify-center gap-1.5 text-[12px]";

  return (
    <div
      className="fixed inset-0 overflow-hidden select-none"
      // Never fully clear, so the mouse does not fall through to the app below.
      style={{ background: dim && !frame ? "rgba(0,0,0,0.3)" : "rgba(0,0,0,0.01)", cursor: "crosshair" }}
      onPointerDown={(e) => {
        if (e.button !== 0 || !session || (e.target as HTMLElement).closest("button, select, [role=toolbar]")) return;
        e.currentTarget.setPointerCapture(e.pointerId);
        setDrag({ ax: e.clientX, ay: e.clientY, bx: e.clientX, by: e.clientY });
      }}
      onPointerMove={(e) => drag && setDrag({ ...drag, bx: e.clientX, by: e.clientY })}
      onPointerUp={release}
      onContextMenu={(e) => {
        e.preventDefault();
        close();
      }}
    >
      {frame && (
        <div
          className="absolute pointer-events-none rounded-[4px]"
          style={{
            left: frame.x,
            top: frame.y,
            width: frame.w,
            height: frame.h,
            boxShadow: `0 0 0 1.5px var(--accent-primary)${dim ? ", 0 0 0 9999px rgba(0,0,0,0.3)" : ""}`,
          }}
        />
      )}
      {!showOriginal &&
        !drag &&
        blocks.map((block, i) =>
          translations[i] ? <Patch key={i} block={block} text={translations[i]} ratio={ratio} onCopy={() => copy(translations[i])} /> : null
        )}

      <div
        role="toolbar"
        aria-label={tr("ترجمة الشاشة", "Screen translation")}
        className="absolute left-1/2 -translate-x-1/2 max-w-[92vw] flex items-center gap-1 rounded-2xl px-2 py-1.5 border border-[var(--surface-border)] bg-[var(--surface-card)] text-[var(--text-primary)] shadow-2xl"
        style={{ top: barBelow ? undefined : 20, bottom: barBelow ? 20 : undefined, cursor: "default", visibility: drag ? "hidden" : undefined }}
      >
        <select
          aria-label={tr("لغة الترجمة", "Translate to")}
          value={target}
          onChange={(e) => {
            setTarget(e.target.value);
            if (blocks.length) void translate(blocks, e.target.value);
          }}
          className="app-field h-9 max-w-[150px] px-2 text-[12px] bg-[var(--surface-card)] text-[var(--text-primary)]"
        >
          {first.map((id) => (
            <option key={id} value={id}>
              {name(id)}
            </option>
          ))}
          <optgroup label={tr("كل اللغات", "All languages")}>
            {ALL_LANGUAGES.filter((l) => !first.includes(l.id)).map((l) => (
              <option key={l.id} value={l.id}>
                {name(l.id)}
              </option>
            ))}
          </optgroup>
        </select>
        {status && (
          <span role="status" dir="auto" className="px-2 text-[12.5px] max-w-[52vw] truncate" title={status}>
            {status}
          </span>
        )}
        {translated.length > 0 && (
          <>
            {engine && <span className="px-1.5 text-[11px] whitespace-nowrap text-[var(--text-muted)]">{t.engines[engine]}</span>}
            <button type="button" aria-pressed={showOriginal} onClick={() => setShowOriginal((v) => !v)} className={button}>
              {showOriginal ? <Eye size={16} /> : <EyeOff size={16} />}
              {showOriginal ? tr("الترجمة", "Translation") : tr("الأصل", "Original")}
            </button>
            <button type="button" onClick={() => copy(translated.join("\n"))} className={button}>
              {copied ? <Check size={16} /> : <Copy size={16} />}
              {copied ? tr("تم النسخ", "Copied") : tr("نسخ", "Copy")}
            </button>
          </>
        )}
        <button type="button" onClick={close} aria-label={tr("إغلاق", "Close")} title="Esc" className={button}>
          <X size={16} />
        </button>
      </div>
    </div>
  );
};
