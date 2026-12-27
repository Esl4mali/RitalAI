import React, { useEffect, useRef, useState } from "react";
import {
  Check,
  ChevronDown,
  Copy,
  History,
  Replace,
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
import { activeModelLabel, providerName, useCatalog } from "../lib/providers";
import { ALL_SERVICES, getLanguageMeta } from "../lib/languages";
import { createResumeGate } from "../lib/popup/core";
import { isArabicText, resolveAccentColors, rgbToHex } from "../lib/themes";
import {
  addHistory,
  buildSystemPrompt,
  cancelAiStream,
  clearHistory,
  copyToClipboard,
  getHistory,
  hideCurrentWindow,
  onEvent,
  openAppWindow,
  replaceSelectedText,
  runAiStream,
  toAiError,
  translateFree,
} from "../lib/tauri";
import type {
  AiError,
  AppSettings,
  CustomPrompt,
  HistoryItem,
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

export const QuickPanelWindow: React.FC = () => {
  const { settings, settingsRef, updateSettings } = useSyncedSettings({
    onLoaded: (loaded) => {
      setActiveTargetLang(loaded.defaultTranslateTarget || "auto");
    },
  });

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

  useEffect(() => {
    inputTextRef.current = inputText;
  }, [inputText]);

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

    const subs = [
      onEvent<{
        text?: string;
        outputText?: string;
        lastWasTranslate?: boolean;
        targetLang?: TranslationLanguage;
        actionTitle?: string;
      }>("rital://open-quick", (payload) => {
        setWindowVisible(true);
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
      }),
      onEvent("rital://quick-hidden", () => {
        setWindowVisible(false);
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
      if (e.key === "Escape") {
        stopSpeechRef.current();
        void hideCurrentWindow("quick");
      }
    };
    window.addEventListener("keydown", onKey);
    return () => {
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

  const switchEngine = async (engine: TranslationEngine) => {
    await updateSettings({ translationEngine: engine });
    if (inputTextRef.current.trim()) await runAction("translate", undefined, undefined, engine);
  };

  const activeProfile = settings.savedModels.find((m) => m.id === settings.activeSavedModelId);
  const activeProvider = activeProfile?.provider ?? settings.selectedProvider;
  const activeLabel = activeModelLabel(settings, catalog);

  const selectAutomatic = async () => {
    setShowModelMenu(false);
    await updateSettings({ activeSavedModelId: null, selectedProvider: "auto" });
  };

  const inputDir = inputText.trim()
    ? isArabicText(inputText)
      ? "rtl"
      : "ltr"
    : settings.uiLanguage === "ar"
    ? "rtl"
    : "ltr";

  const focusRing = "outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";

  return (
    <div className="w-screen h-screen p-2.5 bg-transparent">
      <div className="sr-only" aria-live="polite" aria-atomic="true">
        {liveAnnouncement}
      </div>

      <ObsidianSurface
        streaming={isStreaming}
        visible={windowVisible}
        className="w-full h-full flex flex-col p-4 gap-3 overflow-hidden"
      >
        {/* Draggable Top Bar */}
        <div data-tauri-drag-region className="flex items-center justify-between gap-2 cursor-grab active:cursor-grabbing">
          <div className="flex items-center gap-2">
            <RitalLogo size={24} accentColor={primaryHex} />
            <span className="font-bold text-sm tracking-tight">RitalAI</span>
          </div>

          <div className="flex items-center gap-1.5 relative">
            {/* Saved Model Switcher */}
            <div className="relative">
              <button
                type="button"
                aria-label={t.common.selectModel}
                aria-expanded={showModelMenu}
                aria-haspopup="menu"
                onClick={() => setShowModelMenu((v) => !v)}
                className={`obsidian-card px-2.5 py-1 rounded-full flex items-center gap-1.5 text-[11px] cursor-pointer max-w-[180px] ${focusRing}`}
              >
                <ProviderBrandIcon provider={activeProvider} size={14} />
                <span className="truncate">{activeLabel}</span>
                <ChevronDown size={11} />
              </button>

              {showModelMenu && (
                <div role="menu" className="obsidian-surface absolute top-8 end-0 w-56 rounded-xl p-1.5 z-40 shadow-2xl space-y-1">
                  <button
                    type="button"
                    role="menuitem"
                    onClick={() => void selectAutomatic()}
                    className={`w-full px-2.5 py-1.5 rounded-lg flex items-center justify-between text-xs cursor-pointer border-0 bg-transparent text-[var(--text-primary)] ${focusRing} ${
                      activeProvider === "auto" ? "bg-white/12 font-semibold" : "hover:bg-white/8"
                    }`}
                  >
                    <span className="flex items-center gap-2 truncate">
                      <ProviderBrandIcon provider="auto" size={14} />
                      <span className="truncate">{providerName("auto", settings.uiLanguage === "ar")}</span>
                    </span>
                    {activeProvider === "auto" && <Check size={12} />}
                  </button>
                  {settings.savedModels.map((p) => (
                    <button
                      key={p.id}
                      type="button"
                      role="menuitem"
                      onClick={async () => {
                        setShowModelMenu(false);
                        await updateSettings({ activeSavedModelId: p.id, selectedProvider: p.provider });
                      }}
                      className={`w-full px-2.5 py-1.5 rounded-lg flex items-center justify-between text-xs cursor-pointer border-0 bg-transparent text-[var(--text-primary)] ${focusRing} ${
                        p.id === settings.activeSavedModelId ? "bg-white/12 font-semibold" : "hover:bg-white/8"
                      }`}
                    >
                      <span className="flex items-center gap-2 truncate">
                        <ProviderBrandIcon provider={p.provider} size={14} />
                        <span className="truncate">{p.name}</span>
                      </span>
                      {p.id === settings.activeSavedModelId && <Check size={12} />}
                    </button>
                  ))}
                </div>
              )}
            </div>

            <button
              type="button"
              onClick={() => setShowHistory((v) => !v)}
              aria-label={t.common.history}
              aria-pressed={showHistory}
              className={`w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer ${focusRing}`}
              style={showHistory ? { color: "var(--accent-text)" } : undefined}
              title={t.common.history}
            >
              <History size={14} />
            </button>
            <button
              type="button"
              onClick={() => void openAppWindow("settings")}
              aria-label={t.common.settings}
              className={`w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer ${focusRing}`}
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
              className={`w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer ${focusRing}`}
              title={t.common.close}
            >
              <X size={14} />
            </button>
          </div>
        </div>

        {showHistory ? (
          <div className="flex-1 flex flex-col gap-2 overflow-hidden">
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
                    className={`w-full text-start obsidian-card p-3 rounded-xl space-y-1 cursor-pointer ${focusRing}`}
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
          </div>
        ) : (
          <>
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
              className={`w-full h-24 rounded-xl obsidian-card p-3 text-sm bg-transparent resize-none selectable placeholder:text-[var(--text-muted)] ${focusRing}`}
            />

            {/* Compact 5-Column Rounded Dark Tile Grid */}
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
              return <ServiceTileGrid items={items} columns={5} compact accentColor={primaryHex} />;
            })()}

            {/* Tone chips when Tone is expanded */}
            {showTonePicker && (
              <div className="flex items-center gap-1.5 flex-wrap obsidian-card rounded-xl p-2" role="group" aria-label={t.actions.toneChange}>
                {TONES_ORDER.map((tone) => (
                  <button
                    key={tone}
                    type="button"
                    onClick={() => void runAction("toneChange", tone)}
                    className={`px-2 py-1 rounded-lg text-[11px] cursor-pointer border transition ${focusRing} ${
                      activeTone === tone
                        ? "border-[var(--accent-primary)] bg-white/12 font-semibold"
                        : "border-transparent hover:bg-white/6 text-[var(--text-secondary)]"
                    }`}
                  >
                    {t.tones[tone]}
                  </button>
                ))}
              </div>
            )}

            {/* Custom Prompts strip (fast: false) */}
            {settings.customPrompts.length > 0 && (
              <div className="flex items-center gap-1.5 overflow-x-auto pb-0.5">
                {settings.customPrompts.map((cp) => (
                  <button
                    key={cp.id}
                    type="button"
                    onClick={() => void runCustomPrompt(cp)}
                    className={`shrink-0 px-2.5 py-1 rounded-full obsidian-card text-[11px] flex items-center gap-1 cursor-pointer hover:bg-white/10 ${focusRing}`}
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
              className="flex items-center gap-2 obsidian-card rounded-xl px-3 py-1.5"
            >
              {outputText.trim() && (
                <button
                  type="button"
                  onClick={() => setFollowUpMode((v) => !v)}
                  aria-pressed={followUpMode}
                  className={`px-2 py-0.5 rounded-md text-[10px] font-semibold border cursor-pointer shrink-0 ${focusRing} ${
                    followUpMode
                      ? "border-[var(--accent-primary)] bg-white/12 text-[var(--text-primary)]"
                      : "border-transparent text-[var(--text-muted)] hover:text-[var(--text-primary)]"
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
              <button
                type="submit"
                aria-label={t.common.sendAsk}
                title={t.common.sendAsk}
                className={`w-6 h-6 rounded-lg flex items-center justify-center border-0 cursor-pointer shrink-0 ${focusRing}`}
                style={{ background: accentGrad, color: "var(--accent-on-primary)" }}
              >
                <Send size={12} />
              </button>
            </form>

            {/* Output Card */}
            <div className="flex-1 obsidian-card rounded-xl p-3 flex flex-col gap-2 overflow-hidden">
              {lastWasTranslate && (
                <div className="space-y-1.5">
                  <div className="flex items-center gap-1.5 flex-wrap">
                    <button
                      type="button"
                      aria-expanded={showLangPicker}
                      onClick={() => setShowLangPicker((v) => !v)}
                      className={`px-2 py-1 rounded-lg flex items-center gap-1 text-[11px] cursor-pointer border border-[var(--accent-secondary)] bg-white/10 font-semibold ${focusRing}`}
                    >
                      <span>{getLanguageMeta(activeTargetLang).flag}</span>
                      <span>
                        {settings.uiLanguage === "ar"
                          ? getLanguageMeta(activeTargetLang).ar
                          : getLanguageMeta(activeTargetLang).en}
                      </span>
                      <ChevronDown size={11} />
                    </button>
                    {settings.enabledTranslationEngines.map((eng) => (
                      <button
                        key={eng}
                        type="button"
                        onClick={() => void switchEngine(eng)}
                        aria-pressed={settings.translationEngine === eng}
                        className={`px-2 py-1 rounded-lg flex items-center gap-1 text-[11px] cursor-pointer border transition ${focusRing} ${
                          settings.translationEngine === eng
                            ? "border-[var(--accent-primary)] bg-white/10 font-semibold"
                            : "border-transparent hover:bg-white/6 opacity-80"
                        }`}
                      >
                        <TranslationEngineIcon engine={eng} size={13} />
                        <span>{t.engines[eng]}</span>
                      </button>
                    ))}
                  </div>
                  {showLangPicker && (
                    <SmartLanguagePicker
                      uiLanguage={settings.uiLanguage}
                      selectedLanguage={activeTargetLang}
                      pinnedLanguages={settings.pinnedTranslationLanguages}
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
                  )}
                </div>
              )}

              <div className="flex-1 min-h-[58px] max-h-[192px] overflow-y-auto pe-1">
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
                  <AutoDirText text={outputText} className="text-sm" />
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

              <div className="flex items-center justify-between pt-2 border-t border-[var(--surface-border)]">
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={async () => {
                      if (!outputText) return;
                      const ok = await copyToClipboard(outputText).then(
                        () => true,
                        () => false
                      );
                      setCopyState(ok ? "ok" : "failed");
                      setTimeout(() => setCopyState("idle"), 1400);
                    }}
                    className={`obsidian-card px-2.5 py-1 rounded-lg text-xs flex items-center gap-1 cursor-pointer ${focusRing}`}
                  >
                    {copyState === "ok" ? (
                      <Check size={12} style={{ color: "var(--status-success)" }} />
                    ) : (
                      <Copy size={12} />
                    )}
                    {copyState === "ok" ? t.common.copied : copyState === "failed" ? t.ai.copyFailed : t.common.copy}
                  </button>
                  <button
                    type="button"
                    onClick={() => outputText && void replaceSelectedText(outputText).catch((err) => bindAiError(toAiError(err)))}
                    className={`px-2.5 py-1 rounded-lg text-xs flex items-center gap-1 cursor-pointer border-0 font-semibold ${focusRing}`}
                    style={{ background: accentGrad, color: "var(--accent-on-primary)" }}
                  >
                    <Replace size={12} />
                    {t.common.replace}
                  </button>
                </div>

                <div className="flex items-center gap-1.5">
                  {readAloudEnabled && (
                    <button
                      type="button"
                      onClick={() => speech.toggle(outputText || inputText)}
                      aria-label={speech.isSpeaking ? t.common.stopSpeaking : t.common.speak}
                      aria-pressed={speech.isSpeaking}
                      title={speech.isSpeaking ? t.common.stopSpeaking : t.common.speak}
                      className={`w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer ${focusRing}`}
                      style={speech.isSpeaking ? { color: "var(--accent-text)" } : undefined}
                    >
                      <Volume2 size={13} />
                    </button>
                  )}
                  {isStreaming && (
                    <button
                      type="button"
                      onClick={beginRun}
                      aria-label={t.common.stop}
                      title={t.common.stop}
                      className={`w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer ${focusRing}`}
                      style={{ color: "var(--status-danger)" }}
                    >
                      <Square size={12} />
                    </button>
                  )}
                </div>
              </div>
            </div>
          </>
        )}
      </ObsidianSurface>
    </div>
  );
};
