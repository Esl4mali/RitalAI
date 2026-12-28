import React, { useEffect, useId, useMemo, useRef, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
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
import { MORPH_EXIT, MORPH_SNAP, MORPH_SURFACE, morphTransition } from "../lib/motion";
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
import type {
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
const URL_DEBOUNCE_MS = 320;
/** Shorter drafts are still being typed. Enter or the Submit button tests them anyway. */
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
  reducedMotion?: boolean;
}

export const ProvidersTab: React.FC<ProvidersTabProps> = ({
  settings,
  latestSettings,
  updateSettings,
  catalog,
  accent,
  reducedMotion,
}) => {
  const prefersReduced = useReducedMotion();
  const reduced = Boolean(reducedMotion ?? prefersReduced);
  const lang = settings.uiLanguage;
  const ar = lang === "ar";
  const t = useStrings(lang);
  const selected = settings.selectedProvider;
  const meta = getProviderMeta(selected);
  const entry = catalog.providers[selected];
  const usesProfile = Boolean(settings.activeSavedModelId);
  const isActive = (id: AIProvider) => selected === id && !usesProfile;
  const listboxId = useId();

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

  // Live model list with sequence guard
  const [models, setModels] = useState<{ provider: AIProvider; list: ModelInfo[] }>({ provider: "auto", list: [] });
  const [refreshing, setRefreshing] = useState(false);
  const refreshSeq = useRef(0);
  const refreshModels = async (provider: AIProvider) => {
    const seq = ++refreshSeq.current;
    setRefreshing(true);
    try {
      const list = await fetchModels(provider);
      if (refreshSeq.current === seq) {
        setModels({ provider, list });
      }
    } finally {
      if (refreshSeq.current === seq) {
        setRefreshing(false);
      }
    }
  };

  const [modelInput, setModelInput] = useState(settings.modelByProvider[selected] ?? "");
  const [showDropdown, setShowDropdown] = useState(false);
  const [highlightedIndex, setHighlightedIndex] = useState(0);
  useEffect(() => {
    setModelInput(settings.modelByProvider[selected] ?? "");
    setHighlightedIndex(0);
  }, [selected, settings.modelByProvider]);
  const saveModel = (provider: AIProvider, id: string) =>
    updateSettings({ modelByProvider: { ...latestSettings().modelByProvider, [provider]: id } });

  // Debounced server URL editing (Ollama / Custom) so fast typing never drops keystrokes
  const serverUrlValue = selected === "ollama" ? settings.ollamaBaseUrl : settings.customBaseUrl;
  const [urlDraft, setUrlDraft] = useState(serverUrlValue);
  const urlFocusedRef = useRef(false);
  const urlTimerRef = useRef<number | null>(null);
  const urlTargetProviderRef = useRef<"ollama" | "custom">(selected === "ollama" ? "ollama" : "custom");

  useEffect(() => {
    if (!urlFocusedRef.current) {
      setUrlDraft(serverUrlValue);
    }
    urlTargetProviderRef.current = selected === "ollama" ? "ollama" : "custom";
  }, [selected, serverUrlValue]);

  useEffect(() => {
    return () => {
      if (urlTimerRef.current !== null) window.clearTimeout(urlTimerRef.current);
    };
  }, []);

  const commitServerUrl = (target: "ollama" | "custom", value: string) => {
    if (urlTimerRef.current !== null) {
      window.clearTimeout(urlTimerRef.current);
      urlTimerRef.current = null;
    }
    const patch = target === "ollama" ? { ollamaBaseUrl: value } : { customBaseUrl: value };
    void updateSettings(patch);
  };

  const handleServerUrlChange = (value: string) => {
    const target: "ollama" | "custom" = selected === "ollama" ? "ollama" : "custom";
    urlTargetProviderRef.current = target;
    setUrlDraft(value);
    if (urlTimerRef.current !== null) window.clearTimeout(urlTimerRef.current);
    urlTimerRef.current = window.setTimeout(() => {
      urlTimerRef.current = null;
      commitServerUrl(target, value);
    }, URL_DEBOUNCE_MS);
  };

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
        setDraftProvider(null);
        setNeedsProvider(true);
        setShowAdvanced(true);
        return;
      }
      setNeedsProvider(false);
      setDraftProvider(provider);
      await runTest(provider, key);
    } catch (err) {
      if (submittedKey.current === key) {
        setActionError(toAiError(err));
      }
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

  const chooseProvider = async (provider: AIProvider) => {
    cancelTest();
    refreshSeq.current += 1;
    setRefreshing(false);
    setActionError(null);
    setSessionOnly(false);
    if (needsProvider && keyDraft.trim() && provider !== "auto" && provider !== "ollama") {
      await submitKey(keyDraft, provider);
      return;
    }
    setDraftProvider(null);
    setNeedsProvider(false);
    await updateSettings({ selectedProvider: provider, activeSavedModelId: null });
  };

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
    const latest = latestSettings();
    const profile: SavedModelProfile = {
      id,
      name: profileName.trim() || `${providerName(selected, ar)} (${modelId || t.ai.firstListed})`,
      provider: selected,
      modelId,
      baseUrl: selected === "ollama" ? latest.ollamaBaseUrl : selected === "custom" ? latest.customBaseUrl : null,
      isAutoFree: false,
      keyFromSignIn: selected === "openrouter" && latest.openrouterSignedIn,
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

  const comboboxOptions = useMemo(
    () => [{ id: "", displayName: "", isFree: false } as ModelInfo, ...listedModels],
    [listedModels]
  );

  useEffect(() => {
    if (highlightedIndex >= comboboxOptions.length) {
      setHighlightedIndex(Math.max(0, comboboxOptions.length - 1));
    }
  }, [comboboxOptions.length, highlightedIndex]);

  const selectComboboxOption = (option: ModelInfo) => {
    setModelInput(option.id);
    setShowDropdown(false);
    void saveModel(selected, option.id);
  };

  const focusRing = "outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";
  const primary = `px-3 py-1.5 rounded-lg text-xs font-semibold border border-[var(--control-border)] cursor-pointer disabled:opacity-60 transition-transform duration-150 enabled:active:scale-[0.96] motion-reduce:transition-none ${focusRing}`;
  const secondary = `obsidian-card px-3 py-1.5 rounded-lg text-xs cursor-pointer transition-colors duration-150 ${focusRing}`;
  const link = `text-[11px] bg-transparent border-0 cursor-pointer hover:underline text-[var(--text-secondary)] rounded ${focusRing}`;
  const iconButton = `w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer transition-colors duration-150 ${focusRing}`;

  const activeBadge = (
    <span
      className="px-2.5 py-1 rounded-lg text-[11px] border border-emerald-500/45 bg-emerald-500/15 font-semibold"
      style={{ color: "var(--status-success)" }}
    >
      {t.common.active}
    </span>
  );
  const useButton = (id: AIProvider) =>
    isActive(id) ? (
      activeBadge
    ) : (
      <button type="button" onClick={() => void chooseProvider(id)} className={secondary}>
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
            <span className="text-xs flex items-center gap-1" style={{ color: "var(--status-success)" }}>
              <Check size={13} />
              {t.ai.connected} · <span dir="ltr">{mine.result.resolvedModel}</span> ·{" "}
              <span dir="ltr">{(mine.result.latencyMs / 1000).toFixed(1)}s</span>
            </span>
          )}
        </div>
        {mine?.phase === "done" && mine.result.usedDefault && (
          <div className="text-xs" style={{ color: "var(--status-warning)" }}>
            {t.ai.usedDefault} <span dir="ltr">{mine.result.resolvedModel}</span>
          </div>
        )}
        {mine?.phase === "done" && mine.result.error && <AiErrorText error={mine.result.error} lang={lang} />}
      </div>
    );
  };

  return (
    <div className="space-y-2.5">
      {/* 1. Automatic (free) */}
      <div className="obsidian-card p-3 rounded-2xl space-y-2">
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-2 min-w-0">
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
                void updateSettings({ freeSourceConsent: true, selectedProvider: "auto", activeSavedModelId: null })
              }
              className={primary}
              style={{ background: accent, color: "var(--accent-on-primary)" }}
            >
              {t.ai.useFree}
            </button>
          </div>
        )}
      </div>

      {/* 2. OpenRouter sign-in */}
      <div className="obsidian-card p-3 rounded-2xl space-y-2">
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-2 min-w-0">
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
            <button type="button" onClick={() => void signOut()} className={link}>
              {t.ai.signOut}
            </button>
          </div>
        ) : auth.waiting ? (
          <div className="flex flex-wrap items-center gap-2 text-xs">
            <span>{t.ai.waitingBrowser}</span>
            <button type="button" onClick={auth.cancel} className={secondary}>
              {t.common.cancel}
            </button>
            <button type="button" onClick={() => void startManual()} className={link}>
              {t.ai.useCode}
            </button>
          </div>
        ) : manualCode ? (
          <div className="flex items-center gap-2">
            <input
              dir="ltr"
              value={codeDraft}
              onChange={(e) => setCodeDraft(e.target.value)}
              onKeyDown={(e) => e.key === "Enter" && void finishManual()}
              placeholder={t.ai.codePlaceholder}
              aria-label={t.ai.codePlaceholder}
              className={`flex-1 obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent ${focusRing}`}
            />
            <button
              type="button"
              onClick={() => void finishManual()}
              disabled={confirmingCode}
              className={primary}
              style={{ background: accent, color: "var(--accent-on-primary)" }}
            >
              {t.ai.confirm}
            </button>
            <button type="button" onClick={() => setManualCode(false)} className={secondary}>
              {t.common.cancel}
            </button>
          </div>
        ) : (
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => void startSignIn()}
              className={primary}
              style={{ background: accent, color: "var(--accent-on-primary)" }}
            >
              {t.ai.signIn}
            </button>
            <button type="button" onClick={() => void startManual()} className={link}>
              {t.ai.useCode}
            </button>
          </div>
        )}
        {auth.error && <AiErrorText error={auth.error} lang={lang} />}
      </div>

      {/* 3. Paste a key */}
      <div className="obsidian-card p-3 rounded-2xl space-y-2">
        <div>
          <div className="text-sm font-semibold">{t.ai.pasteTitle}</div>
          <div className="text-xs text-[var(--text-muted)]">{t.ai.pasteText}</div>
        </div>
        <div className="flex items-center gap-2 obsidian-card rounded-xl px-3 py-1.5">
          <input
            type={showKey ? "text" : "password"}
            dir="ltr"
            autoComplete="off"
            spellCheck={false}
            value={keyDraft}
            onChange={(e) => editDraft(e.target.value)}
            onKeyDown={(e) => e.key === "Enter" && void submitKey(keyDraft, selected)}
            placeholder={t.ai.pastePlaceholder}
            aria-label={t.ai.pasteTitle}
            className={`flex-1 bg-transparent border-0 text-xs text-[var(--text-primary)] rounded ${focusRing}`}
          />
          <button
            type="button"
            onClick={() => setShowKey((v) => !v)}
            aria-label={t.ai.showHideKey}
            aria-pressed={showKey}
            title={t.ai.showHideKey}
            className={`w-7 h-7 rounded-lg flex items-center justify-center text-[var(--text-muted)] hover:text-[var(--text-primary)] bg-transparent border-0 cursor-pointer ${focusRing}`}
          >
            {showKey ? <EyeOff size={14} /> : <Eye size={14} />}
          </button>
          <button
            type="button"
            disabled={!keyDraft.trim()}
            onClick={() => void submitKey(keyDraft, selected)}
            className={primary}
            style={{ background: accent, color: "var(--accent-on-primary)" }}
          >
            {t.ai.submitKey}
          </button>
        </div>
        {needsProvider && (
          <div className="text-xs" style={{ color: "var(--status-warning)" }}>
            {t.ai.chooseProvider}
          </div>
        )}
        {draftProvider && (
          <>
            <div className="flex items-center gap-2 text-xs">
              <ProviderBrandIcon provider={draftProvider} size={16} />
              <span className="font-medium">{providerName(draftProvider, ar)}</span>
            </div>
            {testRow(draftProvider, () => void submitKey(keyDraft, draftProvider))}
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
        {sessionOnly && (
          <div className="text-xs" style={{ color: "var(--status-warning)" }}>
            {t.ai.sessionOnly}
          </div>
        )}
      </div>

      {actionError && <AiErrorText error={actionError} lang={lang} />}

      {/* 4. Advanced */}
      <div className="obsidian-card p-3 rounded-2xl">
        <button
          type="button"
          aria-expanded={showAdvanced}
          onClick={() => setShowAdvanced((v) => !v)}
          className={`w-full flex items-center justify-between text-xs font-semibold bg-transparent border-0 cursor-pointer text-[var(--text-primary)] rounded ${focusRing}`}
        >
          <span>{t.ai.advanced}</span>
          <ChevronDown
            size={14}
            className={`transition-transform duration-200 motion-reduce:transition-none ${showAdvanced ? "rotate-180" : ""}`}
          />
        </button>

        <AnimatePresence initial={false}>
          {showAdvanced && (
            <motion.div
              key="providers-advanced"
              initial={reduced ? { opacity: 0 } : { opacity: 0, y: -6 }}
              animate={{ opacity: 1, y: 0 }}
              exit={
                reduced
                  ? { opacity: 0, transition: morphTransition(MORPH_EXIT, true) }
                  : { opacity: 0, y: -6, transition: morphTransition(MORPH_EXIT, false) }
              }
              transition={morphTransition(MORPH_SURFACE, reduced)}
              className="space-y-2.5 pt-2.5"
            >
              <div className="grid grid-cols-2 sm:grid-cols-3 gap-2">
                {PROVIDERS.map((p) => {
                  const activeTile = isActive(p.id);
                  return (
                    <button
                      key={p.id}
                      type="button"
                      aria-pressed={activeTile}
                      onClick={() => void chooseProvider(p.id)}
                      className={`relative px-3 py-1.5 rounded-xl flex items-center gap-2 text-xs font-medium cursor-pointer border transition-colors duration-150 ${focusRing} ${
                        activeTile
                          ? "bg-[var(--control-bg-active)] border-transparent shadow-sm text-[var(--text-primary)]"
                          : selected === p.id
                          ? "bg-[var(--control-bg-hover)] border-[var(--control-border-active)] text-[var(--text-primary)]"
                          : "bg-[var(--control-bg)] border-[var(--control-border)] hover:bg-[var(--control-bg-hover)] text-[var(--text-secondary)]"
                      }`}
                    >
                      {activeTile && (
                        <motion.span
                          layoutId="provider-active-ring"
                          aria-hidden="true"
                          className="pointer-events-none absolute -inset-[1px] rounded-xl border-2"
                          style={{ borderColor: "var(--accent-text)" }}
                          transition={morphTransition(MORPH_SNAP, reduced)}
                        />
                      )}
                      <ProviderBrandIcon provider={p.id} size={18} />
                      <span className="truncate relative z-10">{providerName(p.id, ar)}</span>
                    </button>
                  );
                })}
              </div>

            {(meta.apiKeyUrl || (hasKey && selected !== "openrouter")) && (
              <div className="flex items-center gap-4">
                {meta.apiKeyUrl && (
                  <button
                    type="button"
                    onClick={() => void openExternalUrl(meta.apiKeyUrl!)}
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
                <div className="flex items-center justify-between gap-2">
                  <label className="text-xs font-semibold">{t.ai.serverAddress}</label>
                  {useButton(selected)}
                </div>
                <input
                  dir="ltr"
                  value={urlDraft}
                  aria-label={t.ai.serverAddress}
                  onFocus={() => {
                    urlFocusedRef.current = true;
                  }}
                  onChange={(e) => handleServerUrlChange(e.target.value)}
                  onBlur={() => {
                    urlFocusedRef.current = false;
                    commitServerUrl(urlTargetProviderRef.current, urlDraft);
                  }}
                  className={`w-full obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent ${focusRing}`}
                />
                <div className="flex flex-wrap items-start gap-2">
                  {selected === "custom" && (
                    <button
                      type="button"
                      onClick={() => {
                        setUrlDraft(FREE_LLM_API_URL);
                        void updateSettings({
                          customBaseUrl: FREE_LLM_API_URL,
                          modelByProvider: { ...latestSettings().modelByProvider, custom: "auto" },
                        });
                      }}
                      className={secondary}
                    >
                      {t.ai.freeLlmPreset}
                    </button>
                  )}
                  {testRow(selected)}
                </div>
              </div>
            )}

            {/* Model picker with WAI-ARIA combobox/listbox keyboard navigation */}
            {selected !== "auto" && (
              <div className="space-y-2">
                <label className="text-xs font-semibold">{t.ai.model}</label>
                <div className="relative flex items-center gap-2">
                  <div className="flex-1 flex items-center gap-2 obsidian-card rounded-xl px-3 py-1.5">
                    <Search size={14} className="text-[var(--text-muted)]" />
                    <input
                      dir="ltr"
                      role="combobox"
                      aria-autocomplete="list"
                      aria-expanded={showDropdown}
                      aria-controls={listboxId}
                      aria-activedescendant={
                        showDropdown && highlightedIndex >= 0 && comboboxOptions[highlightedIndex]
                          ? `${listboxId}-opt-${highlightedIndex}`
                          : undefined
                      }
                      aria-label={t.ai.model}
                      value={modelInput}
                      onFocus={() => {
                        setShowDropdown(true);
                        setHighlightedIndex(0);
                      }}
                      onClick={() => setShowDropdown(true)}
                      onChange={(e) => {
                        setModelInput(e.target.value);
                        setShowDropdown(true);
                        setHighlightedIndex(0);
                      }}
                      onKeyDown={(e) => {
                        if (e.key === "ArrowDown") {
                          e.preventDefault();
                          if (!showDropdown) {
                            setShowDropdown(true);
                            setHighlightedIndex(0);
                          } else if (comboboxOptions.length > 0) {
                            setHighlightedIndex((i) => (i + 1) % comboboxOptions.length);
                          }
                        } else if (e.key === "ArrowUp") {
                          e.preventDefault();
                          if (!showDropdown) {
                            setShowDropdown(true);
                            setHighlightedIndex(Math.max(0, comboboxOptions.length - 1));
                          } else if (comboboxOptions.length > 0) {
                            setHighlightedIndex((i) => (i - 1 + comboboxOptions.length) % comboboxOptions.length);
                          }
                        } else if (e.key === "Home" && showDropdown) {
                          e.preventDefault();
                          setHighlightedIndex(0);
                        } else if (e.key === "End" && showDropdown && comboboxOptions.length > 0) {
                          e.preventDefault();
                          setHighlightedIndex(comboboxOptions.length - 1);
                        } else if (e.key === "Enter") {
                          if (showDropdown && comboboxOptions[highlightedIndex]) {
                            e.preventDefault();
                            selectComboboxOption(comboboxOptions[highlightedIndex]);
                          } else {
                            setShowDropdown(false);
                            const id = modelInput.trim();
                            if ((settings.modelByProvider[selected] ?? "") !== id) void saveModel(selected, id);
                          }
                        } else if (e.key === "Escape" && showDropdown) {
                          e.preventDefault();
                          e.stopPropagation();
                          setShowDropdown(false);
                        }
                      }}
                      onBlur={() => {
                        setShowDropdown(false);
                        const id = modelInput.trim();
                        if ((settings.modelByProvider[selected] ?? "") !== id) void saveModel(selected, id);
                      }}
                      placeholder={entry?.default || t.ai.firstListed}
                      className={`flex-1 bg-transparent border-0 text-xs text-[var(--text-primary)] rounded ${focusRing}`}
                    />
                    {modelInput && (
                      <button
                        type="button"
                        aria-label={t.ai.clearModel}
                        title={t.ai.clearModel}
                        onMouseDown={(e) => e.preventDefault()}
                        onClick={() => {
                          setModelInput("");
                          void saveModel(selected, "");
                        }}
                        className={`text-[var(--text-muted)] hover:text-[var(--text-primary)] bg-transparent border-0 cursor-pointer rounded ${focusRing}`}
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
                    aria-label={t.ai.refreshModels}
                    className={`w-9 h-9 rounded-xl obsidian-card flex items-center justify-center cursor-pointer ${focusRing}`}
                    title={t.ai.refreshModels}
                  >
                    <RefreshCw size={14} className={refreshing ? "animate-spin motion-reduce:animate-none" : ""} />
                  </button>

                  <AnimatePresence>
                    {showDropdown && (
                      <motion.div
                        key="provider-model-listbox"
                        id={listboxId}
                        role="listbox"
                        aria-label={t.ai.model}
                        initial={reduced ? { opacity: 0 } : { opacity: 0, y: -6, scale: 0.97 }}
                        animate={{ opacity: 1, y: 0, scale: 1 }}
                        exit={
                          reduced
                            ? { opacity: 0, transition: morphTransition(MORPH_EXIT, true) }
                            : { opacity: 0, y: -6, scale: 0.98, transition: morphTransition(MORPH_EXIT, false) }
                        }
                        transition={morphTransition(MORPH_SNAP, reduced)}
                        style={{ transformOrigin: "top center" }}
                        className="obsidian-surface absolute top-11 start-0 end-11 max-h-56 overflow-y-auto rounded-xl p-1.5 z-30 shadow-2xl space-y-0.5"
                      >
                        {comboboxOptions.map((m, idx) => {
                          const isHighlighted = idx === highlightedIndex;
                          const isSelected = (settings.modelByProvider[selected] ?? "") === m.id;
                          return (
                            <button
                              key={m.id || "default"}
                              id={`${listboxId}-opt-${idx}`}
                              role="option"
                              aria-selected={isSelected}
                              type="button"
                              onMouseEnter={() => setHighlightedIndex(idx)}
                              onMouseDown={(e) => {
                                e.preventDefault();
                                selectComboboxOption(m);
                              }}
                              className={`w-full px-2.5 py-1.5 rounded-lg text-start text-xs flex items-center justify-between gap-2 cursor-pointer border-0 transition-colors duration-150 text-[var(--text-primary)] ${
                                isHighlighted
                                  ? "bg-[var(--control-bg-active)]"
                                  : "bg-transparent hover:bg-[var(--control-bg-hover)]"
                              }`}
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
                                <span
                                  className="text-[11px] px-1.5 py-0.5 rounded bg-emerald-500/20 font-semibold"
                                  style={{ color: "var(--status-success)" }}
                                >
                                  FREE
                                </span>
                              )}
                            </button>
                          );
                        })}
                      </motion.div>
                    )}
                  </AnimatePresence>
                </div>

                <div className="flex items-center gap-2">
                  <input
                    value={profileName}
                    onChange={(e) => setProfileName(e.target.value)}
                    placeholder={t.ai.profileName}
                    aria-label={t.ai.profileName}
                    className={`flex-1 obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent ${focusRing}`}
                  />
                  <button type="button" onClick={() => void saveProfile()} className={`${secondary} flex items-center gap-1.5`}>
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
                  <div key={p.id} className="obsidian-card p-2.5 rounded-xl flex items-center justify-between gap-2">
                    <div className="flex items-center gap-2 min-w-0 flex-1">
                      <ProviderBrandIcon provider={p.provider} size={20} />
                      {draft ? (
                        <div className="flex gap-2 flex-1">
                          <input
                            value={draft.name}
                            onChange={(e) => setEditing({ ...draft, name: e.target.value })}
                            aria-label={t.ai.profileName}
                            className={`flex-1 min-w-0 obsidian-card rounded-lg px-2 py-1 text-xs bg-transparent ${focusRing}`}
                          />
                          <input
                            dir="ltr"
                            value={draft.modelId}
                            onChange={(e) => setEditing({ ...draft, modelId: e.target.value })}
                            aria-label={t.ai.model}
                            className={`flex-1 min-w-0 obsidian-card rounded-lg px-2 py-1 text-xs font-mono bg-transparent ${focusRing}`}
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
                                  m.id === p.id
                                    ? { ...m, name: draft.name.trim() || m.name, modelId: draft.modelId.trim() }
                                    : m
                                ),
                              });
                              setEditing(null);
                            }}
                            className={`px-2.5 py-1 rounded-lg bg-emerald-500/20 text-xs cursor-pointer border-0 font-semibold ${focusRing}`}
                            style={{ color: "var(--status-success)" }}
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
                              onClick={() =>
                                void updateSettings({ activeSavedModelId: p.id, selectedProvider: p.provider })
                              }
                              className={secondary}
                            >
                              {t.common.use}
                            </button>
                          )}
                          <button
                            type="button"
                            aria-label={`${t.common.edit} ${p.name}`}
                            title={t.common.edit}
                            onClick={() => setEditing({ id: p.id, name: p.name, modelId: p.modelId })}
                            className={iconButton}
                          >
                            <Edit3 size={12} />
                          </button>
                          <button
                            type="button"
                            aria-label={`${t.common.delete} ${p.name}`}
                            title={t.common.delete}
                            onClick={() => void deleteProfile(p.id)}
                            className={iconButton}
                            style={{ color: "var(--status-danger)" }}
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
            </motion.div>
          )}
        </AnimatePresence>
      </div>
    </div>
  );
};
