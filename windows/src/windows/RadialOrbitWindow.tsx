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
import { ExpressiveServiceIcon } from "../components/ExpressiveServiceIcon";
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
  DEFAULT_SETTINGS,
  detectSmartContext,
  getApiKey,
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
  translateFree,
} from "../lib/tauri";
import {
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
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);
  const [hoveredId, setHoveredId] = useState<string | null>(null);
  const [showEngineMenu, setShowEngineMenu] = useState(false);
  const [showLanguageMenu, setShowLanguageMenu] = useState(false);
  const [isPinned, setIsPinned] = useState(false);
  const [activeTargetLang, setActiveTargetLang] = useState<TranslationLanguage>("auto");
  const [smartCtx, setSmartCtx] = useState<SmartContextDetection | null>(null);
  const [dictResult, setDictResult] = useState<DictionaryResult | null>(null);
  const activeReqId = useRef<string | null>(null);
  const lastActionRef = useRef<WritingAction>("translate");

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
        setSourceText(payload.text || "");
        setOutputText("");
        setErrorMsg(null);
        setDictResult(null);
        setShowEngineMenu(false);
        setMode("orbit");
        if (payload.smartContext) {
          setSmartCtx(payload.smartContext);
        } else if (payload.text?.trim()) {
          const detected = await detectSmartContext(payload.text).catch(() => null);
          setSmartCtx(detected);
        } else {
          setSmartCtx(null);
        }
      }),
      onEvent<{ requestId: string; chunk: string }>("rital://ai-chunk", ({ requestId, chunk }) => {
        if (activeReqId.current === requestId) {
          setOutputText((prev) => prev + chunk);
        }
      }),
      onEvent<{ requestId: string }>("rital://ai-done", ({ requestId }) => {
        if (activeReqId.current === requestId) {
          setIsStreaming(false);
          activeReqId.current = null;
        }
      }),
      onEvent<{ requestId: string; error: string }>("rital://ai-error", ({ requestId, error }) => {
        if (activeReqId.current === requestId) {
          setErrorMsg(error);
          setIsStreaming(false);
          activeReqId.current = null;
        }
      }),
    ];

    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        if (showLanguageMenu) {
          setShowLanguageMenu(false);
          return;
        }
        if (showEngineMenu) {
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
  const orbitRadius = Math.round(78 * scale);
  const coreSize = Math.round(58 * scale);
  const satSize = Math.round(44 * scale);
  const discSize = Math.round(216 * scale);

  // Dynamically resize transparent OS window so it stays tight in orbit mode
  // and expands smoothly up to 7 lines for results (no clipping, no giant empty box)
  useEffect(() => {
    if (mode === "orbit") {
      const sz = Math.round(discSize + 52);
      void resizeRadialWindow(sz, sz + 26);
    } else if (mode === "more") {
      void resizeRadialWindow(408, 360 + (settings.externalExtensions?.length ? 48 : 0));
    } else {
      const text = outputText || dictResult?.summaryText || "";
      const cardW = text.length > 320 ? 488 : text.length > 130 ? 440 : 412;
      const charsPerLine = Math.max(18, (cardW - 56) / 8.0);
      const lineCount = text
        ? text.split("\n").reduce((acc, p) => acc + Math.max(1, Math.ceil(Math.max(1, p.length) / charsPerLine)), 0)
        : 2;
      const cappedLines = Math.min(7, Math.max(1, lineCount));
      const bodyH = Math.max(58, cappedLines * 24 + 22);
      const extraDropdown = showLanguageMenu ? 236 : showEngineMenu ? 170 : 0;
      const originalH = isTranslateResult && sourceText.trim() ? 30 : 0;
      void resizeRadialWindow(cardW + 20, Math.min(540, 128 + originalH + bodyH + extraDropdown));
    }
  }, [mode, discSize, outputText, dictResult, showLanguageMenu, showEngineMenu, isTranslateResult, sourceText, settings.externalExtensions]);

  const runTranslateWithEngine = async (engine: TranslationEngine, langOverride?: TranslationLanguage) => {
    const targetLang = langOverride ?? activeTargetLang ?? settings.defaultTranslateTarget;
    setActiveTargetLang(targetLang);
    lastActionRef.current = "translate";
    setMode("result");
    setResultTitle(settings.customServiceTitles?.translate?.trim() || t.actions.translate);
    setIsTranslateResult(true);
    setDictResult(null);
    setErrorMsg(null);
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
      setOutputText(translated);
      await addHistory(t.actions.translate, sourceText, translated);
    } catch (err) {
      setErrorMsg(String(err));
    } finally {
      setIsStreaming(false);
    }
  };

  const executeAiAction = async (action: WritingAction, langOverride?: TranslationLanguage) => {
    const targetLang = langOverride ?? activeTargetLang ?? settings.defaultTranslateTarget;
    lastActionRef.current = action;
    setMode("result");
    setResultTitle(settings.customServiceTitles?.[action]?.trim() || t.actions[action]);
    setIsTranslateResult(action === "translate");
    setDictResult(null);
    setErrorMsg(null);
    setOutputText("");
    setShowEngineMenu(false);
    setShowLanguageMenu(false);

    if (activeReqId.current) {
      await cancelAiStream(activeReqId.current);
    }

    const activeProfile = settings.savedModels.find((m) => m.id === settings.activeSavedModelId);
    const provider = activeProfile?.provider ?? settings.selectedProvider;
    const modelId = activeProfile?.modelId ?? settings.modelByProvider[provider] ?? "";
    const baseUrl =
      activeProfile?.baseUrl ??
      (provider === "ollama" ? settings.ollamaBaseUrl : provider === "custom" ? settings.customBaseUrl : undefined);
    const keyAccount = activeProfile ? `profile:${activeProfile.id}` : provider;
    const apiKey = await getApiKey(keyAccount).catch(() => "");
    const customOverride = settings.customServicePrompts?.[action]?.trim();

    const reqId = crypto.randomUUID();
    activeReqId.current = reqId;
    setIsStreaming(true);

    try {
      await runAiStream({
        requestId: reqId,
        provider,
        apiKey,
        modelId,
        baseUrl,
        systemPrompt: customOverride || buildSystemPrompt(action, targetLang),
        userPrompt: sourceText,
      });
    } catch (err) {
      setErrorMsg(String(err));
      setIsStreaming(false);
      activeReqId.current = null;
    }
  };

  const runSmartCard = () => {
    if (!smartCtx) return;
    setMode("result");
    setResultTitle(smartCtx.title);
    setIsTranslateResult(false);
    setDictResult(null);
    setErrorMsg(null);
    setOutputText(smartCtx.formattedResult);
  };

  const runDictionaryLookup = async () => {
    setMode("result");
    setResultTitle(t.actions.dictionary);
    setIsTranslateResult(false);
    setErrorMsg(null);
    setOutputText("");
    setIsStreaming(true);
    try {
      const res = await lookupDictionary(sourceText.trim().split(/\s+/)[0] || sourceText.trim());
      setDictResult(res);
    } catch (err) {
      setErrorMsg(String(err));
    } finally {
      setIsStreaming(false);
    }
  };

  const runWikiLookup = async () => {
    setMode("result");
    setResultTitle(t.actions.wikipedia);
    setIsTranslateResult(false);
    setErrorMsg(null);
    setOutputText("");
    setIsStreaming(true);
    try {
      const res = await lookupWikipedia(sourceText.trim());
      setDictResult(res);
    } catch (err) {
      setErrorMsg(String(err));
    } finally {
      setIsStreaming(false);
    }
  };

  const runExternalExt = async (ext: ExternalExtension) => {
    const encoded = encodeURIComponent(sourceText.trim());
    if (ext.kind === "urlTemplate") {
      await openExternalUrl(ext.endpoint.replace("{text}", encoded));
      return;
    }
    setMode("result");
    setResultTitle(ext.name);
    setIsTranslateResult(false);
    setDictResult(null);
    setErrorMsg(null);
    setOutputText("");
    setIsStreaming(true);
    try {
      const res = await runJsonExtension(ext.endpoint, ext.jsonResponsePath ?? null, sourceText.trim());
      setOutputText(res);
    } catch (err) {
      setErrorMsg(String(err));
    } finally {
      setIsStreaming(false);
    }
  };

  const switchEngine = async (engine: TranslationEngine) => {
    const updated = { ...settings, translationEngine: engine };
    setSettings(updated);
    await saveSettings(updated);
    await runTranslateWithEngine(engine);
  };

  const handleCopy = async () => {
    const txt = outputText || dictResult?.summaryText || "";
    if (!txt) return;
    await navigator.clipboard.writeText(txt);
    setCopied(true);
    setTimeout(() => setCopied(false), 1500);
  };

  const handleSpeak = () => {
    const txt = outputText || sourceText;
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

  const satellites = useMemo(() => {
    const contextual = smartCtx
      ? { id: "smart", label: t.actions.smartConverter, onClick: runSmartCard }
      : { id: "dictionary", label: t.actions.dictionary, onClick: runDictionaryLookup };
    const topThree = orderedEnabledServices.filter((a) => a !== "translate").slice(0, 3);
    const angles = [-90, -18, 54];
    const items: { id: string; label: string; angle: number; onClick: () => void }[] = topThree.map((action, idx) => ({
      id: action,
      label: serviceTitle(action),
      angle: angles[idx],
      onClick: () => {
        void executeAiAction(action);
      },
    }));
    items.push({ ...contextual, angle: 126 });
    items.push({ id: "more", label: t.actions.more, angle: 198, onClick: () => setMode("more") });
    return items;
  }, [smartCtx, settings, sourceText, t, orderedEnabledServices]);

  const hoveredLabel =
    hoveredId === "translate"
      ? t.actions.translate
      : satellites.find((s) => s.id === hoveredId)?.label ?? null;

  return (
    <div className="w-screen h-screen flex items-center justify-center bg-transparent p-2">
      <AnimatePresence mode="wait">
        {mode === "orbit" && (
          <motion.div
            key="orbit"
            initial={{ opacity: 0, scale: 0.72 }}
            animate={{ opacity: 1, scale: 1 }}
            exit={{ opacity: 0, scale: 0.85 }}
            transition={{ type: "spring", stiffness: 420, damping: 28 }}
            className="relative flex flex-col items-center justify-center"
            style={{ width: discSize + 30, height: discSize + 44 }}
          >
            {/* Outer subtle translucent orbit disc */}
            <div
              className="obsidian-surface relative rounded-full shadow-2xl flex items-center justify-center"
              style={{ width: discSize, height: discSize }}
            >
              <div
                className="absolute rounded-full pointer-events-none opacity-25"
                style={{
                  inset: 14,
                  border: `1px dashed ${primaryHex}`,
                }}
              />

              {/* Center Translate Core */}
              <motion.button
                type="button"
                whileHover={{ scale: 1.09 }}
                whileTap={{ scale: 0.94 }}
                onMouseEnter={() => setHoveredId("translate")}
                onMouseLeave={() => setHoveredId(null)}
                onClick={() => runTranslateWithEngine(settings.translationEngine)}
                className="relative z-20 rounded-full flex items-center justify-center text-white border-0 cursor-pointer shadow-lg"
                style={{
                  width: coreSize,
                  height: coreSize,
                  background: `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})`,
                  boxShadow: `0 8px 24px ${primaryHex}55`,
                }}
                title={t.actions.translate}
              >
                <ExpressiveServiceIcon id="translate" size={Math.round(22 * scale)} />
              </motion.button>

              {/* Orbiting Satellites */}
              {satellites.map((sat, i) => {
                const rad = (sat.angle * Math.PI) / 180;
                const x = Math.cos(rad) * orbitRadius;
                const y = Math.sin(rad) * orbitRadius;
                return (
                  <motion.button
                    key={sat.id}
                    type="button"
                    initial={{ opacity: 0, scale: 0.4, x: 0, y: 0 }}
                    animate={{ opacity: 1, scale: 1, x, y }}
                    transition={{ delay: i * 0.03, type: "spring", stiffness: 450, damping: 24 }}
                    whileHover={{ scale: 1.16 }}
                    whileTap={{ scale: 0.92 }}
                    onMouseEnter={() => setHoveredId(sat.id)}
                    onMouseLeave={() => setHoveredId(null)}
                    onClick={sat.onClick}
                    className="absolute z-10 rounded-full obsidian-card flex items-center justify-center cursor-pointer text-[var(--text-primary)] shadow-md"
                    style={{
                      width: satSize,
                      height: satSize,
                    }}
                    title={sat.label}
                  >
                    <ExpressiveServiceIcon id={sat.id} size={Math.round(18 * scale)} />
                  </motion.button>
                );
              })}

              {/* Small Dismiss X pill at bottom */}
              <button
                type="button"
                onClick={() => hideCurrentWindow("radial")}
                className="absolute -bottom-3 w-6 h-6 rounded-full obsidian-surface flex items-center justify-center text-[var(--text-muted)] hover:text-[var(--text-primary)] cursor-pointer"
                title={t.common.close}
              >
                <X size={12} />
              </button>
            </div>

            {/* Dynamic Tooltip Label */}
            <div className="h-6 mt-5 flex items-center justify-center">
              <AnimatePresence>
                {hoveredLabel && (
                  <motion.div
                    initial={{ opacity: 0, y: 4 }}
                    animate={{ opacity: 1, y: 0 }}
                    exit={{ opacity: 0, y: 4 }}
                    className="px-3 py-1 rounded-full obsidian-surface text-xs font-medium shadow-lg"
                  >
                    {hoveredLabel}
                  </motion.div>
                )}
              </AnimatePresence>
            </div>
          </motion.div>
        )}

        {mode === "more" && (
          <motion.div
            key="more"
            initial={{ opacity: 0, scale: 0.88, y: 8 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.92 }}
            className="w-[380px] max-h-[450px]"
          >
            <ObsidianSurface className="p-4 flex flex-col gap-3">
              <div className="flex items-center justify-between">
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

              <div className="grid grid-cols-2 gap-2">
                {orderedEnabledServices.map((action) => (
                  <button
                    key={action}
                    type="button"
                    onClick={() =>
                      action === "translate" ? runTranslateWithEngine(settings.translationEngine) : executeAiAction(action)
                    }
                    className="obsidian-card px-3 py-2 rounded-xl flex items-center gap-2 text-xs font-medium cursor-pointer transition"
                  >
                    <ExpressiveServiceIcon id={action} size={15} />
                    <span>{serviceTitle(action)}</span>
                  </button>
                ))}
              </div>

              <div className="border-t border-[var(--surface-border)] pt-2.5 flex flex-wrap gap-2">
                <button
                  type="button"
                  onClick={runDictionaryLookup}
                  className="obsidian-card px-2.5 py-1.5 rounded-lg text-xs flex items-center gap-1.5 cursor-pointer"
                >
                  <ExpressiveServiceIcon id="dictionary" size={14} />
                  {t.actions.dictionary}
                </button>
                <button
                  type="button"
                  onClick={runWikiLookup}
                  className="obsidian-card px-2.5 py-1.5 rounded-lg text-xs flex items-center gap-1.5 cursor-pointer"
                >
                  <ExpressiveServiceIcon id="wikipedia" size={14} />
                  {t.actions.wikipedia}
                </button>
                {settings.externalExtensions
                  .filter((e) => e.isEnabled)
                  .map((ext) => (
                    <button
                      key={ext.id}
                      type="button"
                      onClick={() => runExternalExt(ext)}
                      className="obsidian-card px-2.5 py-1.5 rounded-lg text-xs flex items-center gap-1.5 cursor-pointer"
                    >
                      <ExternalLink size={12} />
                      {ext.name}
                    </button>
                  ))}
              </div>
            </ObsidianSurface>
          </motion.div>
        )}

        {mode === "result" && (
          <motion.div
            key="result"
            initial={{ opacity: 0, scale: 0.9, y: 10 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.92 }}
            className="w-[410px] max-h-[455px]"
          >
            <ObsidianSurface streaming={isStreaming} className="p-4 flex flex-col gap-3">
              {/* Header */}
              <div className="flex items-center justify-between gap-2">
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() => setMode("orbit")}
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
                    title={isPinned ? "Unpin" : "Pin"}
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
              <div className="min-h-[54px] max-h-[184px] overflow-y-auto px-2 py-1.5 rounded-xl bg-white/4 border border-[var(--surface-border)]">
                {errorMsg ? (
                  <div className="p-3 rounded-xl bg-rose-500/15 border border-rose-500/30 text-rose-300 text-xs leading-relaxed">
                    {errorMsg}
                  </div>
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

              {/* Footer Actions */}
              <div className="flex items-center justify-between border-t border-[var(--surface-border)] pt-2.5">
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={handleCopy}
                    className="obsidian-card px-2.5 py-1.5 rounded-lg text-xs flex items-center gap-1.5 cursor-pointer"
                  >
                    {copied ? <Check size={13} className="text-emerald-400" /> : <Copy size={13} />}
                    {copied ? t.common.copied : t.common.copy}
                  </button>
                  <button
                    type="button"
                    onClick={() => outputText && replaceSelectedText(outputText)}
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
                      onClick={() => activeReqId.current && cancelAiStream(activeReqId.current)}
                      className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer text-rose-400"
                      title={t.common.stop}
                    >
                      <Square size={12} />
                    </button>
                  ) : (
                    <button
                      type="button"
                      onClick={() =>
                        isTranslateResult
                          ? runTranslateWithEngine(settings.translationEngine)
                          : executeAiAction(lastActionRef.current)
                      }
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
