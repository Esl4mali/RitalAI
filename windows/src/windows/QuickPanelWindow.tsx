import React, { useEffect, useRef, useState } from "react";
import {
  Check,
  ChevronDown,
  Copy,
  History,
  Replace,
  Send,
  Settings,
  Square,
  Trash2,
  Volume2,
  X,
} from "lucide-react";
import { AuraShimmer, AutoDirText, ObsidianSurface } from "../components/AuraChrome";
import { ServiceTileGrid, ServiceTileItem } from "../components/ServiceTileGrid";
import { ProviderBrandIcon } from "../components/ProviderBrandIcon";
import { RitalLogo } from "../components/RitalLogo";
import { SmartLanguagePicker } from "../components/SmartLanguagePicker";
import { TranslationEngineIcon } from "../components/TranslationEngineIcon";
import { useStrings } from "../lib/i18n";
import { ALL_SERVICES, getLanguageMeta } from "../lib/languages";
import { applyThemeToDocument, isArabicText, resolveAccentColors, rgbToHex } from "../lib/themes";
import {
  addHistory,
  buildSystemPrompt,
  cancelAiStream,
  clearHistory,
  copyToClipboard,
  DEFAULT_SETTINGS,
  getApiKey,
  getHistory,
  getSettings,
  hideCurrentWindow,
  onEvent,
  openAppWindow,
  replaceSelectedText,
  runAiStream,
  saveSettings,
  translateFree,
} from "../lib/tauri";
import { AppSettings, HistoryItem, TranslationEngine, TranslationLanguage, WritingAction } from "../types/rital";

const ROW1_ACTIONS: WritingAction[] = ["translate", "fixGrammar", "rewrite", "summarize"];
const ROW2_ACTIONS: WritingAction[] = ["expand", "explain", "smartReply", "toneChange"];

export const QuickPanelWindow: React.FC = () => {
  const [settings, setSettings] = useState<AppSettings>(DEFAULT_SETTINGS);
  const [inputText, setInputText] = useState("");
  const [askText, setAskText] = useState("");
  const [outputText, setOutputText] = useState("");
  const [isStreaming, setIsStreaming] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);
  const [showHistory, setShowHistory] = useState(false);
  const [showModelMenu, setShowModelMenu] = useState(false);
  const [showLangPicker, setShowLangPicker] = useState(false);
  const [activeTargetLang, setActiveTargetLang] = useState<TranslationLanguage>("auto");
  const [history, setHistory] = useState<HistoryItem[]>([]);
  const [lastWasTranslate, setLastWasTranslate] = useState(false);
  const activeReqId = useRef<string | null>(null);
  const streamOutputRef = useRef("");
  const inputTextRef = useRef("");
  const lastActionTitleRef = useRef("AI");

  useEffect(() => {
    inputTextRef.current = inputText;
  }, [inputText]);

  const t = useStrings(settings.uiLanguage);
  const primaryHex = rgbToHex(resolveAccentColors(settings).primary);
  const secondaryHex = rgbToHex(resolveAccentColors(settings).secondary);

  useEffect(() => {
    getSettings().then((s) => {
      setSettings(s);
      setActiveTargetLang(s.defaultTranslateTarget || "auto");
      applyThemeToDocument(s);
    });
    getHistory().then(setHistory).catch(() => {});

    const subs = [
      onEvent<AppSettings>("rital://settings-updated", (s) => {
        setSettings(s);
        applyThemeToDocument(s);
      }),
      onEvent<{ text: string }>("rital://open-quick", (payload) => {
        if (payload?.text) setInputText(payload.text);
        setShowHistory(false);
        setErrorMsg(null);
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
            void addHistory(lastActionTitleRef.current, inputTextRef.current, finalOut).then(() =>
              getHistory().then(setHistory).catch(() => {})
            );
          } else {
            getHistory().then(setHistory).catch(() => {});
          }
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
      if (e.key === "Escape") hideCurrentWindow("quick");
    };
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("keydown", onKey);
      subs.forEach((p) => p.then((fn) => fn()));
    };
  }, []);

  const runAction = async (
    action: WritingAction,
    customPrompt?: string,
    langOverride?: TranslationLanguage,
    engineOverride?: TranslationEngine
  ) => {
    const cleanInput = inputText.trim();
    if (!cleanInput && !customPrompt) return;
    const targetLang = langOverride ?? activeTargetLang ?? settings.defaultTranslateTarget;
    const effectiveEngine = engineOverride ?? settings.translationEngine;
    if (action === "translate") setActiveTargetLang(targetLang);
    lastActionTitleRef.current = settings.customServiceTitles?.[action]?.trim() || t.actions[action];
    setErrorMsg(null);
    setOutputText("");
    setShowHistory(false);
    setShowLangPicker(false);
    setLastWasTranslate(action === "translate");

    if (action === "translate" && effectiveEngine !== "aiModel" && !customPrompt) {
      setIsStreaming(true);
      try {
        const res = await translateFree(
          cleanInput,
          targetLang,
          effectiveEngine,
          settings.libreTranslateUrl
        );
        setOutputText(res);
        await addHistory(t.actions.translate, cleanInput, res);
        setHistory(await getHistory().catch(() => []));
      } catch (err) {
        setErrorMsg(String(err));
      } finally {
        setIsStreaming(false);
      }
      return;
    }

    if (activeReqId.current) await cancelAiStream(activeReqId.current);
    const activeProfile = settings.savedModels.find((m) => m.id === settings.activeSavedModelId);
    const provider = activeProfile?.provider ?? settings.selectedProvider;
    const modelId = activeProfile?.modelId ?? settings.modelByProvider[provider] ?? "";
    const baseUrl =
      activeProfile?.baseUrl ??
      (provider === "ollama" ? settings.ollamaBaseUrl : provider === "custom" ? settings.customBaseUrl : undefined);
    const apiKey = await getApiKey(activeProfile ? `profile:${activeProfile.id}` : provider).catch(() => "");
    const serviceOverride = settings.customServicePrompts?.[action]?.trim();
    const reqId = crypto.randomUUID();
    activeReqId.current = reqId;
    streamOutputRef.current = "";
    setIsStreaming(true);

    try {
      await runAiStream({
        requestId: reqId,
        provider,
        apiKey,
        modelId,
        baseUrl,
        systemPrompt: customPrompt ?? serviceOverride ?? buildSystemPrompt(action, targetLang),
        userPrompt: cleanInput || askText,
      });
    } catch (err) {
      setErrorMsg(String(err));
      setIsStreaming(false);
      activeReqId.current = null;
    }
  };

  const switchEngine = async (engine: TranslationEngine) => {
    const updated = { ...settings, translationEngine: engine };
    setSettings(updated);
    await saveSettings(updated);
    if (inputText.trim()) await runAction("translate", undefined, undefined, engine);
  };

  const activeProfile = settings.savedModels.find((m) => m.id === settings.activeSavedModelId);
  const activeProvider = activeProfile?.provider ?? settings.selectedProvider;
  const activeLabel =
    activeProfile?.name || settings.modelByProvider[activeProvider] || activeProvider;

  const inputDir = inputText.trim() ? (isArabicText(inputText) ? "rtl" : "ltr") : settings.uiLanguage === "ar" ? "rtl" : "ltr";

  return (
    <div className="w-screen h-screen p-2.5 bg-transparent">
      <ObsidianSurface streaming={isStreaming} className="w-full h-full flex flex-col p-4 gap-3 overflow-hidden">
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
                onClick={() => setShowModelMenu((v) => !v)}
                className="obsidian-card px-2.5 py-1 rounded-full flex items-center gap-1.5 text-[11px] cursor-pointer max-w-[180px]"
              >
                <ProviderBrandIcon provider={activeProvider} size={14} />
                <span className="truncate">{activeLabel}</span>
                <ChevronDown size={11} />
              </button>

              {showModelMenu && settings.savedModels.length > 0 && (
                <div className="obsidian-surface absolute top-8 end-0 w-56 rounded-xl p-1.5 z-40 shadow-2xl space-y-1">
                  {settings.savedModels.map((p) => (
                    <button
                      key={p.id}
                      type="button"
                      onClick={async () => {
                        const updated = { ...settings, activeSavedModelId: p.id, selectedProvider: p.provider };
                        setSettings(updated);
                        await saveSettings(updated);
                        setShowModelMenu(false);
                      }}
                      className={`w-full px-2.5 py-1.5 rounded-lg flex items-center justify-between text-xs cursor-pointer ${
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
              className={`w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer ${
                showHistory ? "text-[var(--accent-primary)]" : ""
              }`}
              title={t.common.history}
            >
              <History size={14} />
            </button>
            <button
              type="button"
              onClick={() => openAppWindow("settings")}
              className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer"
              title={t.common.settings}
            >
              <Settings size={14} />
            </button>
            <button
              type="button"
              onClick={() => hideCurrentWindow("quick")}
              className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer"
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
                className="text-xs text-rose-400 flex items-center gap-1 cursor-pointer bg-transparent border-0"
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
                      setInputText(item.inputPreview);
                      setOutputText(item.outputText);
                      setShowHistory(false);
                    }}
                    className="w-full text-start obsidian-card p-3 rounded-xl space-y-1 cursor-pointer"
                  >
                    <div className="text-[11px] font-semibold" style={{ color: primaryHex }}>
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
              onChange={(e) => setInputText(e.target.value)}
              placeholder={t.common.inputPlaceholder}
              className="w-full h-24 rounded-xl obsidian-card p-3 text-sm bg-transparent outline-none resize-none selectable placeholder:text-[var(--text-muted)]"
            />

            {/* Compact 5-Column Rounded Dark Tile Grid */}
            {(() => {
              const base = settings.serviceOrder?.length ? settings.serviceOrder : ALL_SERVICES;
              const disabled = new Set(settings.disabledServices ?? []);
              const enabled = base.filter((a) => !disabled.has(a));
              const list = enabled.length > 0 ? enabled : [...ROW1_ACTIONS, ...ROW2_ACTIONS];
              const items: ServiceTileItem[] = list.map((action) => ({
                id: action,
                label: settings.customServiceTitles?.[action]?.trim() || t.actions[action],
                iconId: action,
                onClick: () => runAction(action),
              }));
              return <ServiceTileGrid items={items} columns={5} compact accentColor={primaryHex} />;
            })()}

            {/* Ask AI Bar */}
            <form
              onSubmit={(e) => {
                e.preventDefault();
                if (!askText.trim()) return;
                runAction("explain", askText.trim());
                setAskText("");
              }}
              className="flex items-center gap-2 obsidian-card rounded-xl px-3 py-1.5"
            >
              <input
                value={askText}
                onChange={(e) => setAskText(e.target.value)}
                placeholder={t.common.askPlaceholder}
                className="flex-1 bg-transparent border-0 outline-none text-xs text-[var(--text-primary)] placeholder:text-[var(--text-muted)]"
              />
              <button
                type="submit"
                className="w-6 h-6 rounded-lg flex items-center justify-center text-white border-0 cursor-pointer"
                style={{ background: `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})` }}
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
                      onClick={() => setShowLangPicker((v) => !v)}
                      className="px-2 py-1 rounded-lg flex items-center gap-1 text-[11px] cursor-pointer border border-[var(--accent-secondary)] bg-white/10 font-semibold"
                    >
                      <span>{getLanguageMeta(activeTargetLang).flag}</span>
                      <span>{settings.uiLanguage === "ar" ? getLanguageMeta(activeTargetLang).ar : getLanguageMeta(activeTargetLang).en}</span>
                      <ChevronDown size={11} />
                    </button>
                    {settings.enabledTranslationEngines.map((eng) => (
                      <button
                        key={eng}
                        type="button"
                        onClick={() => switchEngine(eng)}
                        className={`px-2 py-1 rounded-lg flex items-center gap-1 text-[11px] cursor-pointer border transition ${
                          settings.translationEngine === eng
                            ? "border-[var(--accent-primary)] bg-white/10 font-semibold"
                            : "border-transparent hover:bg-white/6 opacity-75"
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
                      onSelect={(lang) => runAction("translate", undefined, lang)}
                      onTogglePin={async (lang) => {
                        const cur = settings.pinnedTranslationLanguages ?? [];
                        const next = cur.includes(lang)
                          ? cur.length > 1
                            ? cur.filter((x) => x !== lang)
                            : cur
                          : [...cur, lang];
                        const updated = { ...settings, pinnedTranslationLanguages: next };
                        setSettings(updated);
                        await saveSettings(updated);
                      }}
                    />
                  )}
                </div>
              )}

              <div className="flex-1 min-h-[58px] max-h-[192px] overflow-y-auto pe-1">
                {errorMsg ? (
                  <div className="p-2.5 rounded-lg bg-rose-500/15 text-rose-300 text-xs">{errorMsg}</div>
                ) : isStreaming && !outputText ? (
                  <AuraShimmer lines={4} />
                ) : (
                  <AutoDirText text={outputText} className="text-sm" />
                )}
              </div>

              <div className="flex items-center justify-between pt-2 border-t border-[var(--surface-border)]">
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={async () => {
                      if (!outputText) return;
                      await copyToClipboard(outputText);
                      setCopied(true);
                      setTimeout(() => setCopied(false), 1400);
                    }}
                    className="obsidian-card px-2.5 py-1 rounded-lg text-xs flex items-center gap-1 cursor-pointer"
                  >
                    {copied ? <Check size={12} className="text-emerald-400" /> : <Copy size={12} />}
                    {copied ? t.common.copied : t.common.copy}
                  </button>
                  <button
                    type="button"
                    onClick={() => outputText && replaceSelectedText(outputText)}
                    className="px-2.5 py-1 rounded-lg text-xs text-white flex items-center gap-1 cursor-pointer border-0"
                    style={{ background: `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})` }}
                  >
                    <Replace size={12} />
                    {t.common.replace}
                  </button>
                </div>

                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={() => {
                      const txt = outputText || inputText;
                      if (!txt || !("speechSynthesis" in window)) return;
                      window.speechSynthesis.cancel();
                      const u = new SpeechSynthesisUtterance(txt);
                      u.lang = isArabicText(txt) ? "ar-SA" : "en-US";
                      window.speechSynthesis.speak(u);
                    }}
                    className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer"
                  >
                    <Volume2 size={13} />
                  </button>
                  {isStreaming && (
                    <button
                      type="button"
                      onClick={() => {
                        const id = activeReqId.current;
                        activeReqId.current = null;
                        setIsStreaming(false);
                        if (id) void cancelAiStream(id);
                      }}
                      className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer text-rose-400"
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
