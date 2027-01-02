import React, { useEffect, useMemo, useRef, useState } from "react";
import { AnimatePresence, motion, useAnimationControls, useReducedMotion } from "framer-motion";
import {
  BookOpen,
  Check,
  ClipboardPaste,
  Copy,
  ExternalLink,
  Globe,
  History,
  Languages,
  Minimize2,
  Puzzle,
  Replace,
  RotateCcw,
  ScanText,
  Search,
  Send,
  Settings,
  Sparkles,
  Square,
  TriangleAlert,
  Volume2,
  X,
  Zap,
} from "lucide-react";
import { AuraShimmer, AutoDirText, ObsidianSurface } from "../components/AuraChrome";
import { AiNotice } from "../components/AiNotice";
import { ProviderBrandIcon } from "../components/ProviderBrandIcon";
import { RitalLogo } from "../components/RitalLogo";
import { SmartLanguagePicker } from "../components/SmartLanguagePicker";
import { TranslationEngineIcon } from "../components/TranslationEngineIcon";
import { VoiceButton } from "../components/menu/VoiceButton";
import { SmartCard } from "../components/menu/cards";
import { ActionRow } from "../components/app/ActionRow";
import { containsMostlyArabic } from "../lib/popup/detect";
import { countUse, loadRecentLanguages, rememberLanguage } from "../lib/popup/storage";
import { HistoryScreen } from "../components/app/History";
import type { Tool } from "../components/app/Home";
import { useSpeech } from "../hooks/useSpeech";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { useStrings } from "../lib/i18n";
import {
  MORPH_EXPAND,
  MORPH_EXIT,
  MORPH_REDUCED,
  MORPH_SNAP,
  morphTransition,
} from "../lib/motion";
import { activeModelLabel, getProviderMeta, providerName, useCatalog } from "../lib/providers";
import { ALL_LANGUAGES, ALL_SERVICES, getLanguageMeta } from "../lib/languages";
import { isShown } from "../lib/popup/tools";
import { createResumeGate, targetLanguages } from "../lib/popup/core";
import { fieldDir, isArabicText } from "../lib/themes";
import { toJpegBase64 } from "../lib/vision";
import {
  addHistory,
  buildPrompt,
  cancelAiStream,
  collapseQuickToPopup,
  copyToClipboard,
  detectSmartContext,
  hasProviderKey,
  openProviderSettings,
  readFromClipboard,
  runJsonExtension,
  getLastSnip,
  getSystemReduceMotion,
  hideCurrentWindow,
  lookupDictionary,
  lookupWikipedia,
  onEvent,
  openAppWindow,
  openExternalUrl,
  quickPainted,
  readImageText,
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
  ExternalExtension,
  SmartContextDetection,
  HistoryItem,
  ImageText,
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
  | { kind: "image"; image: Blob }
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

/** The workspace: the quick window shows it alone, the main window inside a tool's page. */
export const QuickPanel: React.FC<{
  embedded?: boolean;
  /** Opened from one card: only that tool is offered. */
  tool?: Tool | null;
  seed?: HistoryItem;
}> = ({ embedded = false, tool = null, seed }) => {
  /** "More" also reveals the dictionary, search and extension chips. */
  const [showAllTools, setShowAllTools] = useState(false);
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
  const [inputText, setInputText] = useState(seed?.inputPreview ?? "");
  const [askText, setAskText] = useState("");
  const [outputText, setOutputText] = useState(seed?.outputText ?? "");
  const [liveAnnouncement, setLiveAnnouncement] = useState("");
  const [isStreaming, setIsStreaming] = useState(false);
  const [error, setError] = useState<AiError | null>(null);
  const [copyState, setCopyState] = useState<"idle" | "ok" | "failed">("idle");
  const [showHistory, setShowHistory] = useState(false);
  const [showModelMenu, setShowModelMenu] = useState(false);
  const [modelQuery, setModelQuery] = useState("");
  const [modelHighlightIdx, setModelHighlightIdx] = useState(0);
  const [showLangPicker, setShowLangPicker] = useState(false);
  const [activeTone, setActiveTone] = useState<WritingTone>("professional");
  const [activeTargetLang, setActiveTargetLang] = useState<TranslationLanguage>("auto");
  const [smart, setSmart] = useState<SmartContextDetection | null>(null);
  const [smartCopied, setSmartCopied] = useState<string | null>(null);
  const [needsKey, setNeedsKey] = useState(false);
  const [activeAction, setActiveAction] = useState<WritingAction | null>(null);
  const [readingImage, setReadingImage] = useState(false);
  /** What to say about the last image that was read. */
  const [imageNote, setImageNote] = useState<ImageText | null>(null);
  const imageRef = useRef<HTMLInputElement | null>(null);
  /** The image last read, which can also be analysed. "snip" stays on the Rust side until then. */
  const [image, setImage] = useState<Blob | "snip" | null>(null);
  /** The dictionary's or Wikipedia's own page. */
  const [sourceUrl, setSourceUrl] = useState<string | null>(null);
  const askRef = useRef<HTMLInputElement | null>(null);
  const inputRef = useRef<HTMLTextAreaElement | null>(null);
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
  const accent = "var(--accent-primary)";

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
    lastRunRef.current = null;
    setSourceUrl(null);
    setActiveAction(null);
    resumeGate.current.beginRun();
    return runSeq.current;
  };

  useEffect(() => {
    getSystemReduceMotion()
      .then((val) => {
        setSystemReduceMotion(Boolean(val));
      })
      .catch(() => {});

    if (!embedded) {
      paintRafRef.current = window.requestAnimationFrame(() => {
        paintRafRef.current = null;
        void quickPainted();
      });
    }

    const quickSubs = embedded ? [] : [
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
        setImageNote(payload?.ocr ?? null);
        setImage(payload?.ocr?.captured ? "snip" : null);
        setShowHistory(false);
        setShowModelMenu(false);
        setShowLangPicker(false);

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
    ];
    const subs = [
      ...quickSubs,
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
            void addHistory(lastActionTitleRef.current, runInputRef.current, finalOut).catch(() => {});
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
      if (e.key !== "Escape" || e.defaultPrevented) return;
      if (showModelMenuRef.current) {
        e.preventDefault();
        setShowModelMenu(false);
        modelButtonRef.current?.focus();
      } else if (showLangPickerRef.current) {
        e.preventDefault();
        setShowLangPicker(false);
      } else if (showHistoryRef.current) {
        e.preventDefault();
        setShowHistory(false);
      } else if (!embedded) {
        stopSpeechRef.current();
        void hideCurrentWindow("quick");
      }
    };
    window.addEventListener("keydown", onKey, true);
    return () => {
      window.removeEventListener("keydown", onKey, true);
      if (paintRafRef.current !== null) window.cancelAnimationFrame(paintRafRef.current);
      if (copyTimerRef.current !== null) window.clearTimeout(copyTimerRef.current);
      subs.forEach((p) => p.then((fn) => fn()));
      // Leaving the page ends its run.
      if (embedded && activeReqId.current) void cancelAiStream(activeReqId.current);
    };
  }, [surfaceControls, embedded]);

  const converterOn = settings.enabledBuiltInExtensions.includes("smartConverter");
  useEffect(() => {
    let live = true;
    setSmartCopied(null);
    if (!converterOn || !inputText.trim()) {
      setSmart(null);
      return;
    }
    const timer = window.setTimeout(() => {
      void detectSmartContext(inputText, settingsRef.current.uiLanguage)
        .then((found) => live && setSmart(found))
        .catch(() => {});
    }, 350);
    return () => {
      live = false;
      window.clearTimeout(timer);
    };
  }, [inputText, converterOn]);

  useEffect(() => {
    let live = true;
    const provider = settings.selectedProvider;
    if (!getProviderMeta(provider).requiresApiKey || settings.activeSavedModelId) {
      setNeedsKey(false);
      return;
    }
    void hasProviderKey(provider)
      .then((has) => live && setNeedsKey(!has))
      .catch(() => {});
    return () => {
      live = false;
    };
  }, [settings.selectedProvider, settings.activeSavedModelId, windowVisible]);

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
    setActiveAction(action);
    countUse(action);
    runInputRef.current = cleanInput;
    const title = s.customServiceTitles?.[action]?.trim() || t.actions[action];
    lastActionTitleRef.current = title;
    setError(null);
    setOutputText("");
    setShowHistory(false);
    setShowLangPicker(false);
    setLastWasTranslate(action === "translate");

    if (action === "translate" && effectiveEngine !== "aiModel") {
      setIsStreaming(true);
      try {
        const res = await translateFree(cleanInput, targetLang, effectiveEngine, s.libreTranslateUrl);
        if (runSeq.current !== seq) return;
        setOutputText(res);
        setLiveAnnouncement(`${title}: ${res.slice(0, 160)}`);
        await addHistory(title, cleanInput, res).catch(() => {});
      } catch (err) {
        if (runSeq.current === seq) bindAiError(toAiError(err));
      } finally {
        if (runSeq.current === seq) setIsStreaming(false);
      }
      return;
    }

    const reqId = crypto.randomUUID();
    activeReqId.current = reqId;
    streamOutputRef.current = "";
    setIsStreaming(true);

    try {
      const prompt = await buildPrompt(action, {
        uiLanguage: s.uiLanguage,
        text: cleanInput,
        tone,
        targetLang,
        custom: s.customServicePrompts?.[action],
      });
      if (activeReqId.current !== reqId) return;
      await runAiStream({
        requestId: reqId,
        systemPrompt: prompt.system,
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
      const prompt = await buildPrompt("ask", { uiLanguage: s.uiLanguage });
      if (activeReqId.current !== reqId) return;
      await runAiStream({
        requestId: reqId,
        systemPrompt: prompt.system,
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

  /** Sends the image itself to the chosen AI provider. */
  const runImageAnalysis = async (source: Blob | "snip") => {
    const seq = beginRun();
    runInputRef.current = tr("صورة", "Image");
    lastActionTitleRef.current = tr("تحليل صورة", "Vision");
    setError(null);
    setOutputText("");
    setShowHistory(false);
    setShowLangPicker(false);
    setLastWasTranslate(false);
    setIsStreaming(true);
    const reqId = crypto.randomUUID();
    streamOutputRef.current = "";
    try {
      const picture = source === "snip" ? await getLastSnip() : source;
      const jpeg = await toJpegBase64(picture);
      const prompt = await buildPrompt("visionSearch", { uiLanguage: settingsRef.current.uiLanguage });
      if (runSeq.current !== seq) return;
      lastRunRef.current = { kind: "image", image: picture };
      activeReqId.current = reqId;
      await runAiStream({ requestId: reqId, systemPrompt: prompt.system, userPrompt: prompt.user, image: jpeg, fast: false });
    } catch (err) {
      if (runSeq.current !== seq) return;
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
    } else if (last.kind === "image") {
      void runImageAnalysis(last.image);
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
    setLastWasTranslate(false);
    setIsStreaming(true);

    try {
      const result =
        tool === "dictionary"
          ? await lookupDictionary(cleanInput)
          : await lookupWikipedia(cleanInput);
      if (runSeq.current !== seq) return;
      const formatted = formatDictionaryOutput(result);
      setSourceUrl(result.externalUrl?.trim() || null);
      setOutputText(formatted);
      setLiveAnnouncement(`${title}: ${formatted.slice(0, 160)}`);
      if (formatted) {
        await addHistory(title, cleanInput, formatted).catch(() => {});
      }
    } catch (err) {
      if (runSeq.current === seq) bindAiError(toAiError(err));
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const runExtension = async (ext: ExternalExtension) => {
    const text = inputTextRef.current.trim();
    if (!text) return;
    if (ext.kind === "urlTemplate") {
      await openExternalUrl(ext.endpoint.replace("{text}", encodeURIComponent(text)));
      return;
    }
    const seq = beginRun();
    runInputRef.current = text;
    lastActionTitleRef.current = ext.name;
    setError(null);
    setOutputText("");
    setLastWasTranslate(false);
    setIsStreaming(true);
    try {
      const res = await runJsonExtension(ext.id, text);
      if (runSeq.current !== seq) return;
      setOutputText(res);
      setLiveAnnouncement(`${ext.name}: ${res.slice(0, 160)}`);
      await addHistory(ext.name, text, res).catch(() => {});
    } catch (err) {
      if (runSeq.current === seq) bindAiError(toAiError(err));
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const swapLanguages = () => {
    const fallback = settingsRef.current.defaultTranslateTarget;
    const next: TranslationLanguage =
      activeTargetLang === "arabic"
        ? "english"
        : activeTargetLang === "english"
        ? "arabic"
        : activeTargetLang === "auto"
        ? containsMostlyArabic(inputText)
          ? "arabic"
          : "english"
        : activeTargetLang === fallback
        ? "english"
        : fallback;
    const text = outputText.trim() || inputText;
    inputTextRef.current = text;
    setInputText(text);
    void runAction("translate", undefined, next);
  };

  const translateOutput = () => {
    const text = outputText.trim();
    if (!text) return;
    inputTextRef.current = text;
    setInputText(text);
    const [target] = targetLanguages({
      text: text.slice(0, 512),
      defaultTarget: settings.defaultTranslateTarget,
      recent: loadRecentLanguages(),
      pinned: settings.pinnedTranslationLanguages,
      all: ALL_LANGUAGES,
    });
    void runAction("translate", undefined, target);
  };

  /** Keeps what was asked, so it can be asked again. */
  const stopRun = () => {
    const last = lastRunRef.current;
    beginRun();
    lastRunRef.current = last;
  };

  const clearWorkspace = () => {
    beginRun();
    setImageNote(null);
    setImage(null);
    setInputText("");
    setOutputText("");
    setError(null);
    setLastWasTranslate(false);
  };

  /** The text in a picked or pasted image takes the place of the input. */
  const readImage = async (picked: Blob) => {
    setReadingImage(true);
    setImageNote(null);
    setImage(null);
    let read: ImageText;
    try {
      read = await readImageText(picked);
    } catch (e) {
      read = { text: "", arabicMissing: false, error: String(e) };
    }
    setReadingImage(false);
    if (read.text) {
      clearWorkspace();
      setInputText(read.text);
    }
    setImageNote(read);
    setImage(picked);
  };

  const submitAsk = () => {
    const question = askText.trim();
    if (!question) return;
    setAskText("");
    void runAsk(question, Boolean(outputText.trim()));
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

  const tileBtn = `app-tap w-9 h-9 shrink-0 rounded-xl bg-[var(--surface-elevated)] flex items-center justify-center ${focusRing}`;
  const tr = (arabic: string, english: string) => (isRtl ? arabic : english);
  const speak = tr("تحدّث", "Speak");
  const enabledServices = (() => {
    const base = settings.serviceOrder?.length ? settings.serviceOrder : ALL_SERVICES;
    const enabled = base.filter((a) => ALL_SERVICES.includes(a) && isShown(settings, a));
    return enabled.length > 0 ? enabled : ALL_SERVICES;
  })();
  const builtIns = new Set(settings.enabledBuiltInExtensions ?? []);
  const chips: { id: string; icon: React.ReactNode; label: string; onClick: () => void }[] = [
    ...(builtIns.has("dictionary")
      ? [{ id: "dictionary", icon: <BookOpen size={15} />, label: t.actions.dictionary, onClick: () => void runBuiltInTool("dictionary") }]
      : []),
    ...(builtIns.has("wikipedia")
      ? [{ id: "wikipedia", icon: <Globe size={15} />, label: t.actions.wikipedia, onClick: () => void runBuiltInTool("wikipedia") }]
      : []),
    ...(builtIns.has("webSearch")
      ? [{ id: "webSearch", icon: <Search size={15} />, label: t.actions.webSearch, onClick: () => void runBuiltInTool("webSearch") }]
      : []),
    ...settings.externalExtensions
      .filter((ext) => ext.isEnabled)
      .map((ext) => ({ id: ext.id, icon: <Puzzle size={15} />, label: ext.name, onClick: () => void runExtension(ext) })),
    ...settings.customPrompts.filter((cp) => isShown(settings, cp.id)).map((cp) => ({
      id: cp.id,
      icon: <Sparkles size={15} />,
      label: cp.title,
      onClick: () => void runCustomPrompt(cp),
    })),
  ];
  const chip = (id: string, icon: React.ReactNode, label: string, onClick: () => void) => (
    <button key={id} type="button" onClick={onClick} className={`app-tap shrink-0 min-h-9 rounded-[10px] bg-[var(--surface-elevated)] border border-[var(--surface-border)] px-3 flex items-center gap-1.5 text-[12px] font-medium ${focusRing}`}>
      {icon}
      <span>{label}</span>
    </button>
  );
  const notice = error && (
    <>
      <AiNotice
        error={error}
        lang={settings.uiLanguage}
        accent={accent}
        onAgree={() => void agreeToFreeSource()}
        prepareResume={prepareResume}
      />
      {settings.freeModel && settings.selectedProvider === "auto" && error.class !== "consentRequired" && (
        <button
          type="button"
          onClick={() => void updateSettings({ freeModel: "" }).then(() => rerunRef.current())}
          className={`app-tap mt-2 rounded-lg px-3 py-1.5 text-xs font-semibold bg-[var(--surface-elevated)] ${focusRing}`}
        >
          {tr("التبديل إلى التلقائي", "Switch to automatic")}
        </button>
      )}
    </>
  );
  const showResult = Boolean(outputText || error || isStreaming || lastWasTranslate);

  const content = (
    <>
      {/* Header */}
      <div data-tauri-drag-region={embedded ? undefined : true} className={`shrink-0 flex items-center justify-between gap-2 ${embedded ? "" : "cursor-grab active:cursor-grabbing"}`}>
        <div data-tauri-drag-region={embedded ? undefined : true} className="flex items-center gap-2.5 min-w-0">
          <RitalLogo size={38} circular />
          <div data-tauri-drag-region={embedded ? undefined : true} className="min-w-0">
            <div className="text-[18px] font-bold leading-tight">RitalAI</div>
            <div className="text-[11px] text-[var(--text-muted)] truncate">
              {providerName(activeProvider, isRtl)} • <bdi>{activeLabel}</bdi>
            </div>
          </div>
        </div>
        <div className="flex items-center gap-1.5 relative">
          {settings.savedModels.length > 0 && (
              <div ref={modelMenuWrapRef} className="relative">
                <button
                  ref={modelButtonRef}
                  type="button"
                  aria-label={t.common.selectModel}
                  title={t.common.selectModel}
                  aria-expanded={showModelMenu}
                  aria-haspopup="menu"
                  onClick={() => setShowModelMenu((v) => !v)}
                  className={tileBtn}
                >
                  <Zap size={16} />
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
                        <VoiceButton field={modelSearchRef} label={speak} size={22} />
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
          )}
          <button
            type="button"
            aria-label={t.common.searchLanguages}
            title={isRtl ? getLanguageMeta(activeTargetLang).ar : getLanguageMeta(activeTargetLang).en}
            aria-expanded={showLangPicker}
            onClick={() => setShowLangPicker((v) => !v)}
            className={tileBtn}
          >
            {getLanguageMeta(activeTargetLang).flag}
          </button>
          {!embedded && (
            <>
              <button type="button" onClick={() => void collapseQuickToPopup(inputText)} aria-label={t.common.collapseToCompact} title={t.common.collapseToCompact} className={headerIconBtn}>
                <Minimize2 size={13} />
              </button>
              <button type="button" onClick={() => setShowHistory((v) => !v)} aria-label={t.common.history} aria-pressed={showHistory} title={t.common.history} className={headerIconBtn}>
                <History size={14} />
              </button>
              <button type="button" onClick={() => void openAppWindow("settings")} aria-label={t.common.settings} title={t.common.settings} className={headerIconBtn}>
                <Settings size={14} />
              </button>
              <button
                type="button"
                onClick={() => {
                  stopSpeechRef.current();
                  void hideCurrentWindow("quick");
                }}
                aria-label={t.common.close}
                title={t.common.close}
                className={headerIconBtn}
              >
                <X size={14} />
              </button>
            </>
          )}
        </div>
      </div>

      {showHistory ? (
        <HistoryScreen
          settings={settings}
          onPick={(item) => {
            beginRun();
            setError(null);
            setInputText(item.inputPreview);
            setOutputText(item.outputText);
            setLastWasTranslate(false);
            setShowHistory(false);
          }}
        />
      ) : (
        <div className="flex-1 min-h-0 overflow-y-auto flex flex-col gap-3">
          {showLangPicker && (
            <SmartLanguagePicker
              uiLanguage={settings.uiLanguage}
              selectedLanguage={activeTargetLang}
              pinnedLanguages={settings.pinnedTranslationLanguages}
              reducedMotion={reducedMotion}
              onSelect={(lang) => {
                setActiveTargetLang(lang);
                setShowLangPicker(false);
                if (lastWasTranslate || tool === "translate") void runAction("translate", undefined, lang);
              }}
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
          )}

          {needsKey && (
            <button type="button" onClick={() => void openProviderSettings()} className={`app-tap shrink-0 rounded-xl px-3 py-2 flex items-center gap-2 text-[12px] text-start ${focusRing}`} style={{ border: "1px solid var(--status-warning)" }}>
              <TriangleAlert size={17} className="shrink-0" style={{ color: "var(--status-warning)" }} />
              <span className="flex-1">{tr("مفتاح API غير مضبوط لهذا المزوّد", "API key is not configured for this provider")}</span>
              <span className="font-bold" style={{ color: "var(--status-warning)" }}>{tr("ضبط الآن", "Configure")}</span>
            </button>
          )}

          {/* Input card */}
          <div className="app-card shrink-0 rounded-[18px] p-2.5 space-y-1.5">
            <div className="flex items-start gap-1">
              <textarea
                ref={inputRef}
                dir={inputDir}
                rows={3}
                value={inputText}
                onChange={(e) => {
                  invalidateOnTextEdit();
                  setInputText(e.target.value);
                }}
                onPaste={(e) => {
                  // Office copies text together with a picture of it; the text is what is wanted.
                  if (e.clipboardData.getData("text/plain")) return;
                  const image = [...e.clipboardData.files].find((f) => f.type.startsWith("image/"));
                  if (!image) return;
                  e.preventDefault();
                  void readImage(image);
                }}
                placeholder={t.common.inputPlaceholder}
                aria-label={t.common.inputPlaceholder}
                className="flex-1 min-w-0 min-h-[72px] max-h-[168px] [field-sizing:content] resize-none border-0 bg-transparent outline-none p-1.5 text-[14px] selectable text-[var(--text-primary)] placeholder:text-[var(--text-muted)]"
              />
              <VoiceButton field={inputRef} label={speak} />
            </div>
            <div className="flex items-center justify-between gap-2">
              <div className="flex gap-2">
                {chip("paste", <ClipboardPaste size={15} />, tr("لصق", "Paste"), () => {
                  void readFromClipboard()
                    .then((text) => {
                      if (!text.trim()) return;
                      invalidateOnTextEdit();
                      setInputText(text);
                    })
                    .catch(() => {});
                })}
                {chip("ocr", <ScanText size={15} className={readingImage ? "animate-pulse" : ""} />, "OCR", () => {
                  if (!readingImage) imageRef.current?.click();
                })}
                <input
                  ref={imageRef}
                  type="file"
                  accept="image/*"
                  hidden
                  onChange={(e) => {
                    const image = e.target.files?.[0];
                    // The same image can be picked again.
                    e.target.value = "";
                    if (image) void readImage(image);
                  }}
                />
                {inputText && chip("clear", <X size={15} />, tr("مسح", "Clear"), clearWorkspace)}
              </div>
              <span className="text-[11px] text-[var(--text-muted)]">{inputText.length}</span>
            </div>
            {image && (
              <div className="flex">
                {chip("vision", <Sparkles size={15} />, tr("تحليل الصورة بالذكاء", "Analyze Image (AI)"), () => {
                  if (!isStreaming) void runImageAnalysis(image);
                })}
              </div>
            )}
            {imageNote && (!imageNote.text || imageNote.arabicMissing) && (
              <p role="status" className="px-1.5 text-[11.5px] leading-5 text-[var(--text-muted)]">
                {imageNote.error
                  ? tr("تعذّرت قراءة الصورة.", "The image could not be read.")
                  : !imageNote.text
                  ? tr("لم أجد نصاً في الصورة.", "No text found in the image.")
                  : ""}
                {imageNote.arabicMissing &&
                  tr(
                    " لقراءة العربي أضف اللغة العربية من إعدادات Windows ‏> الوقت واللغة > اللغة والمنطقة.",
                    " To read Arabic, add the Arabic language in Windows Settings > Time & language > Language & region."
                  )}
              </p>
            )}
          </div>

          {smart && (
            <div className="shrink-0">
              <SmartCard
                effectiveSmartCtx={smart}
                lang={settings.uiLanguage}
                copiedKey={smartCopied}
                reducedMotion={reducedMotion}
                onCopy={(key, value) => copyToClipboard(value).then(() => setSmartCopied(key))}
              />
            </div>
          )}

          {tool === null && (
            <>
              <ActionRow
                onExpandedChange={setShowAllTools}
                settings={settings}
                text={inputText}
                services={enabledServices}
                tones={TONES_ORDER}
                activeAction={outputText || isStreaming ? activeAction : null}
                activeTone={activeTone}
                activeLang={activeTargetLang}
                reducedMotion={reducedMotion}
                onRun={(action) => void runAction(action)}
                onTone={(tone) => void runAction("toneChange", tone)}
                onLanguage={(lang) => {
                  rememberLanguage(lang);
                  void runAction("translate", undefined, lang);
                }}
                onSwap={swapLanguages}
              />
              {showAllTools && chips.length > 0 && (
                <div className="shrink-0 flex gap-2 overflow-x-auto pb-0.5">
                  {chips.map((c) => chip(c.id, c.icon, c.label, c.onClick))}
                </div>
              )}
            </>
          )}

          {tool === "toneChange" && (
            <div className="shrink-0 flex flex-wrap gap-1.5" role="group" aria-label={t.actions.toneChange}>
              {TONES_ORDER.map((tone) => (
                <button
                  key={tone}
                  type="button"
                  aria-pressed={activeTone === tone}
                  onClick={() => setActiveTone(tone)}
                  className={`app-tap px-2.5 py-1 rounded-lg text-[11px] border ${activeTone === tone ? "border-[var(--text-primary)] font-semibold" : "border-[var(--surface-border)]"} ${focusRing}`}
                >
                  {t.tones[tone]}
                </button>
              ))}
            </div>
          )}

          {tool !== null && tool !== "ask" && (
            <button
              type="button"
              disabled={!inputText.trim() || isStreaming}
              onClick={() => void runAction(tool)}
              className={`app-tap shrink-0 h-12 rounded-xl text-[14px] font-bold disabled:opacity-45 ${focusRing}`}
              style={{ background: accent, color: "var(--accent-on-primary)" }}
            >
              {settings.customServiceTitles?.[tool]?.trim() || t.actions[tool]}
            </button>
          )}

          {/* Result card */}
          {showResult && (
            <div className="app-card shrink-0 rounded-2xl p-2.5 flex flex-col gap-2">
                  {lastWasTranslate && (
                    <div className="space-y-1.5 shrink-0">
                      <div className="flex items-center gap-1.5 flex-wrap">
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
                    </div>
                  )}
              <div className="min-h-[58px]">
                {error && !outputText ? (
                  notice
                ) : isStreaming && !outputText ? (
                  <AuraShimmer lines={4} />
                ) : (
                  <AutoDirText text={outputText} className="text-sm" fallbackDir={inputDir} />
                )}
              </div>
              {/* The part that arrived before the error stays above it */}
              {error && outputText && <div>{notice}</div>}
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

                      {!embedded && (
                      <motion.button
                        type="button"
                        disabled={!outputText}
                        whileTap={reducedMotion || !outputText ? undefined : { scale: 0.96 }}
                        onClick={() =>
                          outputText &&
                          void replaceSelectedText(outputText).catch((err) => bindAiError(toAiError(err)))
                        }
                        className={`px-3.5 py-1.5 rounded-lg text-xs flex items-center gap-1.5 cursor-pointer border border-[var(--control-border)] font-semibold shadow-sm disabled:opacity-45 ${focusRing}`}
                        style={{ background: accent, color: "var(--accent-on-primary)" }}
                      >
                        <Replace size={13} />
                        <span>{t.common.replace}</span>
                      </motion.button>
                      )}
                    </div>

                    <div className="flex items-center gap-1.5">
                      {!isStreaming && outputText && !lastWasTranslate && (
                        <button type="button" onClick={translateOutput} aria-label={t.actions.translate} title={t.actions.translate} className={headerIconBtn}>
                          <Languages size={13} />
                        </button>
                      )}
                      {sourceUrl && (
                        <button type="button" onClick={() => void openExternalUrl(sourceUrl)} aria-label={t.common.openInBrowser} title={t.common.openInBrowser} className={headerIconBtn}>
                          <ExternalLink size={13} />
                        </button>
                      )}
                      {!isStreaming && (outputText || error) && lastRunRef.current && (
                        <button type="button" onClick={() => rerunRef.current()} aria-label={t.common.regenerate} title={t.common.regenerate} className={headerIconBtn}>
                          <RotateCcw size={13} />
                        </button>
                      )}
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
                    </div>
                  </div>
            </div>
          )}
        </div>
      )}

      {/* Follow-up / ask bar; a tool page has one field until there is a result */}
      {!showHistory && (tool === null || tool === "ask" || showResult) && (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            if (isStreaming) stopRun();
            else submitAsk();
          }}
          className="shrink-0 flex items-center gap-1 rounded-2xl bg-[var(--surface-elevated)] border border-[var(--surface-border)] ps-3 pe-1 py-1"
        >
          <input
            ref={askRef}
            dir={fieldDir(askText, outputText.trim() ? t.common.followUpPlaceholder : t.common.askPlaceholder)}
            value={askText}
            onChange={(e) => {
              invalidateOnTextEdit();
              setAskText(e.target.value);
            }}
            placeholder={outputText.trim() ? t.common.followUpPlaceholder : t.common.askPlaceholder}
            aria-label={outputText.trim() ? t.common.followUpPlaceholder : t.common.askPlaceholder}
            className="flex-1 min-w-0 h-9 border-0 bg-transparent outline-none text-[13px] text-[var(--text-primary)] placeholder:text-[var(--text-muted)]"
          />
          <VoiceButton field={askRef} label={speak} />
          <button
            type="submit"
            disabled={!isStreaming && !askText.trim()}
            aria-label={isStreaming ? t.common.stop : t.common.sendAsk}
            title={isStreaming ? t.common.stop : t.common.sendAsk}
            className={`app-tap w-9 h-9 shrink-0 rounded-full flex items-center justify-center disabled:opacity-45 ${focusRing}`}
            style={isStreaming ? { color: "var(--status-danger)" } : undefined}
          >
            {isStreaming ? <Square size={15} /> : <Send size={16} className="rtl:-scale-x-100" />}
          </button>
        </form>
      )}
    </>
  );

  const announcer = (
    <div className="sr-only" aria-live="polite" aria-atomic="true">
      {liveAnnouncement}
    </div>
  );

  if (embedded) {
    return (
      <div className="h-full min-h-0 flex flex-col gap-3 px-4 py-3">
        {announcer}
        {content}
      </div>
    );
  }

  return (
    <div className="w-screen h-screen p-2.5 bg-transparent">
      {announcer}
      <motion.div animate={surfaceControls} style={{ transformOrigin: "center center" }} className="w-full h-full">
        <ObsidianSurface streaming={isStreaming} visible={windowVisible} className="w-full h-full flex flex-col p-3 gap-3 overflow-hidden">
          {content}
        </ObsidianSurface>
      </motion.div>
    </div>
  );
};

export const QuickPanelWindow: React.FC = () => <QuickPanel />;
