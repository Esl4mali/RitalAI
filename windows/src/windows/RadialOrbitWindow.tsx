import React, { useEffect, useMemo, useRef, useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import {
  ArrowLeft,
  Check,
  ChevronDown,
  Copy,
  ExternalLink,
  Maximize2,
  Pin,
  RefreshCw,
  Replace,
  Settings,
  Square,
  Volume2,
  X,
} from "lucide-react";
import { AuraShimmer, AutoDirText, ObsidianSurface } from "../components/AuraChrome";
import { AiNotice } from "../components/AiNotice";
import { ServiceTileGrid, ServiceTileItem } from "../components/ServiceTileGrid";
import { RitalLogo } from "../components/RitalLogo";
import { SmartLanguagePicker } from "../components/SmartLanguagePicker";
import { TranslationEngineIcon } from "../components/TranslationEngineIcon";
import { useStrings } from "../lib/i18n";
import { ALL_SERVICES, getLanguageMeta } from "../lib/languages";
import { applyThemeToDocument, resolveAccentColors, rgbToHex } from "../lib/themes";
import {
  addHistory,
  buildSystemPrompt,
  cancelAiStream,
  copyToClipboard,
  DEFAULT_SETTINGS,
  detectSmartContext,
  getSettings,
  hideCurrentWindow,
  lookupDictionary,
  lookupWikipedia,
  onEvent,
  openAppWindow,
  openExternalUrl,
  replaceSelectedText,
  resizeRadialWindow,
  runAiStream,
  runJsonExtension,
  saveSettings,
  setRadialPinned,
  setRadialTyping,
  toAiError,
  translateFree,
} from "../lib/tauri";
import {
  AiError,
  AppSettings,
  DictionaryResult,
  ExternalExtension,
  OpenRadialPayload,
  SmartContextDetection,
  TranslationEngine,
  TranslationLanguage,
  WritingAction,
} from "../types/rital";

type RadialMode = "orbit" | "more" | "result";

/** What "Regenerate" and "continue after consent" repeat. */
type LastRun =
  | { kind: "translate" }
  | { kind: "action"; action: WritingAction }
  | { kind: "smart" | "dictionary" | "wikipedia" }
  | { kind: "extension"; ext: ExternalExtension };

export const RadialOrbitWindow: React.FC = () => {
  const [settings, setSettings] = useState<AppSettings>(DEFAULT_SETTINGS);
  const [mode, setMode] = useState<RadialMode>("orbit");
  const [sourceText, setSourceText] = useState(
    "Precision in language makes complex ideas effortless to understand."
  );
  const [outputText, setOutputText] = useState("");
  const [resultTitle, setResultTitle] = useState("");
  const [isTranslateResult, setIsTranslateResult] = useState(false);
  const [isStreaming, setIsStreaming] = useState(false);
  const [error, setError] = useState<AiError | null>(null);
  const [copyState, setCopyState] = useState<"idle" | "ok" | "failed">("idle");
  const [showEngineMenu, setShowEngineMenu] = useState(false);
  const [showLanguageMenu, setShowLanguageMenu] = useState(false);
  const [isPinned, setIsPinned] = useState(false);
  const [activeTargetLang, setActiveTargetLang] = useState<TranslationLanguage>("auto");
  const [smartCtx, setSmartCtx] = useState<SmartContextDetection | null>(null);
  const [dictResult, setDictResult] = useState<DictionaryResult | null>(null);
  const activeReqId = useRef<string | null>(null);
  const lastRunRef = useRef<LastRun>({ kind: "translate" });
  /** Goes up on every run, open and dismiss; late results of older runs are dropped. */
  const runSeq = useRef(0);
  /** Goes up when a waiting action must no longer resume: new run, changed text, closed popup. */
  const resumeToken = useRef(0);
  const rerunRef = useRef<() => unknown>(() => {});
  const isPinnedRef = useRef(false);
  const showLanguageMenuRef = useRef(false);
  const showEngineMenuRef = useRef(false);
  const settingsRef = useRef<AppSettings>(settings);
  const streamOutputRef = useRef("");
  const sourceTextRef = useRef(sourceText);
  const resultTitleRef = useRef(resultTitle);

  useEffect(() => {
    settingsRef.current = settings;
  }, [settings]);

  useEffect(() => {
    isPinnedRef.current = isPinned;
  }, [isPinned]);

  useEffect(() => {
    sourceTextRef.current = sourceText;
  }, [sourceText]);

  useEffect(() => {
    resultTitleRef.current = resultTitle;
  }, [resultTitle]);

  useEffect(() => {
    showLanguageMenuRef.current = showLanguageMenu;
  }, [showLanguageMenu]);

  useEffect(() => {
    showEngineMenuRef.current = showEngineMenu;
  }, [showEngineMenu]);

  /** Stops whatever is running and returns the id of the new run. */
  const beginRun = () => {
    if (activeReqId.current) {
      void cancelAiStream(activeReqId.current);
      activeReqId.current = null;
    }
    setIsStreaming(false);
    runSeq.current += 1;
    resumeToken.current += 1;
    return runSeq.current;
  };

  const t = useStrings(settings.uiLanguage);
  const colors = resolveAccentColors(settings);
  const primaryHex = rgbToHex(colors.primary);
  const secondaryHex = rgbToHex(colors.secondary);

  useEffect(() => {
    getSettings().then((s) => {
      setSettings(s);
      applyThemeToDocument(s);
    });

    const subs = [
      onEvent<AppSettings>("rital://settings-updated", (s) => {
        setSettings(s);
        applyThemeToDocument(s);
      }),
      onEvent<OpenRadialPayload>("rital://open-radial", async (payload) => {
        const seq = beginRun();
        setIsPinned(false);
        void setRadialPinned(false);
        setSourceText(payload.text || "");
        setOutputText("");
        setError(null);
        setDictResult(null);
        setShowEngineMenu(false);
        setShowLanguageMenu(false);
        setActiveTargetLang(settingsRef.current.defaultTranslateTarget || "auto");
        setMode("orbit");
        if (payload.smartContext) {
          setSmartCtx(payload.smartContext);
        } else if (payload.text?.trim()) {
          const detected = await detectSmartContext(payload.text).catch(() => null);
          if (runSeq.current === seq) setSmartCtx(detected);
        } else {
          setSmartCtx(null);
        }
      }),
      onEvent("rital://radial-hidden", () => {
        beginRun();
        // Also removes a waiting consent question or sign-in.
        setError(null);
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
            void addHistory(resultTitleRef.current || "AI", sourceTextRef.current, finalOut);
          }
        }
      }),
      onEvent<{ requestId: string; error: AiError }>("rital://ai-error", ({ requestId, error }) => {
        if (activeReqId.current === requestId) {
          setError(error);
          setIsStreaming(false);
          activeReqId.current = null;
        }
      }),
    ];

    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        if (showLanguageMenuRef.current) {
          setShowLanguageMenu(false);
          return;
        }
        if (showEngineMenuRef.current) {
          setShowEngineMenu(false);
          return;
        }
        hideCurrentWindow("radial");
        return;
      }
      const tag = (document.activeElement?.tagName || "").toLowerCase();
      if (tag === "input" || tag === "textarea") return;
      if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey) return;
      hideCurrentWindow("radial");
    };
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("keydown", onKey);
      subs.forEach((p) => p.then((fn) => fn()));
    };
  }, []);

  const scale = Math.min(Math.max(settings.radialPopupScale || 1, 0.75), 1.35);
  const trayWidth = Math.round(448 * scale);
  /** Dictionary results carry their content in entries, not always in a summary. */
  const resultText =
    outputText ||
    dictResult?.summaryText ||
    (dictResult?.entries ?? [])
      .map((e) => [e.partOfSpeech, ...e.definitions.slice(0, 3).map((d) => `• ${d}`)].join("\n"))
      .join("\n");
  const resultCardWidth = useMemo(() => {
    const text = outputText || dictResult?.summaryText || "";
    return text.length > 320 ? 488 : text.length > 130 ? 440 : 412;
  }, [outputText, dictResult]);

  // Dynamically resize transparent OS window so it stays tight around the rounded tile tray
  // and expands smoothly up to 7 lines + dropdowns with zero clipping.
  useEffect(() => {
    if (mode === "orbit") {
      const w = Math.max(360, trayWidth + 24);
      const h = Math.round(188 * scale) + 24;
      void resizeRadialWindow(w, h);
    } else if (mode === "more") {
      const disabled = new Set(settings.disabledServices ?? []);
      const base = settings.serviceOrder?.length ? settings.serviceOrder : ALL_SERVICES;
      const enabledCount = base.filter((a) => !disabled.has(a)).length || ALL_SERVICES.length;
      const extCount = settings.externalExtensions?.filter((e) => e.isEnabled).length ?? 0;
      const totalTiles = enabledCount + 2 + extCount;
      const rows = Math.max(2, Math.ceil(totalTiles / 5));
      const h = 72 + rows * 76 + 32;
      void resizeRadialWindow(478, Math.min(580, h));
    } else {
      const text = outputText || dictResult?.summaryText || "";
      const charsPerLine = Math.max(18, (resultCardWidth - 56) / 8.0);
      const lineCount = text
        ? text.split("\n").reduce((acc, p) => acc + Math.max(1, Math.ceil(Math.max(1, p.length) / charsPerLine)), 0)
        : 2;
      const cappedLines = Math.min(7, Math.max(1, lineCount));
      const textH = Math.max(62, cappedLines * 24 + 26);
      const bodyH = !error ? textH : text ? textH + 122 : 196;
      const extraDropdown = showLanguageMenu ? 256 : showEngineMenu ? 176 : 0;
      const originalH = isTranslateResult && sourceText.trim() ? 32 : 0;
      void resizeRadialWindow(resultCardWidth + 24, Math.min(600, 134 + originalH + bodyH + extraDropdown));
    }
  }, [mode, scale, trayWidth, resultCardWidth, outputText, dictResult, showLanguageMenu, showEngineMenu, isTranslateResult, sourceText, error, settings.externalExtensions, settings.disabledServices, settings.serviceOrder]);

  const runTranslateWithEngine = async (engine: TranslationEngine, langOverride?: TranslationLanguage) => {
    const targetLang = langOverride ?? activeTargetLang ?? settings.defaultTranslateTarget;
    setActiveTargetLang(targetLang);
    lastRunRef.current = { kind: "translate" };
    const seq = beginRun();
    setMode("result");
    setResultTitle(settings.customServiceTitles?.translate?.trim() || t.actions.translate);
    setIsTranslateResult(true);
    setDictResult(null);
    setError(null);
    setOutputText("");
    setShowEngineMenu(false);
    setShowLanguageMenu(false);

    if (engine === "aiModel") {
      await executeAiAction("translate", targetLang);
      return;
    }

    setIsStreaming(true);
    try {
      const translated = await translateFree(
        sourceText,
        targetLang,
        engine,
        settings.libreTranslateUrl
      );
      if (runSeq.current !== seq) return;
      setOutputText(translated);
      void addHistory(t.actions.translate, sourceText, translated).catch(() => {});
    } catch (err) {
      if (runSeq.current === seq) setError(toAiError(err));
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const executeAiAction = async (action: WritingAction, langOverride?: TranslationLanguage) => {
    const targetLang = langOverride ?? activeTargetLang ?? settings.defaultTranslateTarget;
    lastRunRef.current = action === "translate" ? { kind: "translate" } : { kind: "action", action };
    beginRun();
    setMode("result");
    setResultTitle(settings.customServiceTitles?.[action]?.trim() || t.actions[action]);
    setIsTranslateResult(action === "translate");
    setDictResult(null);
    setError(null);
    setOutputText("");
    setShowEngineMenu(false);
    setShowLanguageMenu(false);

    const customOverride = settings.customServicePrompts?.[action]?.trim();

    const reqId = crypto.randomUUID();
    activeReqId.current = reqId;
    streamOutputRef.current = "";
    setIsStreaming(true);

    try {
      await runAiStream({
        requestId: reqId,
        systemPrompt: customOverride || buildSystemPrompt(action, targetLang),
        userPrompt: sourceText,
        fast: action === "translate" || action === "fixGrammar",
      });
    } catch (err) {
      if (activeReqId.current !== reqId) return;
      setError(toAiError(err));
      setIsStreaming(false);
      activeReqId.current = null;
    }
  };

  const runSmartCard = () => {
    if (!smartCtx) return;
    lastRunRef.current = { kind: "smart" };
    beginRun();
    setMode("result");
    setResultTitle(smartCtx.title);
    setIsTranslateResult(false);
    setDictResult(null);
    setError(null);
    setOutputText(smartCtx.formattedResult);
  };

  const runDictionaryLookup = async () => {
    lastRunRef.current = { kind: "dictionary" };
    const seq = beginRun();
    setMode("result");
    setResultTitle(t.actions.dictionary);
    setIsTranslateResult(false);
    setDictResult(null);
    setError(null);
    setOutputText("");
    setIsStreaming(true);
    try {
      const res = await lookupDictionary(sourceText.trim().split(/\s+/)[0] || sourceText.trim());
      if (runSeq.current === seq) setDictResult(res);
    } catch (err) {
      if (runSeq.current === seq) setError(toAiError(err));
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const runWikiLookup = async () => {
    lastRunRef.current = { kind: "wikipedia" };
    const seq = beginRun();
    setMode("result");
    setResultTitle(t.actions.wikipedia);
    setIsTranslateResult(false);
    setDictResult(null);
    setError(null);
    setOutputText("");
    setIsStreaming(true);
    try {
      const res = await lookupWikipedia(sourceText.trim());
      if (runSeq.current === seq) setDictResult(res);
    } catch (err) {
      if (runSeq.current === seq) setError(toAiError(err));
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const runExternalExt = async (ext: ExternalExtension) => {
    const encoded = encodeURIComponent(sourceText.trim());
    if (ext.kind === "urlTemplate") {
      await openExternalUrl(ext.endpoint.replace("{text}", encoded));
      return;
    }
    lastRunRef.current = { kind: "extension", ext };
    const seq = beginRun();
    setMode("result");
    setResultTitle(ext.name);
    setIsTranslateResult(false);
    setDictResult(null);
    setError(null);
    setOutputText("");
    setIsStreaming(true);
    try {
      const res = await runJsonExtension(ext.endpoint, ext.jsonResponsePath ?? null, sourceText.trim());
      if (runSeq.current === seq) setOutputText(res);
    } catch (err) {
      if (runSeq.current === seq) setError(toAiError(err));
    } finally {
      if (runSeq.current === seq) setIsStreaming(false);
    }
  };

  const rerun = () => {
    const last = lastRunRef.current;
    if (last.kind === "translate") return runTranslateWithEngine(settings.translationEngine);
    if (last.kind === "action") return executeAiAction(last.action);
    if (last.kind === "dictionary") return runDictionaryLookup();
    if (last.kind === "wikipedia") return runWikiLookup();
    if (last.kind === "extension") return runExternalExt(last.ext);
    return runSmartCard();
  };

  // Renewed on every render, so a resumed action reads the current text and settings.
  rerunRef.current = rerun;

  /** Captured when consent or sign-in starts; the returned function does nothing once it no longer applies. */
  const prepareResume = () => {
    const token = resumeToken.current;
    const shown = error;
    return () => {
      if (resumeToken.current === token) rerunRef.current();
      else setError((current) => (current === shown ? null : current));
    };
  };

  const agreeToFreeSource = async () => {
    const resume = prepareResume();
    const updated = { ...settingsRef.current, freeSourceConsent: true };
    try {
      await saveSettings(updated);
      setSettings(updated);
      resume();
    } catch (err) {
      setError(toAiError(err));
    }
  };

  const switchEngine = async (engine: TranslationEngine) => {
    const updated = { ...settings, translationEngine: engine };
    setSettings(updated);
    await saveSettings(updated);
    await runTranslateWithEngine(engine);
  };

  const handleCopy = async () => {
    if (!resultText) return;
    const ok = await copyToClipboard(resultText).then(
      () => true,
      () => false
    );
    setCopyState(ok ? "ok" : "failed");
    setTimeout(() => setCopyState("idle"), 1500);
  };

  const goBack = () => {
    beginRun();
    setMode("orbit");
  };

  const handleSpeak = () => {
    const txt = resultText || sourceText;
    if (!txt || !("speechSynthesis" in window)) return;
    window.speechSynthesis.cancel();
    const utter = new SpeechSynthesisUtterance(txt);
    utter.lang = /[\u0600-\u06FF]/.test(txt) ? "ar-SA" : "en-US";
    window.speechSynthesis.speak(utter);
  };

  const orderedEnabledServices = useMemo(() => {
    const base = settings.serviceOrder?.length ? settings.serviceOrder : ALL_SERVICES;
    const disabled = new Set(settings.disabledServices ?? []);
    const active = base.filter((a) => !disabled.has(a));
    return active.length > 0 ? active : ALL_SERVICES;
  }, [settings.serviceOrder, settings.disabledServices]);

  const serviceTitle = (a: WritingAction) => settings.customServiceTitles?.[a]?.trim() || t.actions[a];

  const popupTiles: ServiceTileItem[] = useMemo(() => {
    const items: ServiceTileItem[] = orderedEnabledServices.slice(0, 8).map((action) => ({
      id: action,
      label: serviceTitle(action),
      iconId: action,
      onClick: () => {
        if (action === "translate") {
          void runTranslateWithEngine(settings.translationEngine);
        } else {
          void executeAiAction(action);
        }
      },
    }));

    items.push(
      smartCtx
        ? {
            id: "smart",
            label: t.actions.smartConverter,
            iconId: "smart",
            isSmart: true,
            onClick: runSmartCard,
          }
        : {
            id: "dictionary",
            label: t.actions.dictionary,
            iconId: "dictionary",
            onClick: runDictionaryLookup,
          }
    );

    items.push({
      id: "more",
      label: t.actions.more,
      iconId: "more",
      onClick: () => setMode("more"),
    });

    return items.slice(0, 10);
  }, [smartCtx, settings, sourceText, t, orderedEnabledServices]);

  const moreTiles: ServiceTileItem[] = useMemo(() => {
    const items: ServiceTileItem[] = orderedEnabledServices.map((action) => ({
      id: action,
      label: serviceTitle(action),
      iconId: action,
      onClick: () => {
        if (action === "translate") {
          void runTranslateWithEngine(settings.translationEngine);
        } else {
          void executeAiAction(action);
        }
      },
    }));
    items.push({
      id: "dictionary",
      label: t.actions.dictionary,
      iconId: "dictionary",
      onClick: runDictionaryLookup,
    });
    items.push({
      id: "wikipedia",
      label: t.actions.wikipedia,
      iconId: "wikipedia",
      onClick: runWikiLookup,
    });
    for (const ext of (settings.externalExtensions ?? []).filter((e) => e.isEnabled)) {
      items.push({
        id: `ext-${ext.id}`,
        label: ext.name,
        customIcon: <ExternalLink size={18} strokeWidth={1.85} />,
        onClick: () => runExternalExt(ext),
      });
    }
    return items;
  }, [orderedEnabledServices, settings, sourceText, t]);

  return (
    <div className="w-screen h-screen flex items-center justify-center bg-transparent p-2">
      <AnimatePresence mode="wait">
        {mode === "orbit" && (
          <motion.div
            key="orbit"
            initial={{ opacity: 0, scale: 0.92, y: 6 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.94, y: 4 }}
            transition={{ type: "spring", stiffness: 440, damping: 28 }}
            className="rounded-[20px] p-2.5 shadow-2xl border"
            style={{
              width: trayWidth,
              background: "var(--tile-tray-bg)",
              borderColor: "var(--surface-border)",
              backdropFilter: "blur(24px) saturate(160%)",
            }}
          >
            <ServiceTileGrid items={popupTiles} columns={5} accentColor={primaryHex} />
          </motion.div>
        )}

        {mode === "more" && (
          <motion.div
            key="more"
            initial={{ opacity: 0, scale: 0.92, y: 8 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.94 }}
            transition={{ type: "spring", stiffness: 430, damping: 28 }}
            className="w-[454px] max-h-[calc(100vh-16px)] overflow-y-auto rounded-[20px] p-3 shadow-2xl border flex flex-col gap-2.5"
            style={{
              background: "var(--tile-tray-bg)",
              borderColor: "var(--surface-border)",
              backdropFilter: "blur(24px) saturate(160%)",
            }}
          >
              <div className="flex items-center justify-between px-0.5">
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() => setMode("orbit")}
                    className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer text-[var(--text-secondary)]"
                  >
                    <ArrowLeft size={14} className={settings.uiLanguage === "ar" ? "rotate-180" : ""} />
                  </button>
                  <span className="text-sm font-semibold">{t.actions.more}</span>
                </div>
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={() => openAppWindow("quick")}
                    className="px-2.5 py-1 rounded-lg obsidian-card text-xs flex items-center gap-1 cursor-pointer"
                  >
                    <Maximize2 size={12} />
                    {t.common.expandPanel}
                  </button>
                  <button
                    type="button"
                    onClick={() => hideCurrentWindow("radial")}
                    className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer"
                  >
                    <X size={13} />
                  </button>
                </div>
              </div>

              <ServiceTileGrid items={moreTiles} columns={5} accentColor={primaryHex} />
          </motion.div>
        )}

        {mode === "result" && (
          <motion.div
            key="result"
            initial={{ opacity: 0, scale: 0.9, y: 10 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.92 }}
            className="max-h-[calc(100vh-16px)]"
            style={{ width: resultCardWidth }}
          >
            <ObsidianSurface streaming={isStreaming} className="p-4 flex flex-col gap-3">
              {/* Header */}
              <div className="flex items-center justify-between gap-2">
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={goBack}
                    className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer"
                    title={t.common.back}
                  >
                    <ArrowLeft size={14} className={settings.uiLanguage === "ar" ? "rotate-180" : ""} />
                  </button>
                  <RitalLogo size={20} accentColor={primaryHex} />
                  <span className="text-sm font-semibold">{resultTitle}</span>
                </div>

                <div className="flex items-center gap-1.5 relative">
                  {isTranslateResult && (
                    <>
                      <button
                        type="button"
                        onClick={() => {
                          setShowEngineMenu(false);
                          setShowLanguageMenu((v) => !v);
                        }}
                        className="obsidian-card px-2 py-1 rounded-lg flex items-center gap-1 text-xs cursor-pointer"
                      >
                        <span>{getLanguageMeta(activeTargetLang).flag}</span>
                        <span>{settings.uiLanguage === "ar" ? getLanguageMeta(activeTargetLang).ar : getLanguageMeta(activeTargetLang).en}</span>
                        <ChevronDown size={11} />
                      </button>

                      <div className="relative">
                        <button
                          type="button"
                          onClick={() => {
                            setShowLanguageMenu(false);
                            setShowEngineMenu((v) => !v);
                          }}
                          className="obsidian-card px-2 py-1 rounded-lg flex items-center gap-1.5 text-xs cursor-pointer"
                        >
                          <TranslationEngineIcon engine={settings.translationEngine} size={15} />
                          <span>{t.engines[settings.translationEngine]}</span>
                          <ChevronDown size={12} />
                        </button>

                        {showEngineMenu && (
                          <div className="obsidian-surface absolute top-9 end-0 w-44 rounded-xl p-1.5 shadow-2xl z-30 flex flex-col gap-1">
                            {settings.enabledTranslationEngines.map((eng) => (
                              <button
                                key={eng}
                                type="button"
                                onClick={() => switchEngine(eng)}
                                className={`px-2.5 py-1.5 rounded-lg flex items-center justify-between text-xs cursor-pointer ${
                                  eng === settings.translationEngine ? "bg-white/12 font-semibold" : "hover:bg-white/8"
                                }`}
                              >
                                <span className="flex items-center gap-2">
                                  <TranslationEngineIcon engine={eng} size={15} />
                                  {t.engines[eng]}
                                </span>
                                {eng === settings.translationEngine && <Check size={12} />}
                              </button>
                            ))}
                          </div>
                        )}
                      </div>
                    </>
                  )}

                  <button
                    type="button"
                    onClick={() => {
                      const next = !isPinned;
                      setIsPinned(next);
                      void setRadialPinned(next);
                    }}
                    className={`w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer ${
                      isPinned ? "text-[var(--accent-primary)]" : ""
                    }`}
                    title={isPinned ? t.common.unpin : t.common.pin}
                  >
                    <Pin size={12} className={isPinned ? "fill-current" : ""} />
                  </button>
                  <button
                    type="button"
                    onClick={() => openAppWindow("settings")}
                    className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer"
                    title={t.common.settings}
                  >
                    <Settings size={12} />
                  </button>
                  <button
                    type="button"
                    onClick={() => hideCurrentWindow("radial")}
                    className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer"
                  >
                    <X size={13} />
                  </button>
                </div>
              </div>

              {isTranslateResult && sourceText.trim() && !isStreaming && (
                <div className="px-2.5 py-1 rounded-lg bg-white/5 text-[11px] text-[var(--text-muted)] truncate">
                  {sourceText.replace(/\n/g, " ")}
                </div>
              )}

              {isTranslateResult && showLanguageMenu && (
                <SmartLanguagePicker
                  uiLanguage={settings.uiLanguage}
                  selectedLanguage={activeTargetLang}
                  pinnedLanguages={settings.pinnedTranslationLanguages}
                  onSearchFocusChange={(focused) => {
                    void setRadialTyping(focused);
                  }}
                  onSelect={(lang) => {
                    setActiveTargetLang(lang);
                    setShowLanguageMenu(false);
                    void setRadialTyping(false);
                    runTranslateWithEngine(settings.translationEngine, lang);
                  }}
                  onTogglePin={async (lang) => {
                    const current = settings.pinnedTranslationLanguages ?? [];
                    const next = current.includes(lang)
                      ? current.length > 1
                        ? current.filter((x) => x !== lang)
                        : current
                      : [...current, lang];
                    const updated = { ...settings, pinnedTranslationLanguages: next };
                    setSettings(updated);
                    await saveSettings(updated);
                  }}
                />
              )}

              {/* Result Body — Dynamic 1 to 7 lines with smooth scroll */}
              <div className="min-h-[54px] max-h-[196px] overflow-y-auto px-2 py-1.5 rounded-xl bg-white/4 border border-[var(--surface-border)]">
                {error && !outputText ? (
                  <AiNotice
                    error={error}
                    lang={settings.uiLanguage}
                    accent={`linear-gradient(135deg, ${primaryHex}, ${secondaryHex})`}
                    onAgree={agreeToFreeSource}
                    prepareResume={prepareResume}
                    onWaitingChange={(waiting) => void setRadialPinned(waiting || isPinnedRef.current)}
                  />
                ) : isStreaming && !outputText && !dictResult ? (
                  <AuraShimmer lines={3} />
                ) : dictResult ? (
                  <div className="space-y-2.5 text-sm">
                    <div className="flex items-center justify-between">
                      <span className="font-bold text-base">{dictResult.word}</span>
                      <span className="text-[11px] px-2 py-0.5 rounded-full obsidian-card text-[var(--text-secondary)]">
                        {dictResult.sourceName}
                      </span>
                    </div>
                    {dictResult.phonetic && (
                      <div className="text-xs text-[var(--text-muted)]">{dictResult.phonetic}</div>
                    )}
                    {dictResult.summaryText && <AutoDirText text={dictResult.summaryText} className="text-xs" />}
                    {dictResult.entries.map((entry, idx) => (
                      <div key={idx} className="obsidian-card p-2.5 rounded-xl space-y-1">
                        <div className="text-[11px] font-semibold" style={{ color: primaryHex }}>
                          {entry.partOfSpeech}
                        </div>
                        {entry.definitions.slice(0, 3).map((def, di) => (
                          <div key={di} className="text-xs leading-relaxed selectable">
                            • {def}
                          </div>
                        ))}
                      </div>
                    ))}
                  </div>
                ) : (
                  <AutoDirText text={outputText} className="text-sm" />
                )}
              </div>

              {/* The part that arrived before the error stays above it */}
              {error && outputText && (
                <div className="max-h-[110px] overflow-y-auto">
                  <AiNotice
                    error={error}
                    lang={settings.uiLanguage}
                    accent={`linear-gradient(135deg, ${primaryHex}, ${secondaryHex})`}
                    onAgree={agreeToFreeSource}
                    prepareResume={prepareResume}
                    onWaitingChange={(waiting) => void setRadialPinned(waiting || isPinnedRef.current)}
                  />
                </div>
              )}

              {/* Footer Actions */}
              <div className="flex items-center justify-between border-t border-[var(--surface-border)] pt-2.5">
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={handleCopy}
                    className="obsidian-card px-2.5 py-1.5 rounded-lg text-xs flex items-center gap-1.5 cursor-pointer"
                  >
                    {copyState === "ok" ? <Check size={13} className="text-emerald-400" /> : <Copy size={13} />}
                    {copyState === "ok" ? t.common.copied : copyState === "failed" ? t.ai.copyFailed : t.common.copy}
                  </button>
                  <button
                    type="button"
                    onClick={() => outputText && replaceSelectedText(outputText).catch((err) => setError(toAiError(err)))}
                    className="px-2.5 py-1.5 rounded-lg text-xs font-medium text-white flex items-center gap-1.5 cursor-pointer border-0"
                    style={{ background: `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})` }}
                  >
                    <Replace size={13} />
                    {t.common.replace}
                  </button>
                </div>

                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={handleSpeak}
                    className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer"
                    title={t.common.speak}
                  >
                    <Volume2 size={13} />
                  </button>
                  {isStreaming ? (
                    <button
                      type="button"
                      onClick={beginRun}
                      className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer text-rose-400"
                      title={t.common.stop}
                    >
                      <Square size={12} />
                    </button>
                  ) : (
                    <button
                      type="button"
                      onClick={rerun}
                      className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer"
                      title={t.common.regenerate}
                    >
                      <RefreshCw size={13} />
                    </button>
                  )}
                </div>
              </div>
            </ObsidianSurface>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
};
