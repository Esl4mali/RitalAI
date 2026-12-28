import React, { useEffect, useMemo, useRef, useState } from "react";
import { AnimatePresence, motion, useAnimationControls, useReducedMotion } from "framer-motion";
import {
  Check,
  ChevronDown,
  Copy,
  History,
  Minimize2,
  Replace,
  Search,
  Send,
  Settings,
  Sparkles,
  Square,
  Trash2,
  Volume2,
  X,
} from "lucide-react";
import { AuraShimmer, AutoDirText, ObsidianSurface } from "../components/AuraChrome";
import { AiNotice } from "../components/AiNotice";
import { ServiceTileGrid, type ServiceTileItem } from "../components/ServiceTileGrid";
import { ProviderBrandIcon } from "../components/ProviderBrandIcon";
import { RitalLogo } from "../components/RitalLogo";
import { SmartLanguagePicker } from "../components/SmartLanguagePicker";
import { TranslationEngineIcon } from "../components/TranslationEngineIcon";
import { useSpeech } from "../hooks/useSpeech";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { useStrings } from "../lib/i18n";
import {
  MORPH_EXPAND,
  MORPH_EXIT,
  MORPH_REDUCED,
  MORPH_SNAP,
  MORPH_SURFACE,
  morphTransition,
} from "../lib/motion";
import { activeModelLabel, providerName, useCatalog } from "../lib/providers";
import { ALL_SERVICES, getLanguageMeta } from "../lib/languages";
import { createResumeGate } from "../lib/popup/core";
import { isArabicText, resolveAccentColors, rgbToHex } from "../lib/themes";
import {
  addHistory,
  buildSystemPrompt,
  cancelAiStream,
  clearHistory,
  collapseQuickToPopup,
  copyToClipboard,
  getHistory,
  getSystemReduceMotion,
  hideCurrentWindow,
  lookupDictionary,
  lookupWikipedia,
  onEvent,
  openAppWindow,
  openExternalUrl,
  quickPainted,
  replaceSelectedText,
  runAiStream,
  toAiError,
  translateFree,
} from "../lib/tauri";
import type {
  AiError,
  AIProvider,
  CustomPrompt,
  DictionaryResult,
  HistoryItem,
  MorphRect,
  OpenQuickPayload,
  TranslationEngine,
  TranslationLanguage,
  WritingAction,
  WritingTone,
} from "../types/rital";

const DEEP_ACTIONS: ReadonlySet<WritingAction> = new Set([
  "explain",
  "expand",
  "toneChange",
]);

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

type LastQuickRun =
  | { kind: "action"; action: WritingAction; tone?: WritingTone; langOverride?: TranslationLanguage; engineOverride?: TranslationEngine }
  | { kind: "custom"; prompt: CustomPrompt; userInput: string }
  | { kind: "ask"; question: string; isFollowUp: boolean; baseText: string; prevOutput: string };

function formatDictionaryOutput(result: DictionaryResult): string {
  const parts: string[] = [];
  if (result.phonetic) parts.push(`${result.word} (${result.phonetic})`);
  else parts.push(result.word);
  if (result.summaryText?.trim()) parts.push(result.summaryText.trim());
  for (const entry of result.entries) {
    const heading = entry.partOfSpeech ? `[${entry.partOfSpeech}]` : "";
    const defs = entry.definitions.map((d, i) => `${i + 1}. ${d}`).join("\n");
    const syns = entry.synonyms.length ? `≈ ${entry.synonyms.slice(0, 6).join(", ")}` : "";
    parts.push([heading, defs, syns].filter(Boolean).join("\n"));
  }
  return parts.filter(Boolean).join("\n\n").trim();
}

function computeFlipFrom(fromRect?: MorphRect | null) {
  if (!fromRect || typeof window === "undefined") return null;
  const vw = window.innerWidth || 520;
  const vh = window.innerHeight || 600;
  const pad = 10;
  const targetW = Math.max(200, vw - pad * 2);
  const targetH = Math.max(200, vh - pad * 2);
  // Contract: fromRect is relative to quick's final top-left in logical px.
  const fromCx = fromRect.x + fromRect.w / 2;
  const fromCy = fromRect.y + fromRect.h / 2;
  const x = Math.max(-vw, Math.min(vw, fromCx - vw / 2));
  const y = Math.max(-vh, Math.min(vh, fromCy - vh / 2));
  const scaleX = Math.max(0.28, Math.min(1, fromRect.w / targetW));
  const scaleY = Math.max(0.2, Math.min(1, fromRect.h / targetH));
  return { x, y, scaleX, scaleY };
}

export const QuickPanelWindow: React.FC = () => {
  const { settings, settingsRef, updateSettings } = useSyncedSettings({
    onLoaded: (loaded) => {
      setActiveTargetLang(loaded.defaultTranslateTarget || "auto");
    },
  });

  const prefersReduced = useReducedMotion();
  const [systemReduceMotion, setSystemReduceMotion] = useState(false);
  const reducedMotion = Boolean(prefersReduced || systemReduceMotion);
  const prefersReducedRef = useRef(Boolean(prefersReduced));
  prefersReducedRef.current = Boolean(prefersReduced);
  const systemReduceRef = useRef(systemReduceMotion);
  systemReduceRef.current = systemReduceMotion;

  const surfaceControls = useAnimationControls();
  const paintRafRef = useRef<number | null>(null);
  const copyTimerRef = useRef<number | null>(null);

  const [windowVisible, setWindowVisible] = useState(true);
  const [inputText, setInputText] = useState("");
  const [askText, setAskText] = useState("");
  const [followUpMode, setFollowUpMode] = useState(false);
  const [outputText, setOutputText] = useState("");
  const [liveAnnouncement, setLiveAnnouncement] = useState("");
  const [isStreaming, setIsStreaming] = useState(false);
  const [error, setError] = useState<AiError | null>(null);
  const [copyState, setCopyState] = useState<"idle" | "ok" | "failed">("idle");
  const [showHistory, setShowHistory] = useState(false);
  const [showModelMenu, setShowModelMenu] = useState(false);
  const [modelQuery, setModelQuery] = useState("");
  const [modelHighlightIdx, setModelHighlightIdx] = useState(0);
  const [showLangPicker, setShowLangPicker] = useState(false);
  const [showTonePicker, setShowTonePicker] = useState(false);
  const [activeTone, setActiveTone] = useState<WritingTone>("professional");
  const [activeTargetLang, setActiveTargetLang] = useState<TranslationLanguage>("auto");
  const [history, setHistory] = useState<HistoryItem[]>([]);
  const [lastWasTranslate, setLastWasTranslate] = useState(false);

  const activeReqId = useRef<string | null>(null);
  const streamOutputRef = useRef("");
  const inputTextRef = useRef("");
  /** Text the current result belongs to; the input box may be edited meanwhile. */
  const runInputRef = useRef("");
  const runSeq = useRef(0);
  const resumeGate = useRef(createResumeGate());
  const lastRunRef = useRef<LastQuickRun | null>(null);
  const rerunRef = useRef<() => void>(() => {});
  const lastActionTitleRef = useRef("AI");

  const modelMenuWrapRef = useRef<HTMLDivElement | null>(null);
  const modelButtonRef = useRef<HTMLButtonElement | null>(null);
  const modelSearchRef = useRef<HTMLInputElement | null>(null);

  const showModelMenuRef = useRef(showModelMenu);
  showModelMenuRef.current = showModelMenu;
  const showLangPickerRef = useRef(showLangPicker);
  showLangPickerRef.current = showLangPicker;
  const showTonePickerRef = useRef(showTonePicker);
  showTonePickerRef.current = showTonePicker;
  const showHistoryRef = useRef(showHistory);
  showHistoryRef.current = showHistory;

  useEffect(() => {
    inputTextRef.current = inputText;
  }, [inputText]);

  useEffect(() => {
    if (!showModelMenu) return;
    setModelQuery("");
    setModelHighlightIdx(0);
    const raf = window.requestAnimationFrame(() => modelSearchRef.current?.focus());
    const onPointerDown = (e: MouseEvent) => {
      if (modelMenuWrapRef.current && !modelMenuWrapRef.current.contains(e.target as Node)) {
        setShowModelMenu(false);
      }
    };
    window.addEventListener("mousedown", onPointerDown);
    return () => {
      window.cancelAnimationFrame(raf);
      window.removeEventListener("mousedown", onPointerDown);
    };
  }, [showModelMenu]);

  const readAloudEnabled = settings.enabledBuiltInExtensions.includes("readAloud");
  const speech = useSpeech(readAloudEnabled);
  const stopSpeechRef = useRef(speech.stop);
  stopSpeechRef.current = speech.stop;

  const catalog = useCatalog();
  const t = useStrings(settings.uiLanguage);
  const tRef = useRef(t);
  tRef.current = t;
  const primaryHex = rgbToHex(resolveAccentColors(settings).primary);
  const secondaryHex = rgbToHex(resolveAccentColors(settings).secondary);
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

  /** Stops whatever is running and returns the id of the new run. */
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

  useEffect(() => {
    getHistory().then(setHistory).catch(() => {});
    getSystemReduceMotion()
      .then((val) => {
        setSystemReduceMotion(Boolean(val));
      })
      .catch(() => {});

    paintRafRef.current = window.requestAnimationFrame(() => {
      paintRafRef.current = null;
      void quickPainted();
    });

    const subs = [
      onEvent<OpenQuickPayload>("rital://open-quick", (payload) => {
        setWindowVisible(true);
        if (typeof payload?.reduceMotion === "boolean") {
          setSystemReduceMotion(payload.reduceMotion);
        }
        const effectiveReduced =
          prefersReducedRef.current ||
          (typeof payload?.reduceMotion === "boolean" ? payload.reduceMotion : systemReduceRef.current);

        if (payload?.outputText !== undefined) {
          beginRun();
          setInputText(payload.text ?? "");
          setOutputText(payload.outputText);
          setLastWasTranslate(Boolean(payload.lastWasTranslate));
          if (payload.targetLang) setActiveTargetLang(payload.targetLang);
          if (payload.actionTitle) lastActionTitleRef.current = payload.actionTitle;
          setError(null);
        } else if (payload?.text && payload.text !== inputTextRef.current) {
          // New text must never sit above the previous result. The same or no text keeps it.
          beginRun();
          setInputText(payload.text);
          setOutputText("");
          setLastWasTranslate(false);
          setError(null);
        }
        setShowHistory(false);
        setShowModelMenu(false);
        setShowLangPicker(false);
        setShowTonePicker(false);

        if (paintRafRef.current !== null) {
          window.cancelAnimationFrame(paintRafRef.current);
          paintRafRef.current = null;
        }
        const flip = effectiveReduced ? null : computeFlipFrom(payload?.fromRect);
        if (effectiveReduced) {
          surfaceControls.set({ opacity: 0, x: 0, y: 0, scaleX: 1, scaleY: 1 });
        } else if (flip) {
          surfaceControls.set({ opacity: 0.9, ...flip });
        } else {
          surfaceControls.set({ opacity: 0, x: 0, y: 10, scaleX: 0.98, scaleY: 0.98 });
        }
        paintRafRef.current = window.requestAnimationFrame(() => {
          paintRafRef.current = null;
          void quickPainted();
          void surfaceControls.start(
            { opacity: 1, x: 0, y: 0, scaleX: 1, scaleY: 1 },
            effectiveReduced ? MORPH_REDUCED : MORPH_EXPAND
          );
        });
      }),
      onEvent("rital://quick-hidden", () => {
        if (paintRafRef.current !== null) {
          window.cancelAnimationFrame(paintRafRef.current);
          paintRafRef.current = null;
        }
        setWindowVisible(false);
        setShowModelMenu(false);
        stopSpeechRef.current();
        // Removes a waiting consent question or sign-in; a running answer continues.
        resumeGate.current.invalidate(() => setError(null));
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
          if (finalOut) {
            setLiveAnnouncement(`${lastActionTitleRef.current}: ${finalOut.slice(0, 160)}`);
            void addHistory(lastActionTitleRef.current, runInputRef.current, finalOut).then(() =>
              getHistory().then(setHistory).catch(() => {})
            );
          } else {
            setLiveAnnouncement(tRef.current.common.resultReady);
            getHistory().then(setHistory).catch(() => {});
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
      if (e.key !== "Escape") return;
      if (showModelMenuRef.current) {
        e.preventDefault();
        setShowModelMenu(false);
        modelButtonRef.current?.focus();
      } else if (showLangPickerRef.current) {
        e.preventDefault();
        setShowLangPicker(false);
      } else if (showTonePickerRef.current) {
        e.preventDefault();
        setShowTonePicker(false);
      } else if (showHistoryRef.current) {
        e.preventDefault();
        setShowHistory(false);
      } else {
        stopSpeechRef.current();
        void hideCurrentWindow("quick");
      }
    };
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("keydown", onKey);
      if (paintRafRef.current !== null) window.cancelAnimationFrame(paintRafRef.current);
      if (copyTimerRef.current !== null) window.clearTimeout(copyTimerRef.current);
      subs.forEach((p) => p.then((fn) => fn()));
    };
  }, [surfaceControls]);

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

  const runAction = async (
    action: WritingAction,
    toneOverride?: WritingTone,
    langOverride?: TranslationLanguage,
    engineOverride?: TranslationEngine
  ) => {
    const cleanInput = inputTextRef.current.trim();
    if (!cleanInput) return;
    const s = settingsRef.current;
    const targetLang = langOverride ?? activeTargetLang ?? s.defaultTranslateTarget;
    const effectiveEngine = engineOverride ?? s.translationEngine;
    const tone = toneOverride ?? activeTone;
    if (action === "translate") setActiveTargetLang(targetLang);
    if (action === "toneChange" && toneOverride) setActiveTone(toneOverride);

    const seq = beginRun();
    lastRunRef.current = { kind: "action", action, tone, langOverride, engineOverride };
    runInputRef.current = cleanInput;
    const title = s.customServiceTitles?.[action]?.trim() || t.actions[action];
    lastActionTitleRef.current = title;
    setError(null);
    setOutputText("");
    setShowHistory(false);
    setShowLangPicker(false);
    setShowTonePicker(false);
    setLastWasTranslate(action === "translate");

    if (action === "translate" && effectiveEngine !== "aiModel") {
      setIsStreaming(true);
      try {
        const res = await translateFree(cleanInput, targetLang, effectiveEngine, s.libreTranslateUrl);
        if (runSeq.current !== seq) return;
        setOutputText(res);
        setLiveAnnouncement(`${title}: ${res.slice(0, 160)}`);
        await addHistory(title, cleanInput, res).catch(() => {});
        setHistory(await getHistory().catch(() => []));
      } catch (err) {
        if (runSeq.current === seq) bindAiError(toAiError(err));
      } finally {
        if (runSeq.current === seq) setIsStreaming(false);
      }
      return;
    }

    const serviceOverride = s.customServicePrompts?.[action]?.trim();
    const reqId = crypto.randomUUID();
    activeReqId.current = reqId;
    streamOutputRef.current = "";
    setIsStreaming(true);

    try {
      await runAiStream({
        requestId: reqId,
        systemPrompt: serviceOverride ?? buildSystemPrompt(action, targetLang, tone),
        userPrompt: cleanInput,
        // Deep QuickPanel actions (Explain, Expand, Tone) pass fast: false
        fast: !DEEP_ACTIONS.has(action),
      });
    } catch (err) {
      if (activeReqId.current !== reqId) return;
      bindAiError(toAiError(err));
      setIsStreaming(false);
      activeReqId.current = null;
    }
  };

  const runCustomPrompt = async (prompt: CustomPrompt, textOverride?: string) => {
    const cleanInput = (textOverride ?? inputTextRef.current).trim();
    if (!cleanInput) return;
    beginRun();
    lastRunRef.current = { kind: "custom", prompt, userInput: cleanInput };
    runInputRef.current = cleanInput;
    lastActionTitleRef.current = prompt.title;
    setError(null);
    setOutputText("");
    setShowHistory(false);
    setShowLangPicker(false);
    setShowTonePicker(false);
    setLastWasTranslate(false);

    const reqId = crypto.randomUUID();
    activeReqId.current = reqId;
    streamOutputRef.current = "";
    setIsStreaming(true);

    try {
      await runAiStream({
        requestId: reqId,
        systemPrompt: prompt.instruction,
        userPrompt: cleanInput,
        // Custom prompts in QuickPanel pass fast: false
        fast: false,
      });
    } catch (err) {
      if (activeReqId.current !== reqId) return;
      bindAiError(toAiError(err));
      setIsStreaming(false);
      activeReqId.current = null;
    }
  };

  const runAsk = async (
    questionRaw: string,
    isFollowUp = false,
    prevOutputOverride?: string,
    baseTextOverride?: string
  ) => {
    const question = questionRaw.trim();
    if (!question) return;
    const baseText = (baseTextOverride ?? inputTextRef.current).trim();
    const prevOutput = (prevOutputOverride ?? outputText).trim();
    const s = settingsRef.current;

    beginRun();
    lastRunRef.current = { kind: "ask", question, isFollowUp, baseText, prevOutput };
    runInputRef.current = baseText || question;
    lastActionTitleRef.current = isFollowUp ? t.common.followUpToggle : t.actions.ask;
    setError(null);
    setOutputText("");
    setShowHistory(false);
    setShowLangPicker(false);
    setShowTonePicker(false);
    setLastWasTranslate(false);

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
        systemPrompt: buildSystemPrompt("ask", s.defaultTranslateTarget),
        userPrompt,
        // Ask AI & Follow-up in QuickPanel pass fast: false
        fast: false,
      });
    } catch (err) {
      if (activeReqId.current !== reqId) return;
      bindAiError(toAiError(err));
      setIsStreaming(false);
      activeReqId.current = null;
    }
  };

  // Renewed on every render so a resumed action reads current state.
  rerunRef.current = () => {
    const last = lastRunRef.current;
    if (!last) return;
    if (last.kind === "action") {
      void runAction(last.action, last.tone, last.langOverride, last.engineOverride);
    } else if (last.kind === "custom") {
      void runCustomPrompt(last.prompt, last.userInput);
    } else {
      void runAsk(last.question, last.isFollowUp, last.prevOutput, last.baseText);
    }
  };

  const runBuiltInTool = async (tool: "dictionary" | "wikipedia" | "webSearch") => {
    const cleanInput = inputTextRef.current.trim();
    if (!cleanInput) return;
    if (tool === "webSearch") {
      await openExternalUrl(`https://www.google.com/search?q=${encodeURIComponent(cleanInput)}`);
      return;
    }
    const seq = beginRun();
    runInputRef.current = cleanInput;
    const title = t.actions[tool];
    lastActionTitleRef.current = title;
    setError(null);
    setOutputText("");
    setShowHistory(false);
    setShowLangPicker(false);
    setShowTonePicker(false);
    setLastWasTranslate(false);
    setIsStreaming(true);

    try {
      const result =
        tool === "dictionary"
          ? await lookupDictionary(cleanInput)
          : await lookupWikipedia(cleanInput);
      if (runSeq.current !== seq) return;
      const formatted = formatDictionaryOutput(result);
      setOutputText(formatted);
      setLiveAnnouncement(`${title}: ${formatted.slice(0, 160)}`);
      if (formatted) {
        await addHistory(title, cleanInput, formatted).catch(() => {});
        setHistory(await getHistory().catch(() => []));
      }
    } catch (err) {
      if (runSeq.current === seq) bindAiError(toAiError(err));
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const switchEngine = async (engine: TranslationEngine) => {
    await updateSettings({ translationEngine: engine });
    if (inputTextRef.current.trim()) await runAction("translate", undefined, undefined, engine);
  };

  const activeProfile = settings.savedModels.find((m) => m.id === settings.activeSavedModelId);
  const activeProvider = activeProfile?.provider ?? settings.selectedProvider;
  const activeLabel = activeModelLabel(settings, catalog);
  const isRtl = settings.uiLanguage === "ar";

  const modelMenuOptions = useMemo(() => {
    const all: { id: string; label: string; provider: AIProvider; isAuto: boolean }[] = [
      { id: "__auto__", label: providerName("auto", isRtl), provider: "auto", isAuto: true },
      ...settings.savedModels.map((p) => ({
        id: p.id,
        label: p.name,
        provider: p.provider,
        isAuto: false,
      })),
    ];
    const q = modelQuery.trim().toLowerCase();
    if (!q) return all;
    return all.filter(
      (opt) => opt.label.toLowerCase().includes(q) || opt.provider.toLowerCase().includes(q)
    );
  }, [isRtl, modelQuery, settings.savedModels]);

  useEffect(() => {
    if (modelHighlightIdx >= modelMenuOptions.length) {
      setModelHighlightIdx(Math.max(0, modelMenuOptions.length - 1));
    }
  }, [modelHighlightIdx, modelMenuOptions.length]);

  const selectModelOption = async (opt: { id: string; provider: AIProvider; isAuto: boolean }) => {
    setShowModelMenu(false);
    modelButtonRef.current?.focus();
    if (opt.isAuto) {
      await updateSettings({ activeSavedModelId: null, selectedProvider: "auto" });
    } else {
      await updateSettings({ activeSavedModelId: opt.id, selectedProvider: opt.provider });
    }
  };

  const inputDir = inputText.trim()
    ? isArabicText(inputText)
      ? "rtl"
      : "ltr"
    : isRtl
    ? "rtl"
    : "ltr";

  const focusRing = "outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";
  const headerIconBtn = `w-7 h-7 rounded-lg border border-[var(--control-border)] bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)] flex items-center justify-center cursor-pointer transition-colors duration-150 ${focusRing}`;

  return (
    <div className="w-screen h-screen p-2.5 bg-transparent">
      <div className="sr-only" aria-live="polite" aria-atomic="true">
        {liveAnnouncement}
      </div>

      <motion.div
        animate={surfaceControls}
        style={{ transformOrigin: "center center" }}
        className="w-full h-full"
      >
        <ObsidianSurface
          streaming={isStreaming}
          visible={windowVisible}
          className="w-full h-full flex flex-col p-3 gap-2 overflow-hidden"
        >
          {/* Draggable Top Bar */}
          <div data-tauri-drag-region className="flex items-center justify-between gap-2 cursor-grab active:cursor-grabbing">
            <div className="flex items-center gap-2">
              <RitalLogo size={24} accentColor={primaryHex} />
              <span className="font-bold text-sm tracking-tight">RitalAI</span>
            </div>

            <div className="flex items-center gap-1.5 relative">
              {/* Saved Model Switcher */}
              <div ref={modelMenuWrapRef} className="relative">
                <button
                  ref={modelButtonRef}
                  type="button"
                  aria-label={t.common.selectModel}
                  aria-expanded={showModelMenu}
                  aria-haspopup="menu"
                  onClick={() => setShowModelMenu((v) => !v)}
                  className={`border border-[var(--control-border)] bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)] px-2.5 py-1 rounded-full flex items-center gap-1.5 text-[11px] cursor-pointer max-w-[175px] transition-colors duration-150 ${focusRing}`}
                >
                  <ProviderBrandIcon provider={activeProvider} size={14} />
                  <span className="truncate">{activeLabel}</span>
                  <ChevronDown
                    size={11}
                    className={`shrink-0 transition-transform duration-200 motion-reduce:transition-none ${showModelMenu ? "rotate-180" : ""}`}
                  />
                </button>

                <AnimatePresence>
                  {showModelMenu && (
                    <motion.div
                      key="quick-model-menu"
                      role="menu"
                      aria-label={t.common.selectModel}
                      initial={reducedMotion ? { opacity: 0 } : { opacity: 0, y: -6, scale: 0.97 }}
                      animate={{ opacity: 1, y: 0, scale: 1 }}
                      exit={
                        reducedMotion
                          ? { opacity: 0, transition: morphTransition(MORPH_EXIT, true) }
                          : { opacity: 0, y: -6, scale: 0.98, transition: morphTransition(MORPH_EXIT, false) }
                      }
                      transition={morphTransition(MORPH_SNAP, reducedMotion)}
                      style={{ transformOrigin: isRtl ? "top left" : "top right" }}
                      className="obsidian-surface absolute top-8 end-0 w-60 rounded-xl p-1.5 z-40 shadow-2xl border border-[var(--control-border)] space-y-1.5"
                    >
                      <div className="flex items-center gap-1.5 rounded-lg px-2 py-1 bg-[var(--input-bg)] border border-[var(--control-border)]">
                        <Search size={12} className="text-[var(--text-muted)] shrink-0" />
                        <input
                          ref={modelSearchRef}
                          value={modelQuery}
                          onChange={(e) => {
                            setModelQuery(e.target.value);
                            setModelHighlightIdx(0);
                          }}
                          onKeyDown={(e) => {
                            if (e.key === "ArrowDown") {
                              e.preventDefault();
                              if (modelMenuOptions.length > 0) {
                                setModelHighlightIdx((i) => (i + 1) % modelMenuOptions.length);
                              }
                            } else if (e.key === "ArrowUp") {
                              e.preventDefault();
                              if (modelMenuOptions.length > 0) {
                                setModelHighlightIdx((i) => (i - 1 + modelMenuOptions.length) % modelMenuOptions.length);
                              }
                            } else if (e.key === "Home") {
                              e.preventDefault();
                              setModelHighlightIdx(0);
                            } else if (e.key === "End" && modelMenuOptions.length > 0) {
                              e.preventDefault();
                              setModelHighlightIdx(modelMenuOptions.length - 1);
                            } else if (e.key === "Enter" && modelMenuOptions[modelHighlightIdx]) {
                              e.preventDefault();
                              void selectModelOption(modelMenuOptions[modelHighlightIdx]);
                            }
                          }}
                          placeholder={t.common.modelSearchPlaceholder}
                          aria-label={t.common.modelSearchPlaceholder}
                          className={`flex-1 bg-transparent border-0 text-[11px] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] rounded ${focusRing}`}
                        />
                      </div>

                      <div className="max-h-52 overflow-y-auto space-y-0.5">
                        {modelMenuOptions.length === 0 ? (
                          <div className="text-[11px] text-[var(--text-muted)] text-center py-2">
                            {t.common.noResults}
                          </div>
                        ) : (
                          modelMenuOptions.map((opt, idx) => {
                            const selected = opt.isAuto
                              ? activeProvider === "auto"
                              : opt.id === settings.activeSavedModelId;
                            const highlighted = idx === modelHighlightIdx;
                            return (
                              <button
                                key={opt.id}
                                type="button"
                                role="menuitem"
                                onMouseEnter={() => setModelHighlightIdx(idx)}
                                onClick={() => void selectModelOption(opt)}
                                className={`w-full px-2.5 py-1.5 rounded-lg flex items-center justify-between text-xs cursor-pointer border-0 transition-colors duration-150 text-[var(--text-primary)] ${focusRing} ${
                                  selected || highlighted
                                    ? "bg-[var(--control-bg-active)]"
                                    : "bg-transparent hover:bg-[var(--control-bg-hover)]"
                                } ${selected ? "font-semibold" : ""}`}
                              >
                                <span className="flex items-center gap-2 truncate">
                                  <ProviderBrandIcon provider={opt.provider} size={14} />
                                  <span className="truncate">{opt.label}</span>
                                </span>
                                {selected && <Check size={12} style={{ color: "var(--accent-text)" }} />}
                              </button>
                            );
                          })
                        )}
                      </div>
                    </motion.div>
                  )}
                </AnimatePresence>
              </div>

              <button
                type="button"
                onClick={() => void collapseQuickToPopup(inputText)}
                aria-label={t.common.collapseToCompact}
                className={headerIconBtn}
                title={t.common.collapseToCompact}
              >
                <Minimize2 size={13} />
              </button>
              <button
                type="button"
                onClick={() => setShowHistory((v) => !v)}
                aria-label={t.common.history}
                aria-pressed={showHistory}
                className={headerIconBtn}
                style={showHistory ? { color: "var(--accent-text)", borderColor: "var(--accent-text)" } : undefined}
                title={t.common.history}
              >
                <History size={14} />
              </button>
              <button
                type="button"
                onClick={() => void openAppWindow("settings")}
                aria-label={t.common.settings}
                className={headerIconBtn}
                title={t.common.settings}
              >
                <Settings size={14} />
              </button>
              <button
                type="button"
                onClick={() => {
                  stopSpeechRef.current();
                  void hideCurrentWindow("quick");
                }}
                aria-label={t.common.close}
                className={headerIconBtn}
                title={t.common.close}
              >
                <X size={14} />
              </button>
            </div>
          </div>

          <AnimatePresence mode="wait" initial={false}>
            {showHistory ? (
              <motion.div
                key="quick-history"
                initial={reducedMotion ? { opacity: 0 } : { opacity: 0, x: isRtl ? -14 : 14 }}
                animate={{ opacity: 1, x: 0 }}
                exit={
                  reducedMotion
                    ? { opacity: 0, transition: morphTransition(MORPH_EXIT, true) }
                    : { opacity: 0, x: isRtl ? -10 : 10, transition: morphTransition(MORPH_EXIT, false) }
                }
                transition={morphTransition(MORPH_SURFACE, reducedMotion)}
                className="flex-1 flex flex-col gap-2 overflow-hidden"
              >
                <div className="flex items-center justify-between">
                  <span className="text-xs font-semibold text-[var(--text-secondary)]">{t.common.history}</span>
                  <button
                    type="button"
                    onClick={async () => {
                      await clearHistory();
                      setHistory([]);
                    }}
                    className={`text-xs flex items-center gap-1 cursor-pointer bg-transparent border-0 rounded ${focusRing}`}
                    style={{ color: "var(--status-danger)" }}
                  >
                    <Trash2 size={12} />
                    {t.common.clearHistory}
                  </button>
                </div>
                <div className="flex-1 overflow-y-auto space-y-2 pe-1">
                  {history.length === 0 ? (
                    <div className="text-center text-xs text-[var(--text-muted)] py-10">{t.common.emptyHistory}</div>
                  ) : (
                    history.map((item) => (
                      <button
                        key={item.id}
                        type="button"
                        onClick={() => {
                          beginRun();
                          setError(null);
                          setInputText(item.inputPreview);
                          setOutputText(item.outputText);
                          setShowHistory(false);
                        }}
                        className={`w-full text-start border border-[var(--control-border)] bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)] p-2.5 rounded-xl space-y-1 cursor-pointer transition-colors duration-150 ${focusRing}`}
                      >
                        <div className="text-[11px] font-semibold" style={{ color: "var(--accent-text)" }}>
                          {item.actionTitle}
                        </div>
                        <div className="text-xs text-[var(--text-muted)] truncate">{item.inputPreview}</div>
                        <div className="text-xs line-clamp-2">{item.outputText}</div>
                      </button>
                    ))
                  )}
                </div>
              </motion.div>
            ) : (
              <motion.div
                key="quick-main"
                initial={reducedMotion ? { opacity: 0 } : { opacity: 0, x: isRtl ? 14 : -14 }}
                animate={{ opacity: 1, x: 0 }}
                exit={
                  reducedMotion
                    ? { opacity: 0, transition: morphTransition(MORPH_EXIT, true) }
                    : { opacity: 0, x: isRtl ? 10 : -10, transition: morphTransition(MORPH_EXIT, false) }
                }
                transition={morphTransition(MORPH_SURFACE, reducedMotion)}
                className="flex-1 flex flex-col gap-2 overflow-hidden"
              >
                {/* Input Area */}
                <textarea
                  dir={inputDir}
                  value={inputText}
                  onChange={(e) => {
                    invalidateOnTextEdit();
                    setInputText(e.target.value);
                  }}
                  placeholder={t.common.inputPlaceholder}
                  aria-label={t.common.inputPlaceholder}
                  className={`w-full h-20 shrink-0 rounded-xl border border-[var(--control-border)] bg-[var(--input-bg)] p-2.5 text-sm resize-none selectable text-[var(--text-primary)] placeholder:text-[var(--text-muted)] ${focusRing}`}
                />

                {/* Balanced 4x3 Rounded Tile Grid */}
                {(() => {
                  const base = settings.serviceOrder?.length ? settings.serviceOrder : ALL_SERVICES;
                  const disabled = new Set(settings.disabledServices ?? []);
                  const enabled = base.filter((a) => !disabled.has(a));
                  const list = enabled.length > 0 ? enabled : ALL_SERVICES;
                  const items: ServiceTileItem[] = list.map((action) => ({
                    id: action,
                    label: settings.customServiceTitles?.[action]?.trim() || t.actions[action],
                    iconId: action,
                    isActive: action === "toneChange" && showTonePicker,
                    onClick: () => {
                      if (action === "toneChange") {
                        setShowTonePicker((v) => !v);
                        return;
                      }
                      void runAction(action);
                    },
                  }));
                  const builtIns = new Set(settings.enabledBuiltInExtensions ?? []);
                  if (builtIns.has("dictionary")) {
                    items.push({
                      id: "dictionary",
                      label: t.actions.dictionary,
                      iconId: "dictionary",
                      onClick: () => void runBuiltInTool("dictionary"),
                    });
                  }
                  if (builtIns.has("wikipedia")) {
                    items.push({
                      id: "wikipedia",
                      label: t.actions.wikipedia,
                      iconId: "wikipedia",
                      onClick: () => void runBuiltInTool("wikipedia"),
                    });
                  }
                  if (builtIns.has("webSearch")) {
                    items.push({
                      id: "webSearch",
                      label: t.actions.webSearch,
                      customIcon: <Search size={17} strokeWidth={1.85} />,
                      onClick: () => void runBuiltInTool("webSearch"),
                    });
                  }
                  return <ServiceTileGrid items={items} columns={4} compact accentColor={primaryHex} />;
                })()}

                {/* Tone chips when Tone is expanded */}
                <AnimatePresence initial={false}>
                  {showTonePicker && (
                    <motion.div
                      key="quick-tone-picker"
                      initial={reducedMotion ? { opacity: 0 } : { opacity: 0, y: -6, scale: 0.97 }}
                      animate={{ opacity: 1, y: 0, scale: 1 }}
                      exit={
                        reducedMotion
                          ? { opacity: 0, transition: morphTransition(MORPH_EXIT, true) }
                          : { opacity: 0, y: -6, scale: 0.98, transition: morphTransition(MORPH_EXIT, false) }
                      }
                      transition={morphTransition(MORPH_SNAP, reducedMotion)}
                      style={{ transformOrigin: "top center" }}
                      className="flex items-center gap-1.5 flex-wrap border border-[var(--control-border)] bg-[var(--control-bg)] rounded-xl p-2 shrink-0"
                      role="group"
                      aria-label={t.actions.toneChange}
                    >
                      {TONES_ORDER.map((tone) => (
                        <button
                          key={tone}
                          type="button"
                          onClick={() => void runAction("toneChange", tone)}
                          className={`px-2 py-1 rounded-lg text-[11px] cursor-pointer border transition-colors duration-150 ${focusRing} ${
                            activeTone === tone
                              ? "border-[var(--accent-text)] bg-[var(--control-bg-active)] text-[var(--text-primary)] font-semibold"
                              : "border-transparent bg-transparent hover:bg-[var(--control-bg-hover)] text-[var(--text-secondary)]"
                          }`}
                        >
                          {t.tones[tone]}
                        </button>
                      ))}
                    </motion.div>
                  )}
                </AnimatePresence>

                {/* Custom Prompts strip (fast: false) */}
                {settings.customPrompts.length > 0 && (
                  <div className="flex items-center gap-1.5 overflow-x-auto pb-0.5 shrink-0">
                    {settings.customPrompts.map((cp) => (
                      <button
                        key={cp.id}
                        type="button"
                        onClick={() => void runCustomPrompt(cp)}
                        className={`shrink-0 px-2.5 py-1 rounded-full border border-[var(--control-border)] bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)] text-[11px] flex items-center gap-1 cursor-pointer transition-colors duration-150 ${focusRing}`}
                      >
                        <Sparkles size={11} style={{ color: "var(--accent-text)" }} />
                        <span>{cp.title}</span>
                      </button>
                    ))}
                  </div>
                )}

                {/* Ask AI / Follow-up Bar */}
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    if (!askText.trim()) return;
                    const q = askText.trim();
                    setAskText("");
                    void runAsk(q, Boolean(followUpMode && outputText.trim()));
                  }}
                  className="flex items-center gap-2 border border-[var(--control-border)] bg-[var(--input-bg)] rounded-xl px-3 py-1.5 shrink-0"
                >
                  {outputText.trim() && (
                    <button
                      type="button"
                      onClick={() => setFollowUpMode((v) => !v)}
                      aria-pressed={followUpMode}
                      className={`px-2 py-0.5 rounded-md text-[11px] font-semibold border cursor-pointer shrink-0 transition-colors duration-150 ${focusRing} ${
                        followUpMode
                          ? "border-[var(--accent-text)] bg-[var(--control-bg-active)] text-[var(--text-primary)]"
                          : "border-transparent bg-transparent text-[var(--text-muted)] hover:text-[var(--text-primary)]"
                      }`}
                    >
                      {t.common.followUpToggle}
                    </button>
                  )}
                  <input
                    value={askText}
                    onChange={(e) => {
                      invalidateOnTextEdit();
                      setAskText(e.target.value);
                    }}
                    placeholder={followUpMode && outputText.trim() ? t.common.followUpPlaceholder : t.common.askPlaceholder}
                    aria-label={followUpMode && outputText.trim() ? t.common.followUpPlaceholder : t.common.askPlaceholder}
                    className={`flex-1 bg-transparent border-0 text-xs text-[var(--text-primary)] placeholder:text-[var(--text-muted)] rounded ${focusRing}`}
                  />
                  <motion.button
                    type="submit"
                    disabled={!askText.trim()}
                    whileTap={reducedMotion || !askText.trim() ? undefined : { scale: 0.96 }}
                    aria-label={t.common.sendAsk}
                    title={t.common.sendAsk}
                    className={`w-6 h-6 rounded-lg flex items-center justify-center border border-[var(--control-border)] cursor-pointer shrink-0 disabled:opacity-45 ${focusRing}`}
                    style={{ background: accentGrad, color: "var(--accent-on-primary)" }}
                  >
                    <Send size={12} />
                  </motion.button>
                </form>

                {/* Output Card */}
                <div className="flex-1 min-h-0 obsidian-card rounded-xl p-2.5 flex flex-col gap-2 overflow-hidden">
                  {lastWasTranslate && (
                    <div className="space-y-1.5 shrink-0">
                      <div className="flex items-center gap-1.5 flex-wrap">
                        <button
                          type="button"
                          aria-expanded={showLangPicker}
                          onClick={() => setShowLangPicker((v) => !v)}
                          className={`px-2 py-1 rounded-lg flex items-center gap-1 text-[11px] cursor-pointer border border-[var(--accent-text)] bg-[var(--control-bg-active)] font-semibold transition-colors duration-150 ${focusRing}`}
                        >
                          <span>{getLanguageMeta(activeTargetLang).flag}</span>
                          <span>
                            {isRtl
                              ? getLanguageMeta(activeTargetLang).ar
                              : getLanguageMeta(activeTargetLang).en}
                          </span>
                          <ChevronDown
                            size={11}
                            className={`transition-transform duration-200 motion-reduce:transition-none ${showLangPicker ? "rotate-180" : ""}`}
                          />
                        </button>
                        {settings.enabledTranslationEngines.map((eng) => (
                          <button
                            key={eng}
                            type="button"
                            onClick={() => void switchEngine(eng)}
                            aria-pressed={settings.translationEngine === eng}
                            className={`px-2 py-1 rounded-lg flex items-center gap-1 text-[11px] cursor-pointer border transition-colors duration-150 ${focusRing} ${
                              settings.translationEngine === eng
                                ? "border-[var(--accent-text)] bg-[var(--control-bg-active)] font-semibold"
                                : "border-transparent bg-transparent hover:bg-[var(--control-bg-hover)] opacity-85"
                            }`}
                          >
                            <TranslationEngineIcon engine={eng} size={13} />
                            <span>{t.engines[eng]}</span>
                          </button>
                        ))}
                      </div>
                      <AnimatePresence initial={false}>
                        {showLangPicker && (
                          <motion.div
                            key="quick-lang-picker"
                            initial={reducedMotion ? { opacity: 0 } : { opacity: 0, y: -6, scale: 0.97 }}
                            animate={{ opacity: 1, y: 0, scale: 1 }}
                            exit={
                              reducedMotion
                                ? { opacity: 0, transition: morphTransition(MORPH_EXIT, true) }
                                : { opacity: 0, y: -6, scale: 0.98, transition: morphTransition(MORPH_EXIT, false) }
                            }
                            transition={morphTransition(MORPH_SNAP, reducedMotion)}
                            style={{ transformOrigin: "top center" }}
                          >
                            <SmartLanguagePicker
                              uiLanguage={settings.uiLanguage}
                              selectedLanguage={activeTargetLang}
                              pinnedLanguages={settings.pinnedTranslationLanguages}
                              reducedMotion={reducedMotion}
                              onSelect={(lang) => void runAction("translate", undefined, lang)}
                              onTogglePin={async (lang) => {
                                const cur = settings.pinnedTranslationLanguages ?? [];
                                const next = cur.includes(lang)
                                  ? cur.length > 1
                                    ? cur.filter((x) => x !== lang)
                                    : cur
                                  : [...cur, lang];
                                await updateSettings({ pinnedTranslationLanguages: next });
                              }}
                            />
                          </motion.div>
                        )}
                      </AnimatePresence>
                    </div>
                  )}

                  <div className="flex-1 min-h-[58px] overflow-y-auto pe-1">
                    {error && !outputText ? (
                      <AiNotice
                        error={error}
                        lang={settings.uiLanguage}
                        accent={accentGrad}
                        onAgree={() => void agreeToFreeSource()}
                        prepareResume={prepareResume}
                      />
                    ) : isStreaming && !outputText ? (
                      <AuraShimmer lines={4} />
                    ) : (
                      <AutoDirText text={outputText} className="text-sm" fallbackDir={inputDir} />
                    )}
                  </div>

                  {/* The part that arrived before the error stays above it */}
                  {error && outputText && (
                    <div className="shrink-0 max-h-[110px] overflow-y-auto">
                      <AiNotice
                        error={error}
                        lang={settings.uiLanguage}
                        accent={accentGrad}
                        onAgree={() => void agreeToFreeSource()}
                        prepareResume={prepareResume}
                      />
                    </div>
                  )}

                  <div className="flex items-center justify-between pt-2 border-t border-[var(--surface-border)] shrink-0">
                    <div className="flex items-center gap-2">
                      <motion.button
                        type="button"
                        disabled={!outputText}
                        whileTap={reducedMotion || !outputText ? undefined : { scale: 0.96 }}
                        onClick={async () => {
                          if (!outputText) return;
                          if (copyTimerRef.current !== null) window.clearTimeout(copyTimerRef.current);
                          const ok = await copyToClipboard(outputText).then(
                            () => true,
                            () => false
                          );
                          setCopyState(ok ? "ok" : "failed");
                          copyTimerRef.current = window.setTimeout(() => {
                            copyTimerRef.current = null;
                            setCopyState("idle");
                          }, 1400);
                        }}
                        className={`border border-[var(--control-border)] bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)] px-2.5 py-1.5 rounded-lg text-xs flex items-center gap-1.5 cursor-pointer disabled:opacity-45 transition-colors duration-150 ${focusRing}`}
                      >
                        <AnimatePresence mode="popLayout" initial={false}>
                          {copyState === "ok" ? (
                            <motion.span
                              key="copy-ok"
                              initial={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
                              animate={reducedMotion ? { opacity: 1 } : { opacity: 1, scale: 1, filter: "blur(0px)" }}
                              exit={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
                              transition={morphTransition(MORPH_SNAP, reducedMotion)}
                              className="inline-flex items-center"
                            >
                              <Check size={12} style={{ color: "var(--status-success)" }} />
                            </motion.span>
                          ) : (
                            <motion.span
                              key="copy-idle"
                              initial={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
                              animate={reducedMotion ? { opacity: 1 } : { opacity: 1, scale: 1, filter: "blur(0px)" }}
                              exit={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
                              transition={morphTransition(MORPH_SNAP, reducedMotion)}
                              className="inline-flex items-center"
                            >
                              <Copy size={12} />
                            </motion.span>
                          )}
                        </AnimatePresence>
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
                        disabled={!outputText}
                        whileTap={reducedMotion || !outputText ? undefined : { scale: 0.96 }}
                        onClick={() =>
                          outputText &&
                          void replaceSelectedText(outputText).catch((err) => bindAiError(toAiError(err)))
                        }
                        className={`px-3.5 py-1.5 rounded-lg text-xs flex items-center gap-1.5 cursor-pointer border border-[var(--control-border)] font-semibold shadow-sm disabled:opacity-45 ${focusRing}`}
                        style={{ background: accentGrad, color: "var(--accent-on-primary)" }}
                      >
                        <Replace size={13} />
                        <span>{t.common.replace}</span>
                      </motion.button>
                    </div>

                    <div className="flex items-center gap-1.5">
                      {readAloudEnabled && (
                        <button
                          type="button"
                          onClick={() => speech.toggle(outputText || inputText)}
                          aria-label={speech.isSpeaking ? t.common.stopSpeaking : t.common.speak}
                          aria-pressed={speech.isSpeaking}
                          title={speech.isSpeaking ? t.common.stopSpeaking : t.common.speak}
                          className={headerIconBtn}
                          style={
                            speech.isSpeaking
                              ? { color: "var(--accent-text)", borderColor: "var(--accent-text)" }
                              : undefined
                          }
                        >
                          <AnimatePresence mode="popLayout" initial={false}>
                            {speech.isSpeaking ? (
                              <motion.span
                                key="speak-stop"
                                initial={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
                                animate={reducedMotion ? { opacity: 1 } : { opacity: 1, scale: 1, filter: "blur(0px)" }}
                                exit={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
                                transition={morphTransition(MORPH_SNAP, reducedMotion)}
                                className="inline-flex items-center"
                              >
                                <Square size={11} />
                              </motion.span>
                            ) : (
                              <motion.span
                                key="speak-play"
                                initial={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
                                animate={reducedMotion ? { opacity: 1 } : { opacity: 1, scale: 1, filter: "blur(0px)" }}
                                exit={reducedMotion ? { opacity: 0 } : { opacity: 0, scale: 0.25, filter: "blur(4px)" }}
                                transition={morphTransition(MORPH_SNAP, reducedMotion)}
                                className="inline-flex items-center"
                              >
                                <Volume2 size={13} />
                              </motion.span>
                            )}
                          </AnimatePresence>
                        </button>
                      )}
                      {isStreaming && (
                        <button
                          type="button"
                          onClick={beginRun}
                          aria-label={t.common.stop}
                          title={t.common.stop}
                          className={headerIconBtn}
                          style={{ color: "var(--status-danger)" }}
                        >
                          <Square size={12} />
                        </button>
                      )}
                    </div>
                  </div>
                </div>
              </motion.div>
            )}
          </AnimatePresence>
        </ObsidianSurface>
      </motion.div>
    </div>
  );
};
