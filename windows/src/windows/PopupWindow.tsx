import React, { useEffect, useLayoutEffect, useRef, useState } from "react";
import { Morph } from "../components/Morph";
import { MORPH_EASE, MORPH_MS } from "../lib/motion";
import { useReducedMotion } from "framer-motion";
import {
  Calculator,
  Check,
  CircleUserRound,
  Copy,
  Ellipsis,
  ExternalLink,
  Globe,
  Languages,
  LayoutGrid,
  Lightbulb,
  MessageCircleQuestion,
  Pencil,
  Pin,
  Puzzle,
  Replace,
  Reply,
  RotateCw,
  Search,
  Server,
  Settings,
  Square,
  Volume2,
  WandSparkles,
} from "lucide-react";
import { AiNotice } from "../components/AiNotice";
import { AskBar, BAR_OVERSHOOT, BAR_WIDTH } from "../components/menu/AskBar";
import { DictionaryCard, SmartCard } from "../components/menu/cards";
import { PopupField } from "../components/menu/PopupField";
import { FootButton, Grid, Header, HeaderButton, OptionList, Segment, Working, type Tile } from "../components/menu/parts";
import { useSpeech } from "../hooks/useSpeech";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { useStrings } from "../lib/i18n";
import { ALL_LANGUAGES, DEFAULT_PINNED_LANGUAGES, getLanguageMeta, searchLanguages } from "../lib/languages";
import { targetLanguages, createResumeGate } from "../lib/popup/core";
import { withCopyTile } from "../lib/popup/copyTile";
import { autoTarget, bulletsInstruction, firstLookup, parseReplies, plainText, replyInstruction } from "../lib/popup/menu";
import { customPrompt, keyOf, shownTools, titleOf, visibleChoices, type Place } from "../lib/popup/tools";
import { loadRecentLanguages, rememberLanguage } from "../lib/popup/storage";
import { BOUNCE_EASING } from "../lib/springs";
import { iconColorOf, accessibleAccent, resolveIsLight } from "../lib/themes";
import {
  addHistory,
  buildPrompt,
  cancelAiStream,
  copyToClipboard,
  detectSmartContext,
  expandPopup,
  getSystemReduceMotion,
  hideCurrentWindow,
  lookupDictionary,
  lookupWikipedia,
  onEvent,
  openAppWindow,
  openExternalUrl,
  popupClosed,
  popupLayout,
  popupPainted,
  readFromClipboard,
  replaceSelectedText,
  runAiStream,
  runJsonExtension,
  setRadialPinned,
  setRadialTyping,
  toAiError,
  translateFree,
  type PromptOptions,
} from "../lib/tauri";
import type {
  AiError,
  DictionaryResult,
  ExternalExtension,
  MenuItem,
  OpenRadialPayload,
  RadialClosingPayload,
  SmartContextDetection,
  TranslationEngine,
  TranslationLanguage,
  WritingAction,
  WritingTone,
} from "../types/rital";

type MenuView = "grid" | MenuItem | "lookup" | "more" | "tones" | "reference" | "text";

const TONES: WritingTone[] = [
  "formal",
  "professional",
  "friendly",
  "casual",
  "engaging",
  "confident",
  "concise",
  "humorous",
  "compassionate",
  "romantic",
  "sarcastic",
];

type LastRun =
  | { kind: "translate"; title: string; lang: TranslationLanguage; engine: TranslationEngine; text: string }
  | { kind: "stream"; title: string; system: string; user: string; history: string | null }
  | { kind: "dictionary" | "wikipedia" | "convert" }
  | { kind: "extension"; ext: ExternalExtension };

/** The reply reader needs the marks to tell the replies apart. */
const cleanAnswer = (answer: string, run: LastRun | null) =>
  run?.kind === "stream" && run.title === "smartReplies" ? answer : plainText(answer, run && "text" in run ? run.text : run?.kind === "stream" ? run.user : "");

/** Transparent room around the card for its shadow. */
const PAD = 14;

/** The same menu laid out on the home page, under the page's own text field. */
export interface MenuPage {
  text: string;
  onText: (text: string) => void;
  onSettings: () => void;
  onFullPanel: (output: string) => void;
}

export const PopupWindow: React.FC<{ page?: MenuPage }> = ({ page }) => {
  const { settings, settingsRef, updateSettings } = useSyncedSettings();
  const cssReducedMotion = Boolean(useReducedMotion());
  const [sysReduceMotion, setSysReduceMotion] = useState(false);
  const [payloadReduceMotion, setPayloadReduceMotion] = useState(false);
  const reducedMotion = cssReducedMotion || sysReduceMotion || payloadReduceMotion;

  const [visible, setVisible] = useState(Boolean(page));
  // True once Rust has actually shown the window; the opening motion waits for it.
  const [revealed, setRevealed] = useState(false);
  const [closing, setClosing] = useState(false);
  const [openKey, setOpenKey] = useState(0);
  const [bar, setBar] = useState(false);
  const [barDrop, setBarDrop] = useState(0);
  const [growsUp, setGrowsUp] = useState(false);
  const [edge, setEdge] = useState<"left" | "right" | null>(null);
  const [view, setView] = useState<MenuView>("grid");
  const [pick, setPick] = useState<"language" | "engine" | null>(null);
  const [sub, setSub] = useState(0);
  const [question, setQuestion] = useState("");
  const [langQuery, setLangQuery] = useState("");
  const [sourceText, setSourceText] = useState("");
  const [outputText, setOutputText] = useState("");
  const [resultTitle, setResultTitle] = useState("");
  const [liveAnnouncement, setLiveAnnouncement] = useState("");
  const [targetLang, setTargetLang] = useState<TranslationLanguage>("auto");
  const [activeEngine, setActiveEngine] = useState<TranslationEngine | null>(null);
  const [isStreaming, setIsStreaming] = useState(false);
  const [error, setError] = useState<AiError | null>(null);
  const [copied, setCopied] = useState(false);
  const [smartCopied, setSmartCopied] = useState<string | null>(null);
  const [isPinned, setIsPinned] = useState(false);
  const [editable, setEditable] = useState<boolean | null>(null);
  const [maxBounds, setMaxBounds] = useState({ width: 458, height: 600 });
  const [smartCtx, setSmartCtx] = useState<SmartContextDetection | null>(null);
  const [dictResult, setDictResult] = useState<DictionaryResult | null>(null);
  /** Page only: a tool was tapped before there was anything to work on. */
  const [needsText, setNeedsText] = useState(false);
  /** Page only: a language picked before there was text; the next translation uses it. */
  const [chosenLang, setChosenLang] = useState<TranslationLanguage>();

  const boxRef = useRef<HTMLDivElement>(null);
  const cardRef = useRef<HTMLDivElement>(null);
  const contentRef = useRef<HTMLDivElement>(null);
  const cardHeight = useRef(0);
  const sessionRef = useRef(0);
  const lastSize = useRef({ w: 0, h: 0 });
  const paintedSent = useRef(false);
  const closeSent = useRef(false);
  const closingRef = useRef(false);
  const closingGen = useRef(0);
  const closeTimer = useRef<number | null>(null);
  const hadTyped = useRef(false);
  const activeReqId = useRef<string | null>(null);
  const streamOutput = useRef("");
  const runSeq = useRef(0);
  const resumeGate = useRef(createResumeGate());
  const lastRun = useRef<LastRun | null>(null);
  const textRef = useRef("");
  const isPinnedRef = useRef(false);
  const viewRef = useRef<MenuView>("grid");
  const pickRef = useRef<"language" | "engine" | null>(null);
  const barRef = useRef(false);
  const reducedRef = useRef(reducedMotion);
  const edgeRef = useRef<"left" | "right" | null>(null);
  const growsUpRef = useRef(false);
  const tilesRef = useRef<Tile[]>([]);
  const actionsRef = useRef({ copy: () => {}, expand: () => {}, replace: () => {}, canReplace: false });
  const rerunRef = useRef<() => unknown>(() => {});
  const pageKeyRef = useRef<(e: KeyboardEvent) => void>(() => {});

  if (page) textRef.current = page.text;
  isPinnedRef.current = isPinned;
  viewRef.current = view;
  pickRef.current = pick;
  barRef.current = bar;
  reducedRef.current = reducedMotion;
  edgeRef.current = edge;
  growsUpRef.current = growsUp;

  const t = useStrings(settings.uiLanguage);
  const rtl = settings.uiLanguage === "ar";
  const tr = (ar: string, en: string) => (rtl ? ar : en);
  const readAloud = settings.enabledBuiltInExtensions.includes("readAloud");
  const smart = settings.enabledBuiltInExtensions.includes("smartConverter") ? smartCtx : null;
  const speech = useSpeech(readAloud);
  const stopSpeech = useRef(speech.stop);
  stopSpeech.current = speech.stop;

  const scale = Math.min(1.2, Math.max(0.8, settings.radialPopupScale || 1));
  const motionSeconds = Math.min(1.5, Math.max(0.5, settings.motionSeconds));

  const actionTitle = (action: WritingAction) =>
    settings.customServiceTitles?.[action]?.trim() || t.actions[action];

  const menuTitle = (id: string) =>
    titleOf(settings, id, ({
      translate: tr("ترجمة", "Translate"),
      improve: tr("تحسين", "Improve"),
      understand: tr("شرح", "Understand"),
      reply: tr("رد", "Reply"),
      ask: tr("اسأل", "Ask"),
      lookup: tr("بحث", "Search"),
      edit: tr("تعديل", "Edit"),
      fullPanel: tr("القائمة الكاملة", "Full Panel"),
      fixGrammar: tr("تصحيح", "Fix"),
      rewrite: tr("صياغة", "Rewrite"),
      shorter: tr("أقصر", "Shorter"),
      expand: tr("أطول", "Longer"),
      toneChange: tr("النبرة", "Tone"),
      explain: tr("شرح", "Explain"),
      summarize: tr("تلخيص", "Summary"),
      bullets: tr("نقاط", "Bullets"),
      dictionary: t.actions.dictionary,
      wikipedia: t.actions.wikipedia,
      webSearch: "Google",
    } as Record<string, string>)[id] ?? id);

  const typing = (on: boolean) => {
    if (page) return;
    if (on) hadTyped.current = true;
    void setRadialTyping(on);
  };

  const setText = (text: string) => {
    page?.onText(text);
    textRef.current = text;
    setSourceText(text);
    setNeedsText(false);
  };

  const beginRun = () => {
    if (activeReqId.current) {
      void cancelAiStream(activeReqId.current);
      activeReqId.current = null;
    }
    stopSpeech.current();
    setIsStreaming(false);
    setLiveAnnouncement("");
    runSeq.current += 1;
    resumeGate.current.beginRun();
    return runSeq.current;
  };

  const resetResult = () => {
    beginRun();
    lastRun.current = null;
    setOutputText("");
    setError(null);
    setDictResult(null);
    setCopied(false);
  };

  const bindError = (err: unknown) => {
    resumeGate.current.bindError();
    setError(toAiError(err));
  };

  const startRun = (title: string, run: LastRun) => {
    const seq = beginRun();
    lastRun.current = run;
    setResultTitle(title);
    setOutputText("");
    setError(null);
    setDictResult(null);
    setCopied(false);
    return seq;
  };

  /** Streams an AI answer; `history` null keeps it out of the history. */
  const stream = async (title: string, system: string, user: string, history: string | null) => {
    startRun(title, { kind: "stream", title, system, user, history });
    const requestId = crypto.randomUUID();
    activeReqId.current = requestId;
    streamOutput.current = "";
    setIsStreaming(true);
    try {
      await runAiStream({ requestId, systemPrompt: system, userPrompt: user, fast: true });
    } catch (err) {
      if (activeReqId.current !== requestId) return;
      bindError(err);
      setIsStreaming(false);
      activeReqId.current = null;
    }
  };

  /** Asks the core for the instructions, then streams; a newer run wins. */
  const streamAction = async (
    title: string,
    action: string,
    options: Omit<PromptOptions, "uiLanguage">,
    user: string,
    history: string | null,
  ) => {
    const seq = beginRun();
    try {
      const { uiLanguage, customServicePrompts } = settingsRef.current;
      const custom = action === "ask" ? undefined : customServicePrompts?.[action];
      const { system } = await buildPrompt(action, { ...options, uiLanguage, custom });
      if (runSeq.current === seq) await stream(title, system, user, history);
    } catch (err) {
      if (runSeq.current === seq) bindError(err);
    }
  };

  const runAction = (action: WritingAction, tone?: WritingTone) => {
    const text = textRef.current.trim();
    if (!text) return;
    const targetLang = settingsRef.current.defaultTranslateTarget;
    void streamAction(actionTitle(action), action, { text, tone, targetLang }, text, text);
  };

  const runCustom = (title: string, instruction: string, history = true) => {
    const text = textRef.current.trim();
    if (!text) return;
    void stream(title, instruction, text, history ? text : null);
  };

  const runTranslate = async (lang?: TranslationLanguage, engineOverride?: TranslationEngine) => {
    const text = textRef.current.trim();
    if (!text) return;
    const s = settingsRef.current;
    const target = lang ?? autoTarget(s, text);
    const engine = engineOverride ?? s.translationEngine;
    setTargetLang(target);
    setActiveEngine(engine);
    const title = actionTitle("translate");
    if (engine === "aiModel") {
      await streamAction(title, "translate", { text, targetLang: target }, text, text);
      lastRun.current = { kind: "translate", title, lang: target, engine, text };
      return;
    }
    const seq = startRun(title, { kind: "translate", title, lang: target, engine, text });
    setIsStreaming(true);
    try {
      const translated = await translateFree(text, target, engine, s.libreTranslateUrl);
      if (runSeq.current !== seq) return;
      setOutputText(translated);
      setLiveAnnouncement(`${title}: ${translated.slice(0, 160)}`);
      void addHistory(title, text, translated).catch(() => {});
    } catch (err) {
      if (runSeq.current === seq) bindError(err);
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const runAsk = (q: string) => {
    const text = textRef.current.trim();
    const previous = outputText.trim();
    const user = previous
      ? `${text ? `Original:\n${text}\n\n` : ""}Previous answer:\n${previous}\n\nFollow-up:\n${q}`
      : text
      ? `Text:\n${text}\n\nQuestion:\n${q}`
      : q;
    void streamAction(t.actions.ask, "ask", {}, user, text || q);
  };

  const runLookup = async (kind: "dictionary" | "wikipedia") => {
    const whole = textRef.current.trim();
    const term = kind === "dictionary" ? whole.split(/\s+/)[0] : whole;
    if (!term) return;
    const title = kind === "dictionary" ? t.actions.dictionary : t.actions.wikipedia;
    const seq = startRun(title, { kind });
    setIsStreaming(true);
    try {
      const res = kind === "dictionary" ? await lookupDictionary(term) : await lookupWikipedia(term);
      if (runSeq.current === seq) {
        setDictResult(res);
        setLiveAnnouncement(`${title}: ${res.word}`);
      }
    } catch (err) {
      if (runSeq.current === seq) bindError(err);
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const runExtension = async (ext: ExternalExtension) => {
    const text = textRef.current.trim();
    if (!text) return;
    if (ext.kind === "urlTemplate") {
      await openExternalUrl(ext.endpoint.replace("{text}", encodeURIComponent(text)));
      return;
    }
    setView("reference");
    const seq = startRun(ext.name, { kind: "extension", ext });
    setIsStreaming(true);
    try {
      const res = await runJsonExtension(ext.id, text);
      if (runSeq.current === seq) {
        setOutputText(res);
        setLiveAnnouncement(`${ext.name}: ${res.slice(0, 160)}`);
      }
    } catch (err) {
      if (runSeq.current === seq) bindError(err);
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const runConvert = () => {
    if (!smart) return;
    setView("reference");
    startRun(smart.title, { kind: "convert" });
    setOutputText(smart.formattedResult);
    setLiveAnnouncement(`${smart.title}: ${smart.formattedResult}`);
  };

  const rerun = () => {
    const last = lastRun.current;
    if (!last) return;
    if (last.kind === "translate") return runTranslate(last.lang, last.engine);
    if (last.kind === "stream") return stream(last.title, last.system, last.user, last.history);
    if (last.kind === "dictionary" || last.kind === "wikipedia") return runLookup(last.kind);
    if (last.kind === "extension") return runExtension(last.ext);
    return runConvert();
  };
  rerunRef.current = rerun;

  const ownInstruction = (id: string) => settingsRef.current.customServicePrompts?.[keyOf(id)]?.trim() ?? "";

  const searchWeb = () => {
    const q = textRef.current.trim();
    if (q) void openExternalUrl(`https://www.google.com/search?q=${encodeURIComponent(q)}`);
  };

  const runChip = (of: MenuView, index: number) => {
    const id = visibleChoices(settings, of)[index];
    // The list of tones marks its own chip once one is picked.
    if (id === "toneChange") return setView("tones");
    if (id === "webSearch") return searchWeb();
    setSub(index);
    if (id === "dictionary" || id === "wikipedia") void runLookup(id);
    else if (id === "bullets") runCustom(menuTitle(id), ownInstruction(id) || bulletsInstruction(settingsRef.current.uiLanguage));
    else if (id === "shorter" && ownInstruction(id)) runCustom(menuTitle(id), ownInstruction(id));
    else if (id === "shorter") runAction("toneChange", "concise");
    else if (id) runAction(id as WritingAction);
  };

  /** A new tool starts from a clean card. */
  const open = (next: MenuView) => {
    setNeedsText(false);
    if (!textRef.current.trim() && next !== "ask" && next !== "more") {
      setNeedsText(true);
      return;
    }
    if (next !== "more") resetResult();
    setView(next);
    setPick(null);
    setSub(0);
    setQuestion("");
    if (!textRef.current.trim()) return;
    if (next === "translate") {
      void runTranslate(chosenLang);
      setChosenLang(undefined);
    }
    else if (next === "improve" || next === "understand") runChip(next, 0);
    else if (next === "reply") runCustom("smartReplies", replyInstruction(settingsRef.current.uiLanguage, ownInstruction("reply")), false);
    else if (next === "lookup") runChip(next, firstLookup(visibleChoices(settings, "lookup"), textRef.current));
  };

  const close = () => {
    stopSpeech.current();
    if (!hadTyped.current) void setRadialTyping(false);
    void hideCurrentWindow("radial");
  };

  const toGrid = () => {
    resetResult();
    setView("grid");
    setPick(null);
  };

  const stepBack = () => {
    if (barRef.current) return close();
    if (pickRef.current) return setPick(null);
    if (viewRef.current === "tones") return setView("improve");
    if (viewRef.current !== "grid") return toGrid();
    close();
  };
  const stepBackRef = useRef(stepBack);
  stepBackRef.current = stepBack;

  const clearHidden = () => {
    sessionRef.current = 0;
    closingRef.current = false;
    closingGen.current = 0;
    lastSize.current = { w: 0, h: 0 };
    paintedSent.current = false;
    hadTyped.current = false;
    cardHeight.current = 0;
    setVisible(false);
    setRevealed(false);
    setClosing(false);
    setError(null);
    setOutputText("");
    setDictResult(null);
    setSmartCtx(null);
    setCopied(false);
    setSmartCopied(null);
  };

  const finishClose = (gen: number) => {
    if (closeSent.current || closingGen.current !== gen) return;
    closeSent.current = true;
    if (closeTimer.current !== null) window.clearTimeout(closeTimer.current);
    closeTimer.current = null;
    void popupClosed(gen);
    clearHidden();
  };

  const onOpen = (payload: OpenRadialPayload) => {
    if (closeTimer.current !== null) window.clearTimeout(closeTimer.current);
    closeTimer.current = null;
    resetResult();
    const text = payload.text || "";
    const gen = payload.generation ?? payload.session;
    const s = settingsRef.current;
    sessionRef.current = gen;
    closingRef.current = false;
    closingGen.current = 0;
    lastSize.current = { w: 0, h: 0 };
    paintedSent.current = false;
    closeSent.current = false;
    hadTyped.current = false;
    cardHeight.current = 0;
    setPayloadReduceMotion(Boolean(payload.reduceMotion));
    setEdge(payload.edge ?? null);
    setBar(Boolean(payload.bar));
    setBarDrop(0);
    setGrowsUp(Boolean(payload.growsUp));
    barRef.current = Boolean(payload.bar);
    setRevealed(false);
    setClosing(false);
    setOpenKey(gen);
    setMaxBounds({ width: payload.maxWidth || 458, height: payload.maxHeight || 600 });
    setIsPinned(false);
    void setRadialPinned(false);
    void setRadialTyping(false);
    setEditable(payload.editable ?? null);
    setText(text);
    setPick(null);
    setSub(0);
    setQuestion("");
    setLangQuery("");
    setSmartCopied(null);
    setView(payload.autoTranslate ? "translate" : "grid");
    const converter = s.enabledBuiltInExtensions.includes("smartConverter");
    setSmartCtx(converter ? payload.smartContext ?? null : null);
    setVisible(true);
    if (converter && !payload.smartContext && text.trim()) {
      void detectSmartContext(text, s.uiLanguage)
        .then((found) => {
          if (sessionRef.current === gen) setSmartCtx(found);
        })
        .catch(() => {});
    }
    if (payload.autoTranslate) void runTranslate();
  };
  const onOpenRef = useRef(onOpen);
  onOpenRef.current = onOpen;

  /** The card grows out of its edge (or up from the paragraph) and folds back into it. */
  const animateCard = (opening: boolean) => {
    const card = boxRef.current;
    if (!card || barRef.current) return;
    const seconds = Math.min(1.5, Math.max(0.5, settingsRef.current.motionSeconds));
    const side = edgeRef.current;
    if (reducedRef.current) {
      card.animate([{ opacity: opening ? 0 : 1 }, { opacity: opening ? 1 : 0 }], { duration: 90, fill: "forwards" });
      return;
    }
    const up = growsUpRef.current;
    const originY = up ? "76%" : "24%";
    const origin = side === "right" ? `100% ${originY}` : side === "left" ? `0% ${originY}` : up ? "50% 100%" : "50% 0%";
    const away = side === "right" ? "18px, 0px" : side === "left" ? "-18px, 0px" : up ? "0px, 20px" : "0px, -20px";
    card.style.transformOrigin = origin;
    const folded = (from: number) => `translate(${away}) scale(${from})`;
    const rest = "translate(0px, 0px) scale(1)";
    if (opening) {
      const duration = seconds * 560;
      card.animate([{ transform: folded(0.5) }, { transform: rest }], { duration, easing: BOUNCE_EASING });
      card.animate([{ opacity: 0 }, { opacity: 1, offset: 0.33 }, { opacity: 1 }], { duration });
    } else {
      card.animate([{ transform: rest, opacity: 1 }, { transform: folded(0.7), opacity: 0 }], {
        duration: seconds * 220,
        easing: "linear",
        fill: "forwards",
      });
    }
  };

  useEffect(() => {
    void getSystemReduceMotion().then(setSysReduceMotion).catch(() => {});

    const isPage = Boolean(page);
    const popupSubs = isPage ? [] : [
      onEvent<OpenRadialPayload>("rital://open-radial", (payload) => onOpenRef.current(payload)),
      onEvent<number | { generation: number; reduceMotion?: boolean }>("rital://popup-shown", (ev) => {
        const gen = typeof ev === "number" ? ev : ev?.generation;
        if (gen !== sessionRef.current) return;
        setRevealed(true);
        requestAnimationFrame(() => {
          if (sessionRef.current !== gen || closingRef.current) return;
          animateCard(true);
          if (!paintedSent.current) {
            paintedSent.current = true;
            void popupPainted(gen);
          }
        });
      }),
      onEvent<RadialClosingPayload>("rital://radial-closing", (ev) => {
        const gen = ev?.generation ?? sessionRef.current;
        if (gen < sessionRef.current) return;
        beginRun();
        if (!hadTyped.current) void setRadialTyping(false);
        closingRef.current = true;
        closingGen.current = gen;
        sessionRef.current = gen;
        closeSent.current = false;
        setBarDrop(ev?.barDrop ?? 0);
        setClosing(true);
        animateCard(false);
        const seconds = Math.min(1.5, Math.max(0.5, settingsRef.current.motionSeconds));
        const wait = reducedRef.current ? 95 : seconds * (barRef.current ? 700 : 220) + 16;
        if (closeTimer.current !== null) window.clearTimeout(closeTimer.current);
        closeTimer.current = window.setTimeout(() => finishClose(gen), wait);
      }),
      onEvent("rital://radial-hidden", () => {
        if (closingRef.current) return;
        beginRun();
        void setRadialTyping(false);
        clearHidden();
      }),
      onEvent("rital://popup-escape", () => stepBackRef.current()),
    ];
    const subs = [
      ...popupSubs,
      onEvent<{ requestId: string; chunk: string }>("rital://ai-chunk", ({ requestId, chunk }) => {
        if (activeReqId.current !== requestId) return;
        streamOutput.current += chunk;
        setOutputText(cleanAnswer(streamOutput.current, lastRun.current));
      }),
      onEvent<{ requestId: string }>("rital://ai-done", ({ requestId }) => {
        if (activeReqId.current !== requestId) return;
        const last = lastRun.current;
        const out = cleanAnswer(streamOutput.current.trim(), last);
        setIsStreaming(false);
        activeReqId.current = null;
        if (!out || !last) return;
        setLiveAnnouncement((last.kind === "stream" && last.title === "smartReplies" ? parseReplies(out)[0]?.text ?? plainText(out) : out).slice(0, 160));
        if (last.kind === "stream" && last.history !== null) void addHistory(last.title, last.history, out);
        if (last.kind === "translate") void addHistory(last.title, last.text, out);
      }),
      onEvent<{ requestId: string; error: AiError }>("rital://ai-error", ({ requestId, error: aiError }) => {
        if (activeReqId.current !== requestId) return;
        bindError(aiError);
        setIsStreaming(false);
        activeReqId.current = null;
      }),
    ];

    const onKey = (e: KeyboardEvent) => {
      if (e.isComposing) return;
      if (isPage) return pageKeyRef.current(e);
      if (e.key === "Escape") {
        e.preventDefault();
        stepBackRef.current();
        return;
      }
      const tag = (document.activeElement?.tagName || "").toLowerCase();
      const inField = tag === "input" || tag === "textarea";
      if (e.ctrlKey && !e.altKey && !e.metaKey) {
        const key = e.key.toLowerCase();
        if (key === "e") {
          e.preventDefault();
          actionsRef.current.expand();
        } else if (e.key === "Enter" && actionsRef.current.canReplace) {
          e.preventDefault();
          actionsRef.current.replace();
        } else if (key === "c" && !inField && !window.getSelection()?.toString()) {
          e.preventDefault();
          actionsRef.current.copy();
        }
        return;
      }
      if (inField || e.metaKey || e.altKey || e.shiftKey) return;
      if (viewRef.current === "grid" && e.key >= "1" && e.key <= "4") {
        e.preventDefault();
        tilesRef.current[Number(e.key) - 1]?.onClick();
        return;
      }
      // Any other typing belongs to the app underneath.
      if (e.key.length === 1 && e.key !== " ") close();
    };
    window.addEventListener("keydown", onKey);
    return () => {
      if (closeTimer.current !== null) window.clearTimeout(closeTimer.current);
      window.removeEventListener("keydown", onKey);
      subs.forEach((p) => void p.then((fn) => fn()));
      // Leaving the home page ends its run.
      if (isPage && activeReqId.current) void cancelAiStream(activeReqId.current);
    };
  }, []);

  const narrow = !pick && (view === "grid" || view === "more");
  // The content is 222 or 272 wide, as on Android; padding and hairline come on top.
  const cardWidth = (narrow ? 222 : 272) + 22;
  const barRoom = PAD + 1 + Math.ceil(BAR_WIDTH * scale * BAR_OVERSHOOT);
  const barWidth = Math.min(BAR_WIDTH * scale, maxBounds.width - barRoom);

  const shrinking = useRef(0);
  const measure = () => {
    const session = sessionRef.current;
    const box = boxRef.current;
    const content = contentRef.current;
    if (!session || !box || closingRef.current) return;
    // The window is sized for where the card is going, not for each frame of its way there.
    const w = barRef.current ? box.offsetWidth + barRoom : box.offsetWidth + PAD * 2;
    const inner = content && !barRef.current ? content.offsetHeight + 22 : 0;
    if (inner) cardHeight.current = inner;
    const h = Math.ceil(inner ? inner * scale : box.offsetHeight) + PAD * 2;
    if (w < 60 || h < 40) return;
    if (Math.abs(w - lastSize.current.w) < 1 && Math.abs(h - lastSize.current.h) < 1) return;
    const smaller = h < lastSize.current.h && w <= lastSize.current.w;
    lastSize.current = { w, h };
    window.clearTimeout(shrinking.current);
    const resize = () => {
      if (sessionRef.current === session && !closingRef.current) void popupLayout(session, Math.ceil(w), h);
    };
    // The window waits for the card to finish shrinking, or it would cut it off on the way.
    if (smaller && revealed && !reducedMotion && !barRef.current) shrinking.current = window.setTimeout(resize, MORPH_MS + 20);
    else resize();
  };

  useEffect(() => {
    if (!visible) return;
    let frame = requestAnimationFrame(measure);
    const observer = new ResizeObserver(() => {
      cancelAnimationFrame(frame);
      frame = requestAnimationFrame(measure);
    });
    const node = contentRef.current ?? boxRef.current;
    if (node) observer.observe(node);
    return () => {
      cancelAnimationFrame(frame);
      observer.disconnect();
    };
  }, [visible, revealed, openKey, bar, scale, maxBounds.width, maxBounds.height]);

  // The card takes the shape of the new view while `Morph` melts the old one into it.
  useLayoutEffect(() => {
    const card = cardRef.current;
    const content = contentRef.current;
    if (!card || !content) return;
    const next = content.offsetHeight + 22;
    const previous = cardHeight.current;
    cardHeight.current = next;
    if (!previous || reducedMotion) return;
    card.animate([{ height: `${previous}px`, overflow: "hidden" }, { height: `${next}px`, overflow: "hidden" }], {
      duration: MORPH_MS,
      easing: MORPH_EASE,
    });
  }, [view, pick]);

  const needsTyping = bar || view === "ask" || view === "text" || pick === "language" || Boolean(error);
  useEffect(() => {
    if (page) return;
    if (!visible || (!needsTyping && !hadTyped.current)) void setRadialTyping(false);
  }, [visible, needsTyping]);

  // The bar takes the keyboard as soon as it is on screen.
  useEffect(() => {
    if (visible && bar && revealed) typing(true);
  }, [visible, bar, revealed]);

  const pageHasText = Boolean(page?.text.trim());
  useEffect(() => {
    if (!page) return;
    setNeedsText(false);
    // Emptying the field leaves nothing for a result card to be about.
    if (!pageHasText && view !== "grid" && view !== "ask" && view !== "more") toGrid();
  }, [pageHasText]);

  useEffect(() => {
    if (!page) return;
    setNeedsText(false);
    setSmartCtx(null);
    // The conversion card belongs to the text it was detected in.
    if (lastRun.current?.kind === "convert") toGrid();
    const text = page.text;
    if (!text.trim() || !settings.enabledBuiltInExtensions.includes("smartConverter")) return;
    let live = true;
    const timer = window.setTimeout(() => {
      void detectSmartContext(text, settingsRef.current.uiLanguage)
        .then((found) => live && setSmartCtx(found))
        .catch(() => {});
    }, 350);
    return () => {
      live = false;
      window.clearTimeout(timer);
    };
  }, [page?.text, settings.enabledBuiltInExtensions.includes("smartConverter")]);

  pageKeyRef.current = (e) => {
    // A field that used the key itself (send, pick the first language) keeps it.
    if (e.defaultPrevented) return;
    if (e.key === "Escape" && (pick || view !== "grid")) {
      e.preventDefault();
      stepBack();
    } else if (e.key === "Enter" && e.ctrlKey) {
      e.preventDefault();
      // The card already open names its language, so an edited text goes to the same one.
      if (view === "translate") void runTranslate(targetLang);
      else open("translate");
    }
  };

  const replies = view === "reply" ? parseReplies(outputText) : [];
  const selectedReply = Math.min(sub, Math.max(0, replies.length - 1));
  // Half an answer of JSON is not worth showing.
  const shown = view === "reply" ? replies[selectedReply]?.text ?? (isStreaming ? "" : plainText(outputText)) : outputText;
  const dictText = dictResult
    ? dictResult.summaryText ||
      [dictResult.word, ...dictResult.entries.flatMap((e) => [e.partOfSpeech, ...e.definitions.map((d) => `• ${d}`)])].join("\n")
    : "";
  const copyable = dictText || shown;

  const copy = (text: string) =>
    void copyToClipboard(text).then(
      () => {
        setCopied(true);
        window.setTimeout(() => setCopied(false), 1400);
      },
      () => {}
    );

  const expand = () => {
    stopSpeech.current();
    void expandPopup({
      text: textRef.current,
      outputText: copyable || undefined,
      lastWasTranslate: lastRun.current?.kind === "translate",
      targetLang,
      actionTitle: resultTitle || undefined,
    });
  };

  const replace = () => {
    if (shown.trim()) void replaceSelectedText(shown).catch(bindError);
  };

  const canReplace = !page && editable !== false && !error && !dictResult && Boolean(shown.trim()) && !isStreaming;
  actionsRef.current = { copy: () => copy(copyable || textRef.current), expand, replace, canReplace };

  const prepareResume = () =>
    resumeGate.current.prepareResume(
      () => rerunRef.current(),
      () => setError(null)
    );

  const agree = async () => {
    const resume = prepareResume();
    try {
      await updateSettings({ freeSourceConsent: true });
      resume();
    } catch (err) {
      bindError(err);
    }
  };

  const accentHex = "var(--accent-primary)";
  const notice = error && (
    <div className="max-h-[200px] overflow-y-auto">
      {view === "reply" && (
        <div className="px-2 text-[12px] text-[var(--menu-muted)]">
          {tr("يحتاج الرد الذكي إلى مزود ذكاء اصطناعي.", "Smart replies need an AI provider.")}
        </div>
      )}
      <AiNotice
        error={error}
        lang={settings.uiLanguage}
        accent={accentHex}
        onAgree={() => void agree()}
        prepareResume={prepareResume}
        onWaitingChange={(waiting) => void (page || setRadialPinned(waiting || isPinnedRef.current))}
        onTypingChange={typing}
      />
      {settings.freeModel && settings.selectedProvider === "auto" && error.class !== "consentRequired" && (
        <Segment
          labels={[tr("التبديل إلى التلقائي", "Switch to automatic")]}
          onPick={() => void updateSettings({ freeModel: "" }).then(() => rerunRef.current())}
        />
      )}
    </div>
  );

  if (!visible) return null;

  if (bar) {
    const onRight = edge === "right";
    const isDark = !resolveIsLight(settings);
    const surface = isDark ? { r: 21, g: 23, b: 28 } : { r: 255, g: 255, b: 255 };
    return (
      <div
        dir="ltr"
        onPointerDown={(e) => {
          if (e.target === e.currentTarget) close();
        }}
        className={`w-full h-full flex items-start overflow-hidden ${onRight ? "justify-end" : "justify-start"}`}
        style={{ padding: onRight ? "14px 1px 14px 14px" : "14px 14px 14px 1px", opacity: settings.opacity }}
      >
        <div ref={boxRef} className={`flex flex-col shrink-0 ${revealed ? "" : "opacity-0"}`} style={{ width: barWidth }}>
          <div ref={contentRef} className="flex flex-col">
            <AskBar
              key={`${openKey}-${revealed}`}
              onRight={onRight}
              width={barWidth}
              motionSeconds={motionSeconds}
              reducedMotion={reducedMotion}
              closing={closing}
              drop={barDrop}
              accent={accessibleAccent(iconColorOf(settings), isDark, surface)}
              answer={outputText}
              loading={isStreaming}
              notice={notice}
              labels={{
                hint: tr("اسأل أو اكتب ما تريد…", "Ask or type anything…"),
                speak: tr("تحدّث", "Speak"),
                send: t.common.send,
                stop: t.common.stop,
                copy: t.common.copy,
                close: t.common.close,
              }}
              onSend={runAsk}
              onStop={() => void beginRun()}
              onCopy={() => copy(outputText)}
              copied={copied}
              onClose={close}
              onFocus={() => typing(true)}
            />
          </div>
        </div>
      </div>
    );
  }

  // A tool that works on the text says so instead of doing nothing.
  const onText = (fn: () => void) => () => {
    if (!textRef.current.trim()) setNeedsText(true);
    else fn();
  };

  const toolTile = (id: string): Tile => {
    const own = customPrompt(settings, id);
    const label = menuTitle(id);
    if (own) {
      return {
        id,
        label,
        icon: <CircleUserRound size={18} />,
        onClick: onText(() => {
          resetResult();
          setView("reference");
          runCustom(own.title, own.instruction);
        }),
      };
    }
    if (id === "edit") return { id, label, icon: <Pencil size={18} />, onClick: () => setView("text") };
    if (id === "fullPanel") return { id, label, icon: <LayoutGrid size={18} />, onClick: page ? () => page.onFullPanel(copyable) : expand };
    if (id === "lookup") {
      const onlyWeb = visibleChoices(settings, id).join() === "webSearch";
      return { id, label, icon: <Search size={18} />, onClick: onText(onlyWeb ? searchWeb : () => open("lookup")) };
    }
    const item = id as MenuItem;
    return {
      id,
      label,
      icon: {
        translate: <Languages size={18} />,
        improve: <WandSparkles size={18} />,
        understand: <Lightbulb size={18} />,
        reply: <Reply size={18} />,
        ask: <MessageCircleQuestion size={18} />,
      }[item],
      onClick: () => open(item),
    };
  };
  // The page has its own field with paste above it.
  const toolTiles = (place: Place) => shownTools(settings, place).filter((id) => !(page && id === "edit")).map(toolTile);

  const copyTile: Tile = {
    id: "copyText",
    label: tr("نسخ", "Copy"),
    icon: copied ? <Check size={18} /> : <Copy size={18} />,
    onClick: () => copy(textRef.current),
  };
  const gridTiles: Tile[] = [
    ...withCopyTile(toolTiles("menu"), textRef.current.trim() ? copyTile : null),
    { id: "more", label: tr("المزيد", "More"), icon: <Ellipsis size={18} />, onClick: () => open("more") },
  ];
  tilesRef.current = gridTiles;

  const moreTiles = (): Tile[] => {
    const tiles = toolTiles("more");
    const add = (id: string, label: string, icon: React.ReactNode, onClick: () => void) =>
      tiles.push({ id, label, icon, onClick });
    add("settings", t.common.settings, <Settings size={18} />, () => {
      if (page) return page.onSettings();
      close();
      void openAppWindow("settings");
    });
    if (smart) add("convert", tr("تحويل", "Convert"), <Calculator size={18} />, runConvert);
    settings.externalExtensions
      .filter((ext) => ext.isEnabled)
      .forEach((ext) => add(`ext-${ext.id}`, ext.name, <Puzzle size={18} />, onText(() => void runExtension(ext))));
    return tiles;
  };

  const pinButton = !page && (
    <HeaderButton
      label={isPinned ? t.common.unpin : t.common.pin}
      pressed={isPinned}
      onClick={() => {
        setIsPinned(!isPinned);
        void setRadialPinned(!isPinned);
      }}
    >
      <Pin size={16} />
    </HeaderButton>
  );

  const renderResult = () => {
    const title =
      view === "reference" || view === "grid" || view === "more" || view === "tones" || view === "text"
        ? resultTitle || tr("المزيد", "More")
        : menuTitle(view);
    const chips =
      view === "improve" || view === "understand" || view === "lookup"
        ? visibleChoices(settings, view).map(menuTitle)
        : view === "reply"
        ? replies.map((r) => r.label)
        : [];
    const url = dictResult?.externalUrl?.trim();
    return (
      <>
        <Header title={title} onBack={toGrid} rtl={rtl}>
          {isStreaming ? (
            <HeaderButton label={t.common.stop} onClick={() => void beginRun()}>
              <Square size={16} />
            </HeaderButton>
          ) : (
            copyable && (
              <>
                {canReplace && (
                  <HeaderButton label={t.common.replace} onClick={replace}>
                    <Replace size={16} />
                  </HeaderButton>
                )}
                {readAloud && (
                  <HeaderButton
                    label={speech.isSpeaking ? t.common.stopSpeaking : t.common.speak}
                    onClick={() => speech.toggle(dictResult ? dictResult.word : shown)}
                  >
                    {speech.isSpeaking ? <Square size={16} /> : <Volume2 size={16} />}
                  </HeaderButton>
                )}
                {url && /^https?:\/\//i.test(url) && (
                  <HeaderButton label={t.common.openInBrowser} onClick={() => void openExternalUrl(url)}>
                    <ExternalLink size={16} />
                  </HeaderButton>
                )}
                {view !== "ask" && !dictResult && (
                  <HeaderButton
                    label={t.common.followUpPlaceholder}
                    onClick={() => {
                      setQuestion("");
                      setView("ask");
                    }}
                  >
                    <MessageCircleQuestion size={16} />
                  </HeaderButton>
                )}
                <HeaderButton label={t.common.regenerate} onClick={() => void rerun()}>
                  <RotateCw size={16} />
                </HeaderButton>
                <HeaderButton label={t.common.copy} onClick={() => copy(copyable)}>
                  {copied ? <Check size={16} /> : <Copy size={16} />}
                </HeaderButton>
              </>
            )
          )}
          {pinButton}
        </Header>

        {chips.length > 0 && (
          <div className="mt-2">
            <Segment
              labels={chips}
              selected={view === "reply" ? selectedReply : sub}
              height={27}
              fontSize={10.5}
              onPick={(i) => (view === "reply" ? setSub(i) : runChip(view, i))}
            />
          </div>
        )}

        {view === "reference" && lastRun.current?.kind === "convert" && smart && (
          <div className="mt-2">
            <SmartCard
              effectiveSmartCtx={smart}
              lang={settings.uiLanguage}
              copiedKey={smartCopied}
              reducedMotion={reducedMotion}
              onCopy={(key, value) =>
                void copyToClipboard(value).then(() => {
                  setSmartCopied(key);
                  window.setTimeout(() => setSmartCopied(null), 1400);
                })
              }
            />
          </div>
        )}

        {dictResult ? (
          <div className="mt-2">
            <DictionaryCard dictResult={dictResult} synonymsLabel={t.common.synonyms} />
          </div>
        ) : isStreaming && !shown ? (
          <Working />
        ) : shown && lastRun.current?.kind !== "convert" ? (
          <div
            dir="auto"
            className={`${page ? "max-h-[320px]" : "max-h-[110px]"} overflow-y-auto whitespace-pre-wrap break-words px-3 py-2.5 text-[13.5px] leading-[23px] selectable`}
          >
            {shown}
          </div>
        ) : null}

        {notice}

        {view === "ask" && (
          <div className="mt-1.5">
            <PopupField
              autoFocus
              rows={1}
              value={question}
              onChange={(value) => {
                resumeGate.current.invalidate(() => setError(null));
                setQuestion(value);
              }}
              hint={t.common.askAboutText}
              speakLabel={tr("تحدّث", "Speak")}
              sendLabel={t.common.send}
              onFocus={() => typing(true)}
              onSend={() => {
                runAsk(question.trim());
                setQuestion("");
              }}
            />
          </div>
        )}

        {view === "translate" && !page && <div className="mt-1">{sourceButtons()}</div>}
      </>
    );
  };

  /** What translates, and into what. On the grid this is what Translate is about to use. */
  const sourceButtons = () => {
    const onGrid = Boolean(page) && view === "grid";
    const lang = onGrid ? chosenLang ?? (page?.text.trim() ? autoTarget(settings, page.text.trim()) : "auto") : targetLang;
    const engine = onGrid ? settings.translationEngine : activeEngine ?? settings.translationEngine;
    return (
      <div className="flex gap-px overflow-hidden rounded-[10px]" style={{ background: "var(--menu-line)" }}>
        <FootButton
          icon={<Globe size={15} />}
          label={rtl ? getLanguageMeta(lang).ar : getLanguageMeta(lang).en}
          onClick={() => {
            setLangQuery("");
            setPick("language");
          }}
        />
        <FootButton icon={<Server size={15} />} label={t.engines[engine]} onClick={() => setPick("engine")} />
      </div>
    );
  };

  const renderLanguages = () => {
    const ordered = [
      settings.myLanguage,
      settings.otherLanguage,
      ...targetLanguages({
        text: page ? page.text : sourceText,
        defaultTarget: settings.defaultTranslateTarget,
        recent: loadRecentLanguages(),
        pinned: settings.pinnedTranslationLanguages?.length
          ? settings.pinnedTranslationLanguages
          : DEFAULT_PINNED_LANGUAGES,
        all: ALL_LANGUAGES.map((l) => ({ id: l.id, iso: l.iso })),
      }),
      ...ALL_LANGUAGES.map((l) => l.id),
    ];
    const options = searchLanguages([...new Set(ordered)].filter((id) => id !== "auto"), langQuery);
    const choose = (id: TranslationLanguage) => {
      setPick(null);
      rememberLanguage(id);
      if (page) {
        if (!textRef.current.trim()) return setChosenLang(id);
        setChosenLang(undefined);
        setView("translate");
      }
      void runTranslate(id);
    };
    return (
      <>
        <Header title={tr("لغة الترجمة", "Translate to")} onBack={() => setPick(null)} rtl={rtl} />
        <div className="mt-2">
          <PopupField
            value={langQuery}
            onChange={setLangQuery}
            hint={t.common.searchLanguages}
            speakLabel={tr("تحدّث", "Speak")}
            leadingIcon={<Search size={13} />}
            onFocus={() => typing(true)}
            onEnter={() => options[0] && choose(options[0])}
          />
        </div>
        <OptionList
          options={options}
          selected={page && view === "grid" ? chosenLang ?? (page.text.trim() ? autoTarget(settings, page.text.trim()) : null) : targetLang}
          title={(id) => (rtl ? getLanguageMeta(id).ar : getLanguageMeta(id).en)}
          onPick={choose}
        />
      </>
    );
  };

  const renderBody = () => {
    if (pick === "language") return renderLanguages();
    if (pick === "engine") {
      return (
        <>
          <Header title={tr("مقدم الخدمة", "Provider")} onBack={() => setPick(null)} rtl={rtl} />
          <OptionList
            options={settings.enabledTranslationEngines}
            selected={page && view === "grid" ? settings.translationEngine : activeEngine}
            title={(engine) => t.engines[engine]}
            onPick={(engine) => {
              setPick(null);
              let target: TranslationLanguage | undefined = targetLang;
              if (page) {
                // With nothing to translate the choice is only remembered.
                if (!textRef.current.trim()) return void updateSettings({ translationEngine: engine });
                if (view === "grid") target = chosenLang;
                setChosenLang(undefined);
                setView("translate");
              }
              void updateSettings({ translationEngine: engine }).then(() => runTranslate(target, engine));
            }}
          />
        </>
      );
    }
    if (view === "grid") {
      return <Grid key={openKey + (revealed ? "-on" : "")} tiles={gridTiles} motionSeconds={motionSeconds} reducedMotion={reducedMotion} />;
    }
    if (view === "more") {
      return (
        <>
          <Header title={tr("المزيد", "More")} onBack={toGrid} rtl={rtl}>
            {pinButton}
          </Header>
          <div className={`mt-2 ${page ? "" : "max-h-[260px] overflow-y-auto"}`}>
            <Grid tiles={moreTiles()} motionSeconds={motionSeconds} reducedMotion={reducedMotion} />
          </div>
        </>
      );
    }
    if (view === "tones") {
      return (
        <>
          <Header title={tr("النبرة", "Tone")} onBack={() => setView("improve")} rtl={rtl} />
          <OptionList
            options={TONES}
            selected={null}
            title={(tone) => t.tones[tone]}
            onPick={(tone) => {
              setView("improve");
              setSub(visibleChoices(settings, "improve").indexOf("toneChange"));
              runAction("toneChange", tone);
            }}
          />
        </>
      );
    }
    if (view === "text") {
      return (
        <>
          <Header title={tr("تعديل", "Edit")} onBack={toGrid} rtl={rtl}>
            {pinButton}
          </Header>
          <div className="mt-2">
            <PopupField
              autoFocus
              rows={4}
              value={sourceText}
              onChange={setText}
              hint={t.common.inputPlaceholder}
              speakLabel={tr("تحدّث", "Speak")}
              onFocus={() => typing(true)}
            />
          </div>
          <div className="mt-1">
            <Segment
              labels={[t.common.paste]}
              selected={-1}
              onPick={() =>
                void readFromClipboard()
                  .then((clip) => {
                    if (clip.trim()) setText(clip);
                  })
                  .catch(() => {})
              }
            />
          </div>
        </>
      );
    }
    return renderResult();
  };

  const textNotice = needsText && (
    <div role="status" className="p-1.5 text-[12px] text-[var(--menu-muted)]">
      {tr("اكتب أو الصق نصًا أولًا.", "Type or paste some text first.")}
    </div>
  );

  if (page) {
    return (
      <div dir={rtl ? "rtl" : "ltr"} className="menu-card shrink-0 rounded-[20px] p-2" style={{ zoom: scale * 1.2 }}>
        <div className="sr-only" aria-live="polite" aria-atomic="true">
          {liveAnnouncement}
        </div>
        {!pick && (view === "grid" || view === "translate") && <div className="mb-1.5">{sourceButtons()}</div>}
        <Morph viewKey={`${view}-${pick}`} reducedMotion={reducedMotion} resize>
          {textNotice}
          {renderBody()}
        </Morph>
      </div>
    );
  }

  return (
    <div
      dir="ltr"
      onPointerDown={(e) => {
        if (e.target === e.currentTarget) close();
      }}
      className={`w-full h-full flex ${growsUp ? "items-end" : "items-start"} p-[14px] overflow-hidden ${
        edge === "right" ? "justify-end" : edge === "left" ? "justify-start" : "justify-center"
      }`}
      style={{ opacity: settings.opacity }}
    >
      {/* Screen readers hear finished results, never the stream. */}
      <div className="sr-only" aria-live="polite" aria-atomic="true">
        {liveAnnouncement}
      </div>
      {/* The box keeps the widest card's width, so the window never jumps sideways. */}
      <div
        ref={boxRef}
        className={`flex shrink-0 ${revealed || closing ? "" : "opacity-0"} ${
          edge === "right" ? "justify-end" : edge === "left" ? "justify-start" : "justify-center"
        }`}
        style={{ width: 294 * scale }}
      >
        <div
          ref={cardRef}
          dir={rtl ? "rtl" : "ltr"}
          className="menu-card shrink-0 overflow-hidden rounded-[20px] p-[10px]"
          style={{
            zoom: scale,
            width: cardWidth,
            maxHeight: maxBounds.height / scale - PAD * 2,
            overflowY: "auto",
            transition: reducedMotion ? "none" : `width ${MORPH_MS}ms ${MORPH_EASE}`,
          }}
        >
          <Morph viewKey={`${view}-${pick}`} reducedMotion={reducedMotion} contentRef={contentRef} style={{ width: cardWidth - 22 }}>
            {textNotice}
            {renderBody()}
          </Morph>
        </div>
      </div>
    </div>
  );
};
