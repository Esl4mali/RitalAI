import React, { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { ArrowRight, ChevronDown, ChevronUp, Edit3, Plus, Power, Trash2 } from "lucide-react";
import { ProvidersTab } from "../components/ProvidersTab";
import { RitalLogo } from "../components/RitalLogo";
import { TranslationEngineIcon } from "../components/TranslationEngineIcon";
import { ExpressiveServiceIcon } from "../components/ExpressiveServiceIcon";
import { Choice, Group, MicField, Nav, Segmented, Slide, Toggle, Unfold } from "../components/app/ui";
import { Home } from "../components/app/Home";
import { HistoryScreen } from "../components/app/History";
import { ShortcutField } from "../components/ShortcutField";
import { QuickPanel } from "./QuickPanelWindow";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { useStrings } from "../lib/i18n";
import { MORPH_EXIT, MORPH_SNAP, MORPH_SURFACE, morphTransition } from "../lib/motion";
import { PROVIDERS, providerName as catalogProviderName, useCatalog } from "../lib/providers";
import { ALL_LANGUAGES, ALL_SERVICES, getLanguageMeta } from "../lib/languages";
import { accessibleAccent, hexToRgb, iconColorOf, resolveIsLight, rgbToHex } from "../lib/themes";
import {
  checkForUpdates,
  getAppVersion,
  getHotkeyErrors,
  getLaunchAtLogin,
  getSystemReduceMotion,
  installUpdate,
  onEvent,
  openExternalUrl,
  parseGlossary,
  setLaunchAtLogin,
} from "../lib/tauri";
import { clearPopupHabits } from "../lib/popup/storage";
import type {
  AIProvider,
  AppearanceMode,
  BuiltInExtensionID,
  ExternalExtension,
  HistoryItem,
  MenuItem,
  TranslationEngine,
  TranslationLanguage,
  UpdateCheckResult,
  WritingAction,
} from "../types/rital";

const ALL_ENGINES: TranslationEngine[] = ["googleDirect", "myMemory", "libreTranslate", "aiModel"];
const ALL_BUILTIN_EXTS: { id: BuiltInExtensionID; ar: string; en: string }[] = [
  { id: "dictionary", ar: "القاموس الذكي", en: "Dictionary" },
  { id: "wikipedia", ar: "ويكيبيديا الفورية", en: "Wikipedia" },
  { id: "readAloud", ar: "القراءة الصوتية", en: "Read Aloud" },
  { id: "smartConverter", ar: "المحولات الذكية (ألوان/عملات/حساب)", en: "Smart Converters" },
  { id: "webSearch", ar: "البحث السريع على الويب", en: "Web Search" },
];

const CONTROL_DEBOUNCE_MS = 300;

function isValidHttpsUrl(raw: string): boolean {
  try {
    const parsed = new URL(raw.trim());
    return parsed.protocol === "https:" && Boolean(parsed.hostname);
  } catch {
    return false;
  }
}

function normalizeImportedExtension(raw: unknown): { valid?: ExternalExtension; rejectedName?: string } {
  if (!raw || typeof raw !== "object") return {};
  const obj = raw as Record<string, unknown>;
  const name = typeof obj.name === "string" ? obj.name.trim() : "";
  const endpoint = typeof obj.endpoint === "string" ? obj.endpoint.trim() : "";
  const kind = obj.kind === "jsonAPI" ? "jsonAPI" : "urlTemplate";
  if (!name || !endpoint) return { rejectedName: name || endpoint || "unknown" };
  if (!isValidHttpsUrl(endpoint)) {
    return { rejectedName: `${name} (${endpoint})` };
  }
  return {
    valid: {
      id: crypto.randomUUID(),
      name,
      subtitle: typeof obj.subtitle === "string" && obj.subtitle.trim() ? obj.subtitle.trim() : kind,
      symbolName: typeof obj.symbolName === "string" && obj.symbolName.trim() ? obj.symbolName.trim() : "puzzle",
      kind,
      endpoint,
      jsonResponsePath:
        typeof obj.jsonResponsePath === "string" && obj.jsonResponsePath.trim()
          ? obj.jsonResponsePath.trim()
          : null,
      isEnabled: typeof obj.isEnabled === "boolean" ? obj.isEnabled : true,
      showInDock: typeof obj.showInDock === "boolean" ? obj.showInDock : false,
    },
  };
}

/** Settings pages, numbered like Android's. -1 is the settings home. */
const AI = 0;
const TRANSLATION = 1;
const MENU = 2;
const LOOK = 3;
const SYSTEM = 4;
const MENU_LIMIT = 5;
const MENU_ITEMS: MenuItem[] = ["translate", "improve", "understand", "reply", "ask", "summarize", "fix"];
const ICON_COLORS = ["#21d4ed", "#3b82f5", "#0fba82", "#fa7317", "#8c5cf5"];
const NAMED_FREE_MODELS = [
  ["nvidia/nemotron-3.5-super-vl:free", "Nemotron Super", "nvidia"],
  ["upstage/solar-mini-4-5-free", "Solar Mini", "upstage"],
  ["nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free", "Nemotron Nano", "nvidia"],
];
const PROVIDER_IDS: AIProvider[] = PROVIDERS.map((p) => p.id);

type View =
  | { name: "home" }
  | { name: "work"; seed?: HistoryItem; key: number }
  | { name: "history" }
  | { name: "settings"; page: number };

const BackRow: React.FC<{ title: string; onBack: () => void; label: string }> = ({ title, onBack, label }) => (
  <div className="shrink-0 flex items-center gap-2 px-3.5 pt-3">
    <button type="button" aria-label={label} title={label} onClick={onBack} className="app-tap w-11 h-11 rounded-full flex items-center justify-center bg-[var(--surface-elevated)]">
      <ArrowRight size={20} className="ltr:rotate-180" />
    </button>
    <span className="text-[16px] font-bold">{title}</span>
  </div>
);

function hslToHex(h: number, s: number, l: number): string {
  const a = s * Math.min(l, 1 - l);
  const f = (n: number) => {
    const k = (n + h / 30) % 12;
    return Math.round(255 * (l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1))));
  };
  return rgbToHex({ r: f(0), g: f(8), b: f(4) });
}

function hueOf(hex: string): number {
  const { r, g, b } = hexToRgb(hex);
  const max = Math.max(r, g, b);
  const d = max - Math.min(r, g, b);
  if (!d) return 0;
  const h = max === r ? (g - b) / d : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return Math.round(((h * 60) + 360) % 360);
}

export const SettingsWindow: React.FC = () => {
  const { settings, latestSettings, updateSettings } = useSyncedSettings({
    getTitle: (s) => useStrings(s.uiLanguage).settingsTitle,
    onLoaded: async (loaded) => {
      const startup = await getLaunchAtLogin().catch(() => loaded.launchAtLogin);
      return { launchAtLogin: startup };
    },
  });

  const catalog = useCatalog();
  const prefersReduced = useReducedMotion();
  const [systemReduceMotion, setSystemReduceMotion] = useState(false);
  const reduced = Boolean(prefersReduced || systemReduceMotion);
  const [view, setView] = useState<View>({ name: "home" });
  const [open, setOpen] = useState("");
  /** Kept here so the home field survives a visit to settings or history. */
  const [homeText, setHomeText] = useState("");
  const toggleOpen = (key: string) => setOpen((cur) => (cur === key ? "" : key));
  // Debounced local drafts for URL, slider & color picker so rapid changes never drop keystrokes
  const [libreDraft, setLibreDraft] = useState(settings.libreTranslateUrl);
  const libreFocusedRef = useRef(false);
  const libreTimerRef = useRef<number | null>(null);

  useEffect(() => {
    if (!libreFocusedRef.current) setLibreDraft(settings.libreTranslateUrl);
  }, [settings.libreTranslateUrl]);

  useEffect(() => {
    return () => {
      if (libreTimerRef.current !== null) window.clearTimeout(libreTimerRef.current);
    };
  }, []);

  // Prompts & Extensions drafts
  const [newPromptTitle, setNewPromptTitle] = useState("");
  const [newPromptBody, setNewPromptBody] = useState("");
  const [newExtName, setNewExtName] = useState("");
  const [newExtEndpoint, setNewExtEndpoint] = useState("");
  const [newExtKind, setNewExtKind] = useState<"urlTemplate" | "jsonAPI">("urlTemplate");
  const [extError, setExtError] = useState<string | null>(null);
  const [importPreview, setImportPreview] = useState<{
    valid: ExternalExtension[];
    rejected: string[];
  } | null>(null);
  const [newTerm, setNewTerm] = useState("");
  const [newDef, setNewDef] = useState("");
  const [editingService, setEditingService] = useState<WritingAction | null>(null);
  const [editServiceTitle, setEditServiceTitle] = useState("");
  const [editServicePrompt, setEditServicePrompt] = useState("");
  const [updateResult, setUpdateResult] = useState<UpdateCheckResult | null>(null);
  const [checkingUpdate, setCheckingUpdate] = useState(false);
  const [installing, setInstalling] = useState(false);
  const [updateError, setUpdateError] = useState<string | null>(null);
  const [hotkeyErrors, setHotkeyErrors] = useState<string[]>([]);
  const [usageCleared, setUsageCleared] = useState(false);
  const [appVersion, setAppVersion] = useState("");

  const t = useStrings(settings.uiLanguage);
  const ar = settings.uiLanguage === "ar";
  const accentGrad = "var(--accent-primary)";
  const focusRing = "outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";
  const tr = (arabic: string, english: string) => (ar ? arabic : english);
  const speak = tr("تحدّث", "Speak");

  useEffect(() => {
    getAppVersion().then(setAppVersion).catch(() => {});
    getHotkeyErrors().then(setHotkeyErrors).catch(() => {});
    getSystemReduceMotion()
      .then((val) => setSystemReduceMotion(Boolean(val)))
      .catch(() => {});
    const subs = [
      // The full panel holds its own text, so opening the app returns to it as it was.
      onEvent<void>("rital://open-home", () => setView((v) => (v.name === "work" ? v : { name: "home" }))),
      onEvent<void>("rital://open-updates-tab", () => {
        setView({ name: "settings", page: SYSTEM });
      }),
      onEvent<void>("rital://open-providers", () => {
        setView({ name: "settings", page: AI });
      }),
      onEvent<string[]>("rital://hotkey-errors", (errs) => {
        setHotkeyErrors(Array.isArray(errs) ? errs : []);
      }),
    ];
    return () => {
      subs.forEach((p) => p.then((fn) => fn()));
    };
  }, []);

  // The app stays in the tray for days, so look on start and then once a day. Without a
  // connection (Windows often starts the app before Wi-Fi) it stays quiet and tries again soon.
  useEffect(() => {
    if (!settings.autoCheckUpdates) return;
    let timer = 0;
    let stopped = false;
    const look = async () => {
      let next = 24 * 60 * 60 * 1000;
      try {
        const res = await checkForUpdates();
        if (stopped) return;
        setUpdateResult(res);
      } catch {
        next = 15 * 60 * 1000;
      }
      if (!stopped) timer = window.setTimeout(look, next);
    };
    // A short wait, so the saved choice has loaded before anything is sent.
    timer = window.setTimeout(look, 5000);
    return () => {
      stopped = true;
      window.clearTimeout(timer);
    };
  }, [settings.autoCheckUpdates]);

  /** One update at a time, whichever button started it. */
  const startUpdate = async () => {
    if (installing || !updateResult) return;
    setUpdateError(null);
    if (!updateResult.downloadUrl) return void openExternalUrl(updateResult.htmlUrl);
    setInstalling(true);
    try {
      await installUpdate(updateResult.downloadUrl);
    } catch (err) {
      setUpdateError(
        ar
          ? `لم يكتمل التحديث. جرّب التنزيل من صفحة الإصدار. (${String(err)})`
          : `The update did not finish. Try the release page. (${String(err)})`
      );
    } finally {
      setInstalling(false);
    }
  };

  const triggerDownload = (filename: string, content: string) => {
    const blob = new Blob([content], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    a.click();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
  };

  const backLabel = tr("رجوع", "Back");
  const goHome = () => setView({ name: "home" });
  const openWork = (seed?: HistoryItem) => setView({ name: "work", seed, key: Date.now() });
  const openPage = (page: number) => {
    setOpen("");
    setView({ name: "settings", page });
  };
  const back = () => (view.name === "settings" && view.page >= 0 ? openPage(-1) : goHome());

  // Esc goes one screen up, unless something inside the screen used it first.
  const backRef = useRef(back);
  backRef.current = back;
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape" && !e.defaultPrevented) backRef.current();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  const pageTitles = [
    tr("الذكاء الاصطناعي", "AI"),
    tr("الترجمة", "Translation"),
    tr("القائمة والأدوات", "Menu and tools"),
    tr("الشكل والواجهة", "Look and interface"),
    tr("الأيقونة والنظام", "Icon and system"),
  ];
  const providerName = (id: AIProvider) =>
    id === "auto" ? tr("مجاني تلقائي", "Free automatic") : catalogProviderName(id, ar);
  const themeName = (mode: AppearanceMode) =>
    mode === "light" ? tr("فاتح", "Light") : mode === "dark" ? tr("غامق", "Dark") : tr("تلقائي", "System");
  const languageName = (id: TranslationLanguage) => {
    const meta = getLanguageMeta(id);
    return ar ? meta.ar : meta.en;
  };
  const languages = ALL_LANGUAGES.map((l) => l.id).filter((id) => id !== "auto");
  const menuLabels: Record<MenuItem, string> = {
    translate: tr("ترجمة", "Translate"),
    improve: tr("تحسين", "Improve"),
    understand: tr("شرح", "Understand"),
    reply: tr("رد", "Reply"),
    ask: tr("اسأل", "Ask"),
    summarize: tr("تلخيص", "Summarize"),
    fix: tr("تصحيح", "Fix"),
  };

  const renderHomeSettings = () => (
    <>
      <Group>
        <Toggle title={tr("ترجمة تلقائية", "Auto translate")} checked={settings.autoTranslate} onChange={(autoTranslate) => void updateSettings({ autoTranslate })} />
        <Toggle title={tr("الأيقونة العائمة", "Floating icon")} checked={settings.showFloatingBubble} onChange={(showFloatingBubble) => void updateSettings({ showFloatingBubble })} />
      </Group>
      <Group>
        <Nav title={pageTitles[TRANSLATION]} value={t.engines[settings.translationEngine]} onClick={() => openPage(TRANSLATION)} />
        <Nav title={pageTitles[AI]} value={providerName(settings.selectedProvider)} onClick={() => openPage(AI)} />
        <Nav title={pageTitles[MENU]} onClick={() => openPage(MENU)} />
        <Nav title={pageTitles[LOOK]} value={themeName(settings.appearanceMode)} onClick={() => openPage(LOOK)} />
        <Nav title={pageTitles[SYSTEM]} onClick={() => openPage(SYSTEM)} />
      </Group>
    </>
  );

  const renderTranslation = () => (
    <>
      <Group caption={tr("تنتقل الترجمة التلقائية بين هاتين اللغتين", "Auto translate switches between these")}>
        <Unfold title={tr("لغتي", "My language")} selected={settings.myLanguage} options={languages} open={open === "my"} label={languageName} onToggle={() => toggleOpen("my")} onPick={(myLanguage) => { setOpen(""); void updateSettings({ myLanguage }); }} />
        <Unfold title={tr("اللغة الثانية", "Other language")} selected={settings.otherLanguage} options={languages} open={open === "other"} label={languageName} onToggle={() => toggleOpen("other")} onPick={(otherLanguage) => { setOpen(""); void updateSettings({ otherLanguage }); }} />
      </Group>
      <Group>
        <Unfold
          title={tr("المحرك", "Engine")}
          selected={settings.translationEngine}
          options={ALL_ENGINES}
          open={open === "engine"}
          label={(e) => t.engines[e]}
          onToggle={() => toggleOpen("engine")}
          onPick={(engine) => {
            setOpen("");
            void updateSettings({
              translationEngine: engine,
              enabledTranslationEngines: [...new Set([...settings.enabledTranslationEngines, engine])],
            });
          }}
        />
      </Group>
      <div className="app-card rounded-[18px] px-4 py-3 flex items-center justify-between text-[13px]">
        <span>{t.common.defaultTarget}</span>
        <select
          aria-label={t.common.defaultTarget}
          value={settings.defaultTranslateTarget}
          onChange={(e) => void updateSettings({ defaultTranslateTarget: e.target.value as TranslationLanguage })}
          className={`app-field px-3 py-1.5 text-xs bg-[var(--surface-card)] text-[var(--text-primary)] ${focusRing}`}
        >
          {ALL_LANGUAGES.map((l) => (
            <option key={l.id} value={l.id}>
              {l.flag} {ar ? l.ar : l.en}
            </option>
          ))}
        </select>
      </div>
            <div className="obsidian-card p-3 rounded-2xl space-y-2">
              <div className="text-xs font-semibold">
                {ar ? "محركات الترجمة السريعة" : "Translation Engines"}
              </div>
              {ALL_ENGINES.map((eng) => {
                const enabled = settings.enabledTranslationEngines.includes(eng);
                const isDef = settings.translationEngine === eng;
                return (
                  <div key={eng} className="obsidian-card p-2.5 rounded-xl flex items-center justify-between gap-2">
                    <div className="flex items-center gap-2">
                      <TranslationEngineIcon engine={eng} size={22} />
                      <span className="text-xs font-medium">{t.engines[eng]}</span>
                    </div>
                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        disabled={!enabled}
                        onClick={() => void updateSettings({ translationEngine: eng })}
                        className={`px-2.5 py-1 rounded-lg text-[11px] cursor-pointer border disabled:opacity-40 transition-colors duration-150 ${focusRing} ${
                          isDef
                            ? "border-[var(--accent-text)] bg-[var(--control-bg-active)] font-semibold"
                            : "border-[var(--control-border)] bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)]"
                        }`}
                      >
                        {isDef ? t.common.active : ar ? "افتراضي" : "Default"}
                      </button>
                      <input
                        type="checkbox"
                        aria-label={t.engines[eng]}
                        checked={enabled}
                        onChange={(e) => {
                          const next = e.target.checked
                            ? [...settings.enabledTranslationEngines, eng]
                            : settings.enabledTranslationEngines.filter((x) => x !== eng);
                          if (next.length === 0) return;
                          void updateSettings({
                            enabledTranslationEngines: next,
                            translationEngine: next.includes(settings.translationEngine)
                              ? settings.translationEngine
                              : next[0],
                          });
                        }}
                        className={`accent-[var(--accent-primary)] w-4 h-4 rounded ${focusRing}`}
                      />
                    </div>
                  </div>
                );
              })}

              <div className="pt-2 space-y-1">
                <label className="text-[11px] text-[var(--text-muted)]">
                  {ar ? "رابط خادم LibreTranslate" : "LibreTranslate URL"}
                </label>
                <input
                  dir="ltr"
                  aria-label={ar ? "رابط خادم LibreTranslate" : "LibreTranslate URL"}
                  value={libreDraft}
                  onFocus={() => {
                    libreFocusedRef.current = true;
                  }}
                  onChange={(e) => {
                    const val = e.target.value;
                    setLibreDraft(val);
                    if (libreTimerRef.current !== null) window.clearTimeout(libreTimerRef.current);
                    libreTimerRef.current = window.setTimeout(() => {
                      libreTimerRef.current = null;
                      void updateSettings({ libreTranslateUrl: val });
                    }, CONTROL_DEBOUNCE_MS);
                  }}
                  onBlur={() => {
                    libreFocusedRef.current = false;
                    if (libreTimerRef.current !== null) {
                      window.clearTimeout(libreTimerRef.current);
                      libreTimerRef.current = null;
                    }
                    if (libreDraft !== latestSettings().libreTranslateUrl) {
                      void updateSettings({ libreTranslateUrl: libreDraft });
                    }
                  }}
                  className={`w-full obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent ${focusRing}`}
                />
              </div>
            </div>
            <div className="obsidian-card p-3 rounded-2xl space-y-2">
              <div className="flex items-center justify-between">
                <div className="text-xs font-semibold">
                  {ar ? "القاموس المخصّص" : "Custom Glossary"}
                </div>
                <div className="flex items-center gap-2">
                  <label className="px-2.5 py-1 rounded-lg obsidian-card text-[11px] cursor-pointer focus-within:ring-2 focus-within:ring-[var(--accent-primary)]">
                    {t.common.importGlossary}
                    <input
                      type="file"
                      accept=".csv,.json"
                      className="sr-only"
                      onChange={async (e) => {
                        const file = e.target.files?.[0];
                        e.target.value = "";
                        if (!file) return;
                        const text = await file.text();
                        const entries = await parseGlossary(text).catch(() => []);
                        if (entries.length > 0) {
                          void updateSettings({
                            customGlossaries: [...latestSettings().customGlossaries, ...entries],
                          });
                        }
                      }}
                    />
                  </label>
                  <button
                    type="button"
                    onClick={() =>
                      triggerDownload(
                        "ritalai-glossary.json",
                        JSON.stringify(settings.customGlossaries, null, 2)
                      )
                    }
                    className={`px-2.5 py-1 rounded-lg obsidian-card text-[11px] cursor-pointer ${focusRing}`}
                  >
                    {t.common.exportGlossary}
                  </button>
                </div>
              </div>
              <div className="flex gap-2">
                <MicField value={newTerm} onChange={setNewTerm} hint={ar ? "المصطلح..." : "Term..."} speakLabel={speak} className="w-1/3" />
                <MicField value={newDef} onChange={setNewDef} hint={ar ? "المعنى / التعريف..." : "Definition..."} speakLabel={speak} className="flex-1" />
                <button
                  type="button"
                  onClick={() => {
                    if (!newTerm.trim() || !newDef.trim()) return;
                    void updateSettings({
                      customGlossaries: [
                        ...settings.customGlossaries,
                        { id: crypto.randomUUID(), term: newTerm.trim(), definition: newDef.trim() },
                      ],
                    });
                    setNewTerm("");
                    setNewDef("");
                  }}
                  className={`px-3 rounded-xl text-xs font-semibold border border-[var(--control-border)] cursor-pointer ${focusRing}`}
                  style={{ background: accentGrad, color: "var(--accent-on-primary)" }}
                >
                  {t.common.add}
                </button>
              </div>
              <div className="space-y-1.5">
                {settings.customGlossaries.map((g) => (
                  <div key={g.id} className="obsidian-card px-3 py-1.5 rounded-xl flex items-center justify-between text-xs">
                    <span>
                      <strong>{g.term}:</strong> {g.definition}
                    </span>
                    <button
                      type="button"
                      aria-label={`${t.common.delete} ${g.term}`}
                      onClick={() =>
                        void updateSettings({
                          customGlossaries: settings.customGlossaries.filter((x) => x.id !== g.id),
                        })
                      }
                      className={`bg-transparent border-0 cursor-pointer rounded ${focusRing}`}
                      style={{ color: "var(--status-danger)" }}
                    >
                      <Trash2 size={12} />
                    </button>
                  </div>
                ))}
              </div>
            </div>
    </>
  );

  const renderAi = () => {
    const listed = (catalog.auto ?? []).map((e) => e.model);
    return (
      <>
        <Group>
          <Unfold
            title={tr("المزود", "Provider")}
            selected={settings.selectedProvider}
            options={PROVIDER_IDS}
            open={open === "provider"}
            label={providerName}
            onToggle={() => toggleOpen("provider")}
            onPick={(selectedProvider) => {
              setOpen("");
              void updateSettings({ selectedProvider, activeSavedModelId: null });
            }}
          />
        </Group>
        {settings.selectedProvider === "auto" && (
          <Group caption={tr("الموديل المجاني (دون مفتاح أو تسجيل)", "Free model (no key, no account)")}>
            <Choice title={tr("تلقائي", "Automatic")} note={tr("ينتقل تلقائيًا إلى غيره عند تعطّل أحدها", "Switches by itself when one fails")} selected={!settings.freeModel} onClick={() => void updateSettings({ freeModel: "" })} />
            {NAMED_FREE_MODELS.filter(([id]) => listed.includes(id)).map(([id, name, vendor]) => (
              <Choice key={id} title={name} note={id === listed[0] ? `${vendor} · ${tr("الافتراضي", "default")}` : vendor} selected={settings.freeModel === id} onClick={() => void updateSettings({ freeModel: id })} />
            ))}
          </Group>
        )}
        <ProvidersTab
          settings={settings}
          latestSettings={latestSettings}
          updateSettings={updateSettings}
          catalog={catalog}
          accent={accentGrad}
          reducedMotion={reduced}
        />
      </>
    );
  };

  const renderMenu = () => (
    <>
      <Group caption={tr(`بحد أقصى ${MENU_LIMIT} (مختار ${settings.menuItems.length}). الباقي تحت "المزيد".`, `Up to ${MENU_LIMIT} (${settings.menuItems.length} picked). The rest is under "More".`)}>
        {MENU_ITEMS.map((item) => (
          <Toggle
            key={item}
            title={menuLabels[item]}
            checked={settings.menuItems.includes(item)}
            onChange={(on) => {
              const next = on ? [...new Set([...settings.menuItems, item])] : settings.menuItems.filter((x) => x !== item);
              if (next.length <= MENU_LIMIT) void updateSettings({ menuItems: next });
            }}
          />
        ))}
      </Group>
            <div className="obsidian-card p-3 rounded-2xl space-y-2">
              <div className="text-xs font-semibold">
                {ar ? "تخصيص الخدمات وترتيبها" : "Customize & Reorder Services"}
              </div>
              {(settings.serviceOrder?.length ? settings.serviceOrder.filter((a) => ALL_SERVICES.includes(a)) : ALL_SERVICES).map((action, idx, arr) => {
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
                          aria-label={`${t.common.moveUp}: ${displayName}`}
                          onClick={() => {
                            const next = [...arr];
                            [next[idx - 1], next[idx]] = [next[idx], next[idx - 1]];
                            void updateSettings({ serviceOrder: next });
                          }}
                          className={`w-6 h-6 rounded obsidian-card flex items-center justify-center cursor-pointer disabled:opacity-30 ${focusRing}`}
                        >
                          <ChevronUp size={12} />
                        </button>
                        <button
                          type="button"
                          disabled={idx === arr.length - 1}
                          aria-label={`${t.common.moveDown}: ${displayName}`}
                          onClick={() => {
                            const next = [...arr];
                            [next[idx + 1], next[idx]] = [next[idx], next[idx + 1]];
                            void updateSettings({ serviceOrder: next });
                          }}
                          className={`w-6 h-6 rounded obsidian-card flex items-center justify-center cursor-pointer disabled:opacity-30 ${focusRing}`}
                        >
                          <ChevronDown size={12} />
                        </button>
                        <button
                          type="button"
                          aria-label={`${t.common.edit}: ${displayName}`}
                          onClick={() => {
                            if (isEditing) {
                              setEditingService(null);
                            } else {
                              setEditingService(action);
                              setEditServiceTitle(settings.customServiceTitles?.[action] ?? "");
                              setEditServicePrompt(settings.customServicePrompts?.[action] ?? "");
                            }
                          }}
                          className={`w-6 h-6 rounded obsidian-card flex items-center justify-center cursor-pointer ${focusRing}`}
                        >
                          <Edit3 size={11} />
                        </button>
                        <input
                          type="checkbox"
                          aria-label={displayName}
                          checked={!disabled}
                          onChange={(e) => {
                            const cur = settings.disabledServices ?? [];
                            if (!e.target.checked && arr.length - cur.length <= 1) return;
                            const next = e.target.checked
                              ? cur.filter((x) => x !== action)
                              : [...cur, action];
                            void updateSettings({ disabledServices: next });
                          }}
                          className={`accent-[var(--accent-primary)] w-4 h-4 rounded ${focusRing}`}
                        />
                      </div>
                    </div>

                    <AnimatePresence initial={false}>
                      {isEditing && (
                        <motion.div
                          key={`service-edit-${action}`}
                          initial={reduced ? { opacity: 0 } : { opacity: 0, y: -6 }}
                          animate={{ opacity: 1, y: 0 }}
                          exit={
                            reduced
                              ? { opacity: 0, transition: morphTransition(MORPH_EXIT, true) }
                              : { opacity: 0, y: -6, transition: morphTransition(MORPH_EXIT, false) }
                          }
                          transition={morphTransition(MORPH_SNAP, reduced)}
                          className="space-y-1.5 pt-1 border-t border-[var(--surface-border)]"
                        >
                          <MicField value={editServiceTitle} onChange={setEditServiceTitle} hint={ar ? "اسم مخصص للخدمة..." : "Custom title..."} speakLabel={speak} />
                          <MicField value={editServicePrompt} onChange={setEditServicePrompt} hint={ar ? "تعليمات مخصصة..." : "Custom instruction..."} speakLabel={speak} />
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
                                void updateSettings({ customServiceTitles: titles, customServicePrompts: prompts });
                                setEditingService(null);
                              }}
                              className={`px-3 py-1 rounded-lg bg-emerald-500/20 text-xs font-semibold cursor-pointer border-0 ${focusRing}`}
                              style={{ color: "var(--status-success)" }}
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
                                void updateSettings({ customServiceTitles: titles, customServicePrompts: prompts });
                                setEditingService(null);
                              }}
                              className={`px-3 py-1 rounded-lg obsidian-card text-xs cursor-pointer ${focusRing}`}
                            >
                              {ar ? "الافتراضي" : "Reset"}
                            </button>
                          </div>
                        </motion.div>
                      )}
                    </AnimatePresence>
                  </div>
                );
              })}
              <div className="flex items-center justify-between gap-2 pt-2 border-t border-[var(--surface-border)]">
                <span className="text-[11px] text-[var(--text-muted)]">{t.common.useCountsHint}</span>
                <button
                  type="button"
                  onClick={() => {
                    clearPopupHabits();
                    setUsageCleared(true);
                    setTimeout(() => setUsageCleared(false), 1800);
                  }}
                  className={`px-3 py-1 rounded-lg obsidian-card text-[11px] whitespace-nowrap cursor-pointer ${focusRing}`}
                >
                  {usageCleared ? t.common.useCountsCleared : t.common.clearUseCounts}
                </button>
              </div>
            </div>

            <div className="obsidian-card p-3 rounded-2xl space-y-2">
              <MicField value={newPromptTitle} onChange={setNewPromptTitle} hint={ar ? "عنوان الأمر المخصّص..." : "Prompt title..."} speakLabel={speak} />
              <MicField value={newPromptBody} onChange={setNewPromptBody} hint={ar ? "التعليمات المرسلة للذكاء الاصطناعي..." : "Instruction..."} speakLabel={speak} multiline />
              <button
                type="button"
                onClick={() => {
                  if (!newPromptTitle.trim() || !newPromptBody.trim()) return;
                  void updateSettings({
                    customPrompts: [
                      ...settings.customPrompts,
                      { id: crypto.randomUUID(), title: newPromptTitle.trim(), instruction: newPromptBody.trim() },
                    ],
                  });
                  setNewPromptTitle("");
                  setNewPromptBody("");
                }}
                className={`px-4 py-1.5 rounded-xl text-xs font-semibold border border-[var(--control-border)] cursor-pointer flex items-center gap-1.5 ${focusRing}`}
                style={{ background: accentGrad, color: "var(--accent-on-primary)" }}
              >
                <Plus size={14} />
                {t.common.add}
              </button>
            </div>

            <div className="space-y-2">
              {settings.customPrompts.map((cp) => (
                <div key={cp.id} className="obsidian-card p-3.5 rounded-xl flex items-start justify-between gap-2">
                  <div>
                    <div className="text-xs font-semibold">{cp.title}</div>
                    <div className="text-[11px] text-[var(--text-muted)] mt-1">{cp.instruction}</div>
                  </div>
                  <button
                    type="button"
                    aria-label={`${t.common.delete} ${cp.title}`}
                    onClick={() =>
                      void updateSettings({ customPrompts: settings.customPrompts.filter((x) => x.id !== cp.id) })
                    }
                    className={`w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer shrink-0 ${focusRing}`}
                    style={{ color: "var(--status-danger)" }}
                  >
                    <Trash2 size={13} />
                  </button>
                </div>
              ))}
            </div>
            <div className="obsidian-card p-3 rounded-2xl space-y-2">
              <div className="text-xs font-semibold">
                {ar ? "الأدوات المدمجة" : "Built-in Tools"}
              </div>
              {ALL_BUILTIN_EXTS.map((b) => {
                const on = settings.enabledBuiltInExtensions.includes(b.id);
                return (
                  <label key={b.id} className="flex items-center justify-between text-xs py-1 cursor-pointer">
                    <span>{ar ? b.ar : b.en}</span>
                    <input
                      type="checkbox"
                      checked={on}
                      onChange={(e) =>
                        void updateSettings({
                          enabledBuiltInExtensions: e.target.checked
                            ? [...settings.enabledBuiltInExtensions, b.id]
                            : settings.enabledBuiltInExtensions.filter((x) => x !== b.id),
                        })
                      }
                      className={`accent-[var(--accent-primary)] w-4 h-4 rounded ${focusRing}`}
                    />
                  </label>
                );
              })}
            </div>

            <div className="obsidian-card p-3 rounded-2xl space-y-2">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="text-xs font-semibold">
                  {ar ? "الإضافات الخارجية (.auraext)" : "External Extensions (.auraext)"}
                </div>
                <div className="flex items-center gap-2">
                  <label className="px-2.5 py-1 rounded-lg obsidian-card text-[11px] cursor-pointer focus-within:ring-2 focus-within:ring-[var(--accent-primary)]">
                    {t.common.importExtensions}
                    <input
                      type="file"
                      accept=".auraext,.json"
                      className="sr-only"
                      onChange={async (e) => {
                        const file = e.target.files?.[0];
                        e.target.value = "";
                        if (!file) return;
                        setExtError(null);
                        try {
                          const raw = JSON.parse(await file.text());
                          const items = Array.isArray(raw) ? raw : [raw];
                          const valid: ExternalExtension[] = [];
                          const rejected: string[] = [];
                          for (const item of items) {
                            const norm = normalizeImportedExtension(item);
                            if (norm.valid) valid.push(norm.valid);
                            else if (norm.rejectedName) rejected.push(norm.rejectedName);
                          }
                          if (valid.length === 0 && rejected.length === 0) {
                            setExtError(t.common.noValidExtensionsFound);
                            setImportPreview(null);
                          } else {
                            setImportPreview({ valid, rejected });
                          }
                        } catch {
                          setExtError(t.common.noValidExtensionsFound);
                          setImportPreview(null);
                        }
                      }}
                    />
                  </label>
                  <button
                    type="button"
                    onClick={() =>
                      triggerDownload(
                        "ritalai-extensions.auraext",
                        JSON.stringify(settings.externalExtensions, null, 2)
                      )
                    }
                    className={`px-2.5 py-1 rounded-lg obsidian-card text-[11px] cursor-pointer ${focusRing}`}
                  >
                    {t.common.exportExtensions}
                  </button>
                </div>
              </div>

              <AnimatePresence initial={false}>
                {importPreview && (
                  <motion.div
                    key="ext-import-preview"
                    initial={reduced ? { opacity: 0 } : { opacity: 0, y: -6 }}
                    animate={{ opacity: 1, y: 0 }}
                    exit={
                      reduced
                        ? { opacity: 0, transition: morphTransition(MORPH_EXIT, true) }
                        : { opacity: 0, y: -6, transition: morphTransition(MORPH_EXIT, false) }
                    }
                    transition={morphTransition(MORPH_SNAP, reduced)}
                    className="obsidian-card p-2.5 rounded-xl space-y-2 border border-[var(--accent-text)]"
                  >
                    <div className="text-xs font-semibold">{t.common.importPreviewTitle}</div>
                    {importPreview.valid.length > 0 ? (
                      <div className="space-y-1">
                        {importPreview.valid.map((item) => (
                          <div key={item.id} className="text-[11px] flex items-center justify-between gap-2">
                            <span className="font-medium">{item.name}</span>
                            <span className="font-mono text-[var(--text-muted)] truncate" dir="ltr">
                              {item.endpoint}
                            </span>
                          </div>
                        ))}
                      </div>
                    ) : (
                      <div className="text-[11px]" style={{ color: "var(--status-warning)" }}>
                        {t.common.noValidExtensionsFound}
                      </div>
                    )}
                    {importPreview.rejected.length > 0 && (
                      <div className="text-[11px] space-y-0.5" style={{ color: "var(--status-danger)" }}>
                        <div>{t.common.rejectedEntries}</div>
                        {importPreview.rejected.map((name, idx) => (
                          <div key={idx} dir="ltr" className="font-mono truncate">
                            • {name}
                          </div>
                        ))}
                      </div>
                    )}
                    <div className="flex items-center gap-2 pt-1">
                      {importPreview.valid.length > 0 && (
                        <button
                          type="button"
                          onClick={() => {
                            void updateSettings({
                              externalExtensions: [...latestSettings().externalExtensions, ...importPreview.valid],
                            });
                            setImportPreview(null);
                          }}
                          className={`px-3 py-1 rounded-lg text-xs font-semibold border border-[var(--control-border)] cursor-pointer ${focusRing}`}
                          style={{ background: accentGrad, color: "var(--accent-on-primary)" }}
                        >
                          {t.common.confirmImport} ({importPreview.valid.length})
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={() => setImportPreview(null)}
                        className={`px-3 py-1 rounded-lg obsidian-card text-xs cursor-pointer ${focusRing}`}
                      >
                        {t.common.cancel}
                      </button>
                    </div>
                  </motion.div>
                )}
              </AnimatePresence>

              {settings.externalExtensions.map((ext) => (
                <div key={ext.id} className="obsidian-card p-2.5 rounded-xl flex items-center justify-between gap-2">
                  <div className="min-w-0">
                    <div className="text-xs font-semibold">{ext.name}</div>
                    <div className="text-[11px] text-[var(--text-muted)] truncate" dir="ltr">
                      {ext.endpoint}
                    </div>
                  </div>
                  <div className="flex items-center gap-2">
                    <input
                      type="checkbox"
                      aria-label={ext.name}
                      checked={ext.isEnabled}
                      onChange={(e) =>
                        void updateSettings({
                          externalExtensions: settings.externalExtensions.map((x) =>
                            x.id === ext.id ? { ...x, isEnabled: e.target.checked } : x
                          ),
                        })
                      }
                      className={`accent-[var(--accent-primary)] w-4 h-4 rounded ${focusRing}`}
                    />
                    <button
                      type="button"
                      aria-label={`${t.common.delete} ${ext.name}`}
                      onClick={() =>
                        void updateSettings({
                          externalExtensions: settings.externalExtensions.filter((x) => x.id !== ext.id),
                        })
                      }
                      className={`w-7 h-7 rounded-lg obsidian-card flex items-center justify-center cursor-pointer ${focusRing}`}
                      style={{ color: "var(--status-danger)" }}
                    >
                      <Trash2 size={12} />
                    </button>
                  </div>
                </div>
              ))}

              <div className="grid grid-cols-1 sm:grid-cols-3 gap-2 pt-2 border-t border-[var(--surface-border)]">
                <MicField value={newExtName} onChange={setNewExtName} hint={ar ? "اسم الإضافة..." : "Extension name..."} speakLabel={speak} />
                <input
                  dir="ltr"
                  value={newExtEndpoint}
                  onChange={(e) => {
                    setExtError(null);
                    setNewExtEndpoint(e.target.value);
                  }}
                  placeholder="https://example.com?q={text}"
                  aria-label="https://example.com?q={text}"
                  className={`obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent ${focusRing}`}
                />
                <div className="flex gap-1.5">
                  <select
                    aria-label={ar ? "نوع الإضافة" : "Extension kind"}
                    value={newExtKind}
                    onChange={(e) => setNewExtKind(e.target.value as "urlTemplate" | "jsonAPI")}
                    className={`obsidian-card rounded-xl px-2 py-1.5 text-xs bg-[var(--surface-bg)] text-[var(--text-primary)] ${focusRing}`}
                  >
                    <option value="urlTemplate">{ar ? "رابط ويب" : "URL"}</option>
                    <option value="jsonAPI">JSON API</option>
                  </select>
                  <button
                    type="button"
                    onClick={() => {
                      const name = newExtName.trim();
                      const endpoint = newExtEndpoint.trim();
                      if (!name || !endpoint) return;
                      if (!isValidHttpsUrl(endpoint)) {
                        setExtError(t.common.invalidHttpsUrl);
                        return;
                      }
                      setExtError(null);
                      void updateSettings({
                        externalExtensions: [
                          ...settings.externalExtensions,
                          {
                            id: crypto.randomUUID(),
                            name,
                            subtitle: newExtKind,
                            symbolName: "puzzle",
                            kind: newExtKind,
                            endpoint,
                            isEnabled: true,
                            showInDock: false,
                          },
                        ],
                      });
                      setNewExtName("");
                      setNewExtEndpoint("");
                    }}
                    className={`px-3 rounded-xl text-xs font-semibold border border-[var(--control-border)] cursor-pointer ${focusRing}`}
                    style={{ background: accentGrad, color: "var(--accent-on-primary)" }}
                  >
                    {t.common.add}
                  </button>
                </div>
              </div>
              {extError && (
                <div role="alert" className="text-[11px]" style={{ color: "var(--status-danger)" }}>
                  {extError}
                </div>
              )}
            </div>
    </>
  );

  const renderLook = () => {
    const current = rgbToHex(iconColorOf(settings));
    const currentHex = (settings.iconColor || current).toLowerCase();
    const custom = !ICON_COLORS.includes(currentHex);
    const isDark = !resolveIsLight(settings);
    const mark = (color: string) => <RitalLogo size={40} bare accentColor={color} />;
    const swatch = (label: string, selected: boolean, background: string, onClick: () => void) => (
      <button
        key={label}
        type="button"
        aria-label={label}
        aria-pressed={selected}
        onClick={onClick}
        className={`w-[34px] h-[34px] rounded-full border-2 p-[3px] bg-transparent cursor-pointer ${focusRing}`}
        style={{ borderColor: selected ? "var(--text-primary)" : "transparent" }}
      >
        <span className="block w-full h-full rounded-full" style={{ background }} />
      </button>
    );
    return (
      <>
        <Group caption={tr("لون الأيقونة", "Icon color")}>
          <div className="flex justify-center gap-6 pt-3.5">
            <div className="flex flex-col items-center gap-1">
              <span className="w-[52px] h-[52px] rounded-full flex items-center justify-center bg-[var(--menu-bg)] border-[1.5px]" style={{ borderColor: current }}>
                {mark(accessibleAccent(iconColorOf(settings), isDark, hexToRgb(isDark ? "#15171C" : "#FFFFFF")))}
              </span>
              <span className="text-[10px] text-[var(--text-muted)]">{tr("العائمة", "Floating")}</span>
            </div>
            <div className="flex flex-col items-center gap-1">
              <span className="w-[52px] h-[52px] rounded-[14px] flex items-center justify-center bg-black">{mark("#22D3EE")}</span>
              <span className="text-[10px] text-[var(--text-muted)]">{tr("التطبيق", "App")}</span>
            </div>
          </div>
          <div className="flex justify-center gap-3.5 p-3">
            {ICON_COLORS.map((c) => swatch(c, currentHex === c, c, () => void updateSettings({ iconColor: c })))}
            {swatch(tr("لون مخصص", "Custom color"), custom, "conic-gradient(red, yellow, lime, cyan, blue, magenta, red)", () => void updateSettings({ iconColor: hslToHex(188, 0.8, 0.55) }))}
          </div>
          {custom && (
            <div className="px-4 pb-3">
              <input
                type="range"
                min={0}
                max={359}
                aria-label={tr("اختيار اللون", "Pick the color")}
                value={hueOf(currentHex)}
                onChange={(e) => void updateSettings({ iconColor: hslToHex(Number(e.target.value), 0.8, 0.55) })}
                className="hue-slider w-full"
              />
            </div>
          )}
        </Group>
        <Group caption={tr("المظهر", "Appearance")}>
          <Segmented<AppearanceMode> options={["system", "dark", "light"]} selected={settings.appearanceMode} label={themeName} onPick={(appearanceMode) => void updateSettings({ appearanceMode })} />
          <Slide title={tr("الحجم", "Size")} min={80} max={120} step={5} value={Math.round(settings.radialPopupScale * 100)} label={(v) => `${v}%`} onChange={(v) => void updateSettings({ radialPopupScale: v / 100 })} />
          <Slide title={tr("الحركة", "Motion")} min={0.5} max={1.5} step={0.1} value={settings.motionSeconds} label={(v) => `${v.toFixed(1)}${tr("ث", "s")}`} onChange={(motionSeconds) => void updateSettings({ motionSeconds })} />
          <Slide title={tr("الشفافية", "Opacity")} min={50} max={100} step={5} value={Math.round(settings.opacity * 100)} label={(v) => `${v}%`} onChange={(v) => void updateSettings({ opacity: v / 100 })} />
        </Group>
        <Group caption={tr("الأيقونة العائمة", "Floating icon")}>
          <Toggle title={tr("إخفاء نصف الأيقونة عند الخمول", "Hide half of the icon when idle")} checked={settings.hideBubbleWhenIdle} onChange={(hideBubbleWhenIdle) => void updateSettings({ hideBubbleWhenIdle })} />
        </Group>
        <Group caption={t.common.uiLanguage}>
          <Segmented<"ar" | "en"> options={["ar", "en"]} selected={settings.uiLanguage} label={(l) => (l === "ar" ? "العربية" : "English")} onPick={(uiLanguage) => void updateSettings({ uiLanguage })} />
        </Group>
      </>
    );
  };

  const renderSystem = () => (
    <>
      <Group>
        <Toggle title={tr("الأيقونة العائمة", "Floating icon")} checked={settings.showFloatingBubble} onChange={(showFloatingBubble) => void updateSettings({ showFloatingBubble })} />
        <Toggle title={t.common.autoPopupLabel} checked={settings.autoPopupOnTextSelection} onChange={(autoPopupOnTextSelection) => void updateSettings({ autoPopupOnTextSelection })} />
        <Toggle title={t.common.dragBubbleLabel} checked={settings.dragBubbleToSelectText} onChange={(dragBubbleToSelectText) => void updateSettings({ dragBubbleToSelectText })} />
      </Group>
      <Group caption={tr("مكان الأيقونة", "Icon side")}>
        <Segmented<"left" | "right"> options={["right", "left"]} selected={settings.bubbleEdge === "left" ? "left" : "right"} label={(e) => (e === "left" ? tr("يسار", "Left") : tr("يمين", "Right"))} onPick={(bubbleEdge) => void updateSettings({ bubbleEdge })} />
        <Slide title={tr("الموضع الرأسي", "Height")} min={12} max={88} step={1} value={Math.round(settings.bubbleVerticalRatio * 100)} label={(v) => `${v}%`} onChange={(v) => void updateSettings({ bubbleVerticalRatio: v / 100 })} />
      </Group>
      <div className="app-card rounded-[18px] p-3 space-y-2">
              <div className="grid grid-cols-2 gap-2 pt-2 border-t border-[var(--surface-border)]">
                <ShortcutField
                  label={tr("اختصار اللوحة السريعة", "Quick Panel Hotkey")}
                  value={settings.quickPanelHotkey}
                  ar={ar}
                  onChange={(quickPanelHotkey) => void updateSettings({ quickPanelHotkey })}
                />
                <ShortcutField
                  label={tr("اختصار القائمة", "Menu Hotkey")}
                  value={settings.radialHotkey}
                  ar={ar}
                  onChange={(radialHotkey) => void updateSettings({ radialHotkey })}
                />
                <ShortcutField
                  label={tr("اختصار قراءة نص من الشاشة (OCR)", "Screen Text (OCR) Hotkey")}
                  value={settings.ocrHotkey}
                  ar={ar}
                  onChange={(ocrHotkey) => void updateSettings({ ocrHotkey })}
                />
              </div>
              <p className="text-[11px] text-[var(--text-muted)]">
                {tr("اضغط على الاختصار ثم اضغط المفاتيح الجديدة. Backspace يوقفه.", "Click a shortcut, then press the new keys. Backspace turns it off.")}
              </p>
              {hotkeyErrors.length > 0 && (
                <div
                  role="alert"
                  className="rounded-lg px-2.5 py-1.5 bg-amber-500/12 border border-amber-500/30 text-[11px] space-y-0.5"
                  style={{ color: "var(--status-warning)" }}
                >
                  <div>{t.common.hotkeyConflict}</div>
                  {hotkeyErrors.map((err, i) => (
                    <div key={i} dir="ltr" className="font-mono break-words">{err}</div>
                  ))}
                </div>
              )}
      </div>
            {/* Startup & GitHub Auto-Updates */}
            <div className="obsidian-card p-3 rounded-2xl space-y-2">
              <div className="flex items-center gap-2 text-xs font-semibold">
                <Power size={14} style={{ color: "var(--status-success)" }} />
                <span>{ar ? "النظام والتحديثات التلقائية" : "Startup & Auto-Updates"}</span>
              </div>

              <label className="flex items-center justify-between text-xs cursor-pointer">
                <span>
                  {ar ? "التشغيل تلقائياً مع بدء Windows" : "Launch automatically on Windows startup"}
                </span>
                <input
                  type="checkbox"
                  checked={settings.launchAtLogin}
                  onChange={async (e) => {
                    const applied = await setLaunchAtLogin(e.target.checked).catch(() => e.target.checked);
                    void updateSettings({ launchAtLogin: applied });
                  }}
                  className={`accent-[var(--accent-primary)] w-4 h-4 rounded ${focusRing}`}
                />
              </label>

              <label className="flex items-center justify-between text-xs cursor-pointer">
                <span>
                  {ar
                    ? "التحقق التلقائي من تحديثات GitHub عند التشغيل"
                    : "Automatically check GitHub for updates on launch"}
                </span>
                <input
                  type="checkbox"
                  checked={settings.autoCheckUpdates}
                  onChange={(e) => void updateSettings({ autoCheckUpdates: e.target.checked })}
                  className={`accent-[var(--accent-primary)] w-4 h-4 rounded ${focusRing}`}
                />
              </label>

              <div className="flex items-center justify-between gap-2 pt-2 border-t border-[var(--surface-border)]">
                <span className="text-[11px] text-[var(--text-muted)]">
                  {ar ? `الإصدار الحالي: v${appVersion}` : `Current version: v${appVersion}`}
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
                  className={`px-3 py-1.5 rounded-xl obsidian-card text-xs font-semibold cursor-pointer ${focusRing}`}
                >
                  {checkingUpdate
                    ? ar
                      ? "جارٍ التحقق..."
                      : "Checking..."
                    : ar
                    ? "التحقق من التحديثات"
                    : "Check for Updates"}
                </button>
              </div>

              {updateError && (
                <div role="alert" className="text-[11px]" style={{ color: "var(--status-warning)" }}>
                  {updateError}
                </div>
              )}
              {updateResult && (
                <div className="obsidian-card p-2.5 rounded-xl space-y-2">
                  {updateResult.hasUpdate ? (
                    <>
                      <div className="text-xs font-bold" style={{ color: "var(--accent-text)" }}>
                        {ar
                          ? `تحديث جديد متاح: v${updateResult.latestVersion}`
                          : `Update available: v${updateResult.latestVersion}`}
                      </div>
                      <div className="flex gap-2">
                        {updateResult.downloadUrl && (
                          <button
                            type="button"
                            disabled={installing}
                            onClick={() => void startUpdate()}
                            className={`px-3 py-1.5 rounded-lg text-xs font-semibold border border-[var(--control-border)] cursor-pointer disabled:opacity-60 ${focusRing}`}
                            style={{ background: accentGrad, color: "var(--accent-on-primary)" }}
                          >
                            {installing
                              ? ar
                                ? "جارٍ التنزيل..."
                                : "Downloading..."
                              : ar
                              ? "تنزيل وتثبيت"
                              : "Download & Install"}
                          </button>
                        )}
                        <button
                          type="button"
                          onClick={() => void openExternalUrl(updateResult.htmlUrl)}
                          className={`px-3 py-1.5 rounded-lg obsidian-card text-xs cursor-pointer ${focusRing}`}
                        >
                          {ar ? "صفحة الإصدار" : "Release Page"}
                        </button>
                      </div>
                    </>
                  ) : (
                    <div className="text-xs" style={{ color: "var(--status-success)" }}>
                      {ar ? "أنت تستخدم أحدث إصدار ✓" : "You are up to date ✓"}
                    </div>
                  )}
                </div>
              )}
            </div>
    </>
  );

  const screen = () => {
    switch (view.name) {
      case "home":
        return (
          <Home
            settings={settings}
            update={updateResult}
            updating={installing}
            updateError={updateError}
            onUpdate={() => void startUpdate()}
            text={homeText}
            onText={setHomeText}
            onHistory={() => setView({ name: "history" })}
            onSettings={() => openPage(-1)}
            onEnableIcon={() => void updateSettings({ showFloatingBubble: true })}
            onFullPanel={(output) => openWork({ id: "", actionTitle: "", inputPreview: homeText, outputText: output, createdAt: "" })}
          />
        );
      case "work":
        return (
          <>
            <BackRow title={tr("القائمة الكاملة", "Full Panel")} onBack={goHome} label={backLabel} />
            <div className="flex-1 min-h-0">
              <QuickPanel key={view.key} embedded seed={view.seed} />
            </div>
          </>
        );
      case "history":
        return (
          <>
            <BackRow title={t.common.history} onBack={goHome} label={backLabel} />
            <HistoryScreen settings={settings} onPick={(item) => openWork(item)} />
          </>
        );
      case "settings": {
        const pages = [renderAi, renderTranslation, renderMenu, renderLook, renderSystem];
        return (
          <>
            {view.page < 0 && <BackRow title={t.common.settings} onBack={goHome} label={backLabel} />}
            {view.page >= 0 && <BackRow title={pageTitles[view.page]} onBack={() => openPage(-1)} label={backLabel} />}
            <div className="app-settings flex-1 min-h-0 overflow-y-auto px-3 py-3.5 space-y-3.5">
              {view.page < 0 ? renderHomeSettings() : pages[view.page]()}
            </div>
          </>
        );
      }
    }
  };

  const screenKey = view.name === "settings" ? `settings${view.page}` : view.name === "work" ? `work${view.key}` : view.name;

  return (
    <div className="w-screen h-screen overflow-hidden bg-[var(--surface-bg)]">
      <motion.div
        key={screenKey}
        initial={reduced ? false : { opacity: 0, x: ar ? -16 : 16 }}
        animate={{ opacity: 1, x: 0 }}
        transition={morphTransition(MORPH_SURFACE, reduced)}
        className="h-full mx-auto max-w-[520px] flex flex-col"
      >
        {screen()}
      </motion.div>
    </div>
  );
};
