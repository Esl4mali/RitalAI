import React, { useEffect, useMemo, useState } from "react";
import {
  BookmarkCheck,
  Check,
  ChevronDown,
  ChevronUp,
  Cpu,
  Edit3,
  ExternalLink,
  Eye,
  EyeOff,
  Keyboard,
  Palette,
  Plus,
  Power,
  Puzzle,
  RefreshCw,
  Search,
  Sparkles,
  Trash2,
  X,
} from "lucide-react";
import { ProviderBrandIcon } from "../components/ProviderBrandIcon";
import { RitalLogo } from "../components/RitalLogo";
import { TranslationEngineIcon } from "../components/TranslationEngineIcon";
import { ExpressiveServiceIcon } from "../components/ExpressiveServiceIcon";
import { useStrings } from "../lib/i18n";
import { getProviderMeta, PROVIDERS } from "../lib/providers";
import { ALL_LANGUAGES, ALL_SERVICES } from "../lib/languages";
import { ACCENT_THEMES, applyThemeToDocument, hexToRgb, resolveAccentColors, rgbToHex } from "../lib/themes";
import {
  checkForUpdates,
  DEFAULT_SETTINGS,
  fetchModels,
  getApiKey,
  getAppVersion,
  getLaunchAtLogin,
  getSettings,
  installUpdate,
  onEvent,
  openExternalUrl,
  saveApiKey,
  saveSettings,
  setLaunchAtLogin,
  testProviderConnection,
} from "../lib/tauri";
import {
  AIProvider,
  AppearanceMode,
  AppSettings,
  BuiltInExtensionID,
  GlassStyle,
  ModelInfo,
  SavedModelProfile,
  TranslationEngine,
  TranslationLanguage,
  UpdateCheckResult,
  WritingAction,
} from "../types/rital";

const ALL_ENGINES: TranslationEngine[] = ["googleDirect", "myMemory", "libreTranslate", "aiModel"];
const ALL_LANGS: TranslationLanguage[] = [
  "auto",
  "arabic",
  "english",
  "french",
  "spanish",
  "german",
  "turkish",
  "chinese",
  "japanese",
];
const ALL_BUILTIN_EXTS: { id: BuiltInExtensionID; ar: string; en: string }[] = [
  { id: "dictionary", ar: "القاموس الذكي", en: "Dictionary" },
  { id: "wikipedia", ar: "ويكيبيديا الفورية", en: "Wikipedia" },
  { id: "readAloud", ar: "القراءة الصوتية", en: "Read Aloud" },
  { id: "smartConverter", ar: "المحولات الذكية (ألوان/عملات/حساب)", en: "Smart Converters" },
  { id: "webSearch", ar: "البحث السريع على الويب", en: "Web Search" },
];

export const SettingsWindow: React.FC = () => {
  const [settings, setSettings] = useState<AppSettings>(DEFAULT_SETTINGS);
  const [tab, setTab] = useState<number>(0);

  // Provider state
  const [apiKeyDraft, setApiKeyDraft] = useState("");
  const [showKey, setShowKey] = useState(false);
  const [modelInput, setModelInput] = useState("");
  const [modelSearch, setModelSearch] = useState("");
  const [showDropdown, setShowDropdown] = useState(false);
  const [fetchedModels, setFetchedModels] = useState<ModelInfo[]>([]);
  const [isRefreshing, setIsRefreshing] = useState(false);
  const [isTesting, setIsTesting] = useState(false);
  const [testMsg, setTestMsg] = useState<string | null>(null);
  const [testOk, setTestOk] = useState(false);
  const [resolvedModel, setResolvedModel] = useState("");
  const [profileName, setProfileName] = useState("");
  const [editingId, setEditingId] = useState<string | null>(null);
  const [editName, setEditName] = useState("");
  const [editModelId, setEditModelId] = useState("");

  // Prompts & Extensions drafts
  const [newPromptTitle, setNewPromptTitle] = useState("");
  const [newPromptBody, setNewPromptBody] = useState("");
  const [newExtName, setNewExtName] = useState("");
  const [newExtEndpoint, setNewExtEndpoint] = useState("");
  const [newExtKind, setNewExtKind] = useState<"urlTemplate" | "jsonAPI">("urlTemplate");
  const [newTerm, setNewTerm] = useState("");
  const [newDef, setNewDef] = useState("");
  const [editingService, setEditingService] = useState<WritingAction | null>(null);
  const [editServiceTitle, setEditServiceTitle] = useState("");
  const [editServicePrompt, setEditServicePrompt] = useState("");
  const [updateResult, setUpdateResult] = useState<UpdateCheckResult | null>(null);
  const [checkingUpdate, setCheckingUpdate] = useState(false);
  const [updateError, setUpdateError] = useState<string | null>(null);
  const [appVersion, setAppVersion] = useState("1.1.0");

  const t = useStrings(settings.uiLanguage);
  const colors = resolveAccentColors(settings);
  const primaryHex = rgbToHex(colors.primary);
  const secondaryHex = rgbToHex(colors.secondary);
  const providerMeta = getProviderMeta(settings.selectedProvider);

  useEffect(() => {
    getAppVersion().then(setAppVersion).catch(() => {});
    getSettings().then(async (s) => {
      const startup = await getLaunchAtLogin().catch(() => s.launchAtLogin);
      const merged = { ...s, launchAtLogin: startup };
      setSettings(merged);
      applyThemeToDocument(merged);
      setModelInput(s.modelByProvider[s.selectedProvider] ?? "");
      const key = await getApiKey(s.selectedProvider).catch(() => "");
      setApiKeyDraft(key);
    });
    const subs = [
      onEvent<AppSettings>("rital://settings-updated", (s) => {
        setSettings(s);
        applyThemeToDocument(s);
      }),
      onEvent<void>("rital://open-updates-tab", () => {
        setTab(1);
      }),
      onEvent<UpdateCheckResult>("rital://update-available", (res) => {
        setUpdateResult(res);
      }),
    ];
    return () => {
      subs.forEach((p) => p.then((fn) => fn()));
    };
  }, []);

  const updateSettings = async (patch: Partial<AppSettings>) => {
    const next = { ...settings, ...patch };
    setSettings(next);
    applyThemeToDocument(next);
    await saveSettings(next);
  };

  const selectProvider = async (provider: AIProvider) => {
    await updateSettings({ selectedProvider: provider });
    const key = await getApiKey(provider).catch(() => "");
    setApiKeyDraft(key);
    setModelInput(settings.modelByProvider[provider] ?? "");
    setModelSearch("");
    setShowDropdown(false);
    setTestMsg(null);
    setTestOk(false);
    setFetchedModels([]);
  };

  const handleRefreshModels = async () => {
    setIsRefreshing(true);
    try {
      const baseUrl =
        settings.selectedProvider === "ollama"
          ? settings.ollamaBaseUrl
          : settings.selectedProvider === "custom"
          ? settings.customBaseUrl
          : undefined;
      const list = await fetchModels(settings.selectedProvider, apiKeyDraft, baseUrl);
      setFetchedModels(list);
    } finally {
      setIsRefreshing(false);
    }
  };

  const mergedModels = useMemo(() => {
    const seen = new Set<string>();
    const out: ModelInfo[] = [];
    for (const m of fetchedModels) {
      if (!seen.has(m.id)) {
        seen.add(m.id);
        out.push(m);
      }
    }
    for (const id of providerMeta.suggestedModels) {
      if (!seen.has(id)) {
        seen.add(id);
        out.push({ id, displayName: id, isFree: id.includes(":free") || id.includes("flash") });
      }
    }
    const q = modelSearch.trim().toLowerCase();
    if (!q) return out;
    return out.filter((m) => m.id.toLowerCase().includes(q) || m.displayName.toLowerCase().includes(q));
  }, [fetchedModels, providerMeta, modelSearch]);

  const handleTest = async () => {
    setIsTesting(true);
    setTestMsg(null);
    try {
      await saveApiKey(settings.selectedProvider, apiKeyDraft.trim());
      const baseUrl =
        settings.selectedProvider === "ollama"
          ? settings.ollamaBaseUrl
          : settings.selectedProvider === "custom"
          ? settings.customBaseUrl
          : undefined;
      const res = await testProviderConnection(
        settings.selectedProvider,
        apiKeyDraft.trim(),
        modelInput.trim(),
        baseUrl
      );
      setTestOk(res.success);
      setTestMsg(res.message);
      setResolvedModel(res.resolvedModel);
      if (res.success && !profileName) {
        setProfileName(`${providerMeta.displayName.split(" ")[0]} (${res.resolvedModel})`);
      }
    } catch (err) {
      setTestOk(false);
      setTestMsg(String(err));
    } finally {
      setIsTesting(false);
    }
  };

  const handleSaveModelProfile = async () => {
    const modelId = resolvedModel || modelInput.trim() || providerMeta.bestFreeDefaultModel;
    const id = crypto.randomUUID();
    const profile: SavedModelProfile = {
      id,
      name: profileName.trim() || `${providerMeta.displayName} — ${modelId}`,
      provider: settings.selectedProvider,
      modelId,
      baseUrl:
        settings.selectedProvider === "ollama"
          ? settings.ollamaBaseUrl
          : settings.selectedProvider === "custom"
          ? settings.customBaseUrl
          : null,
      isAutoFree: !modelInput.trim(),
      createdAt: new Date().toISOString(),
    };
    await saveApiKey(`profile:${id}`, apiKeyDraft.trim());
    await updateSettings({
      savedModels: [...settings.savedModels, profile],
      activeSavedModelId: id,
      modelByProvider: { ...settings.modelByProvider, [settings.selectedProvider]: modelId },
    });
    setProfileName("");
    setTestMsg(settings.uiLanguage === "ar" ? "تم حفظ الموديل بنجاح ✓" : "Model saved successfully ✓");
  };

  const navItems = [
    { idx: 0, label: t.tabs.providers, Icon: Cpu, bg: "from-indigo-500 to-cyan-500" },
    { idx: 1, label: t.tabs.shortcuts, Icon: Keyboard, bg: "from-sky-500 to-blue-600" },
    { idx: 2, label: t.tabs.prompts, Icon: Sparkles, bg: "from-violet-500 to-fuchsia-500" },
    { idx: 3, label: t.tabs.appearance, Icon: Palette, bg: "from-cyan-500 to-emerald-500" },
    { idx: 4, label: t.tabs.extensions, Icon: Puzzle, bg: "from-emerald-500 to-teal-500" },
  ];

  return (
    <div className="obsidian-surface w-screen h-screen flex overflow-hidden">
      {/* Sidebar */}
      <aside className="w-[225px] shrink-0 border-e border-[var(--surface-border)] p-4 flex flex-col gap-5 bg-black/20">
        <div className="flex items-center gap-3 px-1">
          <RitalLogo size={38} accentColor={primaryHex} />
          <div>
            <div className="font-bold text-base leading-tight">RitalAI</div>
            <div className="text-[11px] text-[var(--text-muted)]">Windows · Tauri v2</div>
          </div>
        </div>

        <nav className="flex flex-col gap-1.5 flex-1">
          {navItems.map(({ idx, label, Icon, bg }) => {
            const active = tab === idx;
            return (
              <button
                key={idx}
                type="button"
                onClick={() => setTab(idx)}
                className={`w-full px-3 py-2.5 rounded-xl flex items-center gap-2.5 text-xs font-medium cursor-pointer border transition ${
                  active
                    ? "bg-white/10 border-[var(--accent-primary)]/45 text-[var(--text-primary)]"
                    : "bg-transparent border-transparent text-[var(--text-secondary)] hover:bg-white/5"
                }`}
              >
                <span className={`w-7 h-7 rounded-lg bg-gradient-to-br ${bg} flex items-center justify-center text-white shrink-0`}>
                  <Icon size={14} />
                </span>
                <span className="truncate">{label}</span>
              </button>
            );
          })}
        </nav>

        <div className="obsidian-card p-2.5 rounded-xl flex items-center gap-2.5">
          <TranslationEngineIcon engine={settings.translationEngine} size={22} />
          <div className="min-w-0">
            <div className="text-[11px] font-semibold truncate">{t.engines[settings.translationEngine]}</div>
            <div className="text-[10px] text-[var(--text-muted)] truncate">
              {settings.modelByProvider[settings.selectedProvider] || providerMeta.bestFreeDefaultModel}
            </div>
          </div>
        </div>
      </aside>

      {/* Main Content */}
      <main className="flex-1 overflow-y-auto p-6 space-y-5">
        <header>
          <h1 className="text-xl font-bold">{navItems[tab].label}</h1>
          <p className="text-xs text-[var(--text-muted)] mt-0.5">{t.subtitle}</p>
        </header>

        {/* TAB 0: AI Providers */}
        {tab === 0 && (
          <div className="space-y-4">
            <div className="obsidian-card p-4 rounded-2xl space-y-3">
              <div className="grid grid-cols-2 sm:grid-cols-3 gap-2">
                {PROVIDERS.map((p) => {
                  const selected = settings.selectedProvider === p.id;
                  return (
                    <button
                      key={p.id}
                      type="button"
                      onClick={() => selectProvider(p.id)}
                      className={`px-3 py-2.5 rounded-xl flex items-center gap-2 text-xs font-medium cursor-pointer border transition ${
                        selected
                          ? "bg-white/10 border-[var(--accent-primary)] shadow-md"
                          : "bg-white/3 border-[var(--surface-border)] hover:bg-white/7"
                      }`}
                    >
                      <ProviderBrandIcon provider={p.id} size={18} />
                      <span className="truncate">{p.displayName}</span>
                    </button>
                  );
                })}
              </div>

              {/* API Key + Get API Key link */}
              <div className="space-y-1.5 pt-2">
                <div className="flex items-center justify-between">
                  <label className="text-xs font-semibold">API Key</label>
                  {providerMeta.apiKeyUrl && (
                    <button
                      type="button"
                      onClick={() => openExternalUrl(providerMeta.apiKeyUrl!)}
                      className="text-[11px] flex items-center gap-1 cursor-pointer bg-transparent border-0 hover:underline"
                      style={{ color: primaryHex }}
                    >
                      <span>{t.common.getApiKey}</span>
                      <ExternalLink size={11} />
                    </button>
                  )}
                </div>
                <div className="flex items-center gap-2 obsidian-card rounded-xl px-3 py-2">
                  <input
                    type={showKey ? "text" : "password"}
                    dir="ltr"
                    value={apiKeyDraft}
                    onChange={(e) => setApiKeyDraft(e.target.value)}
                    onBlur={() => saveApiKey(settings.selectedProvider, apiKeyDraft.trim())}
                    placeholder={providerMeta.requiresApiKey ? "sk-..." : "Optional"}
                    className="flex-1 bg-transparent border-0 outline-none text-xs text-[var(--text-primary)]"
                  />
                  <button
                    type="button"
                    onClick={() => setShowKey((v) => !v)}
                    className="text-[var(--text-muted)] hover:text-[var(--text-primary)] bg-transparent border-0 cursor-pointer"
                  >
                    {showKey ? <EyeOff size={14} /> : <Eye size={14} />}
                  </button>
                </div>
              </div>

              {(settings.selectedProvider === "ollama" || settings.selectedProvider === "custom") && (
                <div className="space-y-1">
                  <label className="text-xs font-semibold">Base URL</label>
                  <input
                    dir="ltr"
                    value={settings.selectedProvider === "ollama" ? settings.ollamaBaseUrl : settings.customBaseUrl}
                    onChange={(e) =>
                      updateSettings(
                        settings.selectedProvider === "ollama"
                          ? { ollamaBaseUrl: e.target.value }
                          : { customBaseUrl: e.target.value }
                      )
                    }
                    className="w-full obsidian-card rounded-xl px-3 py-2 text-xs bg-transparent outline-none"
                  />
                </div>
              )}
            </div>

            {/* Smart Searchable Model Dropdown */}
            <div className="obsidian-card p-4 rounded-2xl space-y-3">
              <div className="flex items-center justify-between">
                <label className="text-xs font-semibold">Model</label>
                <span className="text-[11px] text-[var(--text-muted)]">{t.common.autoFreeHint}</span>
              </div>

              <div className="relative flex items-center gap-2">
                <div className="flex-1 flex items-center gap-2 obsidian-card rounded-xl px-3 py-2">
                  <Search size={14} className="text-[var(--text-muted)]" />
                  <input
                    dir="ltr"
                    value={showDropdown ? modelSearch : modelInput}
                    onFocus={() => {
                      setShowDropdown(true);
                      setModelSearch(modelInput);
                    }}
                    onChange={(e) => {
                      setModelSearch(e.target.value);
                      setModelInput(e.target.value);
                    }}
                    onBlur={() => {
                      const trimmed = modelInput.trim();
                      if ((settings.modelByProvider[settings.selectedProvider] ?? "") !== trimmed) {
                        updateSettings({
                          modelByProvider: { ...settings.modelByProvider, [settings.selectedProvider]: trimmed },
                        });
                      }
                      setTimeout(() => setShowDropdown(false), 120);
                    }}
                    placeholder={t.common.modelSearchPlaceholder}
                    className="flex-1 bg-transparent border-0 outline-none text-xs text-[var(--text-primary)]"
                  />
                  {modelInput && (
                    <button
                      type="button"
                      onClick={() => {
                        setModelInput("");
                        setModelSearch("");
                        updateSettings({
                          modelByProvider: { ...settings.modelByProvider, [settings.selectedProvider]: "" },
                        });
                      }}
                      className="text-[var(--text-muted)] bg-transparent border-0 cursor-pointer"
                    >
                      <X size={13} />
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={() => setShowDropdown((v) => !v)}
                    className="text-[var(--text-muted)] bg-transparent border-0 cursor-pointer"
                  >
                    <ChevronDown size={14} />
                  </button>
                </div>

                <button
                  type="button"
                  onClick={handleRefreshModels}
                  className="w-9 h-9 rounded-xl obsidian-card flex items-center justify-center cursor-pointer"
                  title="Refresh Models"
                >
                  <RefreshCw size={14} className={isRefreshing ? "animate-spin" : ""} />
                </button>

                {showDropdown && (
                  <div className="obsidian-surface absolute top-11 start-0 end-11 max-h-56 overflow-y-auto rounded-xl p-1.5 z-30 shadow-2xl space-y-0.5">
                    <button
                      type="button"
                      onMouseDown={(e) => {
                        e.preventDefault();
                        setModelInput("");
                        setModelSearch("");
                        setShowDropdown(false);
                        updateSettings({
                          activeSavedModelId: null,
                          modelByProvider: { ...settings.modelByProvider, [settings.selectedProvider]: "" },
                        });
                      }}
                      className="w-full px-2.5 py-2 rounded-lg text-start text-xs hover:bg-white/8 flex items-center justify-between cursor-pointer"
                    >
                      <span>✨ {settings.uiLanguage === "ar" ? "تلقائي (أفضل موديل مجاني)" : "Auto (Best Free Model)"}</span>
                      <span className="text-[10px] text-emerald-400">{providerMeta.bestFreeDefaultModel}</span>
                    </button>
                    {mergedModels.map((m) => (
                      <button
                        key={m.id}
                        type="button"
                        onMouseDown={(e) => {
                          e.preventDefault();
                          setModelInput(m.id);
                          setModelSearch("");
                          setShowDropdown(false);
                          updateSettings({
                            activeSavedModelId: null,
                            modelByProvider: { ...settings.modelByProvider, [settings.selectedProvider]: m.id },
                          });
                        }}
                        className="w-full px-2.5 py-1.5 rounded-lg text-start text-xs hover:bg-white/8 flex items-center justify-between cursor-pointer"
                      >
                        <span className="truncate font-mono text-[11px]" dir="ltr">{m.id}</span>
                        {m.isFree && (
                          <span className="text-[10px] px-1.5 py-0.5 rounded bg-emerald-500/20 text-emerald-300">
                            FREE
                          </span>
                        )}
                      </button>
                    ))}
                  </div>
                )}
              </div>

              {/* Test + Save Model */}
              <div className="flex flex-wrap items-center gap-2 pt-1">
                <button
                  type="button"
                  disabled={isTesting}
                  onClick={handleTest}
                  className="px-4 py-2 rounded-xl text-xs font-semibold text-white border-0 cursor-pointer disabled:opacity-60"
                  style={{ background: `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})` }}
                >
                  {isTesting ? t.common.testing : t.common.testConnection}
                </button>
                {testMsg && (
                  <span className={`text-xs ${testOk ? "text-emerald-400" : "text-rose-400"}`}>{testMsg}</span>
                )}
              </div>

              {testOk && (
                <div className="flex items-center gap-2 pt-2 border-t border-[var(--surface-border)]">
                  <input
                    value={profileName}
                    onChange={(e) => setProfileName(e.target.value)}
                    placeholder={settings.uiLanguage === "ar" ? "اسم الموديل المحفوظ..." : "Saved profile name..."}
                    className="flex-1 obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent outline-none"
                  />
                  <button
                    type="button"
                    onClick={handleSaveModelProfile}
                    className="px-3 py-1.5 rounded-xl obsidian-card text-xs font-semibold flex items-center gap-1.5 cursor-pointer text-emerald-300"
                  >
                    <BookmarkCheck size={14} />
                    {t.common.saveModel}
                  </button>
                </div>
              )}
            </div>

            {/* Saved Models Manager */}
            <div className="obsidian-card p-4 rounded-2xl space-y-2.5">
              <div className="text-xs font-semibold">{t.common.savedModelsTitle}</div>
              {settings.savedModels.length === 0 ? (
                <div className="text-xs text-[var(--text-muted)] py-2">{t.common.noSavedModels}</div>
              ) : (
                <div className="space-y-2">
                  {settings.savedModels.map((p) => {
                    const isActive = p.id === settings.activeSavedModelId;
                    const isEditing = editingId === p.id;
                    return (
                      <div key={p.id} className="obsidian-card p-3 rounded-xl flex items-center justify-between gap-3">
                        <div className="flex items-center gap-2.5 min-w-0 flex-1">
                          <ProviderBrandIcon provider={p.provider} size={20} />
                          {isEditing ? (
                            <div className="flex gap-2 flex-1">
                              <input
                                value={editName}
                                onChange={(e) => setEditName(e.target.value)}
                                className="flex-1 obsidian-card rounded-lg px-2 py-1 text-xs bg-transparent outline-none"
                              />
                              <input
                                dir="ltr"
                                value={editModelId}
                                onChange={(e) => setEditModelId(e.target.value)}
                                className="flex-1 obsidian-card rounded-lg px-2 py-1 text-xs font-mono bg-transparent outline-none"
                              />
                            </div>
                          ) : (
                            <div className="min-w-0">
                              <div className="text-xs font-semibold truncate">{p.name}</div>
                              <div className="text-[11px] font-mono text-[var(--text-muted)] truncate" dir="ltr">
                                {p.modelId}
                              </div>
                            </div>
                          )}
                        </div>

                        <div className="flex items-center gap-1.5 shrink-0">
                          {isEditing ? (
                            <>
                              <button
                                type="button"
                                onClick={async () => {
                                  const next = settings.savedModels.map((m) =>
                                    m.id === p.id ? { ...m, name: editName, modelId: editModelId } : m
                                  );
                                  await updateSettings({ savedModels: next });
                                  setEditingId(null);
                                }}
                                className="px-2.5 py-1 rounded-lg bg-emerald-500/20 text-emerald-300 text-xs cursor-pointer border-0"
                              >
                                {t.common.save}
                              </button>
                              <button
                                type="button"
                                onClick={() => setEditingId(null)}
                                className="px-2 py-1 rounded-lg obsidian-card text-xs cursor-pointer"
                              >
                                {t.common.cancel}
                              </button>
                            </>
                          ) : (
                            <>
                              <button
                                type="button"
                                onClick={() =>
                                  updateSettings({ activeSavedModelId: p.id, selectedProvider: p.provider })
                                }
                                className={`px-2.5 py-1 rounded-lg text-[11px] cursor-pointer border ${
                                  isActive
                                    ? "border-emerald-400/50 bg-emerald-500/15 text-emerald-300"
                                    : "border-[var(--surface-border)] bg-white/5"
                                }`}
                              >
                                {isActive ? t.common.active : t.common.use}
                              </button>
                              <button
                                type="button"
                                onClick={() => {
                                  setEditingId(p.id);
                                  setEditName(p.name);
                                  setEditModelId(p.modelId);
                                }}
                                className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer"
                              >
                                <Edit3 size={12} />
                              </button>
                              <button
                                type="button"
                                onClick={() =>
                                  updateSettings({
                                    savedModels: settings.savedModels.filter((m) => m.id !== p.id),
                                    activeSavedModelId: isActive ? null : settings.activeSavedModelId,
                                  })
                                }
                                className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer text-rose-400"
                              >
                                <Trash2 size={12} />
                              </button>
                            </>
                          )}
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          </div>
        )}

        {/* TAB 1: Shortcuts & Translation Engines */}
        {tab === 1 && (
          <div className="space-y-4">
            <div className="obsidian-card p-4 rounded-2xl space-y-3">
              <div className="flex items-center justify-between text-xs">
                <span>{t.common.uiLanguage}</span>
                <div className="flex gap-1.5">
                  {(["ar", "en"] as const).map((lang) => (
                    <button
                      key={lang}
                      type="button"
                      onClick={() => updateSettings({ uiLanguage: lang })}
                      className={`px-3 py-1.5 rounded-lg text-xs cursor-pointer border ${
                        settings.uiLanguage === lang
                          ? "border-[var(--accent-primary)] bg-white/10 font-semibold"
                          : "border-[var(--surface-border)]"
                      }`}
                    >
                      {lang === "ar" ? "العربية" : "English"}
                    </button>
                  ))}
                </div>
              </div>

              <div className="flex items-center justify-between text-xs">
                <span>{t.common.defaultTarget}</span>
                <select
                  value={settings.defaultTranslateTarget}
                  onChange={(e) => updateSettings({ defaultTranslateTarget: e.target.value as TranslationLanguage })}
                  className="obsidian-card rounded-lg px-3 py-1.5 text-xs bg-[var(--surface-bg)] text-[var(--text-primary)] outline-none"
                >
                  {ALL_LANGUAGES.map((l) => (
                    <option key={l.id} value={l.id}>
                      {l.flag} {settings.uiLanguage === "ar" ? l.ar : l.en}
                    </option>
                  ))}
                </select>
              </div>

              <label className="flex items-center justify-between text-xs cursor-pointer pt-1">
                <span>{t.common.autoPopupLabel}</span>
                <input
                  type="checkbox"
                  checked={settings.autoPopupOnTextSelection}
                  onChange={(e) => updateSettings({ autoPopupOnTextSelection: e.target.checked })}
                  className="accent-cyan-400 w-4 h-4"
                />
              </label>

              <label className="flex items-center justify-between text-xs cursor-pointer">
                <span>{t.common.dragBubbleLabel}</span>
                <input
                  type="checkbox"
                  checked={settings.dragBubbleToSelectText}
                  onChange={(e) => updateSettings({ dragBubbleToSelectText: e.target.checked })}
                  className="accent-cyan-400 w-4 h-4"
                />
              </label>

              <label className="flex items-center justify-between text-xs cursor-pointer">
                <span>{settings.uiLanguage === "ar" ? "إظهار الأيقونة العائمة الجانبية" : "Show Floating Edge Bubble"}</span>
                <input
                  type="checkbox"
                  checked={settings.showFloatingBubble}
                  onChange={(e) => updateSettings({ showFloatingBubble: e.target.checked })}
                  className="accent-cyan-400 w-4 h-4"
                />
              </label>

              <div className="space-y-1">
                <div className="flex justify-between text-xs">
                  <span>{t.common.bubbleOpacityLabel}</span>
                  <span style={{ color: primaryHex }}>{Math.round(settings.bubbleIdleOpacity * 100)}%</span>
                </div>
                <input
                  type="range"
                  min={0.35}
                  max={1.0}
                  step={0.05}
                  value={settings.bubbleIdleOpacity}
                  onChange={(e) => updateSettings({ bubbleIdleOpacity: Number(e.target.value) })}
                  className="w-full accent-cyan-400"
                />
              </div>

              <div className="grid grid-cols-2 gap-3 pt-2 border-t border-[var(--surface-border)]">
                <div className="space-y-1">
                  <div className="text-[11px] text-[var(--text-muted)]">
                    {settings.uiLanguage === "ar" ? "اختصار اللوحة السريعة" : "Quick Panel Hotkey"}
                  </div>
                  <select
                    dir="ltr"
                    value={settings.quickPanelHotkey}
                    onChange={(e) => updateSettings({ quickPanelHotkey: e.target.value })}
                    className="w-full obsidian-card rounded-lg px-2.5 py-1.5 text-xs font-mono bg-[var(--surface-bg)] text-[var(--text-primary)] outline-none"
                  >
                    {["Ctrl+Shift+Space", "Alt+Q", "Alt+Space", "Ctrl+Alt+Space"].map((k) => (
                      <option key={k} value={k}>
                        {k}
                      </option>
                    ))}
                  </select>
                </div>
                <div className="space-y-1">
                  <div className="text-[11px] text-[var(--text-muted)]">
                    {settings.uiLanguage === "ar" ? "اختصار القائمة الدائرية" : "Radial Orbit Hotkey"}
                  </div>
                  <select
                    dir="ltr"
                    value={settings.radialHotkey}
                    onChange={(e) => updateSettings({ radialHotkey: e.target.value })}
                    className="w-full obsidian-card rounded-lg px-2.5 py-1.5 text-xs font-mono bg-[var(--surface-bg)] text-[var(--text-primary)] outline-none"
                  >
                    {["Alt+Shift+T", "Ctrl+Shift+T", "Alt+Shift+R", "Ctrl+Alt+T"].map((k) => (
                      <option key={k} value={k}>
                        {k}
                      </option>
                    ))}
                  </select>
                </div>
              </div>
            </div>

            <div className="obsidian-card p-4 rounded-2xl space-y-2.5">
              <div className="text-xs font-semibold">
                {settings.uiLanguage === "ar" ? "محركات الترجمة السريعة" : "Translation Engines"}
              </div>
              {ALL_ENGINES.map((eng) => {
                const enabled = settings.enabledTranslationEngines.includes(eng);
                const isDef = settings.translationEngine === eng;
                return (
                  <div key={eng} className="obsidian-card p-3 rounded-xl flex items-center justify-between gap-2">
                    <div className="flex items-center gap-2.5">
                      <TranslationEngineIcon engine={eng} size={22} />
                      <span className="text-xs font-medium">{t.engines[eng]}</span>
                    </div>
                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        disabled={!enabled}
                        onClick={() => updateSettings({ translationEngine: eng })}
                        className={`px-2.5 py-1 rounded-lg text-[11px] cursor-pointer border disabled:opacity-40 ${
                          isDef
                            ? "border-[var(--accent-primary)] bg-white/10 font-semibold"
                            : "border-[var(--surface-border)]"
                        }`}
                      >
                        {isDef ? t.common.active : settings.uiLanguage === "ar" ? "افتراضي" : "Default"}
                      </button>
                      <input
                        type="checkbox"
                        checked={enabled}
                        onChange={(e) => {
                          const next = e.target.checked
                            ? [...settings.enabledTranslationEngines, eng]
                            : settings.enabledTranslationEngines.filter((x) => x !== eng);
                          if (next.length === 0) return;
                          updateSettings({
                            enabledTranslationEngines: next,
                            translationEngine: next.includes(settings.translationEngine)
                              ? settings.translationEngine
                              : next[0],
                          });
                        }}
                        className="accent-cyan-400 w-4 h-4"
                      />
                    </div>
                  </div>
                );
              })}

              <div className="pt-2 space-y-1">
                <label className="text-[11px] text-[var(--text-muted)]">LibreTranslate URL</label>
                <input
                  dir="ltr"
                  value={settings.libreTranslateUrl}
                  onChange={(e) => updateSettings({ libreTranslateUrl: e.target.value })}
                  className="w-full obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent outline-none"
                />
              </div>
            </div>

            {/* Startup & GitHub Auto-Updates */}
            <div className="obsidian-card p-4 rounded-2xl space-y-3">
              <div className="flex items-center gap-2 text-xs font-semibold">
                <Power size={14} className="text-emerald-400" />
                <span>{settings.uiLanguage === "ar" ? "النظام والتحديثات التلقائية" : "Startup & Auto-Updates"}</span>
              </div>

              <label className="flex items-center justify-between text-xs cursor-pointer">
                <span>
                  {settings.uiLanguage === "ar"
                    ? "التشغيل تلقائياً مع بدء Windows"
                    : "Launch automatically on Windows startup"}
                </span>
                <input
                  type="checkbox"
                  checked={settings.launchAtLogin}
                  onChange={async (e) => {
                    const applied = await setLaunchAtLogin(e.target.checked).catch(() => e.target.checked);
                    updateSettings({ launchAtLogin: applied });
                  }}
                  className="accent-cyan-400 w-4 h-4"
                />
              </label>

              <label className="flex items-center justify-between text-xs cursor-pointer">
                <span>
                  {settings.uiLanguage === "ar"
                    ? "التحقق التلقائي من تحديثات GitHub عند التشغيل"
                    : "Automatically check GitHub for updates on launch"}
                </span>
                <input
                  type="checkbox"
                  checked={settings.autoCheckUpdates}
                  onChange={(e) => updateSettings({ autoCheckUpdates: e.target.checked })}
                  className="accent-cyan-400 w-4 h-4"
                />
              </label>

              <div className="flex items-center justify-between gap-2 pt-2 border-t border-[var(--surface-border)]">
                <span className="text-[11px] text-[var(--text-muted)]">
                  {settings.uiLanguage === "ar" ? `الإصدار الحالي: v${appVersion}` : `Current version: v${appVersion}`}
                </span>
                <button
                  type="button"
                  disabled={checkingUpdate}
                  onClick={async () => {
                    setCheckingUpdate(true);
                    setUpdateError(null);
                    try {
                      const res = await checkForUpdates();
                      setUpdateResult(res);
                    } catch (err) {
                      setUpdateError(String(err));
                    } finally {
                      setCheckingUpdate(false);
                    }
                  }}
                  className="px-3 py-1.5 rounded-xl obsidian-card text-xs font-semibold cursor-pointer"
                >
                  {checkingUpdate
                    ? settings.uiLanguage === "ar"
                      ? "جارٍ التحقق..."
                      : "Checking..."
                    : settings.uiLanguage === "ar"
                    ? "التحقق من التحديثات"
                    : "Check for Updates"}
                </button>
              </div>

              {updateError && <div className="text-[11px] text-amber-400">{updateError}</div>}
              {updateResult && (
                <div className="obsidian-card p-3 rounded-xl space-y-2">
                  {updateResult.hasUpdate ? (
                    <>
                      <div className="text-xs font-bold text-cyan-300">
                        {settings.uiLanguage === "ar"
                          ? `تحديث جديد متاح: v${updateResult.latestVersion}`
                          : `Update available: v${updateResult.latestVersion}`}
                      </div>
                      <div className="flex gap-2">
                        {updateResult.downloadUrl && (
                          <button
                            type="button"
                            onClick={() => installUpdate(updateResult.downloadUrl!)}
                            className="px-3 py-1.5 rounded-lg text-xs font-semibold text-white border-0 cursor-pointer"
                            style={{ background: `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})` }}
                          >
                            {settings.uiLanguage === "ar" ? "تنزيل وتثبيت" : "Download & Install"}
                          </button>
                        )}
                        <button
                          type="button"
                          onClick={() => openExternalUrl(updateResult.htmlUrl)}
                          className="px-3 py-1.5 rounded-lg obsidian-card text-xs cursor-pointer"
                        >
                          {settings.uiLanguage === "ar" ? "صفحة الإصدار" : "Release Page"}
                        </button>
                      </div>
                    </>
                  ) : (
                    <div className="text-xs text-emerald-400">
                      {settings.uiLanguage === "ar"
                        ? "أنت تستخدم أحدث إصدار ✓"
                        : "You are up to date ✓"}
                    </div>
                  )}
                </div>
              )}
            </div>
          </div>
        )}

        {/* TAB 2: Services Customization & Custom Prompts */}
        {tab === 2 && (
          <div className="space-y-4">
            <div className="obsidian-card p-4 rounded-2xl space-y-2.5">
              <div className="text-xs font-semibold">
                {settings.uiLanguage === "ar"
                  ? "تخصيص الخدمات وترتيبها"
                  : "Customize & Reorder Services"}
              </div>
              {(settings.serviceOrder?.length ? settings.serviceOrder : ALL_SERVICES).map((action, idx, arr) => {
                const disabled = (settings.disabledServices ?? []).includes(action);
                const isEditing = editingService === action;
                const displayName = settings.customServiceTitles?.[action]?.trim() || t.actions[action];
                return (
                  <div key={action} className="obsidian-card p-2.5 rounded-xl space-y-2">
                    <div className="flex items-center justify-between gap-2">
                      <div className="flex items-center gap-2 min-w-0">
                        <ExpressiveServiceIcon id={action} size={15} />
                        <span className={`text-xs font-semibold truncate ${disabled ? "opacity-45" : ""}`}>
                          {displayName}
                        </span>
                      </div>
                      <div className="flex items-center gap-1.5 shrink-0">
                        <button
                          type="button"
                          disabled={idx === 0}
                          onClick={() => {
                            const next = [...arr];
                            [next[idx - 1], next[idx]] = [next[idx], next[idx - 1]];
                            updateSettings({ serviceOrder: next });
                          }}
                          className="w-6 h-6 rounded obsidian-card flex items-center justify-center cursor-pointer disabled:opacity-30"
                        >
                          <ChevronUp size={12} />
                        </button>
                        <button
                          type="button"
                          disabled={idx === arr.length - 1}
                          onClick={() => {
                            const next = [...arr];
                            [next[idx + 1], next[idx]] = [next[idx], next[idx + 1]];
                            updateSettings({ serviceOrder: next });
                          }}
                          className="w-6 h-6 rounded obsidian-card flex items-center justify-center cursor-pointer disabled:opacity-30"
                        >
                          <ChevronDown size={12} />
                        </button>
                        <button
                          type="button"
                          onClick={() => {
                            if (isEditing) {
                              setEditingService(null);
                            } else {
                              setEditingService(action);
                              setEditServiceTitle(settings.customServiceTitles?.[action] ?? "");
                              setEditServicePrompt(settings.customServicePrompts?.[action] ?? "");
                            }
                          }}
                          className="w-6 h-6 rounded obsidian-card flex items-center justify-center cursor-pointer"
                        >
                          <Edit3 size={11} />
                        </button>
                        <input
                          type="checkbox"
                          checked={!disabled}
                          onChange={(e) => {
                            const cur = settings.disabledServices ?? [];
                            if (!e.target.checked && arr.length - cur.length <= 1) return;
                            const next = e.target.checked
                              ? cur.filter((x) => x !== action)
                              : [...cur, action];
                            updateSettings({ disabledServices: next });
                          }}
                          className="accent-cyan-400 w-4 h-4"
                        />
                      </div>
                    </div>

                    {isEditing && (
                      <div className="space-y-1.5 pt-1 border-t border-[var(--surface-border)]">
                        <input
                          value={editServiceTitle}
                          onChange={(e) => setEditServiceTitle(e.target.value)}
                          placeholder={settings.uiLanguage === "ar" ? "اسم مخصص للخدمة..." : "Custom title..."}
                          className="w-full obsidian-card rounded-lg px-2.5 py-1.5 text-xs bg-transparent outline-none"
                        />
                        <input
                          value={editServicePrompt}
                          onChange={(e) => setEditServicePrompt(e.target.value)}
                          placeholder={settings.uiLanguage === "ar" ? "تعليمات مخصصة..." : "Custom instruction..."}
                          className="w-full obsidian-card rounded-lg px-2.5 py-1.5 text-xs bg-transparent outline-none"
                        />
                        <div className="flex gap-1.5">
                          <button
                            type="button"
                            onClick={() => {
                              const titles = { ...(settings.customServiceTitles ?? {}) };
                              const prompts = { ...(settings.customServicePrompts ?? {}) };
                              if (editServiceTitle.trim()) titles[action] = editServiceTitle.trim();
                              else delete titles[action];
                              if (editServicePrompt.trim()) prompts[action] = editServicePrompt.trim();
                              else delete prompts[action];
                              updateSettings({ customServiceTitles: titles, customServicePrompts: prompts });
                              setEditingService(null);
                            }}
                            className="px-3 py-1 rounded-lg bg-emerald-500/20 text-emerald-300 text-xs cursor-pointer border-0"
                          >
                            {t.common.save}
                          </button>
                          <button
                            type="button"
                            onClick={() => {
                              const titles = { ...(settings.customServiceTitles ?? {}) };
                              const prompts = { ...(settings.customServicePrompts ?? {}) };
                              delete titles[action];
                              delete prompts[action];
                              updateSettings({ customServiceTitles: titles, customServicePrompts: prompts });
                              setEditingService(null);
                            }}
                            className="px-3 py-1 rounded-lg obsidian-card text-xs cursor-pointer"
                          >
                            {settings.uiLanguage === "ar" ? "الافتراضي" : "Reset"}
                          </button>
                        </div>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>

            <div className="obsidian-card p-4 rounded-2xl space-y-2.5">
              <input
                value={newPromptTitle}
                onChange={(e) => setNewPromptTitle(e.target.value)}
                placeholder={settings.uiLanguage === "ar" ? "عنوان الأمر المخصّص..." : "Prompt title..."}
                className="w-full obsidian-card rounded-xl px-3 py-2 text-xs bg-transparent outline-none"
              />
              <textarea
                value={newPromptBody}
                onChange={(e) => setNewPromptBody(e.target.value)}
                placeholder={settings.uiLanguage === "ar" ? "التعليمات المرسلة للذكاء الاصطناعي..." : "Instruction..."}
                className="w-full h-20 obsidian-card rounded-xl px-3 py-2 text-xs bg-transparent outline-none resize-none"
              />
              <button
                type="button"
                onClick={() => {
                  if (!newPromptTitle.trim() || !newPromptBody.trim()) return;
                  updateSettings({
                    customPrompts: [
                      ...settings.customPrompts,
                      { id: crypto.randomUUID(), title: newPromptTitle.trim(), instruction: newPromptBody.trim() },
                    ],
                  });
                  setNewPromptTitle("");
                  setNewPromptBody("");
                }}
                className="px-4 py-2 rounded-xl text-xs font-semibold text-white border-0 cursor-pointer flex items-center gap-1.5"
                style={{ background: `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})` }}
              >
                <Plus size={14} />
                {t.common.add}
              </button>
            </div>

            <div className="space-y-2">
              {settings.customPrompts.map((cp) => (
                <div key={cp.id} className="obsidian-card p-3.5 rounded-xl flex items-start justify-between gap-3">
                  <div>
                    <div className="text-xs font-semibold">{cp.title}</div>
                    <div className="text-[11px] text-[var(--text-muted)] mt-1">{cp.instruction}</div>
                  </div>
                  <button
                    type="button"
                    onClick={() =>
                      updateSettings({ customPrompts: settings.customPrompts.filter((x) => x.id !== cp.id) })
                    }
                    className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer text-rose-400 shrink-0"
                  >
                    <Trash2 size={13} />
                  </button>
                </div>
              ))}
            </div>
          </div>
        )}

        {/* TAB 3: Appearance Studio */}
        {tab === 3 && (
          <div className="space-y-4">
            {/* Live Interactive Preview Stage */}
            <div className="obsidian-card p-5 rounded-2xl relative overflow-hidden">
              <div className="text-[11px] text-[var(--text-muted)] mb-3">{t.common.livePreview}</div>
              <div className="flex items-center justify-around gap-4 flex-wrap">
                <div
                  className="obsidian-surface rounded-full flex items-center justify-center shadow-xl"
                  style={{
                    width: Math.round(92 * settings.radialPopupScale),
                    height: Math.round(92 * settings.radialPopupScale),
                  }}
                >
                  <div
                    className="rounded-full flex items-center justify-center text-white shadow-lg"
                    style={{
                      width: Math.round(44 * settings.radialPopupScale),
                      height: Math.round(44 * settings.radialPopupScale),
                      background: `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})`,
                    }}
                  >
                    <ExpressiveServiceIcon id="translate" size={18} />
                  </div>
                </div>
                <div className="obsidian-surface p-3.5 rounded-2xl w-60 space-y-2">
                  <div className="flex items-center gap-2">
                    <RitalLogo size={20} accentColor={primaryHex} />
                    <span className="text-xs font-bold">RitalAI — للترجمة</span>
                  </div>
                  <div className="text-[11px] text-[var(--text-secondary)]">
                    الترجمة الفورية بتصميم OLED Obsidian فاخر وسلس.
                  </div>
                </div>
              </div>
            </div>

            <div className="obsidian-card p-4 rounded-2xl space-y-4">
              {/* Appearance Mode */}
              <div className="space-y-2">
                <div className="text-xs font-semibold">{t.common.appearanceMode}</div>
                <div className="grid grid-cols-3 gap-2">
                  {(["system", "dark", "light"] as AppearanceMode[]).map((m) => (
                    <button
                      key={m}
                      type="button"
                      onClick={() => updateSettings({ appearanceMode: m })}
                      className={`py-2 rounded-xl text-xs cursor-pointer border ${
                        settings.appearanceMode === m
                          ? "border-[var(--accent-primary)] bg-white/10 font-semibold"
                          : "border-[var(--surface-border)]"
                      }`}
                    >
                      {m === "system" ? "System" : m === "dark" ? "Dark" : "Light"}
                    </button>
                  ))}
                </div>
              </div>

              {/* Accent Colors + Pure White + Pure Black + Custom Color Picker */}
              <div className="space-y-2">
                <div className="text-xs font-semibold">{t.common.accentColor}</div>
                <div className="flex flex-wrap gap-2.5">
                  {ACCENT_THEMES.map((th) => {
                    const active = settings.accentTheme === th.id;
                    const hex = th.id === "custom" ? rgbToHex(settings.customAccentRgb) : rgbToHex(th.primary);
                    return (
                      <button
                        key={th.id}
                        type="button"
                        onClick={() => updateSettings({ accentTheme: th.id })}
                        className={`flex flex-col items-center gap-1 bg-transparent border-0 cursor-pointer`}
                      >
                        <span
                          className={`w-9 h-9 rounded-full flex items-center justify-center border-2 transition ${
                            active ? "scale-110 border-white shadow-lg" : "border-white/15"
                          }`}
                          style={{
                            background:
                              th.id === "custom"
                                ? "conic-gradient(#f43f5e, #f59e0b, #10b981, #22d3ee, #6366f1, #f43f5e)"
                                : hex,
                          }}
                        >
                          {active && <Check size={14} className={th.id === "pureWhite" ? "text-slate-900" : "text-white"} />}
                        </span>
                        <span className="text-[10px] text-[var(--text-secondary)]">
                          {settings.uiLanguage === "ar" ? th.labelAr : th.labelEn}
                        </span>
                      </button>
                    );
                  })}
                </div>

                {settings.accentTheme === "custom" && (
                  <div className="flex items-center gap-3 pt-2">
                    <input
                      type="color"
                      value={rgbToHex(settings.customAccentRgb)}
                      onChange={(e) => updateSettings({ customAccentRgb: hexToRgb(e.target.value) })}
                      className="w-10 h-8 rounded cursor-pointer border-0 bg-transparent"
                    />
                    <span className="text-xs font-mono" dir="ltr">
                      {rgbToHex(settings.customAccentRgb).toUpperCase()}
                    </span>
                  </div>
                )}
              </div>

              {/* Glass Style */}
              <div className="space-y-2">
                <div className="text-xs font-semibold">{t.common.glassStyle}</div>
                <div className="grid grid-cols-4 gap-2">
                  {(["liquidGlass", "glass", "translucent", "solid"] as GlassStyle[]).map((g) => (
                    <button
                      key={g}
                      type="button"
                      onClick={() => updateSettings({ glassStyle: g })}
                      className={`py-2 rounded-xl text-[11px] cursor-pointer border ${
                        settings.glassStyle === g
                          ? "border-[var(--accent-primary)] bg-white/10 font-semibold"
                          : "border-[var(--surface-border)]"
                      }`}
                    >
                      {g === "liquidGlass" ? "Liquid" : g === "glass" ? "Glass" : g === "translucent" ? "Blur" : "Solid"}
                    </button>
                  ))}
                </div>
              </div>

              {/* Radial Scale + Bubble Controls */}
              <div className="space-y-3 pt-2 border-t border-[var(--surface-border)]">
                <div className="space-y-1">
                  <div className="flex justify-between text-xs">
                    <span>{t.common.radialScaleLabel}</span>
                    <span style={{ color: primaryHex }}>{Math.round(settings.radialPopupScale * 100)}%</span>
                  </div>
                  <input
                    type="range"
                    min={0.75}
                    max={1.35}
                    step={0.05}
                    value={settings.radialPopupScale}
                    onChange={(e) => updateSettings({ radialPopupScale: Number(e.target.value) })}
                    className="w-full accent-cyan-400"
                  />
                </div>

                <div className="flex items-center justify-between text-xs">
                  <span>{t.common.bubbleEdgeLabel}</span>
                  <div className="flex gap-1.5">
                    {(["right", "left"] as const).map((edge) => (
                      <button
                        key={edge}
                        type="button"
                        onClick={() => updateSettings({ bubbleEdge: edge })}
                        className={`px-3 py-1 rounded-lg text-xs cursor-pointer border ${
                          settings.bubbleEdge === edge
                            ? "border-[var(--accent-primary)] bg-white/10 font-semibold"
                            : "border-[var(--surface-border)]"
                        }`}
                      >
                        {edge === "right" ? t.common.right : t.common.left}
                      </button>
                    ))}
                  </div>
                </div>
              </div>
            </div>
          </div>
        )}

        {/* TAB 4: Extensions & Dictionaries */}
        {tab === 4 && (
          <div className="space-y-4">
            <div className="obsidian-card p-4 rounded-2xl space-y-2.5">
              <div className="text-xs font-semibold">
                {settings.uiLanguage === "ar" ? "الأدوات المدمجة" : "Built-in Tools"}
              </div>
              {ALL_BUILTIN_EXTS.map((b) => {
                const on = settings.enabledBuiltInExtensions.includes(b.id);
                return (
                  <label key={b.id} className="flex items-center justify-between text-xs py-1 cursor-pointer">
                    <span>{settings.uiLanguage === "ar" ? b.ar : b.en}</span>
                    <input
                      type="checkbox"
                      checked={on}
                      onChange={(e) =>
                        updateSettings({
                          enabledBuiltInExtensions: e.target.checked
                            ? [...settings.enabledBuiltInExtensions, b.id]
                            : settings.enabledBuiltInExtensions.filter((x) => x !== b.id),
                        })
                      }
                      className="accent-cyan-400 w-4 h-4"
                    />
                  </label>
                );
              })}
            </div>

            <div className="obsidian-card p-4 rounded-2xl space-y-3">
              <div className="text-xs font-semibold">
                {settings.uiLanguage === "ar" ? "الإضافات الخارجية (.auraext)" : "External Extensions (.auraext)"}
              </div>
              {settings.externalExtensions.map((ext) => (
                <div key={ext.id} className="obsidian-card p-3 rounded-xl flex items-center justify-between gap-2">
                  <div className="min-w-0">
                    <div className="text-xs font-semibold">{ext.name}</div>
                    <div className="text-[11px] text-[var(--text-muted)] truncate" dir="ltr">
                      {ext.endpoint}
                    </div>
                  </div>
                  <div className="flex items-center gap-2">
                    <input
                      type="checkbox"
                      checked={ext.isEnabled}
                      onChange={(e) =>
                        updateSettings({
                          externalExtensions: settings.externalExtensions.map((x) =>
                            x.id === ext.id ? { ...x, isEnabled: e.target.checked } : x
                          ),
                        })
                      }
                      className="accent-cyan-400 w-4 h-4"
                    />
                    <button
                      type="button"
                      onClick={() =>
                        updateSettings({
                          externalExtensions: settings.externalExtensions.filter((x) => x.id !== ext.id),
                        })
                      }
                      className="w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer text-rose-400"
                    >
                      <Trash2 size={12} />
                    </button>
                  </div>
                </div>
              ))}

              <div className="grid grid-cols-1 sm:grid-cols-3 gap-2 pt-2 border-t border-[var(--surface-border)]">
                <input
                  value={newExtName}
                  onChange={(e) => setNewExtName(e.target.value)}
                  placeholder="Name"
                  className="obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent outline-none"
                />
                <input
                  dir="ltr"
                  value={newExtEndpoint}
                  onChange={(e) => setNewExtEndpoint(e.target.value)}
                  placeholder="https://example.com?q={text}"
                  className="obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent outline-none"
                />
                <div className="flex gap-1.5">
                  <select
                    value={newExtKind}
                    onChange={(e) => setNewExtKind(e.target.value as "urlTemplate" | "jsonAPI")}
                    className="obsidian-card rounded-xl px-2 py-1.5 text-xs bg-[var(--surface-bg)] text-[var(--text-primary)] outline-none"
                  >
                    <option value="urlTemplate">URL</option>
                    <option value="jsonAPI">JSON API</option>
                  </select>
                  <button
                    type="button"
                    onClick={() => {
                      if (!newExtName.trim() || !newExtEndpoint.trim()) return;
                      updateSettings({
                        externalExtensions: [
                          ...settings.externalExtensions,
                          {
                            id: crypto.randomUUID(),
                            name: newExtName.trim(),
                            subtitle: newExtKind,
                            symbolName: "puzzle",
                            kind: newExtKind,
                            endpoint: newExtEndpoint.trim(),
                            isEnabled: true,
                            showInDock: false,
                          },
                        ],
                      });
                      setNewExtName("");
                      setNewExtEndpoint("");
                    }}
                    className="px-3 rounded-xl text-xs font-semibold text-white border-0 cursor-pointer"
                    style={{ background: `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})` }}
                  >
                    {t.common.add}
                  </button>
                </div>
              </div>
            </div>

            <div className="obsidian-card p-4 rounded-2xl space-y-3">
              <div className="flex items-center justify-between">
                <div className="text-xs font-semibold">
                  {settings.uiLanguage === "ar" ? "القاموس المخصّص" : "Custom Glossary"}
                </div>
                <div className="flex items-center gap-2">
                  <label className="px-2.5 py-1 rounded-lg obsidian-card text-[11px] cursor-pointer">
                    {settings.uiLanguage === "ar" ? "استيراد CSV/JSON" : "Import CSV/JSON"}
                    <input
                      type="file"
                      accept=".csv,.json"
                      className="hidden"
                      onChange={async (e) => {
                        const file = e.target.files?.[0];
                        if (!file) return;
                        const text = await file.text();
                        const entries: { id: string; term: string; definition: string }[] = [];
                        if (text.trim().startsWith("[")) {
                          try {
                            const parsed = JSON.parse(text);
                            if (Array.isArray(parsed)) {
                              for (const item of parsed) {
                                if (item?.term && item?.definition) {
                                  entries.push({
                                    id: crypto.randomUUID(),
                                    term: String(item.term),
                                    definition: String(item.definition),
                                  });
                                }
                              }
                            }
                          } catch {}
                        } else {
                          for (const [idx, line] of text.split(/\r?\n/).entries()) {
                            const parts = line.split(",").map((s) => s.trim().replace(/^"|"$/g, ""));
                            if (parts.length >= 2 && !(idx === 0 && parts[0].toLowerCase() === "term")) {
                              entries.push({ id: crypto.randomUUID(), term: parts[0], definition: parts[1] });
                            }
                          }
                        }
                        if (entries.length > 0) {
                          updateSettings({ customGlossaries: [...settings.customGlossaries, ...entries] });
                        }
                        e.target.value = "";
                      }}
                    />
                  </label>
                  <button
                    type="button"
                    onClick={() => {
                      const blob = new Blob([JSON.stringify(settings.customGlossaries, null, 2)], {
                        type: "application/json",
                      });
                      const url = URL.createObjectURL(blob);
                      const a = document.createElement("a");
                      a.href = url;
                      a.download = "ritalai-glossary.json";
                      a.click();
                      URL.revokeObjectURL(url);
                    }}
                    className="px-2.5 py-1 rounded-lg obsidian-card text-[11px] cursor-pointer"
                  >
                    {settings.uiLanguage === "ar" ? "تصدير JSON" : "Export JSON"}
                  </button>
                </div>
              </div>
              <div className="flex gap-2">
                <input
                  value={newTerm}
                  onChange={(e) => setNewTerm(e.target.value)}
                  placeholder={settings.uiLanguage === "ar" ? "المصطلح..." : "Term..."}
                  className="w-1/3 obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent outline-none"
                />
                <input
                  value={newDef}
                  onChange={(e) => setNewDef(e.target.value)}
                  placeholder={settings.uiLanguage === "ar" ? "المعنى / التعريف..." : "Definition..."}
                  className="flex-1 obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent outline-none"
                />
                <button
                  type="button"
                  onClick={() => {
                    if (!newTerm.trim() || !newDef.trim()) return;
                    updateSettings({
                      customGlossaries: [
                        ...settings.customGlossaries,
                        { id: crypto.randomUUID(), term: newTerm.trim(), definition: newDef.trim() },
                      ],
                    });
                    setNewTerm("");
                    setNewDef("");
                  }}
                  className="px-3 rounded-xl text-xs font-semibold text-white border-0 cursor-pointer"
                  style={{ background: `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})` }}
                >
                  {t.common.add}
                </button>
              </div>
              <div className="space-y-1.5">
                {settings.customGlossaries.map((g) => (
                  <div key={g.id} className="obsidian-card px-3 py-2 rounded-xl flex items-center justify-between text-xs">
                    <span>
                      <strong>{g.term}:</strong> {g.definition}
                    </span>
                    <button
                      type="button"
                      onClick={() =>
                        updateSettings({
                          customGlossaries: settings.customGlossaries.filter((x) => x.id !== g.id),
                        })
                      }
                      className="text-rose-400 bg-transparent border-0 cursor-pointer"
                    >
                      <Trash2 size={12} />
                    </button>
                  </div>
                ))}
              </div>
            </div>
          </div>
        )}
      </main>
    </div>
  );
};
