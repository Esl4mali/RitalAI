import React, { useEffect, useMemo, useRef, useState } from "react";
import {
  BookmarkCheck,
  Check,
  ChevronDown,
  Edit3,
  ExternalLink,
  Eye,
  EyeOff,
  RefreshCw,
  Search,
  Trash2,
  X,
} from "lucide-react";
import { useStrings } from "../lib/i18n";
import { getProviderMeta, providerName, PROVIDERS } from "../lib/providers";
import {
  cancelConnectionTest,
  copyKeyToProfile,
  deleteApiKey,
  fetchModels,
  hasProviderKey,
  identifyKey,
  openExternalUrl,
  openRouterManualFinish,
  openRouterManualStart,
  openRouterSignOut,
  testConnection,
  testPastedKey,
  toAiError,
} from "../lib/tauri";
import {
  AiError,
  AIProvider,
  AppSettings,
  Catalog,
  ModelInfo,
  SavedModelProfile,
  TestConnectionResult,
} from "../types/rital";
import { AiErrorText, useOpenRouterSignIn } from "./AiNotice";
import { ProviderBrandIcon } from "./ProviderBrandIcon";

const FREE_LLM_API_URL = "http://localhost:3001/v1";
const AUTO_TEST_DELAY_MS = 700;
/** Shorter drafts are still being typed. Enter submits them anyway. */
const MIN_KEY_LENGTH = 20;

type TestState =
  | { phase: "running"; provider: AIProvider }
  | { phase: "done"; provider: AIProvider; result: TestConnectionResult };

interface ProvidersTabProps {
  settings: AppSettings;
  /** Newest settings, also after an await. */
  latestSettings: () => AppSettings;
  updateSettings: (patch: Partial<AppSettings>) => Promise<void>;
  catalog: Catalog;
  accent: string;
}

export const ProvidersTab: React.FC<ProvidersTabProps> = ({
  settings,
  latestSettings,
  updateSettings,
  catalog,
  accent,
}) => {
  const lang = settings.uiLanguage;
  const ar = lang === "ar";
  const t = useStrings(lang);
  const selected = settings.selectedProvider;
  const meta = getProviderMeta(selected);
  const entry = catalog.providers[selected];
  const usesProfile = Boolean(settings.activeSavedModelId);
  const isActive = (id: AIProvider) => selected === id && !usesProfile;

  // Keys: the UI only knows whether one exists
  const [hasKey, setHasKey] = useState(false);
  const [hasRouterKey, setHasRouterKey] = useState(false);
  const [keyRevision, setKeyRevision] = useState(0);
  useEffect(() => {
    let live = true;
    void Promise.all([hasProviderKey(selected), hasProviderKey("openrouter")])
      .then(([own, router]) => {
        if (!live) return;
        setHasKey(own);
        setHasRouterKey(router);
      })
      .catch(() => {});
    return () => {
      live = false;
    };
    // A key belongs to one address, so changing the address can hide it.
  }, [selected, keyRevision, settings.ollamaBaseUrl, settings.customBaseUrl]);
  const keysChanged = () => setKeyRevision((n) => n + 1);

  const [actionError, setActionError] = useState<AiError | null>(null);
  const [sessionOnly, setSessionOnly] = useState(false);

  // Connection test
  const [test, setTest] = useState<TestState | null>(null);
  const testId = useRef<string | null>(null);
  const cancelTest = () => {
    if (testId.current) void cancelConnectionTest(testId.current).catch(() => {});
    testId.current = null;
    setTest(null);
  };
  useEffect(
    () => () => {
      if (testId.current) void cancelConnectionTest(testId.current).catch(() => {});
      testId.current = null;
    },
    []
  );

  // Live model list
  const [models, setModels] = useState<{ provider: AIProvider; list: ModelInfo[] }>({ provider: "auto", list: [] });
  const [refreshing, setRefreshing] = useState(false);
  const refreshModels = async (provider: AIProvider) => {
    setRefreshing(true);
    try {
      setModels({ provider, list: await fetchModels(provider) });
    } finally {
      setRefreshing(false);
    }
  };

  const [modelInput, setModelInput] = useState(settings.modelByProvider[selected] ?? "");
  const [showDropdown, setShowDropdown] = useState(false);
  useEffect(() => {
    setModelInput(settings.modelByProvider[selected] ?? "");
  }, [selected, settings.modelByProvider]);
  const saveModel = (provider: AIProvider, id: string) =>
    updateSettings({ modelByProvider: { ...latestSettings().modelByProvider, [provider]: id } });

  /** With `key`, tests that pasted key before anything is saved; otherwise the stored one. */
  const runTest = async (provider: AIProvider, key?: string) => {
    cancelTest();
    const id = crypto.randomUUID();
    testId.current = id;
    setTest({ phase: "running", provider });
    let result: TestConnectionResult;
    try {
      if (key) {
        const outcome = await testPastedKey(id, provider, key);
        result = outcome.test;
        if (testId.current === id && outcome.saved) {
          clearDraft();
          setSessionOnly(!outcome.persisted);
          // The result of a user-set server is shown next to its address.
          if (provider === "custom") setShowAdvanced(true);
          keysChanged();
        }
      } else {
        result = await testConnection(id, provider);
      }
    } catch (err) {
      result = { success: false, resolvedModel: "", latencyMs: 0, usedDefault: false, error: toAiError(err) };
    }
    if (testId.current !== id) return;
    testId.current = null;
    setTest({ phase: "done", provider, result });
    if (!result.success) return;
    if (result.usedDefault && !key) await saveModel(provider, result.resolvedModel);
    if (provider !== "auto") void refreshModels(provider).catch(() => {});
  };

  const chooseProvider = async (provider: AIProvider) => {
    cancelTest();
    setActionError(null);
    setSessionOnly(false);
    if (needsProvider && keyDraft.trim() && provider !== "auto") {
      await submitKey(keyDraft, provider);
      return;
    }
    await updateSettings({ selectedProvider: provider, activeSavedModelId: null });
  };

  // Paste a key
  const [keyDraft, setKeyDraft] = useState("");
  const [showKey, setShowKey] = useState(false);
  const [needsProvider, setNeedsProvider] = useState(false);
  const [showAdvanced, setShowAdvanced] = useState(false);
  /** Provider of the draft being tested, or whose key was refused. Nothing is saved yet. */
  const [draftProvider, setDraftProvider] = useState<AIProvider | null>(null);
  const submittedKey = useRef("");
  const clearDraft = () => {
    setKeyDraft("");
    setShowKey(false);
    setNeedsProvider(false);
    setDraftProvider(null);
    submittedKey.current = "";
  };
  const editDraft = (value: string) => {
    if (draftProvider) cancelTest();
    setDraftProvider(null);
    setNeedsProvider(false);
    submittedKey.current = "";
    setKeyDraft(value);
  };
  const submitKey = async (raw: string, fallback: AIProvider) => {
    const key = raw.trim();
    if (!key) return;
    submittedKey.current = key;
    setActionError(null);
    setSessionOnly(false);
    try {
      const provider = await identifyKey(key, fallback);
      if (submittedKey.current !== key) return;
      if (!provider) {
        setNeedsProvider(true);
        setShowAdvanced(true);
        return;
      }
      setNeedsProvider(false);
      setDraftProvider(provider);
      await runTest(provider, key);
    } catch (err) {
      setActionError(toAiError(err));
    }
  };
  useEffect(() => {
    const key = keyDraft.trim();
    if (key.length < MIN_KEY_LENGTH || /\s/.test(key) || key === submittedKey.current) return;
    const timer = setTimeout(() => {
      if (key !== submittedKey.current) void submitKey(key, latestSettings().selectedProvider);
    }, AUTO_TEST_DELAY_MS);
    return () => clearTimeout(timer);
  }, [keyDraft]);

  // OpenRouter sign-in
  const auth = useOpenRouterSignIn();
  const [codeDraft, setCodeDraft] = useState("");
  const [manualCode, setManualCode] = useState(false);
  const [confirmingCode, setConfirmingCode] = useState(false);
  const signedIn = (persisted: boolean) => {
    setSessionOnly(!persisted);
    setManualCode(false);
    setCodeDraft("");
    keysChanged();
    void runTest("openrouter");
  };
  const startSignIn = async () => {
    cancelTest();
    setActionError(null);
    setManualCode(false);
    const persisted = await auth.signIn();
    if (persisted !== null) signedIn(persisted);
  };
  const startManual = async () => {
    auth.cancel();
    setActionError(null);
    try {
      await openRouterManualStart();
      setManualCode(true);
    } catch (err) {
      setActionError(toAiError(err));
    }
  };
  const finishManual = async () => {
    if (!codeDraft.trim() || confirmingCode) return;
    setConfirmingCode(true);
    setActionError(null);
    try {
      signedIn(await openRouterManualFinish(codeDraft.trim()));
    } catch (err) {
      setActionError(toAiError(err));
    } finally {
      setConfirmingCode(false);
    }
  };
  const signOut = async () => {
    cancelTest();
    await openRouterSignOut().catch((err) => setActionError(toAiError(err)));
    keysChanged();
  };

  // Saved models
  const [profileName, setProfileName] = useState("");
  const [editing, setEditing] = useState<{ id: string; name: string; modelId: string } | null>(null);
  const saveProfile = async () => {
    const modelId = modelInput.trim() || entry?.default || "";
    const id = crypto.randomUUID();
    const profile: SavedModelProfile = {
      id,
      name: profileName.trim() || `${providerName(selected, ar)} (${modelId || t.ai.firstListed})`,
      provider: selected,
      modelId,
      baseUrl: selected === "ollama" ? settings.ollamaBaseUrl : selected === "custom" ? settings.customBaseUrl : null,
      isAutoFree: false,
      keyFromSignIn: selected === "openrouter" && latestSettings().openrouterSignedIn,
      createdAt: new Date().toISOString(),
    };
    try {
      await copyKeyToProfile(selected, id);
      await updateSettings({ savedModels: [...latestSettings().savedModels, profile], activeSavedModelId: id });
      setProfileName("");
    } catch (err) {
      setActionError(toAiError(err));
    }
  };
  const deleteProfile = async (id: string) => {
    const latest = latestSettings();
    await updateSettings({
      savedModels: latest.savedModels.filter((m) => m.id !== id),
      activeSavedModelId: latest.activeSavedModelId === id ? null : latest.activeSavedModelId,
    });
    await deleteApiKey(`profile:${id}`).catch(() => {});
  };

  const listedModels = useMemo(() => {
    const live = models.provider === selected ? models.list : [];
    const known = new Set(live.map((m) => m.id));
    const suggested = (entry?.suggested ?? [])
      .filter((id) => !known.has(id))
      .map((id): ModelInfo => ({ id, displayName: id, isFree: id.endsWith(":free") }));
    const all = [...suggested, ...live];
    const q = modelInput.trim().toLowerCase();
    // Opening the list on the saved model shows everything, not just that one.
    if (!q || q === (settings.modelByProvider[selected] ?? "").toLowerCase()) return all;
    return all.filter((m) => m.id.toLowerCase().includes(q) || m.displayName.toLowerCase().includes(q));
  }, [models, selected, entry, modelInput, settings.modelByProvider]);

  const primary = "px-3 py-1.5 rounded-lg text-xs font-semibold text-white border-0 cursor-pointer disabled:opacity-60";
  const secondary = "obsidian-card px-3 py-1.5 rounded-lg text-xs cursor-pointer";
  const link = "text-[11px] bg-transparent border-0 cursor-pointer hover:underline text-[var(--text-secondary)]";
  const iconButton = "w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer";

  const activeBadge = (
    <span className="px-2.5 py-1 rounded-lg text-[11px] border border-emerald-400/50 bg-emerald-500/15 text-emerald-300">
      {t.common.active}
    </span>
  );
  const useButton = (id: AIProvider) =>
    isActive(id) ? (
      activeBadge
    ) : (
      <button type="button" onClick={() => chooseProvider(id)} className={secondary}>
        {t.common.use}
      </button>
    );

  /** Test button and its result, shown in the card the test belongs to. */
  const testRow = (provider: AIProvider, run: () => void = () => void runTest(provider)) => {
    const mine = test?.provider === provider ? test : null;
    return (
      <div className="space-y-2">
        <div className="flex flex-wrap items-center gap-2">
          {mine?.phase === "running" ? (
            <>
              <button type="button" onClick={cancelTest} className={secondary}>
                {t.common.cancel}
              </button>
              <span className="text-xs text-[var(--text-muted)]">{t.ai.testing}</span>
            </>
          ) : (
            <button type="button" onClick={run} className={secondary}>
              {t.common.testConnection}
            </button>
          )}
          {mine?.phase === "done" && mine.result.success && (
            <span className="text-xs text-emerald-400 flex items-center gap-1">
              <Check size={13} />
              {t.ai.connected} · <span dir="ltr">{mine.result.resolvedModel}</span> ·{" "}
              <span dir="ltr">{(mine.result.latencyMs / 1000).toFixed(1)}s</span>
            </span>
          )}
        </div>
        {mine?.phase === "done" && mine.result.usedDefault && (
          <div className="text-xs text-amber-400">
            {t.ai.usedDefault} <span dir="ltr">{mine.result.resolvedModel}</span>
          </div>
        )}
        {mine?.phase === "done" && mine.result.error && <AiErrorText error={mine.result.error} lang={lang} />}
      </div>
    );
  };

  return (
    <div className="space-y-4">
      {/* 1. Automatic (free) */}
      <div className="obsidian-card p-4 rounded-2xl space-y-3">
        <div className="flex items-center justify-between gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <ProviderBrandIcon provider="auto" size={26} />
            <div className="min-w-0">
              <div className="text-sm font-semibold">{t.ai.autoTitle}</div>
              <div className="text-xs text-[var(--text-muted)]">{t.ai.autoText}</div>
            </div>
          </div>
          {useButton("auto")}
        </div>
        {settings.freeSourceConsent ? (
          <>
            <div className="flex items-center justify-between gap-2 text-xs text-[var(--text-secondary)]">
              <span>{t.ai.consentGiven}</span>
              <button
                type="button"
                onClick={() => {
                  if (test?.provider === "auto") cancelTest();
                  void updateSettings({ freeSourceConsent: false });
                }}
                className={link}
              >
                {t.ai.revoke}
              </button>
            </div>
            {testRow("auto")}
          </>
        ) : (
          <div className="space-y-2">
            <div className="text-xs leading-relaxed text-[var(--text-secondary)]">{t.ai.consentText}</div>
            <button
              type="button"
              onClick={() =>
                updateSettings({ freeSourceConsent: true, selectedProvider: "auto", activeSavedModelId: null })
              }
              className={primary}
              style={{ background: accent }}
            >
              {t.ai.useFree}
            </button>
          </div>
        )}
      </div>

      {/* 2. OpenRouter sign-in */}
      <div className="obsidian-card p-4 rounded-2xl space-y-3">
        <div className="flex items-center justify-between gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <ProviderBrandIcon provider="openrouter" size={26} />
            <div className="min-w-0">
              <div className="text-sm font-semibold">OpenRouter</div>
              <div className="text-xs text-[var(--text-muted)]">{hasRouterKey ? t.ai.signedIn : t.ai.openRouterText}</div>
            </div>
          </div>
          {hasRouterKey && useButton("openrouter")}
        </div>
        {hasRouterKey ? (
          <div className="flex flex-wrap items-start justify-between gap-2">
            {testRow("openrouter")}
            <button type="button" onClick={signOut} className={link}>
              {t.ai.signOut}
            </button>
          </div>
        ) : auth.waiting ? (
          <div className="flex flex-wrap items-center gap-2 text-xs">
            <span>{t.ai.waitingBrowser}</span>
            <button type="button" onClick={auth.cancel} className={secondary}>
              {t.common.cancel}
            </button>
            <button type="button" onClick={startManual} className={link}>
              {t.ai.useCode}
            </button>
          </div>
        ) : manualCode ? (
          <div className="flex items-center gap-2">
            <input
              dir="ltr"
              value={codeDraft}
              onChange={(e) => setCodeDraft(e.target.value)}
              onKeyDown={(e) => e.key === "Enter" && finishManual()}
              placeholder={t.ai.codePlaceholder}
              className="flex-1 obsidian-card rounded-xl px-3 py-2 text-xs bg-transparent outline-none"
            />
            <button
              type="button"
              onClick={finishManual}
              disabled={confirmingCode}
              className={primary}
              style={{ background: accent }}
            >
              {t.ai.confirm}
            </button>
            <button type="button" onClick={() => setManualCode(false)} className={secondary}>
              {t.common.cancel}
            </button>
          </div>
        ) : (
          <div className="flex flex-wrap items-center gap-3">
            <button type="button" onClick={startSignIn} className={primary} style={{ background: accent }}>
              {t.ai.signIn}
            </button>
            <button type="button" onClick={startManual} className={link}>
              {t.ai.useCode}
            </button>
          </div>
        )}
        {auth.error && <AiErrorText error={auth.error} lang={lang} />}
      </div>

      {/* 3. Paste a key */}
      <div className="obsidian-card p-4 rounded-2xl space-y-3">
        <div>
          <div className="text-sm font-semibold">{t.ai.pasteTitle}</div>
          <div className="text-xs text-[var(--text-muted)]">{t.ai.pasteText}</div>
        </div>
        <div className="flex items-center gap-2 obsidian-card rounded-xl px-3 py-2">
          <input
            type={showKey ? "text" : "password"}
            dir="ltr"
            autoComplete="off"
            spellCheck={false}
            value={keyDraft}
            onChange={(e) => editDraft(e.target.value)}
            onKeyDown={(e) => e.key === "Enter" && submitKey(keyDraft, selected)}
            placeholder={t.ai.pastePlaceholder}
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
        {needsProvider && <div className="text-xs text-amber-400">{t.ai.chooseProvider}</div>}
        {draftProvider && (
          <>
            <div className="flex items-center gap-2 text-xs">
              <ProviderBrandIcon provider={draftProvider} size={16} />
              <span className="font-medium">{providerName(draftProvider, ar)}</span>
            </div>
            {testRow(draftProvider, () => submitKey(keyDraft, draftProvider))}
          </>
        )}
        {!draftProvider && meta.requiresApiKey && selected !== "openrouter" && (
          <>
            <div className="flex items-center gap-2 text-xs">
              <ProviderBrandIcon provider={selected} size={16} />
              <span className="font-medium">{meta.displayName}</span>
              <span className="text-[var(--text-muted)]">{hasKey ? t.ai.keySaved : t.ai.noKey}</span>
              {hasKey && isActive(selected) && activeBadge}
            </div>
            {hasKey && testRow(selected)}
          </>
        )}
        {sessionOnly && <div className="text-xs text-amber-400">{t.ai.sessionOnly}</div>}
      </div>

      {actionError && <AiErrorText error={actionError} lang={lang} />}

      {/* 4. Advanced */}
      <div className="obsidian-card p-4 rounded-2xl space-y-4">
        <button
          type="button"
          aria-expanded={showAdvanced}
          onClick={() => setShowAdvanced((v) => !v)}
          className="w-full flex items-center justify-between text-xs font-semibold bg-transparent border-0 cursor-pointer text-[var(--text-primary)]"
        >
          <span>{t.ai.advanced}</span>
          <ChevronDown size={14} className={showAdvanced ? "rotate-180" : ""} />
        </button>

        {showAdvanced && (
          <>
            <div className="grid grid-cols-2 sm:grid-cols-3 gap-2">
              {PROVIDERS.map((p) => (
                <button
                  key={p.id}
                  type="button"
                  onClick={() => chooseProvider(p.id)}
                  className={`px-3 py-2.5 rounded-xl flex items-center gap-2 text-xs font-medium cursor-pointer border transition ${
                    selected === p.id
                      ? "bg-white/10 border-[var(--accent-primary)] shadow-md"
                      : "bg-white/3 border-[var(--surface-border)] hover:bg-white/7"
                  }`}
                >
                  <ProviderBrandIcon provider={p.id} size={18} />
                  <span className="truncate">{providerName(p.id, ar)}</span>
                </button>
              ))}
            </div>

            {(meta.apiKeyUrl || (hasKey && selected !== "openrouter")) && (
              <div className="flex items-center gap-4">
                {meta.apiKeyUrl && (
                  <button
                    type="button"
                    onClick={() => openExternalUrl(meta.apiKeyUrl!)}
                    className={`${link} flex items-center gap-1`}
                  >
                    <span>{selected === "ollama" ? "ollama.com" : t.common.getApiKey}</span>
                    <ExternalLink size={11} />
                  </button>
                )}
                {hasKey && selected !== "openrouter" && (
                  <button
                    type="button"
                    onClick={async () => {
                      cancelTest();
                      await deleteApiKey(selected).catch((err) => setActionError(toAiError(err)));
                      keysChanged();
                    }}
                    className={link}
                  >
                    {t.ai.deleteKey}
                  </button>
                )}
              </div>
            )}

            {(selected === "ollama" || selected === "custom") && (
              <div className="space-y-2">
                <label className="text-xs font-semibold">{t.ai.serverAddress}</label>
                <input
                  dir="ltr"
                  value={selected === "ollama" ? settings.ollamaBaseUrl : settings.customBaseUrl}
                  onChange={(e) =>
                    updateSettings(
                      selected === "ollama" ? { ollamaBaseUrl: e.target.value } : { customBaseUrl: e.target.value }
                    )
                  }
                  className="w-full obsidian-card rounded-xl px-3 py-2 text-xs bg-transparent outline-none"
                />
                <div className="flex flex-wrap items-start gap-2">
                  {selected === "custom" && (
                    <button
                      type="button"
                      onClick={() =>
                        updateSettings({
                          customBaseUrl: FREE_LLM_API_URL,
                          modelByProvider: { ...latestSettings().modelByProvider, custom: "auto" },
                        })
                      }
                      className={secondary}
                    >
                      {t.ai.freeLlmPreset}
                    </button>
                  )}
                  {testRow(selected)}
                </div>
              </div>
            )}

            {/* Model picker */}
            {selected !== "auto" && (
              <div className="space-y-2">
                <label className="text-xs font-semibold">{t.ai.model}</label>
                <div className="relative flex items-center gap-2">
                  <div className="flex-1 flex items-center gap-2 obsidian-card rounded-xl px-3 py-2">
                    <Search size={14} className="text-[var(--text-muted)]" />
                    <input
                      dir="ltr"
                      value={modelInput}
                      onFocus={() => setShowDropdown(true)}
                      onClick={() => setShowDropdown(true)}
                      onChange={(e) => setModelInput(e.target.value)}
                      onBlur={() => {
                        setShowDropdown(false);
                        const id = modelInput.trim();
                        if ((settings.modelByProvider[selected] ?? "") !== id) void saveModel(selected, id);
                      }}
                      placeholder={entry?.default || t.ai.firstListed}
                      className="flex-1 bg-transparent border-0 outline-none text-xs text-[var(--text-primary)]"
                    />
                    {modelInput && (
                      <button
                        type="button"
                        onMouseDown={(e) => e.preventDefault()}
                        onClick={() => {
                          setModelInput("");
                          void saveModel(selected, "");
                        }}
                        className="text-[var(--text-muted)] bg-transparent border-0 cursor-pointer"
                      >
                        <X size={13} />
                      </button>
                    )}
                  </div>
                  <button
                    type="button"
                    disabled={refreshing}
                    onClick={() => {
                      setActionError(null);
                      refreshModels(selected).catch((err) => setActionError(toAiError(err)));
                    }}
                    className="w-9 h-9 rounded-xl obsidian-card flex items-center justify-center cursor-pointer"
                    title={t.ai.refreshModels}
                  >
                    <RefreshCw size={14} className={refreshing ? "animate-spin" : ""} />
                  </button>

                  {showDropdown && (
                    <div className="obsidian-surface absolute top-11 start-0 end-11 max-h-56 overflow-y-auto rounded-xl p-1.5 z-30 shadow-2xl space-y-0.5">
                      {[{ id: "", displayName: "", isFree: false } as ModelInfo, ...listedModels].map((m) => (
                        <button
                          key={m.id || "default"}
                          type="button"
                          onMouseDown={(e) => {
                            e.preventDefault();
                            setModelInput(m.id);
                            setShowDropdown(false);
                            void saveModel(selected, m.id);
                          }}
                          className="w-full px-2.5 py-1.5 rounded-lg text-start text-xs hover:bg-white/8 flex items-center justify-between gap-2 cursor-pointer"
                        >
                          {m.id ? (
                            <span className="truncate font-mono text-[11px]" dir="ltr">
                              {m.id}
                            </span>
                          ) : (
                            <span>
                              {t.ai.defaultModel}:{" "}
                              <span dir={entry ? "ltr" : undefined}>{entry?.default || t.ai.firstListed}</span>
                            </span>
                          )}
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

                <div className="flex items-center gap-2">
                  <input
                    value={profileName}
                    onChange={(e) => setProfileName(e.target.value)}
                    placeholder={t.ai.profileName}
                    className="flex-1 obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent outline-none"
                  />
                  <button type="button" onClick={saveProfile} className={`${secondary} flex items-center gap-1.5`}>
                    <BookmarkCheck size={14} />
                    {t.common.saveModel}
                  </button>
                </div>
              </div>
            )}

            {/* Saved models */}
            <div className="space-y-2">
              <div className="text-xs font-semibold">{t.common.savedModelsTitle}</div>
              {settings.savedModels.length === 0 && (
                <div className="text-xs text-[var(--text-muted)]">{t.common.noSavedModels}</div>
              )}
              {settings.savedModels.map((p) => {
                const active = p.id === settings.activeSavedModelId;
                const draft = editing?.id === p.id ? editing : null;
                return (
                  <div key={p.id} className="obsidian-card p-3 rounded-xl flex items-center justify-between gap-3">
                    <div className="flex items-center gap-2.5 min-w-0 flex-1">
                      <ProviderBrandIcon provider={p.provider} size={20} />
                      {draft ? (
                        <div className="flex gap-2 flex-1">
                          <input
                            value={draft.name}
                            onChange={(e) => setEditing({ ...draft, name: e.target.value })}
                            className="flex-1 min-w-0 obsidian-card rounded-lg px-2 py-1 text-xs bg-transparent outline-none"
                          />
                          <input
                            dir="ltr"
                            value={draft.modelId}
                            onChange={(e) => setEditing({ ...draft, modelId: e.target.value })}
                            className="flex-1 min-w-0 obsidian-card rounded-lg px-2 py-1 text-xs font-mono bg-transparent outline-none"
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
                      {draft ? (
                        <>
                          <button
                            type="button"
                            onClick={async () => {
                              await updateSettings({
                                savedModels: latestSettings().savedModels.map((m) =>
                                  m.id === p.id ? { ...m, name: draft.name.trim() || m.name, modelId: draft.modelId.trim() } : m
                                ),
                              });
                              setEditing(null);
                            }}
                            className="px-2.5 py-1 rounded-lg bg-emerald-500/20 text-emerald-300 text-xs cursor-pointer border-0"
                          >
                            {t.common.save}
                          </button>
                          <button type="button" onClick={() => setEditing(null)} className={secondary}>
                            {t.common.cancel}
                          </button>
                        </>
                      ) : (
                        <>
                          {active ? (
                            activeBadge
                          ) : (
                            <button
                              type="button"
                              onClick={() => updateSettings({ activeSavedModelId: p.id, selectedProvider: p.provider })}
                              className={secondary}
                            >
                              {t.common.use}
                            </button>
                          )}
                          <button
                            type="button"
                            title={t.common.edit}
                            onClick={() => setEditing({ id: p.id, name: p.name, modelId: p.modelId })}
                            className={iconButton}
                          >
                            <Edit3 size={12} />
                          </button>
                          <button
                            type="button"
                            title={t.common.delete}
                            onClick={() => deleteProfile(p.id)}
                            className={`${iconButton} text-rose-400`}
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
          </>
        )}
      </div>
    </div>
  );
};
