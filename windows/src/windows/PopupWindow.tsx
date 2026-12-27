import React, { useEffect, useMemo, useRef, useState } from "react";
import {
  ArrowLeft,
  ArrowRight,
  BookOpen,
  Calculator,
  Check,
  ChevronUp,
  ClipboardPaste,
  Copy,
  ExternalLink,
  Globe,
  LayoutGrid,
  Maximize2,
  MoreHorizontal,
  Pin,
  RefreshCw,
  Replace,
  Search,
  Sparkles,
  Square,
  Volume2,
  X,
} from "lucide-react";
import { AiNotice } from "../components/AiNotice";
import { ExpressiveServiceIcon } from "../components/ExpressiveServiceIcon";
import { useSpeech } from "../hooks/useSpeech";
import { useStrings } from "../lib/i18n";
import { ALL_LANGUAGES, ALL_SERVICES, DEFAULT_PINNED_LANGUAGES, getLanguageMeta } from "../lib/languages";
import {
  back,
  createResumeGate,
  initialState,
  leavePanel,
  openPanel,
  rankActions,
  showResult,
  showsInput,
  shortList,
  targetLanguages,
  VISIBLE_COUNT,
  type PopupState,
  type SmartAction,
} from "../lib/popup/core";
import { countUse, loadRecentLanguages, loadUseCounts, rememberLanguage } from "../lib/popup/storage";
import { applyThemeToDocument, resolveAccentColors, rgbToHex, subscribeSystemTheme } from "../lib/themes";
import {
  addHistory,
  buildSystemPrompt,
  cancelAiStream,
  copyToClipboard,
  DEFAULT_SETTINGS,
  detectSmartContext,
  expandPopup,
  getSettings,
  hideCurrentWindow,
  lookupDictionary,
  lookupWikipedia,
  onEvent,
  openExternalUrl,
  popupLayout,
  readFromClipboard,
  replaceSelectedText,
  runAiStream,
  runJsonExtension,
  saveSettings,
  setRadialPinned,
  setRadialTyping,
  toAiError,
  translateFree,
} from "../lib/tauri";
import type {
  AiError,
  AppSettings,
  CustomPrompt,
  DictionaryResult,
  ExternalExtension,
  OpenRadialPayload,
  SmartContextDetection,
  TranslationEngine,
  TranslationLanguage,
  WritingAction,
  WritingTone,
} from "../types/rital";

const TONES_ORDER: WritingTone[] = [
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
  | { kind: "translate"; lang: TranslationLanguage; engine?: TranslationEngine }
  | { kind: "action"; action: WritingAction; tone?: WritingTone }
  | { kind: "custom"; prompt: CustomPrompt }
  | { kind: "ask"; question: string; baseText: string }
  | { kind: "followUp"; question: string; baseText: string; prevOutput: string }
  | { kind: "dictionary" | "wikipedia" | "convert" }
  | { kind: "extension"; ext: ExternalExtension };

interface RowOption {
  id: string;
  label: string;
  icon?: React.ReactNode;
  selected?: boolean;
  onClick: () => void;
}

const SHADOW_PAD = 28; // 14px around the card so drop shadow never clips
const MAX_POPUP_WIDTH = 430;

const NAVIGATION_KEYS = new Set([
  "Tab",
  "Enter",
  " ",
  "Spacebar",
  "ArrowUp",
  "ArrowDown",
  "ArrowLeft",
  "ArrowRight",
  "PageUp",
  "PageDown",
  "Home",
  "End",
  "CapsLock",
  "NumLock",
  "ScrollLock",
  "Shift",
  "Control",
  "Alt",
  "Meta",
  "ContextMenu",
]);

function tileClass(style: "normal" | "suggested" | "selected" | "quiet" | "danger", iconOnly = false): string {
  const base =
    "popup-tile-in inline-flex items-center justify-center gap-1.5 h-[32px] text-[12px] font-medium whitespace-nowrap rounded-[var(--tile-radius)] border transition cursor-pointer outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";
  const pad = iconOnly ? "px-2 min-w-[32px]" : "px-2.5";
  const tone =
    style === "selected"
      ? "bg-[rgba(var(--accent-primary-rgb),0.24)] border-[rgba(var(--accent-primary-rgb),0.65)] text-[var(--text-primary)]"
      : style === "suggested"
      ? "bg-[rgba(var(--accent-primary-rgb),0.15)] border-[rgba(var(--accent-primary-rgb),0.32)] text-[var(--text-primary)] hover:bg-[rgba(var(--accent-primary-rgb),0.23)]"
      : style === "danger"
      ? "bg-rose-500/15 border-rose-500/30 hover:bg-rose-500/25"
      : style === "quiet"
      ? "bg-transparent border-transparent text-[var(--text-secondary)] hover:bg-[var(--surface-card-hover)] hover:text-[var(--text-primary)]"
      : "bg-[var(--tile-bg)] border-[var(--tile-border)] text-[var(--text-primary)] hover:bg-[var(--tile-bg-hover)] hover:border-[var(--tile-border-hover)]";
  return `${base} ${pad} ${tone}`;
}

export const PopupWindow: React.FC = () => {
  const [settings, setSettings] = useState<AppSettings>(DEFAULT_SETTINGS);
  const [visible, setVisible] = useState(false);
  const [morphEdge, setMorphEdge] = useState<"left" | "right" | null>(null);
  // True once Rust has actually shown the window; morph-in animations wait for it.
  const [revealed, setRevealed] = useState(false);
  const [closing, setClosing] = useState(false);
  const [openKey, setOpenKey] = useState(0);
  const [popup, setPopup] = useState<PopupState>(() => initialState(false));
  const [sourceText, setSourceText] = useState("");
  const [askInput, setAskInput] = useState("");
  const [followUpInput, setFollowUpInput] = useState("");
  const [langQuery, setLangQuery] = useState("");
  const [outputText, setOutputText] = useState("");
  const [resultTitle, setResultTitle] = useState("");
  const [liveAnnouncement, setLiveAnnouncement] = useState("");
  const [lastAction, setLastAction] = useState<WritingAction | null>(null);
  const [lastTone, setLastTone] = useState<WritingTone | null>(null);
  const [lastWasTranslate, setLastWasTranslate] = useState(false);
  const [activeTargetLang, setActiveTargetLang] = useState<TranslationLanguage>("auto");
  const [activeEngine, setActiveEngine] = useState<TranslationEngine | null>(null);
  const [isStreaming, setIsStreaming] = useState(false);
  const [error, setError] = useState<AiError | null>(null);
  const [copyState, setCopyState] = useState<"idle" | "ok" | "failed">("idle");
  const [inputCopyState, setInputCopyState] = useState<"idle" | "ok">("idle");
  const [isPinned, setIsPinned] = useState(false);
  const [isDrop, setIsDrop] = useState(false);
  const [editable, setEditable] = useState<boolean | null>(null);
  const [maxBounds, setMaxBounds] = useState({ width: MAX_POPUP_WIDTH + SHADOW_PAD, height: 600 });
  const [smartCtx, setSmartCtx] = useState<SmartContextDetection | null>(null);
  const [dictResult, setDictResult] = useState<DictionaryResult | null>(null);
  const [usageVersion, setUsageVersion] = useState(0);

  const boxRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLTextAreaElement | null>(null);
  const searchRef = useRef<HTMLInputElement | null>(null);
  const sessionRef = useRef(0);
  const lastSizeRef = useRef({ w: 0, h: 0 });
  const hideTimerRef = useRef<number | null>(null);
  const activeReqId = useRef<string | null>(null);
  const streamOutputRef = useRef("");
  const runSeq = useRef(0);
  const resumeGate = useRef(createResumeGate());
  const lastRunRef = useRef<LastRun | null>(null);
  const rerunRef = useRef<() => unknown>(() => {});
  const popupRef = useRef(popup);
  const settingsRef = useRef(settings);
  const isPinnedRef = useRef(false);
  const sourceTextRef = useRef("");
  const runInputRef = useRef("");
  const resultTitleRef = useRef("");

  useEffect(() => { popupRef.current = popup; }, [popup]);
  useEffect(() => { settingsRef.current = settings; }, [settings]);
  useEffect(() => { isPinnedRef.current = isPinned; }, [isPinned]);
  useEffect(() => { sourceTextRef.current = sourceText; }, [sourceText]);
  useEffect(() => { resultTitleRef.current = resultTitle; }, [resultTitle]);

  const readAloudEnabled = settings.enabledBuiltInExtensions.includes("readAloud");
  const smartConverterEnabled = settings.enabledBuiltInExtensions.includes("smartConverter");
  const effectiveSmartCtx = smartConverterEnabled ? smartCtx : null;

  const speech = useSpeech(readAloudEnabled);
  const stopSpeechRef = useRef(speech.stop);
  stopSpeechRef.current = speech.stop;

  const t = useStrings(settings.uiLanguage);
  const tRef = useRef(t);
  tRef.current = t;
  const rtl = settings.uiLanguage === "ar";
  const colors = resolveAccentColors(settings);
  const primaryHex = rgbToHex(colors.primary);
  const secondaryHex = rgbToHex(colors.secondary);
  const accentGrad = `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})`;

  const bindAiError = (aiErr: AiError) => {
    resumeGate.current.bindError();
    setError(aiErr);
  };

  const invalidateOnTextEdit = () => {
    resumeGate.current.invalidate(() => {
      setError((cur) => (cur ? null : cur));
    });
  };

  const beginRun = () => {
    if (activeReqId.current) {
      void cancelAiStream(activeReqId.current);
      activeReqId.current = null;
    }
    stopSpeechRef.current();
    setIsStreaming(false);
    setLiveAnnouncement("");
    runSeq.current += 1;
    resumeGate.current.beginRun();
    return runSeq.current;
  };

  const clearResult = () => {
    beginRun();
    setOutputText("");
    setError(null);
    setDictResult(null);
    setCopyState("idle");
  };

  const stepBack = () => {
    const next = back(popupRef.current);
    if (!next) {
      stopSpeechRef.current();
      void setRadialTyping(false);
      void hideCurrentWindow("radial");
      return;
    }
    if (popupRef.current.result !== "none" && next.result === "none") {
      clearResult();
    }
    setPopup(next);
  };

  const stepBackRef = useRef(stepBack);
  stepBackRef.current = stepBack;

  const measureAndResize = () => {
    const session = sessionRef.current;
    const node = boxRef.current;
    if (!session || !node) return;
    const w = Math.ceil(node.offsetWidth) + SHADOW_PAD;
    const h = Math.ceil(node.offsetHeight) + SHADOW_PAD;
    if (w < 60 || h < 40) return;
    if (Math.abs(w - lastSizeRef.current.w) < 1 && Math.abs(h - lastSizeRef.current.h) < 1) return;
    lastSizeRef.current = { w, h };
    void popupLayout(session, w, h);
  };

  useEffect(() => {
    if (!visible) return;
    const node = boxRef.current;
    if (!node) return;
    let raf = requestAnimationFrame(measureAndResize);
    const observer = new ResizeObserver(() => {
      cancelAnimationFrame(raf);
      raf = requestAnimationFrame(measureAndResize);
    });
    observer.observe(node);
    return () => {
      cancelAnimationFrame(raf);
      observer.disconnect();
    };
  }, [visible, openKey, maxBounds.width, maxBounds.height]);

  useEffect(() => {
    if (showsInput(popup) || popup.panel === "ask") {
      requestAnimationFrame(() => inputRef.current?.focus());
    } else if (popup.panel === "languages" && popup.expanded) {
      requestAnimationFrame(() => searchRef.current?.focus());
    }
  }, [popup.editing, popup.asking, popup.panel, popup.expanded]);

  // Reset radialTyping if no text input is mounted (e.g. unmounted while focused)
  const hasMountedInput =
    visible &&
    (showsInput(popup) ||
      popup.panel === "ask" ||
      (popup.panel === "languages" && popup.expanded) ||
      (popup.result === "text" && popup.tools && !isStreaming && !dictResult && Boolean(outputText)) ||
      Boolean(error));

  useEffect(() => {
    if (!hasMountedInput) {
      void setRadialTyping(false);
    }
  }, [hasMountedInput]);

  const runTranslate = async (
    targetLang: TranslationLanguage,
    engineOverride?: TranslationEngine,
    textOverride?: string
  ) => {
    const text = (textOverride ?? sourceTextRef.current).trim();
    if (!text) return;
    const s = settingsRef.current;
    const engine = engineOverride ?? s.translationEngine;
    const seq = beginRun();
    runInputRef.current = text;
    lastRunRef.current = { kind: "translate", lang: targetLang, engine };
    setLastAction("translate");
    setLastTone(null);
    setLastWasTranslate(true);
    setActiveTargetLang(targetLang);
    setActiveEngine(engine);
    const title = s.customServiceTitles?.translate?.trim() || t.actions.translate;
    setResultTitle(title);
    setDictResult(null);
    setError(null);
    setOutputText("");
    setCopyState("idle");
    setPopup((cur) => showResult(cur, "text"));

    if (engine === "aiModel") {
      const reqId = crypto.randomUUID();
      activeReqId.current = reqId;
      streamOutputRef.current = "";
      setIsStreaming(true);
      try {
        await runAiStream({
          requestId: reqId,
          systemPrompt: s.customServicePrompts?.translate?.trim() || buildSystemPrompt("translate", targetLang),
          userPrompt: text,
          fast: true,
        });
      } catch (err) {
        if (activeReqId.current !== reqId) return;
        bindAiError(toAiError(err));
        setIsStreaming(false);
        activeReqId.current = null;
      }
      return;
    }

    setIsStreaming(true);
    try {
      const translated = await translateFree(text, targetLang, engine, s.libreTranslateUrl);
      if (runSeq.current !== seq) return;
      setOutputText(translated);
      setLiveAnnouncement(`${title}: ${translated.slice(0, 160)}`);
      void addHistory(title, text, translated).catch(() => {});
    } catch (err) {
      if (runSeq.current === seq) bindAiError(toAiError(err));
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const runTranslateRef = useRef(runTranslate);
  runTranslateRef.current = runTranslate;

  const runAiAction = async (action: WritingAction, tone?: WritingTone) => {
    const text = sourceTextRef.current.trim();
    if (!text) return;
    const s = settingsRef.current;
    beginRun();
    runInputRef.current = text;
    lastRunRef.current = { kind: "action", action, tone };
    setLastAction(action);
    setLastTone(tone ?? null);
    setLastWasTranslate(false);
    setActiveEngine(null);
    setResultTitle(s.customServiceTitles?.[action]?.trim() || t.actions[action]);
    setDictResult(null);
    setError(null);
    setOutputText("");
    setCopyState("idle");
    setPopup((cur) => showResult(cur, "text"));

    const reqId = crypto.randomUUID();
    activeReqId.current = reqId;
    streamOutputRef.current = "";
    setIsStreaming(true);
    try {
      await runAiStream({
        requestId: reqId,
        systemPrompt:
          s.customServicePrompts?.[action]?.trim() ||
          buildSystemPrompt(action, s.defaultTranslateTarget, tone ?? "professional"),
        userPrompt: text,
        fast: true,
      });
    } catch (err) {
      if (activeReqId.current !== reqId) return;
      bindAiError(toAiError(err));
      setIsStreaming(false);
      activeReqId.current = null;
    }
  };

  const runCustomPrompt = async (prompt: CustomPrompt) => {
    const text = sourceTextRef.current.trim();
    if (!text) return;
    beginRun();
    runInputRef.current = text;
    lastRunRef.current = { kind: "custom", prompt };
    setLastAction(null);
    setLastTone(null);
    setLastWasTranslate(false);
    setActiveEngine(null);
    setResultTitle(prompt.title);
    setDictResult(null);
    setError(null);
    setOutputText("");
    setCopyState("idle");
    setPopup((cur) => showResult(cur, "text"));

    const reqId = crypto.randomUUID();
    activeReqId.current = reqId;
    streamOutputRef.current = "";
    setIsStreaming(true);
    try {
      await runAiStream({
        requestId: reqId,
        systemPrompt: prompt.instruction,
        userPrompt: text,
        fast: true,
      });
    } catch (err) {
      if (activeReqId.current !== reqId) return;
      bindAiError(toAiError(err));
      setIsStreaming(false);
      activeReqId.current = null;
    }
  };

  const runAsk = async (
    questionRaw?: string,
    isFollowUp = false,
    prevOutputOverride?: string,
    baseTextOverride?: string
  ) => {
    const question = (questionRaw ?? (isFollowUp ? followUpInput : popup.asking ? sourceText : askInput)).trim();
    if (!question) return;
    const prevOutput = (prevOutputOverride ?? outputText).trim();
    const baseText = (baseTextOverride ?? (popup.asking ? "" : sourceTextRef.current)).trim();
    beginRun();
    runInputRef.current = baseText || question;
    lastRunRef.current = isFollowUp
      ? { kind: "followUp", question, baseText, prevOutput }
      : { kind: "ask", question, baseText };
    if (isFollowUp) setFollowUpInput("");
    setLastAction(null);
    setLastWasTranslate(false);
    setActiveEngine(null);
    setResultTitle(t.actions.ask);
    setDictResult(null);
    setError(null);
    setOutputText("");
    setCopyState("idle");
    setPopup((cur) => showResult(cur, "text"));

    const userPrompt = isFollowUp && prevOutput
      ? `${baseText ? `Original:\n${baseText}\n\n` : ""}Previous answer:\n${prevOutput}\n\nFollow-up:\n${question}`
      : baseText
      ? `Text:\n${baseText}\n\nQuestion:\n${question}`
      : question;

    const reqId = crypto.randomUUID();
    activeReqId.current = reqId;
    streamOutputRef.current = "";
    setIsStreaming(true);
    try {
      await runAiStream({
        requestId: reqId,
        systemPrompt: buildSystemPrompt("ask", settingsRef.current.defaultTranslateTarget),
        userPrompt,
        fast: true,
      });
    } catch (err) {
      if (activeReqId.current !== reqId) return;
      bindAiError(toAiError(err));
      setIsStreaming(false);
      activeReqId.current = null;
    }
  };

  const runDictionary = async () => {
    const term = sourceTextRef.current.trim().split(/\s+/)[0] || sourceTextRef.current.trim();
    if (!term) return;
    const seq = beginRun();
    runInputRef.current = term;
    lastRunRef.current = { kind: "dictionary" };
    setLastAction(null);
    setLastWasTranslate(false);
    setResultTitle(t.actions.dictionary);
    setDictResult(null);
    setError(null);
    setOutputText("");
    setPopup((cur) => showResult(cur, "text"));
    setIsStreaming(true);
    try {
      const res = await lookupDictionary(term);
      if (runSeq.current === seq) {
        setDictResult(res);
        setLiveAnnouncement(`${t.actions.dictionary}: ${res.word}`);
      }
    } catch (err) {
      if (runSeq.current === seq) bindAiError(toAiError(err));
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const runWikipedia = async () => {
    const query = sourceTextRef.current.trim();
    if (!query) return;
    const seq = beginRun();
    runInputRef.current = query;
    lastRunRef.current = { kind: "wikipedia" };
    setLastAction(null);
    setLastWasTranslate(false);
    setResultTitle(t.actions.wikipedia);
    setDictResult(null);
    setError(null);
    setOutputText("");
    setPopup((cur) => showResult(cur, "text"));
    setIsStreaming(true);
    try {
      const res = await lookupWikipedia(query);
      if (runSeq.current === seq) {
        setDictResult(res);
        setLiveAnnouncement(`${t.actions.wikipedia}: ${res.word}`);
      }
    } catch (err) {
      if (runSeq.current === seq) bindAiError(toAiError(err));
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const runExtension = async (ext: ExternalExtension) => {
    const text = sourceTextRef.current.trim();
    if (!text) return;
    if (ext.kind === "urlTemplate") {
      await openExternalUrl(ext.endpoint.replace("{text}", encodeURIComponent(text)));
      return;
    }
    const seq = beginRun();
    runInputRef.current = text;
    lastRunRef.current = { kind: "extension", ext };
    setLastAction(null);
    setLastWasTranslate(false);
    setResultTitle(ext.name);
    setDictResult(null);
    setError(null);
    setOutputText("");
    setPopup((cur) => showResult(cur, "text"));
    setIsStreaming(true);
    try {
      const res = await runJsonExtension(ext.id, text);
      if (runSeq.current === seq) {
        setOutputText(res);
        setLiveAnnouncement(`${ext.name}: ${res.slice(0, 160)}`);
      }
    } catch (err) {
      if (runSeq.current === seq) bindAiError(toAiError(err));
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const runConvert = () => {
    if (!effectiveSmartCtx) return;
    beginRun();
    runInputRef.current = sourceTextRef.current.trim();
    lastRunRef.current = { kind: "convert" };
    setResultTitle(effectiveSmartCtx.title);
    setOutputText(effectiveSmartCtx.formattedResult);
    setDictResult(null);
    setError(null);
    setLastWasTranslate(false);
    setPopup((cur) => showResult(cur, "conversion"));
    setLiveAnnouncement(`${effectiveSmartCtx.title}: ${effectiveSmartCtx.formattedResult}`);
  };

  const rerun = () => {
    const last = lastRunRef.current;
    if (!last) return;
    if (last.kind === "translate") return runTranslate(last.lang, last.engine);
    if (last.kind === "action") return runAiAction(last.action, last.tone);
    if (last.kind === "custom") return runCustomPrompt(last.prompt);
    if (last.kind === "ask") return runAsk(last.question, false, undefined, last.baseText);
    if (last.kind === "followUp") return runAsk(last.question, true, last.prevOutput, last.baseText);
    if (last.kind === "dictionary") return runDictionary();
    if (last.kind === "wikipedia") return runWikipedia();
    if (last.kind === "extension") return runExtension(last.ext);
    return runConvert();
  };
  rerunRef.current = rerun;

  useEffect(() => {
    getSettings().then((s) => {
      settingsRef.current = s;
      setSettings(s);
      applyThemeToDocument(s);
    }).catch(() => {});

    const unsubSystemTheme = subscribeSystemTheme(() => settingsRef.current);

    const subs = [
      onEvent<AppSettings>("rital://settings-updated", (s) => {
        settingsRef.current = s;
        setSettings(s);
        applyThemeToDocument(s);
      }),
      onEvent<OpenRadialPayload>("rital://open-radial", async (payload) => {
        if (hideTimerRef.current !== null) {
          window.clearTimeout(hideTimerRef.current);
          hideTimerRef.current = null;
        }
        const seq = beginRun();
        const text = payload.text || "";
        const hasText = Boolean(text.trim());
        sessionRef.current = payload.session;
        lastSizeRef.current = { w: 0, h: 0 };
        setMorphEdge(payload.edge ?? null);
        setRevealed(false);
        setClosing(false);
        setOpenKey(payload.session);
        setMaxBounds({ width: payload.maxWidth || MAX_POPUP_WIDTH + SHADOW_PAD, height: payload.maxHeight || 600 });
        setIsPinned(false);
        void setRadialPinned(false);
        void setRadialTyping(false);
        setIsDrop(Boolean(payload.isDrop));
        setEditable(payload.editable ?? null);
        sourceTextRef.current = text;
        setSourceText(text);
        setAskInput("");
        setFollowUpInput("");
        setLangQuery("");
        setOutputText("");
        setError(null);
        setDictResult(null);
        setLastAction(null);
        setLastTone(null);
        setLastWasTranslate(false);
        setActiveEngine(null);
        setActiveTargetLang(settingsRef.current.defaultTranslateTarget || "auto");
        setCopyState("idle");
        setInputCopyState("idle");
        setPopup(initialState(!hasText));

        const converterOn = settingsRef.current.enabledBuiltInExtensions.includes("smartConverter");
        setSmartCtx(converterOn ? payload.smartContext ?? null : null);
        setVisible(true);

        if (converterOn && !payload.smartContext && hasText) {
          const detected = await detectSmartContext(text, settingsRef.current.uiLanguage).catch(() => null);
          if (runSeq.current === seq) setSmartCtx(detected);
        }

        // Only send immediately on drop if the user explicitly enabled that option.
        if (payload.isDrop && settingsRef.current.translateOnDrop && hasText && runSeq.current === seq) {
          setPopup(openPanel(initialState(false), "languages"));
          void runTranslateRef.current(settingsRef.current.defaultTranslateTarget || "auto", undefined, text);
        }
      }),
      onEvent<number>("rital://popup-shown", (session) => {
        if (session === sessionRef.current) setRevealed(true);
      }),
      onEvent("rital://radial-hidden", () => {
        if (hideTimerRef.current !== null) {
          window.clearTimeout(hideTimerRef.current);
          hideTimerRef.current = null;
        }
        beginRun();
        void setRadialTyping(false);
        sessionRef.current = 0;
        lastSizeRef.current = { w: 0, h: 0 };
        const clearHiddenState = () => {
          setVisible(false);
          setClosing(false);
          setError(null);
          setOutputText("");
          setDictResult(null);
          setSmartCtx(null);
          setInputCopyState("idle");
        };
        if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
          clearHiddenState();
          return;
        }
        setClosing(true);
        hideTimerRef.current = window.setTimeout(() => {
          hideTimerRef.current = null;
          if (sessionRef.current === 0) clearHiddenState();
        }, 125);
      }),
      onEvent("rital://popup-escape", () => {
        stepBackRef.current();
      }),
      onEvent<{ requestId: string; chunk: string }>("rital://ai-chunk", ({ requestId, chunk }) => {
        if (activeReqId.current === requestId) {
          streamOutputRef.current += chunk;
          setOutputText(streamOutputRef.current);
        }
      }),
      onEvent<{ requestId: string }>("rital://ai-done", ({ requestId }) => {
        if (activeReqId.current === requestId) {
          const finalOut = streamOutputRef.current.trim();
          setIsStreaming(false);
          activeReqId.current = null;
          const title = resultTitleRef.current || "AI";
          if (finalOut) {
            setLiveAnnouncement(`${title}: ${finalOut.slice(0, 160)}`);
            void addHistory(title, runInputRef.current || sourceTextRef.current, finalOut);
          } else {
            setLiveAnnouncement(tRef.current.common.resultReady);
          }
        }
      }),
      onEvent<{ requestId: string; error: AiError }>("rital://ai-error", ({ requestId, error: aiErr }) => {
        if (activeReqId.current === requestId) {
          bindAiError(aiErr);
          setIsStreaming(false);
          activeReqId.current = null;
        }
      }),
    ];

    const onKey = (e: KeyboardEvent) => {
      if (e.isComposing) return;
      if (e.key === "Escape") {
        e.preventDefault();
        stepBackRef.current();
        return;
      }
      if (NAVIGATION_KEYS.has(e.key) || /^F\d{1,2}$/.test(e.key)) return;
      const tag = (document.activeElement?.tagName || "").toLowerCase();
      if (tag === "input" || tag === "textarea" || tag === "select") return;
      if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey) return;
      stopSpeechRef.current();
      void hideCurrentWindow("radial");
    };
    window.addEventListener("keydown", onKey);
    return () => {
      if (hideTimerRef.current !== null) {
        window.clearTimeout(hideTimerRef.current);
        hideTimerRef.current = null;
      }
      unsubSystemTheme();
      window.removeEventListener("keydown", onKey);
      subs.forEach((p) => p.then((fn) => fn()));
    };
  }, []);

  const prepareResume = () =>
    resumeGate.current.prepareResume(
      () => rerunRef.current(),
      () => setError((cur) => (cur ? null : cur))
    );

  const agreeToFreeSource = async () => {
    const resume = prepareResume();
    const updated = { ...settingsRef.current, freeSourceConsent: true };
    try {
      await saveSettings(updated);
      settingsRef.current = updated;
      setSettings(updated);
      resume();
    } catch (err) {
      bindAiError(toAiError(err));
    }
  };

  const switchEngine = async (engine: TranslationEngine) => {
    const updated = { ...settingsRef.current, translationEngine: engine };
    settingsRef.current = updated;
    setSettings(updated);
    await saveSettings(updated);
    await runTranslate(activeTargetLang, engine);
  };

  const spokenText = useMemo(() => {
    if (dictResult) {
      return (
        dictResult.word ||
        dictResult.summaryText ||
        dictResult.entries.flatMap((e) => e.definitions).join(". ")
      );
    }
    return outputText || sourceText;
  }, [dictResult, outputText, sourceText]);

  const copyableText = useMemo(() => {
    if (popup.result === "conversion") return effectiveSmartCtx?.formattedResult ?? "";
    if (dictResult) {
      return (
        dictResult.summaryText ||
        [
          dictResult.word,
          ...dictResult.entries.flatMap((e) => [e.partOfSpeech, ...e.definitions.map((d) => `• ${d}`)]),
        ].join("\n")
      );
    }
    return outputText;
  }, [popup.result, effectiveSmartCtx, dictResult, outputText]);

  const handleCopy = async () => {
    if (!copyableText) return;
    const ok = await copyToClipboard(copyableText).then(() => true, () => false);
    setCopyState(ok ? "ok" : "failed");
    setTimeout(() => setCopyState("idle"), 1500);
  };

  const handleCopyInput = async () => {
    const text = sourceTextRef.current.trim();
    if (!text) return;
    const ok = await copyToClipboard(text).then(() => true, () => false);
    if (!ok) return;
    setInputCopyState("ok");
    setTimeout(() => setInputCopyState("idle"), 1400);
  };

  const handleExpand = async () => {
    stopSpeechRef.current();
    await expandPopup({
      text: sourceText,
      outputText: copyableText || undefined,
      lastWasTranslate,
      targetLang: activeTargetLang,
      actionTitle: resultTitle || undefined,
    });
  };

  const handleTranslateOutput = () => {
    const text = copyableText.trim();
    if (!text || isStreaming) return;
    const s = settingsRef.current;
    const smartTarget =
      targetLanguages({
        text,
        defaultTarget: s.defaultTranslateTarget,
        recent: loadRecentLanguages(),
        pinned: s.pinnedTranslationLanguages?.length
          ? s.pinnedTranslationLanguages
          : DEFAULT_PINNED_LANGUAGES,
        all: ALL_LANGUAGES.map((l) => ({ id: l.id, iso: l.iso })),
      })[0] ?? "auto";
    invalidateOnTextEdit();
    sourceTextRef.current = text;
    setSourceText(text);
    setLangQuery("");
    setDictResult(null);
    setPopup((cur) => openPanel(cur, "languages"));
    trackUse("translate");
    void runTranslate(smartTarget, undefined, text);
  };

  const handlePaste = async () => {
    const clip = await readFromClipboard().catch(() => "");
    if (clip.trim()) {
      invalidateOnTextEdit();
      sourceTextRef.current = clip;
      setSourceText(clip);
      if (smartConverterEnabled) {
        const seq = runSeq.current;
        const detected = await detectSmartContext(clip, settingsRef.current.uiLanguage).catch(() => null);
        if (runSeq.current === seq) setSmartCtx(detected);
      }
    }
  };

  const trackUse = (id: string) => {
    countUse(id);
    setUsageVersion((v) => v + 1);
  };

  const orderedEnabledServices = useMemo(() => {
    const base = settings.serviceOrder?.length ? settings.serviceOrder : ALL_SERVICES;
    const disabled = new Set(settings.disabledServices ?? []);
    const active = base.filter((a) => !disabled.has(a));
    return active.length > 0 ? active : ALL_SERVICES;
  }, [settings.serviceOrder, settings.disabledServices]);

  const useCounts = useMemo(() => loadUseCounts(), [usageVersion, visible]);

  const hasText = Boolean(sourceText.trim());
  const inputShown = showsInput(popup);
  const isEmptyCompact = !hasText && inputShown && popup.result === "none" && !popup.asking && !isDrop;
  const wide =
    inputShown ||
    popup.result !== "none" ||
    popup.expanded ||
    popup.panel === "ask" ||
    (isDrop && !hasText);
  const maxCardWidth = Math.max(180, Math.min(MAX_POPUP_WIDTH, maxBounds.width - SHADOW_PAD));
  const focusRing = "outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";

  const renderHeaderControls = () => (
    <div className="flex items-center gap-0.5 shrink-0">
      <button
        type="button"
        onClick={() => void handleExpand()}
        aria-label={t.common.expandPanel}
        title={t.common.expandPanel}
        className={`w-[26px] h-[26px] min-w-[26px] min-h-[26px] rounded-md flex items-center justify-center border-0 bg-transparent text-[var(--text-muted)] hover:text-[var(--text-primary)] cursor-pointer ${focusRing}`}
      >
        <LayoutGrid size={13} />
      </button>
      <button
        type="button"
        onClick={() => {
          const next = !isPinned;
          setIsPinned(next);
          void setRadialPinned(next);
        }}
        aria-label={isPinned ? t.common.unpin : t.common.pin}
        aria-pressed={isPinned}
        title={isPinned ? t.common.unpin : t.common.pin}
        className={`w-[26px] h-[26px] min-w-[26px] min-h-[26px] rounded-md flex items-center justify-center border-0 bg-transparent cursor-pointer ${focusRing} ${
          isPinned ? "" : "text-[var(--text-muted)] hover:text-[var(--text-primary)]"
        }`}
        style={isPinned ? { color: "var(--accent-text)" } : undefined}
      >
        <Pin size={13} />
      </button>
      <button
        type="button"
        onClick={() => {
          stopSpeechRef.current();
          void hideCurrentWindow("radial");
        }}
        aria-label={t.common.close}
        title={t.common.close}
        className={`w-[26px] h-[26px] min-w-[26px] min-h-[26px] rounded-md flex items-center justify-center border-0 bg-transparent text-[var(--text-muted)] hover:text-[var(--text-primary)] cursor-pointer ${focusRing}`}
      >
        <X size={14} />
      </button>
    </div>
  );

  const renderBackTile = (onClick: () => void) => (
    <button
      type="button"
      className={tileClass("quiet", true)}
      style={{ ["--i" as string]: 0 }}
      aria-label={t.common.back}
      title={t.common.back}
      onClick={onClick}
    >
      {rtl ? <ArrowRight size={14} /> : <ArrowLeft size={14} />}
    </button>
  );

  const renderOptionRow = (all: RowOption[], best: RowOption[]) => {
    const shown = popup.expanded ? all : best;
    const hasSelected = shown.some((o) => o.selected);
    return (
      <div className="flex flex-wrap items-center gap-[var(--popup-space)]" key={`${popup.panel}-${popup.expanded}`}>
        {popup.panel !== "actions" && renderBackTile(() => setPopup((cur) => leavePanel(cur)))}
        {shown.map((opt, idx) => (
          <button
            key={opt.id}
            type="button"
            className={tileClass(opt.selected ? "selected" : idx === 0 && !hasSelected ? "suggested" : "normal")}
            style={{ ["--i" as string]: idx }}
            aria-pressed={opt.selected}
            onClick={opt.onClick}
          >
            {opt.icon}
            <span>{opt.label}</span>
          </button>
        ))}
        {(all.length > best.length || popup.expanded) && (
          <button
            type="button"
            className={tileClass("quiet", !popup.expanded && popup.panel !== "actions")}
            style={{ ["--i" as string]: shown.length }}
            aria-label={popup.expanded ? t.actions.less : t.actions.more}
            aria-expanded={popup.expanded}
            title={popup.expanded ? t.actions.less : t.actions.more}
            onClick={() => setPopup((cur) => ({ ...cur, expanded: !cur.expanded }))}
          >
            {popup.expanded ? <ChevronUp size={14} /> : <MoreHorizontal size={14} />}
            {(popup.expanded || popup.panel === "actions") && (
              <span>{popup.expanded ? t.actions.less : t.actions.more}</span>
            )}
          </button>
        )}
      </div>
    );
  };

  const renderActionsRow = () => {
    const ranked = rankActions({
      text: sourceText,
      uiLanguage: settings.uiLanguage,
      enabled: orderedEnabledServices,
      isEditable: editable === true,
      hasConversion: Boolean(effectiveSmartCtx),
      useCounts,
    });
    const pick = (item: SmartAction) => {
      if (item === "convert") {
        trackUse("convert");
        runConvert();
      } else if (item === "translate") {
        setPopup((cur) => openPanel(cur, "languages"));
      } else if (item === "toneChange") {
        setPopup((cur) => openPanel(cur, "tones"));
      } else {
        trackUse(item);
        void runAiAction(item);
      }
    };
    const coreOptions: RowOption[] = ranked.map((item) =>
      item === "convert"
        ? {
            id: "convert",
            label: t.actions.convert,
            icon: <Calculator size={13} />,
            selected: popup.result === "conversion",
            onClick: () => pick(item),
          }
        : {
            id: item,
            label: settings.customServiceTitles?.[item]?.trim() || t.actions[item],
            icon: <ExpressiveServiceIcon id={item} size={13} />,
            selected: popup.result === "text" && lastAction === item,
            onClick: () => pick(item),
          }
    );
    const extras: RowOption[] = [
      {
        id: "ask",
        label: t.actions.ask,
        icon: <Sparkles size={13} />,
        onClick: () => setPopup((cur) => openPanel(cur, "ask")),
      },
      ...(settings.customPrompts ?? []).map((cp) => ({
        id: `cp-${cp.id}`,
        label: cp.title,
        icon: <Sparkles size={12} />,
        onClick: () => void runCustomPrompt(cp),
      })),
    ];
    if (settings.enabledBuiltInExtensions.includes("dictionary")) {
      extras.push({
        id: "dictionary",
        label: t.actions.dictionary,
        icon: <BookOpen size={13} />,
        onClick: () => void runDictionary(),
      });
    }
    if (settings.enabledBuiltInExtensions.includes("wikipedia")) {
      extras.push({
        id: "wikipedia",
        label: t.actions.wikipedia,
        icon: <Globe size={13} />,
        onClick: () => void runWikipedia(),
      });
    }
    if (settings.enabledBuiltInExtensions.includes("webSearch")) {
      extras.push({
        id: "webSearch",
        label: t.actions.webSearch,
        icon: <Search size={13} />,
        onClick: () =>
          void openExternalUrl(`https://www.google.com/search?q=${encodeURIComponent(sourceTextRef.current.trim())}`),
      });
    }
    for (const ext of settings.externalExtensions ?? []) {
      if (!ext.isEnabled) continue;
      extras.push({
        id: `ext-${ext.id}`,
        label: ext.name,
        icon: <ExternalLink size={12} />,
        onClick: () => void runExtension(ext),
      });
    }
    const copyOption: RowOption = {
      id: "copyInput",
      label: inputCopyState === "ok" ? t.common.copied : t.common.copy,
      icon: inputCopyState === "ok" ? <Check size={13} /> : <Copy size={13} />,
      onClick: () => void handleCopyInput(),
    };
    const bestOptions = coreOptions.slice(0, VISIBLE_COUNT);
    const tBestIdx = bestOptions.findIndex((o) => o.id === "translate");
    if (tBestIdx >= 0) bestOptions.splice(tBestIdx + 1, 0, copyOption);
    else bestOptions.push(copyOption);
    const allCore = [...coreOptions];
    const tAllIdx = allCore.findIndex((o) => o.id === "translate");
    if (tAllIdx >= 0) allCore.splice(tAllIdx + 1, 0, copyOption);
    else allCore.push(copyOption);
    return renderOptionRow([...allCore, ...extras], bestOptions);
  };

  const renderLanguagesRow = () => {
    const languages = targetLanguages({
      text: sourceText,
      defaultTarget: settings.defaultTranslateTarget,
      recent: loadRecentLanguages(),
      pinned: settings.pinnedTranslationLanguages?.length
        ? settings.pinnedTranslationLanguages
        : DEFAULT_PINNED_LANGUAGES,
      all: ALL_LANGUAGES.map((l) => ({ id: l.id, iso: l.iso })),
    });
    const selected: TranslationLanguage | null =
      popup.result === "text" && lastWasTranslate && activeTargetLang !== "auto" ? activeTargetLang : null;
    const q = langQuery.trim().toLowerCase();
    const filtered = popup.expanded && q
      ? languages.filter((id) => {
          const m = getLanguageMeta(id);
          return (
            m.ar.toLowerCase().includes(q) ||
            m.en.toLowerCase().includes(q) ||
            m.native.toLowerCase().includes(q) ||
            m.iso.toLowerCase().includes(q)
          );
        })
      : languages;
    const toOpt = (id: TranslationLanguage): RowOption => {
      const m = getLanguageMeta(id);
      return {
        id,
        label: rtl ? m.ar : m.en,
        icon: <span className="text-[12px] leading-none">{m.flag}</span>,
        selected: id === selected,
        onClick: () => {
          trackUse("translate");
          rememberLanguage(id);
          setLangQuery("");
          void runTranslate(id);
        },
      };
    };
    return (
      <div className="space-y-[var(--popup-space)]">
        {popup.expanded && (
          <div className="flex items-center gap-1.5 px-2.5 h-[32px] rounded-[var(--tile-radius)] bg-[var(--tile-bg)] border border-[var(--tile-border)]">
            <Search size={13} className="text-[var(--text-muted)] shrink-0" />
            <input
              ref={searchRef}
              value={langQuery}
              onChange={(e) => setLangQuery(e.target.value)}
              onFocus={() => void setRadialTyping(true)}
              onBlur={() => void setRadialTyping(false)}
              onKeyDown={(e) => {
                if (e.key === "Enter" && filtered[0]) toOpt(filtered[0]).onClick();
              }}
              placeholder={t.common.searchLanguages}
              aria-label={t.common.searchLanguages}
              className="w-full bg-transparent border-0 outline-none text-[12px] text-[var(--text-primary)] placeholder:text-[var(--text-muted)]"
            />
          </div>
        )}
        {renderOptionRow(filtered.map(toOpt), shortList(languages, selected).map(toOpt))}
        {popup.expanded && filtered.length === 0 && (
          <div className="text-[11px] text-[var(--text-muted)] px-1">{t.common.noResults}</div>
        )}
      </div>
    );
  };

  const renderTonesRow = () => {
    const selected: WritingTone | null = popup.result === "text" && lastAction === "toneChange" ? lastTone : null;
    const toOpt = (tone: WritingTone): RowOption => ({
      id: tone,
      label: t.tones[tone],
      selected: tone === selected,
      onClick: () => {
        trackUse("toneChange");
        void runAiAction("toneChange", tone);
      },
    });
    return renderOptionRow(TONES_ORDER.map(toOpt), shortList(TONES_ORDER, selected).map(toOpt));
  };

  const renderEnginesRow = () => {
    const engines = settings.enabledTranslationEngines?.length
      ? settings.enabledTranslationEngines
      : (["googleDirect", "myMemory", "aiModel"] as TranslationEngine[]);
    const selected = activeEngine ?? settings.translationEngine;
    const toOpt = (engine: TranslationEngine): RowOption => ({
      id: engine,
      label: t.engines[engine],
      selected: engine === selected,
      onClick: () => void switchEngine(engine),
    });
    return renderOptionRow(engines.map(toOpt), shortList(engines, selected).map(toOpt));
  };

  const renderSmartCard = () => {
    if (!effectiveSmartCtx) return null;
    const kind = effectiveSmartCtx.kind;
    return (
      <div className="rounded-[var(--card-radius)] p-2.5 bg-[var(--surface-card)] border border-[var(--surface-border)] space-y-1.5">
        {kind.type === "hexColor" ? (
          <div className="flex items-center gap-3">
            <div
              className="w-11 h-11 rounded-[10px] border border-white/25 shrink-0"
              style={{ backgroundColor: kind.hex }}
            />
            <div className="space-y-0.5 text-[11px] font-mono selectable" dir="ltr">
              <div className="font-bold text-[13px]">{kind.hex}</div>
              <div className="text-[var(--text-secondary)]">{effectiveSmartCtx.subtitle}</div>
              <div className="text-[var(--text-muted)]">{kind.hslText}</div>
            </div>
          </div>
        ) : kind.type === "currency" ? (
          <div className="space-y-1.5" dir="ltr">
            <div className="text-[12.5px] font-bold">{kind.sourceFormatted}</div>
            <div className="grid grid-cols-2 gap-1.5">
              {kind.conversions.map((c) => (
                <div
                  key={c.code}
                  className="px-2 py-1 rounded-lg bg-[var(--tile-bg)] text-[11.5px] font-semibold tabular-nums selectable"
                >
                  {c.formatted}
                </div>
              ))}
            </div>
          </div>
        ) : kind.type === "unitConversion" ? (
          <div className="flex items-center gap-2 text-[13px]" dir="ltr">
            <span className="text-[var(--text-secondary)]">{kind.sourceFormatted}</span>
            <span style={{ color: "var(--accent-text)" }}>→</span>
            <span className="font-bold selectable">{kind.targetFormatted}</span>
          </div>
        ) : kind.type === "mathResult" ? (
          <div dir="ltr">
            <div className="text-[11px] font-mono text-[var(--text-secondary)]">{kind.expression}</div>
            <div className="text-[17px] font-bold tabular-nums selectable">= {kind.result}</div>
          </div>
        ) : (
          <pre
            dir="ltr"
            className="m-0 max-h-[120px] overflow-auto text-[11px] font-mono selectable whitespace-pre-wrap"
          >
            {kind.pretty}
          </pre>
        )}
      </div>
    );
  };

  if (!visible) return null;

  const previewLine = sourceText.trim().slice(0, 300).replace(/\s+/g, " ");
  const canReplace = editable !== false && !error && !dictResult && Boolean(outputText.trim());
  const canRegenerate =
    lastRunRef.current !== null &&
    lastRunRef.current.kind !== "dictionary" &&
    lastRunRef.current.kind !== "wikipedia";
  const safeExternalUrl =
    dictResult?.externalUrl && /^https?:\/\//i.test(dictResult.externalUrl.trim())
      ? dictResult.externalUrl.trim()
      : null;

  const morphClass = closing
    ? morphEdge === "right"
      ? "popup-morph-out-right"
      : morphEdge === "left"
      ? "popup-morph-out-left"
      : "popup-morph-out-center"
    : !revealed
    ? "popup-morph-pending"
    : morphEdge === "right"
    ? "popup-morph-in-right"
    : morphEdge === "left"
    ? "popup-morph-in-left"
    : "popup-morph-in-center";

  return (
    <div
      dir={rtl ? "rtl" : "ltr"}
      className="w-full h-full flex items-start justify-start p-[14px] bg-transparent overflow-hidden"
    >
      {/* Screen reader announces only finished results (never streaming deltas) */}
      <div className="sr-only" aria-live="polite" aria-atomic="true">
        {liveAnnouncement}
      </div>

      <div
        key={openKey}
        ref={boxRef}
        className={`popup-surface ${morphClass} shrink-0 flex flex-col gap-[var(--popup-space)]`}
        style={{
          width: isEmptyCompact
            ? `${Math.min(356, maxCardWidth)}px`
            : wide
            ? `${maxCardWidth}px`
            : "max-content",
          minWidth: "200px",
          maxWidth: `${maxCardWidth}px`,
        }}
      >
        {/* Header: 1-line clickable text preview, menu, pin & close (>=26px targets) */}
        {!isEmptyCompact && (
          <div className="flex items-center gap-1 min-h-[26px] w-full">
            {hasText && !inputShown ? (
              <button
                type="button"
                onClick={() => setPopup((cur) => ({ ...cur, editing: true }))}
                title={t.common.edit}
                aria-label={t.common.edit}
                className={`flex-1 min-w-0 text-start text-[11.5px] text-[var(--text-secondary)] hover:text-[var(--text-primary)] truncate bg-transparent border-0 px-1 py-0.5 cursor-pointer rounded ${focusRing}`}
                dir="auto"
              >
                {previewLine}
              </button>
            ) : (
              <div className="flex-1" />
            )}
            {renderHeaderControls()}
          </div>
        )}

        {/* Empty drop hint */}
        {isDrop && !hasText && (
          <div className="text-[11px] text-[var(--text-secondary)] px-1">{t.common.noTextAtDrop}</div>
        )}

        {/* Input / edit field */}
        {inputShown && (
          <textarea
            ref={inputRef}
            rows={popup.editing ? 2 : 1}
            dir="auto"
            value={sourceText}
            onChange={(e) => {
              const val = e.target.value;
              invalidateOnTextEdit();
              sourceTextRef.current = val;
              setSourceText(val);
            }}
            onFocus={() => void setRadialTyping(true)}
            onBlur={() => void setRadialTyping(false)}
            onKeyDown={(e) => {
              if (e.key === "Enter" && !e.shiftKey && popup.asking) {
                e.preventDefault();
                void runAsk(sourceText, false);
              }
            }}
            placeholder={popup.asking && !popup.editing ? t.common.askQuestion : t.common.inputPlaceholder}
            aria-label={popup.asking && !popup.editing ? t.common.askQuestion : t.common.inputPlaceholder}
            className="w-full resize-none rounded-[var(--tile-radius)] px-2.5 py-1.5 text-[12.5px] leading-snug bg-[var(--tile-bg)] border border-[var(--tile-border)] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] outline-none focus:border-[var(--accent-primary)] focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]"
          />
        )}

        {/* Single action row */}
        {popup.asking ? (
          <div className="flex items-center gap-[var(--popup-space)]">
            {renderBackTile(stepBack)}
            {popup.result === "none" && (
              <button
                type="button"
                className={tileClass("suggested")}
                onClick={() => void runAsk(sourceText, false)}
              >
                <Sparkles size={13} />
                <span>{t.actions.ask}</span>
              </button>
            )}
          </div>
        ) : !hasText ? (
          <div className="flex items-center gap-[var(--popup-space)]">
            <button type="button" className={tileClass("suggested")} onClick={() => void handlePaste()}>
              <ClipboardPaste size={13} />
              <span>{t.common.paste}</span>
            </button>
            <button
              type="button"
              className={tileClass("normal")}
              style={{ ["--i" as string]: 1 }}
              onClick={() => setPopup((cur) => ({ ...cur, hasInput: true, asking: true, expanded: false }))}
            >
              <Sparkles size={13} />
              <span>{t.actions.ask}</span>
            </button>
            {isEmptyCompact && <div className="ms-auto">{renderHeaderControls()}</div>}
          </div>
        ) : popup.panel === "actions" ? (
          renderActionsRow()
        ) : popup.panel === "languages" ? (
          renderLanguagesRow()
        ) : popup.panel === "tones" ? (
          renderTonesRow()
        ) : popup.panel === "engines" ? (
          renderEnginesRow()
        ) : (
          <div className="flex items-center gap-[var(--popup-space)]">
            {renderBackTile(() => setPopup((cur) => leavePanel(cur)))}
            <textarea
              ref={inputRef}
              rows={1}
              dir="auto"
              value={askInput}
              onChange={(e) => {
                invalidateOnTextEdit();
                setAskInput(e.target.value);
              }}
              onFocus={() => void setRadialTyping(true)}
              onBlur={() => void setRadialTyping(false)}
              onKeyDown={(e) => {
                if (e.key === "Enter" && !e.shiftKey) {
                  e.preventDefault();
                  void runAsk(askInput, false);
                }
              }}
              placeholder={t.common.askAboutText}
              aria-label={t.common.askAboutText}
              className="flex-1 resize-none rounded-[var(--tile-radius)] px-2.5 py-1.5 text-[12.5px] bg-[var(--tile-bg)] border border-[var(--tile-border)] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] outline-none focus:border-[var(--accent-primary)] focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]"
            />
          </div>
        )}

        {/* Result below the row */}
        {popup.result === "conversion" && effectiveSmartCtx && (
          <div className="space-y-[var(--popup-space)]">
            {renderSmartCard()}
            <div className="flex items-center gap-[var(--popup-space)]">
              <button type="button" className={tileClass("suggested")} onClick={() => void handleCopy()}>
                {copyState === "ok" ? (
                  <Check size={13} style={{ color: "var(--status-success)" }} />
                ) : (
                  <Copy size={13} />
                )}
                <span>{copyState === "ok" ? t.common.copied : copyState === "failed" ? t.ai.copyFailed : t.common.copy}</span>
              </button>
              <button
                type="button"
                className={tileClass("normal", true)}
                aria-label={t.common.expandPanel}
                title={t.common.expandPanel}
                onClick={() => void handleExpand()}
              >
                <Maximize2 size={13} />
              </button>
            </div>
          </div>
        )}

        {popup.result === "text" && (
          <div className="space-y-[var(--popup-space)] border-t border-[var(--surface-border)] pt-2">
            {dictResult ? (
              <div className="max-h-[240px] overflow-y-auto rounded-[var(--card-radius)] p-2.5 bg-[var(--surface-card)] border border-[var(--surface-border)] space-y-2 text-[12px]">
                <div className="flex items-center justify-between gap-2">
                  <span className="font-bold text-[14px] selectable" dir="auto">{dictResult.word}</span>
                  <span className="text-[10px] px-2 py-0.5 rounded-full bg-[var(--tile-bg)] text-[var(--text-secondary)]">
                    {dictResult.sourceName}
                  </span>
                </div>
                {dictResult.phonetic && (
                  <div className="text-[11px] text-[var(--text-muted)]">{dictResult.phonetic}</div>
                )}
                {dictResult.summaryText && (
                  <div dir="auto" className="leading-relaxed selectable">{dictResult.summaryText}</div>
                )}
                {dictResult.entries.map((entry, idx) => (
                  <div key={idx} className="space-y-1 pt-1 border-t border-[var(--surface-border)]">
                    {entry.partOfSpeech && (
                      <div className="text-[10px] font-bold uppercase" style={{ color: "var(--accent-text)" }}>
                        {entry.partOfSpeech}
                      </div>
                    )}
                    {entry.definitions.map((def, di) => (
                      <div key={di} dir="auto" className="leading-relaxed selectable">
                        {di + 1}. {def}
                      </div>
                    ))}
                    {entry.synonyms.length > 0 && (
                      <div className="flex flex-wrap gap-1 pt-0.5">
                        <span className="text-[10px] text-[var(--text-muted)]">{t.common.synonyms}:</span>
                        {entry.synonyms.slice(0, 6).map((syn) => (
                          <span key={syn} className="text-[10px] px-1.5 py-0.5 rounded-full bg-[var(--tile-bg)]">
                            {syn}
                          </span>
                        ))}
                      </div>
                    )}
                  </div>
                ))}
              </div>
            ) : outputText ? (
              <div
                dir="auto"
                className="max-h-[240px] overflow-y-auto px-1.5 py-1 text-[13.5px] leading-relaxed whitespace-pre-wrap break-words selectable"
              >
                {outputText}
              </div>
            ) : isStreaming ? (
              <div className="flex items-center gap-2 px-1 py-1 text-[12px] text-[var(--text-secondary)]">
                <span className="w-3.5 h-3.5 rounded-full border-2 border-[var(--accent-primary)] border-t-transparent animate-spin motion-reduce:animate-none" />
                <span>{lastWasTranslate ? t.common.translating : t.common.processing}</span>
              </div>
            ) : null}

            {error && (
              <div className="max-h-[160px] overflow-y-auto">
                <AiNotice
                  error={error}
                  lang={settings.uiLanguage}
                  accent={accentGrad}
                  onAgree={() => void agreeToFreeSource()}
                  prepareResume={prepareResume}
                  onWaitingChange={(waiting) => void setRadialPinned(waiting || isPinnedRef.current)}
                  onTypingChange={(typing) => void setRadialTyping(typing)}
                />
              </div>
            )}

            {/* Primary result actions */}
            <div className="flex flex-wrap items-center gap-[var(--popup-space)]">
              {isStreaming ? (
                <button
                  type="button"
                  className={tileClass("danger")}
                  style={{ color: "var(--status-danger)" }}
                  onClick={beginRun}
                >
                  <Square size={11} />
                  <span>{t.common.stop}</span>
                </button>
              ) : (
                <>
                  {copyableText && (
                    <button type="button" className={tileClass("suggested")} onClick={() => void handleCopy()}>
                      {copyState === "ok" ? (
                        <Check size={13} style={{ color: "var(--status-success)" }} />
                      ) : (
                        <Copy size={13} />
                      )}
                      <span>
                        {copyState === "ok" ? t.common.copied : copyState === "failed" ? t.ai.copyFailed : t.common.copy}
                      </span>
                    </button>
                  )}
                  {copyableText && !lastWasTranslate && (
                    <button type="button" className={tileClass("normal")} onClick={handleTranslateOutput}>
                      <ExpressiveServiceIcon id="translate" size={13} />
                      <span>{t.actions.translate}</span>
                    </button>
                  )}
                  {canReplace && (
                    <button
                      type="button"
                      className={tileClass("normal")}
                      onClick={() => void replaceSelectedText(outputText).catch((err) => bindAiError(toAiError(err)))}
                    >
                      <Replace size={13} />
                      <span>{t.common.replace}</span>
                    </button>
                  )}
                  {copyableText && (
                    <button
                      type="button"
                      className={tileClass("normal", true)}
                      aria-label={t.common.expandPanel}
                      title={t.common.expandPanel}
                      onClick={() => void handleExpand()}
                    >
                      <Maximize2 size={13} />
                    </button>
                  )}
                  {error && canRegenerate && (
                    <button type="button" className={tileClass("normal")} onClick={() => void rerun()}>
                      <RefreshCw size={13} />
                      <span>{t.common.regenerate}</span>
                    </button>
                  )}
                  <button
                    type="button"
                    className={tileClass(popup.tools ? "selected" : "quiet", true)}
                    aria-label={popup.tools ? t.actions.less : t.actions.more}
                    aria-pressed={popup.tools}
                    title={popup.tools ? t.actions.less : t.actions.more}
                    onClick={() => setPopup((cur) => ({ ...cur, tools: !cur.tools }))}
                  >
                    <MoreHorizontal size={14} />
                  </button>
                </>
              )}
            </div>

            {/* Extra tools behind "…" */}
            {popup.tools && !isStreaming && (
              <div className="space-y-[var(--popup-space)]">
                <div className="flex flex-wrap items-center gap-[var(--popup-space)]">
                  {lastWasTranslate && (
                    <button
                      type="button"
                      className={tileClass("normal")}
                      onClick={() => setPopup((cur) => openPanel(cur, "engines"))}
                    >
                      <Globe size={13} />
                      <span>{t.engines[activeEngine ?? settings.translationEngine]}</span>
                    </button>
                  )}
                  {canRegenerate && !error && (
                    <button type="button" className={tileClass("normal")} onClick={() => void rerun()}>
                      <RefreshCw size={13} />
                      <span>{t.common.regenerate}</span>
                    </button>
                  )}
                  {readAloudEnabled && (
                    <button type="button" className={tileClass("normal")} onClick={() => speech.toggle(spokenText)}>
                      <Volume2 size={13} />
                      <span>{speech.isSpeaking ? t.common.stopSpeaking : t.common.speak}</span>
                    </button>
                  )}
                  {settings.enabledBuiltInExtensions.includes("wikipedia") &&
                    lastRunRef.current?.kind === "dictionary" && (
                      <button type="button" className={tileClass("normal")} onClick={() => void runWikipedia()}>
                        <Globe size={13} />
                        <span>{t.actions.wikipedia}</span>
                      </button>
                    )}
                  {safeExternalUrl && (
                    <button
                      type="button"
                      className={tileClass("normal")}
                      onClick={() => void openExternalUrl(safeExternalUrl)}
                    >
                      <ExternalLink size={13} />
                      <span>{t.common.openInBrowser}</span>
                    </button>
                  )}
                </div>
                {!dictResult && outputText && (
                  <textarea
                    rows={1}
                    dir="auto"
                    value={followUpInput}
                    onChange={(e) => {
                      invalidateOnTextEdit();
                      setFollowUpInput(e.target.value);
                    }}
                    onFocus={() => void setRadialTyping(true)}
                    onBlur={() => void setRadialTyping(false)}
                    onKeyDown={(e) => {
                      if (e.key === "Enter" && !e.shiftKey) {
                        e.preventDefault();
                        void runAsk(followUpInput, true);
                      }
                    }}
                    placeholder={t.common.followUpPlaceholder}
                    aria-label={t.common.followUpPlaceholder}
                    className="w-full resize-none rounded-[var(--tile-radius)] px-2.5 py-1.5 text-[12px] bg-[var(--tile-bg)] border border-[var(--tile-border)] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] outline-none focus:border-[var(--accent-primary)] focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]"
                  />
                )}
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  );
};
