import React, { useEffect, useMemo, useRef, useState } from "react";
import { AnimatePresence, motion, useAnimationControls, useReducedMotion } from "framer-motion";
import {
  ArrowLeft,
  ArrowRight,
  BookOpen,
  Calculator,
  Check,
  ChevronDown,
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
import { TranslationEngineIcon } from "../components/TranslationEngineIcon";
import { useSpeech } from "../hooks/useSpeech";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { useStrings } from "../lib/i18n";
import { ALL_LANGUAGES, ALL_SERVICES, DEFAULT_PINNED_LANGUAGES, getLanguageMeta } from "../lib/languages";
import {
  clampPopupScale,
  computeBubbleMorphFrames,
  formatClipboardPreview,
  MORPH_EXIT,
  MORPH_PRESS,
  MORPH_REDUCED,
  MORPH_SNAP,
  MORPH_SURFACE,
  morphTransition,
  resolveSmartInlinePreview,
} from "../lib/motion";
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
import { resolveAccentColors, rgbToHex } from "../lib/themes";
import {
  addHistory,
  buildSystemPrompt,
  cancelAiStream,
  copyToClipboard,
  detectSmartContext,
  expandPopup,
  getSystemReduceMotion,
  hideCurrentWindow,
  lookupDictionary,
  lookupWikipedia,
  onEvent,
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
} from "../lib/tauri";
import type {
  AiError,
  CustomPrompt,
  DictionaryResult,
  ExternalExtension,
  MorphFrom,
  OpenRadialPayload,
  RadialClosingPayload,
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

type PopupShownEvent =
  | number
  | {
      generation: number;
      morphFrom?: MorphFrom | null;
      reduceMotion?: boolean;
    };

interface RowOption {
  id: string;
  label: string;
  icon?: React.ReactNode;
  selected?: boolean;
  suggested?: boolean;
  iconOnly?: boolean;
  title?: string;
  ariaLabel?: string;
  shortcutEligible?: boolean;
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
    "relative inline-flex items-center justify-center gap-1.5 h-[32px] text-[12px] font-medium whitespace-nowrap rounded-[var(--tile-radius)] border transition-[background-color,border-color,color,opacity] duration-150 motion-reduce:transition-none cursor-pointer outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";
  const pad = iconOnly ? "px-2 min-w-[32px]" : "px-2.5";
  const tone =
    style === "selected"
      ? "bg-transparent border-transparent text-[var(--text-primary)]"
      : style === "suggested"
      ? "bg-[var(--control-bg-active)] border-[var(--control-border-active)] text-[var(--text-primary)] hover:opacity-95"
      : style === "danger"
      ? "bg-rose-500/15 border-rose-500/30 hover:bg-rose-500/25"
      : style === "quiet"
      ? "bg-transparent border-transparent text-[var(--text-secondary)] hover:bg-[var(--control-bg-hover)] hover:text-[var(--text-primary)]"
      : "bg-[var(--tile-bg)] border-[var(--tile-border)] text-[var(--text-primary)] hover:bg-[var(--tile-bg-hover)] hover:border-[var(--tile-border-hover)]";
  return `${base} ${pad} ${tone}`;
}

interface CopyIconSwapProps {
  copied: boolean;
  reducedMotion: boolean;
  size?: number;
  idleIcon?: React.ReactNode;
}

const CopyIconSwap: React.FC<CopyIconSwapProps> = ({ copied, reducedMotion, size = 13, idleIcon }) => (
  <AnimatePresence mode="popLayout" initial={false}>
    {copied ? (
      <motion.span
        key="ok"
        initial={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
        animate={reducedMotion ? { opacity: 1 } : { opacity: 1, scale: 1, filter: "blur(0px)" }}
        exit={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
        transition={morphTransition(MORPH_SNAP, reducedMotion)}
        className="inline-flex items-center justify-center"
      >
        <Check size={size} style={{ color: "var(--status-success)" }} />
      </motion.span>
    ) : (
      <motion.span
        key="idle"
        initial={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
        animate={reducedMotion ? { opacity: 1 } : { opacity: 1, scale: 1, filter: "blur(0px)" }}
        exit={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
        transition={morphTransition(MORPH_SNAP, reducedMotion)}
        className="inline-flex items-center justify-center"
      >
        {idleIcon ?? <Copy size={size} />}
      </motion.span>
    )}
  </AnimatePresence>
);

export const PopupWindow: React.FC = () => {
  const { settings, settingsRef, updateSettings } = useSyncedSettings();
  const cssReducedMotion = Boolean(useReducedMotion());
  const [sysReduceMotion, setSysReduceMotion] = useState(false);
  const [payloadReduceMotion, setPayloadReduceMotion] = useState(false);
  const effectiveReduce = cssReducedMotion || sysReduceMotion || payloadReduceMotion;

  const [visible, setVisible] = useState(false);
  const [morphEdge, setMorphEdge] = useState<"left" | "right" | null>(null);
  // True once Rust has actually shown the window; morph-in waits for it and calls popupPainted().
  const [revealed, setRevealed] = useState(false);
  const [closing, setClosing] = useState(false);
  const [openKey, setOpenKey] = useState(0);
  const [popup, setPopup] = useState<PopupState>(() => initialState(false));
  const [sourceText, setSourceText] = useState("");
  const [clipboardPreview, setClipboardPreview] = useState("");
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
  const [smartCopiedKey, setSmartCopiedKey] = useState<string | null>(null);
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
  const surfaceControls = useAnimationControls();
  const sessionRef = useRef(0);
  const lastSizeRef = useRef({ w: 0, h: 0 });
  const measuredCardRef = useRef({ w: 340, h: 64 });
  const morphFromRef = useRef<MorphFrom | null>(null);
  const paintedSentRef = useRef(false);
  const closeSentRef = useRef(false);
  const closingRef = useRef(false);
  const closingGenRef = useRef(0);
  const closeFallbackTimerRef = useRef<number | null>(null);
  const copyTimerRef = useRef<number | null>(null);
  const inputCopyTimerRef = useRef<number | null>(null);
  const smartCopyTimerRef = useRef<number | null>(null);
  const hadTypedRef = useRef(false);
  const activeReqId = useRef<string | null>(null);
  const streamOutputRef = useRef("");
  const runSeq = useRef(0);
  const resumeGate = useRef(createResumeGate());
  const lastRunRef = useRef<LastRun | null>(null);
  const rerunRef = useRef<() => unknown>(() => {});
  const popupRef = useRef(popup);
  const isPinnedRef = useRef(false);
  const sourceTextRef = useRef("");
  const runInputRef = useRef("");
  const resultTitleRef = useRef("");
  const effectiveReduceRef = useRef(effectiveReduce);
  const popupScaleRef = useRef(1);
  const quickOptionsRef = useRef<RowOption[]>([]);
  const handleCopyRef = useRef<() => Promise<void>>(async () => {});
  const handleExpandRef = useRef<() => Promise<void>>(async () => {});
  const handleReplaceRef = useRef<() => Promise<void>>(async () => {});
  const canReplaceRef = useRef(false);
  const copyableTextRef = useRef("");

  const popupScale = clampPopupScale(settings.radialPopupScale);

  useEffect(() => { popupRef.current = popup; }, [popup]);
  useEffect(() => { isPinnedRef.current = isPinned; }, [isPinned]);
  useEffect(() => { sourceTextRef.current = sourceText; }, [sourceText]);
  useEffect(() => { resultTitleRef.current = resultTitle; }, [resultTitle]);
  useEffect(() => { closingRef.current = closing; }, [closing]);
  useEffect(() => { effectiveReduceRef.current = effectiveReduce; }, [effectiveReduce]);
  useEffect(() => { popupScaleRef.current = popupScale; }, [popupScale]);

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

  const clearFeedbackTimers = () => {
    if (copyTimerRef.current !== null) {
      window.clearTimeout(copyTimerRef.current);
      copyTimerRef.current = null;
    }
    if (inputCopyTimerRef.current !== null) {
      window.clearTimeout(inputCopyTimerRef.current);
      inputCopyTimerRef.current = null;
    }
    if (smartCopyTimerRef.current !== null) {
      window.clearTimeout(smartCopyTimerRef.current);
      smartCopyTimerRef.current = null;
    }
  };

  const clearHiddenState = () => {
    clearFeedbackTimers();
    sessionRef.current = 0;
    closingRef.current = false;
    closingGenRef.current = 0;
    lastSizeRef.current = { w: 0, h: 0 };
    paintedSentRef.current = false;
    hadTypedRef.current = false;
    setVisible(false);
    setRevealed(false);
    setClosing(false);
    morphFromRef.current = null;
    setError(null);
    setOutputText("");
    setDictResult(null);
    setSmartCtx(null);
    setClipboardPreview("");
    setCopyState("idle");
    setInputCopyState("idle");
    setSmartCopiedKey(null);
  };

  const finishClose = (gen: number) => {
    if (closeSentRef.current || closingGenRef.current !== gen) return;
    closeSentRef.current = true;
    if (closeFallbackTimerRef.current !== null) {
      window.clearTimeout(closeFallbackTimerRef.current);
      closeFallbackTimerRef.current = null;
    }
    void popupClosed(gen);
    if (closingGenRef.current === gen || sessionRef.current === gen || sessionRef.current === 0) {
      clearHiddenState();
    }
  };

  const finishCloseRef = useRef(finishClose);
  finishCloseRef.current = finishClose;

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
      if (!hadTypedRef.current) {
        void setRadialTyping(false);
      }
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

  const handleInputFocus = () => {
    hadTypedRef.current = true;
    void setRadialTyping(true);
  };

  const handleInputBlur = () => {
    // Keep `radial_typing` active when moving focus from an input to a button inside the popup
    // so `hide_radial_internal` reliably restores focus to the previous foreground application.
    requestAnimationFrame(() => {
      if (!boxRef.current?.contains(document.activeElement) && !hadTypedRef.current) {
        void setRadialTyping(false);
      }
    });
  };

  const measureAndResize = () => {
    const session = sessionRef.current;
    const node = boxRef.current;
    if (!session || !node || closingRef.current) return;
    const scale = popupScaleRef.current;
    const cardW = Math.ceil(node.offsetWidth * scale);
    const cardH = Math.ceil(node.offsetHeight * scale);
    const w = cardW + SHADOW_PAD;
    const h = cardH + SHADOW_PAD;
    if (w < 60 || h < 40) return;
    measuredCardRef.current = { w: cardW, h: cardH };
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
  }, [visible, openKey, popupScale, maxBounds.width, maxBounds.height]);

  useEffect(() => {
    if (showsInput(popup) || popup.panel === "ask") {
      requestAnimationFrame(() => inputRef.current?.focus());
    } else if (popup.panel === "languages" && popup.expanded) {
      requestAnimationFrame(() => searchRef.current?.focus());
    }
  }, [popup.editing, popup.asking, popup.panel, popup.expanded]);

  const hasMountedInput =
    visible &&
    (showsInput(popup) ||
      popup.panel === "ask" ||
      (popup.panel === "languages" && popup.expanded) ||
      (popup.result === "text" && popup.tools && !isStreaming && !dictResult && Boolean(outputText)) ||
      Boolean(error));

  useEffect(() => {
    if (!visible || (!hasMountedInput && !hadTypedRef.current)) {
      void setRadialTyping(false);
    }
  }, [visible, hasMountedInput]);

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

    const userPrompt =
      isFollowUp && prevOutput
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
    void getSystemReduceMotion().then(setSysReduceMotion).catch(() => {});

    const subs = [
      onEvent<OpenRadialPayload>("rital://open-radial", async (payload) => {
        if (closeFallbackTimerRef.current !== null) {
          window.clearTimeout(closeFallbackTimerRef.current);
          closeFallbackTimerRef.current = null;
        }
        clearFeedbackTimers();
        const seq = beginRun();
        const text = payload.text || "";
        const hasText = Boolean(text.trim());
        const gen = payload.generation ?? payload.session;
        sessionRef.current = gen;
        closingRef.current = false;
        closingGenRef.current = 0;
        lastSizeRef.current = { w: 0, h: 0 };
        paintedSentRef.current = false;
        closeSentRef.current = false;
        hadTypedRef.current = false;
        setMorphEdge(payload.edge ?? null);
        morphFromRef.current = payload.morphFrom ?? null;
        setPayloadReduceMotion(Boolean(payload.reduceMotion));
        setRevealed(false);
        setClosing(false);
        setOpenKey(gen);
        setMaxBounds({ width: payload.maxWidth || MAX_POPUP_WIDTH + SHADOW_PAD, height: payload.maxHeight || 600 });
        setIsPinned(false);
        void setRadialPinned(false);
        void setRadialTyping(false);
        setIsDrop(Boolean(payload.isDrop));
        setEditable(payload.editable ?? null);
        sourceTextRef.current = text;
        setSourceText(text);
        setClipboardPreview("");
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
        setSmartCopiedKey(null);
        setPopup(initialState(!hasText));

        const converterOn = settingsRef.current.enabledBuiltInExtensions.includes("smartConverter");
        setSmartCtx(converterOn ? payload.smartContext ?? null : null);
        setVisible(true);

        if (!hasText) {
          void readFromClipboard()
            .then((clip) => {
              if (sessionRef.current === gen) {
                setClipboardPreview(formatClipboardPreview(clip, 28));
              }
            })
            .catch(() => {});
        }

        if (converterOn && !payload.smartContext && hasText) {
          const detected = await detectSmartContext(text, settingsRef.current.uiLanguage).catch(() => null);
          if (runSeq.current === seq) setSmartCtx(detected);
        }

        if (payload.isDrop && settingsRef.current.translateOnDrop && hasText && runSeq.current === seq) {
          setPopup(openPanel(initialState(false), "languages"));
          void runTranslateRef.current(settingsRef.current.defaultTranslateTarget || "auto", undefined, text);
        }
      }),
      onEvent<PopupShownEvent>("rital://popup-shown", (ev) => {
        const gen = typeof ev === "number" ? ev : ev?.generation;
        if (gen !== sessionRef.current) return;
        let activeMorph = morphFromRef.current;
        let useReduce = effectiveReduceRef.current;
        if (typeof ev === "object" && ev !== null) {
          if (ev.morphFrom !== undefined) {
            activeMorph = ev.morphFrom ?? null;
            morphFromRef.current = activeMorph;
          }
          if (typeof ev.reduceMotion === "boolean") {
            useReduce = useReduce || ev.reduceMotion;
            setPayloadReduceMotion(ev.reduceMotion);
          }
        }
        setRevealed(true);
        requestAnimationFrame(() => {
          if (sessionRef.current !== gen || closingRef.current) return;
          const node = boxRef.current;
          const scale = popupScaleRef.current;
          const cardW = node ? Math.ceil(node.offsetWidth * scale) : measuredCardRef.current.w;
          const cardH = node ? Math.ceil(node.offsetHeight * scale) : measuredCardRef.current.h;
          if (cardW >= 42 && cardH >= 32) {
            measuredCardRef.current = { w: cardW, h: cardH };
          }
          const frames =
            activeMorph && !useReduce
              ? computeBubbleMorphFrames(
                  activeMorph,
                  { left: 14, top: 14, width: measuredCardRef.current.w, height: measuredCardRef.current.h },
                  18
                )
              : null;

          if (frames) {
            surfaceControls.set({ ...frames.collapsed, scale: 1 });
          } else if (useReduce) {
            surfaceControls.set({
              opacity: 0,
              x: 0,
              y: 0,
              scale: 1,
              clipPath: "inset(0px 0px 0px 0px round 18px)",
            });
          } else {
            surfaceControls.set({
              opacity: 0,
              x: 0,
              y: 6,
              scale: 0.96,
              clipPath: "inset(0px 0px 0px 0px round 18px)",
            });
          }

          requestAnimationFrame(() => {
            if (sessionRef.current !== gen || closingRef.current) return;
            if (!paintedSentRef.current) {
              paintedSentRef.current = true;
              void popupPainted(gen);
            }
            if (frames) {
              void surfaceControls.start({ ...frames.expanded, scale: 1 }, MORPH_SURFACE);
            } else if (useReduce) {
              void surfaceControls.start({ opacity: 1 }, MORPH_REDUCED);
            } else {
              void surfaceControls.start({ opacity: 1, y: 0, scale: 1 }, MORPH_SURFACE);
            }
          });
        });
      }),
      onEvent<RadialClosingPayload>("rital://radial-closing", (ev) => {
        const gen = ev?.generation ?? sessionRef.current;
        if (gen < sessionRef.current) return;
        beginRun();
        if (!hadTypedRef.current) {
          void setRadialTyping(false);
        }
        closingRef.current = true;
        closingGenRef.current = gen;
        sessionRef.current = gen;
        closeSentRef.current = false;
        const useReduce = Boolean(ev?.reduceMotion) || effectiveReduceRef.current;
        const fromBubble = Boolean(ev?.fromBubble);
        setPayloadReduceMotion(useReduce);
        setClosing(true);

        if (closeFallbackTimerRef.current !== null) {
          window.clearTimeout(closeFallbackTimerRef.current);
        }
        closeFallbackTimerRef.current = window.setTimeout(() => {
          closeFallbackTimerRef.current = null;
          finishCloseRef.current(gen);
        }, useReduce ? 130 : 175);

        const activeMorph = morphFromRef.current;
        const frames =
          fromBubble && activeMorph && !useReduce
            ? computeBubbleMorphFrames(
                activeMorph,
                { left: 14, top: 14, width: measuredCardRef.current.w, height: measuredCardRef.current.h },
                18
              )
            : null;

        const exitPromise = useReduce
          ? surfaceControls.start({ opacity: 0 }, MORPH_REDUCED)
          : frames
          ? surfaceControls.start({ ...frames.collapsed, opacity: 0.2 }, MORPH_EXIT)
          : surfaceControls.start({ opacity: 0, scale: 0.97, y: 4 }, MORPH_EXIT);
        void exitPromise.then(() => {
          finishCloseRef.current(gen);
        });
      }),
      onEvent("rital://radial-hidden", () => {
        if (closingRef.current) return;
        if (closeFallbackTimerRef.current !== null) {
          window.clearTimeout(closeFallbackTimerRef.current);
          closeFallbackTimerRef.current = null;
        }
        beginRun();
        void setRadialTyping(false);
        clearHiddenState();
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

      const tag = (document.activeElement?.tagName || "").toLowerCase();
      const inTextField = tag === "input" || tag === "textarea" || tag === "select";

      // Power shortcuts: Ctrl+E expand, Ctrl+Enter replace, Ctrl+C copy result, 1-4 quick actions.
      if (e.ctrlKey && !e.altKey && !e.metaKey) {
        const lower = e.key.toLowerCase();
        if (lower === "e") {
          e.preventDefault();
          void handleExpandRef.current();
          return;
        }
        if (e.key === "Enter" && canReplaceRef.current) {
          e.preventDefault();
          void handleReplaceRef.current();
          return;
        }
        if (lower === "c" && !inTextField && !window.getSelection()?.toString() && copyableTextRef.current) {
          e.preventDefault();
          void handleCopyRef.current();
          return;
        }
      }

      if (!inTextField && !e.metaKey && !e.ctrlKey && !e.altKey && !e.shiftKey) {
        if (e.key >= "1" && e.key <= "4" && !popupRef.current.asking) {
          const opt = quickOptionsRef.current[Number(e.key) - 1];
          if (opt) {
            e.preventDefault();
            opt.onClick();
            return;
          }
        }
      }

      if (NAVIGATION_KEYS.has(e.key) || /^F\d{1,2}$/.test(e.key)) return;
      if (inTextField) return;
      if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey) return;
      stopSpeechRef.current();
      void hideCurrentWindow("radial");
    };
    window.addEventListener("keydown", onKey);
    return () => {
      if (closeFallbackTimerRef.current !== null) {
        window.clearTimeout(closeFallbackTimerRef.current);
        closeFallbackTimerRef.current = null;
      }
      clearFeedbackTimers();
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
    try {
      await updateSettings({ freeSourceConsent: true });
      resume();
    } catch (err) {
      bindAiError(toAiError(err));
    }
  };

  const switchEngine = async (engine: TranslationEngine) => {
    await updateSettings({ translationEngine: engine });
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
    if (copyTimerRef.current !== null) window.clearTimeout(copyTimerRef.current);
    copyTimerRef.current = window.setTimeout(() => {
      copyTimerRef.current = null;
      setCopyState("idle");
    }, 1500);
  };

  const handleCopyInput = async () => {
    const text = sourceTextRef.current.trim();
    if (!text) return;
    const ok = await copyToClipboard(text).then(() => true, () => false);
    if (!ok) return;
    setInputCopyState("ok");
    if (inputCopyTimerRef.current !== null) window.clearTimeout(inputCopyTimerRef.current);
    inputCopyTimerRef.current = window.setTimeout(() => {
      inputCopyTimerRef.current = null;
      setInputCopyState("idle");
    }, 1400);
  };

  const copySmartValue = async (key: string, value: string) => {
    const clean = value.trim();
    if (!clean) return;
    const ok = await copyToClipboard(clean).then(() => true, () => false);
    if (!ok) return;
    setSmartCopiedKey(key);
    if (smartCopyTimerRef.current !== null) window.clearTimeout(smartCopyTimerRef.current);
    smartCopyTimerRef.current = window.setTimeout(() => {
      smartCopyTimerRef.current = null;
      setSmartCopiedKey(null);
    }, 1400);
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

  const handleReplace = async () => {
    if (!outputText.trim()) return;
    try {
      await replaceSelectedText(outputText);
    } catch (err) {
      bindAiError(toAiError(err));
    }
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
      setClipboardPreview("");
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
  const maxCardWidth = Math.max(180, Math.min(MAX_POPUP_WIDTH, Math.floor((maxBounds.width - SHADOW_PAD) / popupScale)));
  const focusRing = "outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";

  const canReplace = editable !== false && !error && !dictResult && Boolean(outputText.trim());
  const canRegenerate =
    lastRunRef.current !== null &&
    lastRunRef.current.kind !== "dictionary" &&
    lastRunRef.current.kind !== "wikipedia";
  const safeExternalUrl =
    dictResult?.externalUrl && /^https?:\/\//i.test(dictResult.externalUrl.trim())
      ? dictResult.externalUrl.trim()
      : null;

  handleCopyRef.current = handleCopy;
  handleExpandRef.current = handleExpand;
  handleReplaceRef.current = handleReplace;
  canReplaceRef.current = canReplace;
  copyableTextRef.current = copyableText;

  const hasExtraResultTools =
    (canRegenerate && !error) ||
    readAloudEnabled ||
    (settings.enabledBuiltInExtensions.includes("wikipedia") && lastRunRef.current?.kind === "dictionary") ||
    Boolean(safeExternalUrl) ||
    (!dictResult && Boolean(outputText));

  const renderHeaderControls = () => (
    <div className="flex items-center gap-0.5 shrink-0">
      <button
        type="button"
        onClick={() => void handleExpand()}
        aria-label={t.common.expandPanel}
        title={`${t.common.expandPanel} (Ctrl+E)`}
        className={`w-[26px] h-[26px] min-w-[26px] min-h-[26px] rounded-md flex items-center justify-center border-0 bg-transparent text-[var(--text-muted)] hover:bg-[var(--control-bg-hover)] hover:text-[var(--text-primary)] transition-[background-color,color] duration-150 cursor-pointer ${focusRing}`}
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
        className={`w-[26px] h-[26px] min-w-[26px] min-h-[26px] rounded-md flex items-center justify-center border-0 bg-transparent hover:bg-[var(--control-bg-hover)] transition-[background-color,color] duration-150 cursor-pointer ${focusRing} ${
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
        className={`w-[26px] h-[26px] min-w-[26px] min-h-[26px] rounded-md flex items-center justify-center border-0 bg-transparent text-[var(--text-muted)] hover:bg-[var(--control-bg-hover)] hover:text-[var(--text-primary)] transition-[background-color,color] duration-150 cursor-pointer ${focusRing}`}
      >
        <X size={14} />
      </button>
    </div>
  );

  const renderBackTile = (onClick: () => void) => (
    <motion.button
      type="button"
      whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
      className={tileClass("quiet", true)}
      aria-label={t.common.back}
      title={t.common.back}
      onClick={onClick}
    >
      {rtl ? <ArrowRight size={14} /> : <ArrowLeft size={14} />}
    </motion.button>
  );

  const renderTileButton = (
    opt: RowOption,
    style: "normal" | "suggested" | "selected" | "quiet",
    shortcutNumber?: number
  ) => (
    <motion.button
      key={opt.id}
      type="button"
      whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
      className={tileClass(style, opt.iconOnly)}
      aria-pressed={opt.selected}
      aria-label={opt.ariaLabel}
      title={opt.title}
      onClick={opt.onClick}
    >
      {style === "selected" && (
        <motion.span
          layoutId="popup-active-pill"
          transition={morphTransition(MORPH_SNAP, effectiveReduce)}
          className="pointer-events-none absolute inset-0 rounded-[inherit] bg-[var(--control-bg-active)] border border-[var(--control-border-active)]"
        />
      )}
      <span className="relative z-10 inline-flex items-center gap-1.5">
        {opt.icon}
        {!opt.iconOnly && <span>{opt.label}</span>}
        {shortcutNumber !== undefined && !opt.iconOnly && (
          <kbd className="text-[11px] leading-none font-mono text-[var(--text-muted)] opacity-60 px-0.5">
            {shortcutNumber}
          </kbd>
        )}
      </span>
    </motion.button>
  );

  const renderOptionRow = (all: RowOption[], best: RowOption[]) => {
    const shown = popup.expanded ? all : best;
    const hasSelected = shown.some((o) => o.selected);
    const shortcutList = shown.filter((o) => o.shortcutEligible !== false).slice(0, 4);
    quickOptionsRef.current = shortcutList;

    return (
      <motion.div
        layout={!effectiveReduce}
        transition={morphTransition(MORPH_SURFACE, effectiveReduce)}
        className="flex flex-wrap items-center gap-[var(--popup-space)]"
      >
        {popup.panel !== "actions" && renderBackTile(() => setPopup((cur) => leavePanel(cur)))}
        {shown.map((opt, idx) => {
          const style = opt.selected
            ? "selected"
            : opt.suggested || (idx === 0 && !hasSelected)
            ? "suggested"
            : "normal";
          const shortcutIdx = !popup.expanded ? shortcutList.indexOf(opt) : -1;
          return renderTileButton(opt, style, shortcutIdx >= 0 ? shortcutIdx + 1 : undefined);
        })}
        {(all.length > best.length || popup.expanded) && (
          <motion.button
            type="button"
            whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
            className={tileClass("quiet", !popup.expanded && popup.panel !== "actions")}
            aria-label={popup.expanded ? t.actions.less : t.actions.more}
            aria-expanded={popup.expanded}
            title={popup.expanded ? t.actions.less : t.actions.more}
            onClick={() => setPopup((cur) => ({ ...cur, expanded: !cur.expanded }))}
          >
            {popup.expanded ? <ChevronUp size={14} /> : <MoreHorizontal size={14} />}
            {(popup.expanded || popup.panel === "actions") && (
              <span>{popup.expanded ? t.actions.less : t.actions.more}</span>
            )}
          </motion.button>
        )}
      </motion.div>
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

    const smartPreviewLabel = effectiveSmartCtx ? resolveSmartInlinePreview(effectiveSmartCtx) : "";
    const makeSmartPreviewIcon = () => {
      if (!effectiveSmartCtx) return <Calculator size={13} />;
      const idle =
        effectiveSmartCtx.kind.type === "hexColor" ? (
          <span
            className="w-3 h-3 rounded-full border border-[var(--control-border)] shrink-0"
            style={{ backgroundColor: effectiveSmartCtx.kind.hex }}
          />
        ) : (
          <Calculator size={13} />
        );
      return <CopyIconSwap copied={smartCopiedKey === "inline"} reducedMotion={effectiveReduce} size={13} idleIcon={idle} />;
    };

    const coreOptions: RowOption[] = ranked.map((item) =>
      item === "convert" && effectiveSmartCtx
        ? {
            id: "convert",
            label: smartCopiedKey === "inline" ? t.common.copied : smartPreviewLabel || t.actions.convert,
            icon: makeSmartPreviewIcon(),
            selected: false,
            suggested: true,
            title: `${effectiveSmartCtx.title} — ${t.common.copy}`,
            onClick: () => {
              trackUse("convert");
              void copySmartValue("inline", effectiveSmartCtx.formattedResult);
            },
          }
        : item === "convert"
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

    const copyOption: RowOption = {
      id: "copyInput",
      label: inputCopyState === "ok" ? t.common.copied : t.common.copy,
      icon: <CopyIconSwap copied={inputCopyState === "ok"} reducedMotion={effectiveReduce} size={13} />,
      onClick: () => void handleCopyInput(),
    };

    const writingOptions: RowOption[] = coreOptions.filter((o) => o.id !== "convert");
    const tWriteIdx = writingOptions.findIndex((o) => o.id === "translate");
    if (tWriteIdx >= 0) writingOptions.splice(tWriteIdx + 1, 0, copyOption);
    else writingOptions.push(copyOption);
    writingOptions.push(
      {
        id: "ask",
        label: t.actions.ask,
        icon: <Sparkles size={13} />,
        onClick: () => setPopup((cur) => openPanel(cur, "ask")),
      },
      ...(settings.customPrompts ?? []).map((cp) => ({
        id: `cp-${cp.id}`,
        label: cp.title,
        icon: <Sparkles size={13} />,
        onClick: () => void runCustomPrompt(cp),
      }))
    );

    const referenceOptions: RowOption[] = [];
    if (effectiveSmartCtx) {
      referenceOptions.push({
        id: "convert-details",
        label: effectiveSmartCtx.title || t.actions.convert,
        icon: <Calculator size={13} />,
        selected: popup.result === "conversion",
        onClick: () => {
          trackUse("convert");
          runConvert();
        },
      });
    }
    if (settings.enabledBuiltInExtensions.includes("dictionary")) {
      referenceOptions.push({
        id: "dictionary",
        label: t.actions.dictionary,
        icon: <BookOpen size={13} />,
        onClick: () => void runDictionary(),
      });
    }
    if (settings.enabledBuiltInExtensions.includes("wikipedia")) {
      referenceOptions.push({
        id: "wikipedia",
        label: t.actions.wikipedia,
        icon: <Globe size={13} />,
        onClick: () => void runWikipedia(),
      });
    }
    if (settings.enabledBuiltInExtensions.includes("webSearch")) {
      referenceOptions.push({
        id: "webSearch",
        label: t.actions.webSearch,
        icon: <Search size={13} />,
        onClick: () =>
          void openExternalUrl(`https://www.google.com/search?q=${encodeURIComponent(sourceTextRef.current.trim())}`),
      });
    }

    const extensionOptions: RowOption[] = (settings.externalExtensions ?? [])
      .filter((ext) => ext.isEnabled)
      .map((ext) => ({
        id: `ext-${ext.id}`,
        label: ext.name,
        icon: <ExternalLink size={13} />,
        onClick: () => void runExtension(ext),
      }));

    if (popup.expanded) {
      const sections: { id: string; title: string; items: RowOption[] }[] = [
        { id: "writing", title: t.common.writingGroup, items: writingOptions },
        ...(referenceOptions.length > 0
          ? [{ id: "reference", title: t.common.referenceGroup, items: referenceOptions }]
          : []),
        ...(extensionOptions.length > 0
          ? [{ id: "extensions", title: t.common.extensionsGroup, items: extensionOptions }]
          : []),
      ];
      quickOptionsRef.current = writingOptions.slice(0, 4);

      return (
        <motion.div
          layout={!effectiveReduce}
          transition={morphTransition(MORPH_SURFACE, effectiveReduce)}
          className="space-y-2"
        >
          {sections.map((section) => (
            <div key={section.id} className="space-y-1">
              <div className="text-[11px] font-semibold text-[var(--text-muted)] px-1">{section.title}</div>
              <div className="flex flex-wrap items-center gap-[var(--popup-space)]">
                {section.items.map((opt) => renderTileButton(opt, opt.selected ? "selected" : "normal"))}
              </div>
            </div>
          ))}
          <div className="flex items-center justify-end">
            <motion.button
              type="button"
              whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
              className={tileClass("quiet")}
              aria-label={t.actions.less}
              aria-expanded={true}
              title={t.actions.less}
              onClick={() => setPopup((cur) => ({ ...cur, expanded: false }))}
            >
              <ChevronUp size={14} />
              <span>{t.actions.less}</span>
            </motion.button>
          </div>
        </motion.div>
      );
    }

    const bestOptions = coreOptions.slice(0, VISIBLE_COUNT);
    if (effectiveSmartCtx && bestOptions[0]?.id === "convert") {
      bestOptions.splice(1, 0, {
        id: "convert-expand",
        label: t.common.moreDetails,
        icon: <ChevronDown size={13} />,
        iconOnly: true,
        selected: popup.result === "conversion",
        title: t.common.moreDetails,
        ariaLabel: t.common.moreDetails,
        shortcutEligible: false,
        onClick: () => {
          trackUse("convert");
          runConvert();
        },
      });
    } else {
      const tBestIdx = bestOptions.findIndex((o) => o.id === "translate");
      if (tBestIdx >= 0) bestOptions.splice(tBestIdx + 1, 0, copyOption);
      else bestOptions.push(copyOption);
    }

    const totalAll = [...writingOptions, ...referenceOptions, ...extensionOptions];
    return renderOptionRow(totalAll, bestOptions);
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
    const filtered =
      popup.expanded && q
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
          <div className="flex items-center gap-1.5 px-2.5 h-[32px] rounded-[var(--tile-radius)] bg-[var(--input-bg)] border border-[var(--control-border)]">
            <Search size={13} className="text-[var(--text-muted)] shrink-0" />
            <input
              ref={searchRef}
              value={langQuery}
              onChange={(e) => setLangQuery(e.target.value)}
              onFocus={handleInputFocus}
              onBlur={handleInputBlur}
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
      icon: <TranslationEngineIcon engine={engine} size={13} />,
      selected: engine === selected,
      onClick: () => void switchEngine(engine),
    });
    return renderOptionRow(engines.map(toOpt), shortList(engines, selected).map(toOpt));
  };

  const renderSmartChipButton = (copyKey: string, value: string, content: React.ReactNode, extraClass = "") => {
    const isCopied = smartCopiedKey === copyKey;
    return (
      <motion.button
        key={copyKey}
        type="button"
        whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
        onClick={() => void copySmartValue(copyKey, value)}
        title={`${t.common.copy}: ${value}`}
        className={`group flex items-center justify-between gap-1.5 px-2 py-1 rounded-lg bg-[var(--tile-bg)] hover:bg-[var(--tile-bg-hover)] border border-[var(--tile-border)] hover:border-[var(--tile-border-hover)] text-start cursor-pointer transition-[background-color,border-color] duration-150 ${focusRing} ${extraClass}`}
      >
        <span className="min-w-0 truncate">{content}</span>
        <span className="shrink-0 opacity-70 group-hover:opacity-100">
          <CopyIconSwap copied={isCopied} reducedMotion={effectiveReduce} size={11} />
        </span>
      </motion.button>
    );
  };

  const renderSmartCard = () => {
    if (!effectiveSmartCtx) return null;
    const kind = effectiveSmartCtx.kind;
    return (
      <div className="rounded-[var(--card-radius)] p-2.5 bg-[var(--surface-card)] border border-[var(--surface-border)] space-y-1.5">
        {kind.type === "hexColor" ? (
          <div className="flex items-center gap-3">
            <div
              className="w-11 h-11 rounded-[10px] border border-[var(--control-border)] shrink-0"
              style={{ backgroundColor: kind.hex }}
            />
            <div className="flex-1 min-w-0 space-y-1 text-[11px] font-mono" dir="ltr">
              {renderSmartChipButton("hex", kind.hex, <span className="font-bold text-[12.5px]">{kind.hex}</span>, "w-full")}
              <div className="grid grid-cols-2 gap-1">
                {renderSmartChipButton("rgb", effectiveSmartCtx.subtitle, <span className="text-[var(--text-secondary)]">{effectiveSmartCtx.subtitle}</span>)}
                {renderSmartChipButton("hsl", kind.hslText, <span className="text-[var(--text-muted)]">{kind.hslText}</span>)}
              </div>
            </div>
          </div>
        ) : kind.type === "currency" ? (
          <div className="space-y-1.5" dir="ltr">
            <div className="text-[12.5px] font-bold">{kind.sourceFormatted}</div>
            <div className="grid grid-cols-2 gap-1.5">
              {kind.conversions.map((c) =>
                renderSmartChipButton(
                  `curr-${c.code}`,
                  c.formatted,
                  <span className="text-[11.5px] font-semibold tabular-nums">{c.formatted}</span>
                )
              )}
            </div>
          </div>
        ) : kind.type === "unitConversion" ? (
          <div className="flex items-center justify-between gap-2 text-[13px]" dir="ltr">
            <div className="flex items-center gap-2 min-w-0">
              <span className="text-[var(--text-secondary)]">{kind.sourceFormatted}</span>
              <span style={{ color: "var(--accent-text)" }}>→</span>
            </div>
            {renderSmartChipButton(
              "unit",
              kind.targetFormatted,
              <span className="font-bold tabular-nums">{kind.targetFormatted}</span>
            )}
          </div>
        ) : kind.type === "mathResult" ? (
          <div className="space-y-1" dir="ltr">
            <div className="text-[11px] font-mono text-[var(--text-secondary)]">{kind.expression}</div>
            {renderSmartChipButton(
              "math",
              kind.result,
              <span className="text-[16px] font-bold tabular-nums">= {kind.result}</span>,
              "w-full"
            )}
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

  const outerJustify =
    morphEdge === "right"
      ? "justify-end"
      : morphEdge === "left"
      ? "justify-start"
      : rtl
      ? "justify-end"
      : "justify-start";

  const transformOrigin =
    morphEdge === "right"
      ? "100% 24%"
      : morphEdge === "left"
      ? "0% 24%"
      : rtl
      ? "100% 0%"
      : "0% 0%";

  if (!hasText) {
    quickOptionsRef.current = [];
  }

  return (
    <div
      dir="ltr"
      className={`w-full h-full flex items-start ${outerJustify} p-[14px] bg-transparent overflow-hidden`}
    >
      {/* Screen reader announces only finished results (never streaming deltas) */}
      <div className="sr-only" aria-live="polite" aria-atomic="true">
        {liveAnnouncement}
      </div>

      <motion.div
        key={openKey}
        initial={{ opacity: 0 }}
        animate={surfaceControls}
        className={`popup-surface shrink-0 ${!revealed && !closing ? "popup-morph-pending" : ""}`}
        style={{
          transformOrigin,
          overflow: "hidden",
        }}
      >
        {/* Inner measuring wrapper stays untouched by outer morph transforms */}
        <motion.div
          ref={boxRef}
          dir={rtl ? "rtl" : "ltr"}
          initial={effectiveReduce ? { opacity: 1 } : { opacity: 0, y: 4 }}
          animate={
            effectiveReduce
              ? { opacity: 1, y: 0 }
              : revealed && !closing
              ? { opacity: 1, y: 0 }
              : { opacity: 0, y: 4 }
          }
          transition={
            effectiveReduce
              ? MORPH_REDUCED
              : { duration: 0.16, delay: revealed && !closing ? 0.06 : 0, ease: [0.22, 1, 0.36, 1] }
          }
          className="flex flex-col gap-[var(--popup-space)]"
          style={
            {
              width: isEmptyCompact
                ? `${Math.min(356, maxCardWidth)}px`
                : wide
                ? `${maxCardWidth}px`
                : "max-content",
              minWidth: "200px",
              maxWidth: `${maxCardWidth}px`,
              ...(popupScale !== 1 ? { zoom: popupScale } : {}),
            } as React.CSSProperties
          }
        >
          {/* Header: 1-line clickable text preview, expand, pin & close (>=26px targets) */}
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
              onFocus={handleInputFocus}
              onBlur={handleInputBlur}
              onKeyDown={(e) => {
                if (e.key === "Enter" && !e.shiftKey && popup.asking) {
                  e.preventDefault();
                  void runAsk(sourceText, false);
                }
              }}
              placeholder={popup.asking && !popup.editing ? t.common.askQuestion : t.common.inputPlaceholder}
              aria-label={popup.asking && !popup.editing ? t.common.askQuestion : t.common.inputPlaceholder}
              className="w-full resize-none rounded-[var(--tile-radius)] px-2.5 py-1.5 text-[12.5px] leading-snug bg-[var(--input-bg)] border border-[var(--control-border)] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] outline-none focus:border-[var(--accent-primary)] focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]"
            />
          )}

          {/* Single action row with smooth popLayout transitions */}
          <AnimatePresence mode="popLayout" initial={false}>
            {popup.asking ? (
              <motion.div
                key="asking"
                initial={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: 4 }}
                animate={{ opacity: 1, y: 0 }}
                exit={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: -4 }}
                transition={morphTransition(MORPH_SNAP, effectiveReduce)}
                className="flex items-center gap-[var(--popup-space)]"
              >
                {renderBackTile(stepBack)}
                {popup.result === "none" && (
                  <motion.button
                    type="button"
                    whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                    className={tileClass("suggested")}
                    onClick={() => void runAsk(sourceText, false)}
                  >
                    <Sparkles size={13} />
                    <span>{t.actions.ask}</span>
                  </motion.button>
                )}
              </motion.div>
            ) : !hasText ? (
              <motion.div
                key="empty"
                initial={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: 4 }}
                animate={{ opacity: 1, y: 0 }}
                exit={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: -4 }}
                transition={morphTransition(MORPH_SNAP, effectiveReduce)}
                className="flex items-center gap-[var(--popup-space)]"
              >
                <motion.button
                  type="button"
                  whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                  className={`${tileClass("suggested")} max-w-[220px]`}
                  title={clipboardPreview ? `${t.common.paste}: ${clipboardPreview}` : t.common.paste}
                  onClick={() => void handlePaste()}
                >
                  <ClipboardPaste size={13} className="shrink-0" />
                  <span className="shrink-0">{t.common.paste}</span>
                  {clipboardPreview && (
                    <span
                      dir="auto"
                      className="truncate text-[11px] font-normal text-[var(--text-secondary)] max-w-[130px]"
                    >
                      · {clipboardPreview}
                    </span>
                  )}
                </motion.button>
                <motion.button
                  type="button"
                  whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                  className={tileClass("normal")}
                  onClick={() => setPopup((cur) => ({ ...cur, hasInput: true, asking: true, expanded: false }))}
                >
                  <Sparkles size={13} />
                  <span>{t.actions.ask}</span>
                </motion.button>
                {isEmptyCompact && <div className="ms-auto">{renderHeaderControls()}</div>}
              </motion.div>
            ) : (
              <motion.div
                key={popup.panel}
                initial={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: 4 }}
                animate={{ opacity: 1, y: 0 }}
                exit={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: -4 }}
                transition={morphTransition(MORPH_SNAP, effectiveReduce)}
              >
                {popup.panel === "actions" ? (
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
                      onFocus={handleInputFocus}
                      onBlur={handleInputBlur}
                      onKeyDown={(e) => {
                        if (e.key === "Enter" && !e.shiftKey) {
                          e.preventDefault();
                          void runAsk(askInput, false);
                        }
                      }}
                      placeholder={t.common.askAboutText}
                      aria-label={t.common.askAboutText}
                      className="flex-1 resize-none rounded-[var(--tile-radius)] px-2.5 py-1.5 text-[12.5px] bg-[var(--input-bg)] border border-[var(--control-border)] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] outline-none focus:border-[var(--accent-primary)] focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]"
                    />
                  </div>
                )}
              </motion.div>
            )}
          </AnimatePresence>

          {/* Result below the row */}
          <AnimatePresence initial={false}>
            {popup.result === "conversion" && effectiveSmartCtx && (
              <motion.div
                key="result-conversion"
                initial={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: 6 }}
                animate={{ opacity: 1, y: 0 }}
                exit={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: -4 }}
                transition={morphTransition(MORPH_SURFACE, effectiveReduce)}
                className="space-y-[var(--popup-space)]"
              >
                {renderSmartCard()}
                <div className="flex items-center gap-[var(--popup-space)]">
                  <motion.button
                    type="button"
                    whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                    className={tileClass("suggested")}
                    onClick={() => void handleCopy()}
                  >
                    <CopyIconSwap copied={copyState === "ok"} reducedMotion={effectiveReduce} size={13} />
                    <span>
                      {copyState === "ok"
                        ? t.common.copied
                        : copyState === "failed"
                        ? t.ai.copyFailed
                        : t.common.copy}
                    </span>
                  </motion.button>
                  <motion.button
                    type="button"
                    whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                    className={tileClass("normal", true)}
                    aria-label={t.common.expandPanel}
                    title={`${t.common.expandPanel} (Ctrl+E)`}
                    onClick={() => void handleExpand()}
                  >
                    <Maximize2 size={13} />
                  </motion.button>
                </div>
              </motion.div>
            )}

            {popup.result === "text" && (
              <motion.div
                key="result-text"
                initial={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: 6 }}
                animate={{ opacity: 1, y: 0 }}
                exit={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: -4 }}
                transition={morphTransition(MORPH_SURFACE, effectiveReduce)}
                className="space-y-[var(--popup-space)] border-t border-[var(--surface-border)] pt-2"
              >
                {dictResult ? (
                  <div className="max-h-[240px] overflow-y-auto rounded-[var(--card-radius)] p-2.5 bg-[var(--surface-card)] border border-[var(--surface-border)] space-y-2 text-[12px]">
                    <div className="flex items-center justify-between gap-2">
                      <span className="font-bold text-[14px] selectable" dir="auto">
                        {dictResult.word}
                      </span>
                      <span className="text-[11px] px-2 py-0.5 rounded-full bg-[var(--tile-bg)] text-[var(--text-secondary)]">
                        {dictResult.sourceName}
                      </span>
                    </div>
                    {dictResult.phonetic && (
                      <div className="text-[11px] text-[var(--text-muted)]">{dictResult.phonetic}</div>
                    )}
                    {dictResult.summaryText && (
                      <div dir="auto" className="leading-relaxed selectable">
                        {dictResult.summaryText}
                      </div>
                    )}
                    {dictResult.entries.map((entry, idx) => (
                      <div key={idx} className="space-y-1 pt-1 border-t border-[var(--surface-border)]">
                        {entry.partOfSpeech && (
                          <div className="text-[11px] font-bold uppercase" style={{ color: "var(--accent-text)" }}>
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
                            <span className="text-[11px] text-[var(--text-muted)]">{t.common.synonyms}:</span>
                            {entry.synonyms.slice(0, 6).map((syn) => (
                              <span key={syn} className="text-[11px] px-1.5 py-0.5 rounded-full bg-[var(--tile-bg)]">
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
                      onTypingChange={(typing) => {
                        if (typing) hadTypedRef.current = true;
                        void setRadialTyping(typing);
                      }}
                    />
                  </div>
                )}

                {/* Primary result actions + 1-tap active engine pill */}
                <div className="flex flex-wrap items-center gap-[var(--popup-space)]">
                  {isStreaming ? (
                    <motion.button
                      type="button"
                      whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                      className={tileClass("danger")}
                      style={{ color: "var(--status-danger)" }}
                      onClick={beginRun}
                    >
                      <Square size={11} />
                      <span>{t.common.stop}</span>
                    </motion.button>
                  ) : (
                    <>
                      {copyableText && (
                        <motion.button
                          type="button"
                          whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                          className={tileClass("suggested")}
                          title={`${t.common.copy} (Ctrl+C)`}
                          onClick={() => void handleCopy()}
                        >
                          <CopyIconSwap copied={copyState === "ok"} reducedMotion={effectiveReduce} size={13} />
                          <span>
                            {copyState === "ok"
                              ? t.common.copied
                              : copyState === "failed"
                              ? t.ai.copyFailed
                              : t.common.copy}
                          </span>
                        </motion.button>
                      )}
                      {copyableText && !lastWasTranslate && (
                        <motion.button
                          type="button"
                          whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                          className={tileClass("normal")}
                          onClick={handleTranslateOutput}
                        >
                          <ExpressiveServiceIcon id="translate" size={13} />
                          <span>{t.actions.translate}</span>
                        </motion.button>
                      )}
                      {canReplace && (
                        <motion.button
                          type="button"
                          whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                          className={tileClass("normal")}
                          title={`${t.common.replace} (Ctrl+Enter)`}
                          onClick={() => void handleReplace()}
                        >
                          <Replace size={13} />
                          <span>{t.common.replace}</span>
                        </motion.button>
                      )}
                      {lastWasTranslate && (
                        <motion.button
                          type="button"
                          whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                          className={tileClass("normal")}
                          aria-label={`${t.common.engineLabel}: ${t.engines[activeEngine ?? settings.translationEngine]}`}
                          title={t.common.engineLabel}
                          onClick={() => setPopup((cur) => openPanel(cur, "engines"))}
                        >
                          <TranslationEngineIcon engine={activeEngine ?? settings.translationEngine} size={13} />
                          <span>{t.engines[activeEngine ?? settings.translationEngine]}</span>
                        </motion.button>
                      )}
                      {copyableText && (
                        <motion.button
                          type="button"
                          whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                          className={tileClass("normal", true)}
                          aria-label={t.common.expandPanel}
                          title={`${t.common.expandPanel} (Ctrl+E)`}
                          onClick={() => void handleExpand()}
                        >
                          <Maximize2 size={13} />
                        </motion.button>
                      )}
                      {error && canRegenerate && (
                        <motion.button
                          type="button"
                          whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                          className={tileClass("normal")}
                          onClick={() => void rerun()}
                        >
                          <RefreshCw size={13} />
                          <span>{t.common.regenerate}</span>
                        </motion.button>
                      )}
                      {hasExtraResultTools && (
                        <motion.button
                          type="button"
                          whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                          className={tileClass(popup.tools ? "selected" : "quiet", true)}
                          aria-label={popup.tools ? t.actions.less : t.actions.more}
                          aria-pressed={popup.tools}
                          title={popup.tools ? t.actions.less : t.actions.more}
                          onClick={() => setPopup((cur) => ({ ...cur, tools: !cur.tools }))}
                        >
                          {popup.tools && (
                            <motion.span
                              layoutId="popup-tools-pill"
                              transition={morphTransition(MORPH_SNAP, effectiveReduce)}
                              className="pointer-events-none absolute inset-0 rounded-[inherit] bg-[var(--control-bg-active)] border border-[var(--control-border-active)]"
                            />
                          )}
                          <span className="relative z-10 inline-flex items-center justify-center">
                            <MoreHorizontal size={14} />
                          </span>
                        </motion.button>
                      )}
                    </>
                  )}
                </div>

                {/* Extra tools behind "…" */}
                <AnimatePresence initial={false}>
                  {popup.tools && !isStreaming && hasExtraResultTools && (
                    <motion.div
                      key="extra-tools"
                      initial={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: 4 }}
                      animate={{ opacity: 1, y: 0 }}
                      exit={effectiveReduce ? { opacity: 0 } : { opacity: 0, y: -4 }}
                      transition={morphTransition(MORPH_SNAP, effectiveReduce)}
                      className="space-y-[var(--popup-space)]"
                    >
                      <div className="flex flex-wrap items-center gap-[var(--popup-space)]">
                        {canRegenerate && !error && (
                          <motion.button
                            type="button"
                            whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                            className={tileClass("normal")}
                            onClick={() => void rerun()}
                          >
                            <RefreshCw size={13} />
                            <span>{t.common.regenerate}</span>
                          </motion.button>
                        )}
                        {readAloudEnabled && (
                          <motion.button
                            type="button"
                            whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                            className={tileClass("normal")}
                            onClick={() => speech.toggle(spokenText)}
                          >
                            <Volume2 size={13} />
                            <span>{speech.isSpeaking ? t.common.stopSpeaking : t.common.speak}</span>
                          </motion.button>
                        )}
                        {settings.enabledBuiltInExtensions.includes("wikipedia") &&
                          lastRunRef.current?.kind === "dictionary" && (
                            <motion.button
                              type="button"
                              whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                              className={tileClass("normal")}
                              onClick={() => void runWikipedia()}
                            >
                              <Globe size={13} />
                              <span>{t.actions.wikipedia}</span>
                            </motion.button>
                          )}
                        {safeExternalUrl && (
                          <motion.button
                            type="button"
                            whileTap={effectiveReduce ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
                            className={tileClass("normal")}
                            onClick={() => void openExternalUrl(safeExternalUrl)}
                          >
                            <ExternalLink size={13} />
                            <span>{t.common.openInBrowser}</span>
                          </motion.button>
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
                          onFocus={handleInputFocus}
                          onBlur={handleInputBlur}
                          onKeyDown={(e) => {
                            if (e.key === "Enter" && !e.shiftKey) {
                              e.preventDefault();
                              void runAsk(followUpInput, true);
                            }
                          }}
                          placeholder={t.common.followUpPlaceholder}
                          aria-label={t.common.followUpPlaceholder}
                          className="w-full resize-none rounded-[var(--tile-radius)] px-2.5 py-1.5 text-[12px] bg-[var(--input-bg)] border border-[var(--control-border)] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] outline-none focus:border-[var(--accent-primary)] focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]"
                        />
                      )}
                    </motion.div>
                  )}
                </AnimatePresence>
              </motion.div>
            )}
          </AnimatePresence>
        </motion.div>
      </motion.div>
    </div>
  );
};
