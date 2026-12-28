import React, { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  Check,
  ChevronDown,
  ChevronUp,
  Cpu,
  Edit3,
  Keyboard,
  Palette,
  Plus,
  Power,
  Puzzle,
  Sparkles,
  Trash2,
} from "lucide-react";
import { ProvidersTab } from "../components/ProvidersTab";
import { RitalLogo } from "../components/RitalLogo";
import { TranslationEngineIcon } from "../components/TranslationEngineIcon";
import { ExpressiveServiceIcon } from "../components/ExpressiveServiceIcon";
import { useSyncedSettings } from "../hooks/useSyncedSettings";
import { useStrings } from "../lib/i18n";
import { MORPH_EXIT, MORPH_SNAP, MORPH_SURFACE, morphTransition } from "../lib/motion";
import { activeModelLabel, useCatalog } from "../lib/providers";
import { ALL_LANGUAGES, ALL_SERVICES } from "../lib/languages";
import { ACCENT_THEMES, contrastForeground, hexToRgb, resolveAccentColors, rgbToHex } from "../lib/themes";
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
  AppearanceMode,
  BuiltInExtensionID,
  ExternalExtension,
  GlassStyle,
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
  const [tab, setTab] = useState<number>(0);
  const [tabDirection, setTabDirection] = useState<1 | -1>(1);
  const tabButtonRefs = useRef<(HTMLButtonElement | null)[]>([]);

  const selectTab = (next: number, moveFocus = false) => {
    setTab((cur) => {
      if (next !== cur) setTabDirection(next > cur ? 1 : -1);
      return next;
    });
    if (moveFocus) {
      window.requestAnimationFrame(() => tabButtonRefs.current[next]?.focus());
    }
  };

  // Debounced local drafts for URL, slider & color picker so rapid changes never drop keystrokes
  const [libreDraft, setLibreDraft] = useState(settings.libreTranslateUrl);
  const libreFocusedRef = useRef(false);
  const libreTimerRef = useRef<number | null>(null);

  const [opacityDraft, setOpacityDraft] = useState(settings.bubbleIdleOpacity);
  const opacityTimerRef = useRef<number | null>(null);

  const [scaleDraft, setScaleDraft] = useState(settings.radialPopupScale);
  const scaleTimerRef = useRef<number | null>(null);

  const [colorDraft, setColorDraft] = useState(rgbToHex(settings.customAccentRgb));
  const colorTimerRef = useRef<number | null>(null);

  useEffect(() => {
    if (!libreFocusedRef.current) setLibreDraft(settings.libreTranslateUrl);
  }, [settings.libreTranslateUrl]);

  useEffect(() => {
    if (opacityTimerRef.current === null) setOpacityDraft(settings.bubbleIdleOpacity);
  }, [settings.bubbleIdleOpacity]);

  useEffect(() => {
    if (scaleTimerRef.current === null) setScaleDraft(settings.radialPopupScale);
  }, [settings.radialPopupScale]);

  useEffect(() => {
    if (colorTimerRef.current === null) setColorDraft(rgbToHex(settings.customAccentRgb));
  }, [settings.customAccentRgb]);

  useEffect(() => {
    return () => {
      if (libreTimerRef.current !== null) window.clearTimeout(libreTimerRef.current);
      if (opacityTimerRef.current !== null) window.clearTimeout(opacityTimerRef.current);
      if (colorTimerRef.current !== null) window.clearTimeout(colorTimerRef.current);
      if (scaleTimerRef.current !== null) window.clearTimeout(scaleTimerRef.current);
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
  const [appVersion, setAppVersion] = useState("1.3.1");

  const t = useStrings(settings.uiLanguage);
  const ar = settings.uiLanguage === "ar";
  const colors = resolveAccentColors(settings);
  const primaryHex = rgbToHex(colors.primary);
  const secondaryHex = rgbToHex(colors.secondary);
  const accentGrad = `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})`;
  const focusRing = "outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";

  useEffect(() => {
    getAppVersion().then(setAppVersion).catch(() => {});
    getHotkeyErrors().then(setHotkeyErrors).catch(() => {});
    getSystemReduceMotion()
      .then((val) => setSystemReduceMotion(Boolean(val)))
      .catch(() => {});
    const subs = [
      onEvent<void>("rital://open-updates-tab", () => {
        selectTab(1);
      }),
      onEvent<UpdateCheckResult>("rital://update-available", (res) => {
        setUpdateResult(res);
      }),
      onEvent<string[]>("rital://hotkey-errors", (errs) => {
        setHotkeyErrors(Array.isArray(errs) ? errs : []);
      }),
    ];
    return () => {
      subs.forEach((p) => p.then((fn) => fn()));
    };
  }, []);

  const navItems = [
    { idx: 0, label: t.tabs.providers, Icon: Cpu, bg: "from-indigo-500 to-cyan-500" },
    { idx: 1, label: t.tabs.shortcuts, Icon: Keyboard, bg: "from-sky-500 to-blue-600" },
    { idx: 2, label: t.tabs.prompts, Icon: Sparkles, bg: "from-violet-500 to-fuchsia-500" },
    { idx: 3, label: t.tabs.appearance, Icon: Palette, bg: "from-cyan-500 to-emerald-500" },
    { idx: 4, label: t.tabs.extensions, Icon: Puzzle, bg: "from-emerald-500 to-teal-500" },
  ];

  const triggerDownload = (filename: string, content: string) => {
    const blob = new Blob([content], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    a.click();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
  };

  return (
    <div className="obsidian-surface w-screen h-screen flex overflow-hidden">
      {/* Sidebar */}
      <aside className="w-[225px] shrink-0 border-e border-[var(--surface-border)] p-3 flex flex-col gap-5 bg-[var(--input-bg)]">
        <div className="flex items-center gap-2 px-1">
          <RitalLogo size={38} accentColor={primaryHex} />
          <div>
            <div className="font-bold text-base leading-tight">RitalAI</div>
            <div className="text-[11px] text-[var(--text-muted)]">
              {ar ? "ويندوز · إصدار سطح المكتب" : "Windows · Desktop"}
            </div>
          </div>
        </div>

        <nav
          role="tablist"
          aria-orientation="vertical"
          aria-label={t.common.settings}
          className="flex flex-col gap-1.5 flex-1"
          onKeyDown={(e) => {
            if (e.key === "ArrowDown") {
              e.preventDefault();
              selectTab((tab + 1) % navItems.length, true);
            } else if (e.key === "ArrowUp") {
              e.preventDefault();
              selectTab((tab - 1 + navItems.length) % navItems.length, true);
            } else if (e.key === "Home") {
              e.preventDefault();
              selectTab(0, true);
            } else if (e.key === "End") {
              e.preventDefault();
              selectTab(navItems.length - 1, true);
            }
          }}
        >
          {navItems.map(({ idx, label, Icon, bg }) => {
            const active = tab === idx;
            return (
              <button
                key={idx}
                ref={(el) => {
                  tabButtonRefs.current[idx] = el;
                }}
                id={`settings-tab-${idx}`}
                role="tab"
                tabIndex={active ? 0 : -1}
                aria-selected={active}
                aria-controls="settings-tabpanel"
                type="button"
                onClick={() => selectTab(idx)}
                className={`relative w-full px-3 py-1.5 rounded-xl flex items-center gap-2 text-xs font-medium cursor-pointer border border-transparent transition-colors duration-150 ${focusRing} ${
                  active
                    ? "bg-transparent text-[var(--text-primary)]"
                    : "bg-transparent text-[var(--text-secondary)] hover:bg-[var(--control-bg-hover)]"
                }`}
              >
                {active && (
                  <motion.span
                    layoutId="settings-active-tab"
                    aria-hidden="true"
                    className="pointer-events-none absolute inset-0 rounded-xl bg-[var(--control-bg-active)] border border-[var(--control-border-active)]"
                    transition={morphTransition(MORPH_SNAP, reduced)}
                  />
                )}
                <span className={`relative z-10 w-7 h-7 rounded-lg bg-gradient-to-br ${bg} flex items-center justify-center text-white shrink-0`}>
                  <Icon size={14} />
                </span>
                <span className="relative z-10 truncate">{label}</span>
              </button>
            );
          })}
        </nav>

        <div className="obsidian-card p-2.5 rounded-xl flex items-center gap-2">
          <TranslationEngineIcon engine={settings.translationEngine} size={22} />
          <div className="min-w-0">
            <div className="text-[11px] font-semibold truncate">{t.engines[settings.translationEngine]}</div>
            <div className="text-[11px] text-[var(--text-muted)] truncate">
              {activeModelLabel(settings, catalog)}
            </div>
          </div>
        </div>
      </aside>

      {/* Main Content */}
      <main
        id="settings-tabpanel"
        role="tabpanel"
        aria-labelledby={`settings-tab-${tab}`}
        className="flex-1 overflow-y-auto p-6 space-y-3"
      >
        <header>
          <h1 className="text-xl font-bold">{navItems[tab].label}</h1>
          <p className="text-xs text-[var(--text-muted)] mt-0.5">{t.subtitle}</p>
        </header>

        <AnimatePresence mode="wait" initial={false}>
          <motion.div
            key={tab}
            initial={reduced ? { opacity: 0 } : { opacity: 0, y: tabDirection * 8 }}
            animate={{ opacity: 1, y: 0 }}
            exit={
              reduced
                ? { opacity: 0, transition: morphTransition(MORPH_EXIT, true) }
                : { opacity: 0, y: tabDirection * -6, transition: morphTransition(MORPH_EXIT, false) }
            }
            transition={morphTransition(MORPH_SURFACE, reduced)}
            className="space-y-2.5"
          >
        {/* TAB 0: AI Providers */}
        {tab === 0 && (
          <ProvidersTab
            settings={settings}
            latestSettings={latestSettings}
            updateSettings={updateSettings}
            catalog={catalog}
            accent={accentGrad}
            reducedMotion={reduced}
          />
        )}

        {/* TAB 1: Shortcuts & Translation Engines */}
        {tab === 1 && (
          <div className="space-y-2.5">
            <div className="obsidian-card p-3 rounded-2xl space-y-2">
              <div className="flex items-center justify-between text-xs">
                <span>{t.common.uiLanguage}</span>
                <div className="flex gap-1.5">
                  {(["ar", "en"] as const).map((lang) => (
                    <button
                      key={lang}
                      type="button"
                      aria-pressed={settings.uiLanguage === lang}
                      onClick={() => void updateSettings({ uiLanguage: lang })}
                      className={`px-3 py-1.5 rounded-lg text-xs cursor-pointer border transition-colors duration-150 ${focusRing} ${
                        settings.uiLanguage === lang
                          ? "border-[var(--accent-text)] bg-[var(--control-bg-active)] font-semibold"
                          : "border-[var(--control-border)] bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)]"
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
                  aria-label={t.common.defaultTarget}
                  value={settings.defaultTranslateTarget}
                  onChange={(e) => void updateSettings({ defaultTranslateTarget: e.target.value as TranslationLanguage })}
                  className={`obsidian-card rounded-lg px-3 py-1.5 text-xs bg-[var(--surface-bg)] text-[var(--text-primary)] ${focusRing}`}
                >
                  {ALL_LANGUAGES.map((l) => (
                    <option key={l.id} value={l.id}>
                      {l.flag} {ar ? l.ar : l.en}
                    </option>
                  ))}
                </select>
              </div>

              <label className="flex items-center justify-between text-xs cursor-pointer pt-1">
                <span>{t.common.autoPopupLabel}</span>
                <input
                  type="checkbox"
                  checked={settings.autoPopupOnTextSelection}
                  onChange={(e) => void updateSettings({ autoPopupOnTextSelection: e.target.checked })}
                  className={`accent-cyan-400 w-4 h-4 rounded ${focusRing}`}
                />
              </label>

              <label className="flex items-center justify-between text-xs cursor-pointer">
                <span>{t.common.dragBubbleLabel}</span>
                <input
                  type="checkbox"
                  checked={settings.dragBubbleToSelectText}
                  onChange={(e) => void updateSettings({ dragBubbleToSelectText: e.target.checked })}
                  className={`accent-cyan-400 w-4 h-4 rounded ${focusRing}`}
                />
              </label>

              <label className="flex items-center justify-between text-xs cursor-pointer">
                <span>{t.common.translateOnDropLabel}</span>
                <input
                  type="checkbox"
                  checked={settings.translateOnDrop}
                  onChange={(e) => void updateSettings({ translateOnDrop: e.target.checked })}
                  className={`accent-cyan-400 w-4 h-4 rounded ${focusRing}`}
                />
              </label>

              <label className="flex items-center justify-between text-xs cursor-pointer">
                <span>{ar ? "إظهار الأيقونة العائمة الجانبية" : "Show Floating Edge Bubble"}</span>
                <input
                  type="checkbox"
                  checked={settings.showFloatingBubble}
                  onChange={(e) => void updateSettings({ showFloatingBubble: e.target.checked })}
                  className={`accent-cyan-400 w-4 h-4 rounded ${focusRing}`}
                />
              </label>

              <div className="space-y-1">
                <div className="flex justify-between text-xs">
                  <span>{t.common.bubbleOpacityLabel}</span>
                  <span style={{ color: "var(--accent-text)" }}>{Math.round(opacityDraft * 100)}%</span>
                </div>
                <input
                  type="range"
                  aria-label={t.common.bubbleOpacityLabel}
                  min={0.35}
                  max={1.0}
                  step={0.05}
                  value={opacityDraft}
                  onChange={(e) => {
                    const val = Number(e.target.value);
                    setOpacityDraft(val);
                    if (opacityTimerRef.current !== null) window.clearTimeout(opacityTimerRef.current);
                    opacityTimerRef.current = window.setTimeout(() => {
                      opacityTimerRef.current = null;
                      void updateSettings({ bubbleIdleOpacity: val });
                    }, CONTROL_DEBOUNCE_MS);
                  }}
                  onPointerUp={() => {
                    if (opacityTimerRef.current !== null) {
                      window.clearTimeout(opacityTimerRef.current);
                      opacityTimerRef.current = null;
                    }
                    void updateSettings({ bubbleIdleOpacity: opacityDraft });
                  }}
                  className={`w-full accent-cyan-400 rounded ${focusRing}`}
                />
              </div>

              <div className="space-y-1">
                <div className="flex justify-between text-xs">
                  <span>{ar ? "حجم النافذة المنبثقة" : "Popup Size"}</span>
                  <span style={{ color: "var(--accent-text)" }}>{Math.round(scaleDraft * 100)}%</span>
                </div>
                <input
                  type="range"
                  aria-label={ar ? "حجم النافذة المنبثقة" : "Popup Size"}
                  min={0.85}
                  max={1.25}
                  step={0.05}
                  value={scaleDraft}
                  onChange={(e) => {
                    const val = Number(e.target.value);
                    setScaleDraft(val);
                    if (scaleTimerRef.current !== null) window.clearTimeout(scaleTimerRef.current);
                    scaleTimerRef.current = window.setTimeout(() => {
                      scaleTimerRef.current = null;
                      void updateSettings({ radialPopupScale: val });
                    }, CONTROL_DEBOUNCE_MS);
                  }}
                  className={`w-full accent-cyan-400 rounded ${focusRing}`}
                />
              </div>

              <div className="grid grid-cols-2 gap-2 pt-2 border-t border-[var(--surface-border)]">
                <div className="space-y-1">
                  <div className="text-[11px] text-[var(--text-muted)]">
                    {ar ? "اختصار اللوحة السريعة" : "Quick Panel Hotkey"}
                  </div>
                  <select
                    dir="ltr"
                    aria-label={ar ? "اختصار اللوحة السريعة" : "Quick Panel Hotkey"}
                    value={settings.quickPanelHotkey}
                    onChange={(e) => void updateSettings({ quickPanelHotkey: e.target.value })}
                    className={`w-full obsidian-card rounded-lg px-2.5 py-1.5 text-xs font-mono bg-[var(--surface-bg)] text-[var(--text-primary)] ${focusRing}`}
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
                    {ar ? "اختصار القائمة الدائرية" : "Radial Orbit Hotkey"}
                  </div>
                  <select
                    dir="ltr"
                    aria-label={ar ? "اختصار القائمة الدائرية" : "Radial Orbit Hotkey"}
                    value={settings.radialHotkey}
                    onChange={(e) => void updateSettings({ radialHotkey: e.target.value })}
                    className={`w-full obsidian-card rounded-lg px-2.5 py-1.5 text-xs font-mono bg-[var(--surface-bg)] text-[var(--text-primary)] ${focusRing}`}
                  >
                    {["Alt+Shift+T", "Ctrl+Shift+T", "Alt+Shift+R", "Ctrl+Alt+T"].map((k) => (
                      <option key={k} value={k}>
                        {k}
                      </option>
                    ))}
                  </select>
                </div>
              </div>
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
                        className={`accent-cyan-400 w-4 h-4 rounded ${focusRing}`}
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
                  className={`accent-cyan-400 w-4 h-4 rounded ${focusRing}`}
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
                  className={`accent-cyan-400 w-4 h-4 rounded ${focusRing}`}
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
                            onClick={async () => {
                              setInstalling(true);
                              setUpdateError(null);
                              try {
                                await installUpdate(updateResult.downloadUrl!);
                              } catch (err) {
                                setUpdateError(
                                  ar
                                    ? `لم يكتمل التحديث. جرّب التنزيل من صفحة الإصدار. (${String(err)})`
                                    : `The update did not finish. Try the release page. (${String(err)})`
                                );
                              } finally {
                                setInstalling(false);
                              }
                            }}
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
          </div>
        )}

        {/* TAB 2: Services Customization & Custom Prompts */}
        {tab === 2 && (
          <div className="space-y-2.5">
            <div className="obsidian-card p-3 rounded-2xl space-y-2">
              <div className="text-xs font-semibold">
                {ar ? "تخصيص الخدمات وترتيبها" : "Customize & Reorder Services"}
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
                          className={`accent-cyan-400 w-4 h-4 rounded ${focusRing}`}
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
                          <input
                            value={editServiceTitle}
                            onChange={(e) => setEditServiceTitle(e.target.value)}
                            placeholder={ar ? "اسم مخصص للخدمة..." : "Custom title..."}
                            aria-label={ar ? "اسم مخصص للخدمة" : "Custom title"}
                            className={`w-full rounded-lg px-2.5 py-1.5 text-xs border border-[var(--control-border)] bg-[var(--input-bg)] ${focusRing}`}
                          />
                          <input
                            value={editServicePrompt}
                            onChange={(e) => setEditServicePrompt(e.target.value)}
                            placeholder={ar ? "تعليمات مخصصة..." : "Custom instruction..."}
                            aria-label={ar ? "تعليمات مخصصة" : "Custom instruction"}
                            className={`w-full rounded-lg px-2.5 py-1.5 text-xs border border-[var(--control-border)] bg-[var(--input-bg)] ${focusRing}`}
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
              <input
                value={newPromptTitle}
                onChange={(e) => setNewPromptTitle(e.target.value)}
                placeholder={ar ? "عنوان الأمر المخصّص..." : "Prompt title..."}
                aria-label={ar ? "عنوان الأمر المخصّص" : "Prompt title"}
                className={`w-full obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent ${focusRing}`}
              />
              <textarea
                value={newPromptBody}
                onChange={(e) => setNewPromptBody(e.target.value)}
                placeholder={ar ? "التعليمات المرسلة للذكاء الاصطناعي..." : "Instruction..."}
                aria-label={ar ? "التعليمات المرسلة للذكاء الاصطناعي" : "Instruction"}
                className={`w-full h-20 obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent resize-none ${focusRing}`}
              />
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
          </div>
        )}

        {/* TAB 3: Appearance Studio */}
        {tab === 3 && (
          <div className="space-y-2.5">
            {/* Live Preview of the unified single-row popup */}
            <div className="obsidian-card p-5 rounded-2xl relative overflow-hidden">
              <div className="text-[11px] text-[var(--text-muted)] mb-3">{t.common.livePreview}</div>
              <div className="flex items-center justify-center">
                <div className="popup-surface flex items-center gap-[var(--popup-space)]">
                  {((settings.serviceOrder?.length ? settings.serviceOrder : ALL_SERVICES)
                    .filter((a) => !(settings.disabledServices ?? []).includes(a))
                    .slice(0, 3)
                  ).map((act, idx) => (
                    <div
                      key={act}
                      className={`inline-flex items-center gap-1.5 h-[32px] px-2.5 rounded-[var(--tile-radius)] text-[12px] font-medium border ${
                        idx === 0
                          ? "bg-[rgba(var(--accent-primary-rgb),0.18)] border-[rgba(var(--accent-primary-rgb),0.45)]"
                          : "bg-[var(--tile-bg)] border-[var(--tile-border)]"
                      }`}
                    >
                      <ExpressiveServiceIcon id={act} size={13} />
                      <span>{settings.customServiceTitles?.[act]?.trim() || t.actions[act]}</span>
                    </div>
                  ))}
                  <div className="inline-flex items-center gap-1 h-[32px] px-2.5 rounded-[var(--tile-radius)] text-[12px] text-[var(--text-secondary)]">
                    <span>⋯</span>
                    <span>{t.actions.more}</span>
                  </div>
                </div>
              </div>
            </div>

            <div className="obsidian-card p-3 rounded-2xl space-y-2.5">
              {/* Appearance Mode */}
              <div className="space-y-2">
                <div className="text-xs font-semibold">{t.common.appearanceMode}</div>
                <div className="grid grid-cols-3 gap-2">
                  {(
                    [
                      { id: "system", label: t.common.appearanceSystem },
                      { id: "dark", label: t.common.appearanceDark },
                      { id: "light", label: t.common.appearanceLight },
                    ] as { id: AppearanceMode; label: string }[]
                  ).map((m) => (
                    <button
                      key={m.id}
                      type="button"
                      aria-pressed={settings.appearanceMode === m.id}
                      onClick={() => void updateSettings({ appearanceMode: m.id })}
                      className={`py-1.5 rounded-xl text-xs cursor-pointer border transition-colors duration-150 ${focusRing} ${
                        settings.appearanceMode === m.id
                          ? "border-[var(--accent-text)] bg-[var(--control-bg-active)] font-semibold"
                          : "border-[var(--control-border)] bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)]"
                      }`}
                    >
                      {m.label}
                    </button>
                  ))}
                </div>
              </div>

              {/* Accent Colors + Pure White + Pure Black + Custom Color Picker */}
              <div className="space-y-2">
                <div className="text-xs font-semibold">{t.common.accentColor}</div>
                <div className="grid grid-cols-3 gap-2">
                  {ACCENT_THEMES.map((th) => {
                    const active = settings.accentTheme === th.id;
                    const rgb = th.id === "custom" ? hexToRgb(colorDraft) : th.primary;
                    const hex = rgbToHex(rgb);
                    const label = ar ? th.labelAr : th.labelEn;
                    const checkFg = contrastForeground(rgb);
                    return (
                      <button
                        key={th.id}
                        type="button"
                        aria-label={label}
                        aria-pressed={active}
                        onClick={() => void updateSettings({ accentTheme: th.id })}
                        className={`flex flex-col items-center gap-1.5 bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)] border border-[var(--control-border)] cursor-pointer rounded-xl py-1.5 px-2 transition-colors duration-150 ${focusRing}`}
                      >
                        <span className="relative w-9 h-9 inline-flex items-center justify-center">
                          {active && (
                            <motion.span
                              layoutId="accent-active-ring"
                              aria-hidden="true"
                              className="pointer-events-none absolute -inset-1 rounded-full border-2"
                              style={{ borderColor: "var(--accent-text)" }}
                              transition={morphTransition(MORPH_SNAP, reduced)}
                            />
                          )}
                          <span
                            className={`w-9 h-9 rounded-full flex items-center justify-center border border-[var(--control-border)] transition-transform duration-150 motion-reduce:transition-none ${
                              active ? "scale-105 motion-reduce:scale-100 shadow-md" : ""
                            }`}
                            style={{
                              background:
                                th.id === "custom"
                                  ? "conic-gradient(#f43f5e, #f59e0b, #10b981, #22d3ee, #6366f1, #f43f5e)"
                                  : hex,
                              color: th.id === "custom" ? "#ffffff" : checkFg,
                            }}
                          >
                            {active && <Check size={14} />}
                          </span>
                        </span>
                        <span className="text-[11px] text-[var(--text-secondary)]">{label}</span>
                      </button>
                    );
                  })}
                </div>

                {settings.accentTheme === "custom" && (
                  <div className="flex items-center gap-2 pt-2">
                    <input
                      type="color"
                      aria-label={t.common.accentColor}
                      value={colorDraft}
                      onChange={(e) => {
                        const val = e.target.value;
                        setColorDraft(val);
                        if (colorTimerRef.current !== null) window.clearTimeout(colorTimerRef.current);
                        colorTimerRef.current = window.setTimeout(() => {
                          colorTimerRef.current = null;
                          void updateSettings({ customAccentRgb: hexToRgb(val) });
                        }, CONTROL_DEBOUNCE_MS);
                      }}
                      onBlur={() => {
                        if (colorTimerRef.current !== null) {
                          window.clearTimeout(colorTimerRef.current);
                          colorTimerRef.current = null;
                        }
                        void updateSettings({ customAccentRgb: hexToRgb(colorDraft) });
                      }}
                      className={`w-10 h-8 rounded cursor-pointer border-0 bg-transparent ${focusRing}`}
                    />
                    <span className="text-xs font-mono" dir="ltr">
                      {colorDraft.toUpperCase()}
                    </span>
                  </div>
                )}
              </div>

              {/* Glass Style */}
              <div className="space-y-2">
                <div className="text-xs font-semibold">{t.common.glassStyle}</div>
                <div className="grid grid-cols-4 gap-2">
                  {(
                    [
                      { id: "liquidGlass", label: t.common.glassLiquid },
                      { id: "glass", label: t.common.glassStandard },
                      { id: "translucent", label: t.common.glassBlur },
                      { id: "solid", label: t.common.glassSolid },
                    ] as { id: GlassStyle; label: string }[]
                  ).map((g) => (
                    <button
                      key={g.id}
                      type="button"
                      aria-pressed={settings.glassStyle === g.id}
                      onClick={() => void updateSettings({ glassStyle: g.id })}
                      className={`py-1.5 rounded-xl text-[11px] cursor-pointer border transition-colors duration-150 ${focusRing} ${
                        settings.glassStyle === g.id
                          ? "border-[var(--accent-text)] bg-[var(--control-bg-active)] font-semibold"
                          : "border-[var(--control-border)] bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)]"
                      }`}
                    >
                      {g.label}
                    </button>
                  ))}
                </div>
              </div>

              {/* Bubble Controls */}
              <div className="space-y-2 pt-2 border-t border-[var(--surface-border)]">
                <div className="flex items-center justify-between text-xs">
                  <span>{t.common.bubbleEdgeLabel}</span>
                  <div className="flex gap-1.5">
                    {(["right", "left"] as const).map((edge) => (
                      <button
                        key={edge}
                        type="button"
                        aria-pressed={settings.bubbleEdge === edge}
                        onClick={() => void updateSettings({ bubbleEdge: edge })}
                        className={`px-3 py-1 rounded-lg text-xs cursor-pointer border transition-colors duration-150 ${focusRing} ${
                          settings.bubbleEdge === edge
                            ? "border-[var(--accent-text)] bg-[var(--control-bg-active)] font-semibold"
                            : "border-[var(--control-border)] bg-[var(--control-bg)] hover:bg-[var(--control-bg-hover)]"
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
          <div className="space-y-2.5">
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
                      className={`accent-cyan-400 w-4 h-4 rounded ${focusRing}`}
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
                      className={`accent-cyan-400 w-4 h-4 rounded ${focusRing}`}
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
                <input
                  value={newExtName}
                  onChange={(e) => setNewExtName(e.target.value)}
                  placeholder={ar ? "اسم الإضافة..." : "Extension name..."}
                  aria-label={ar ? "اسم الإضافة" : "Extension name"}
                  className={`obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent ${focusRing}`}
                />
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
                <input
                  value={newTerm}
                  onChange={(e) => setNewTerm(e.target.value)}
                  placeholder={ar ? "المصطلح..." : "Term..."}
                  aria-label={ar ? "المصطلح" : "Term"}
                  className={`w-1/3 obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent ${focusRing}`}
                />
                <input
                  value={newDef}
                  onChange={(e) => setNewDef(e.target.value)}
                  placeholder={ar ? "المعنى / التعريف..." : "Definition..."}
                  aria-label={ar ? "المعنى أو التعريف" : "Definition"}
                  className={`flex-1 obsidian-card rounded-xl px-3 py-1.5 text-xs bg-transparent ${focusRing}`}
                />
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
          </div>
        )}
          </motion.div>
        </AnimatePresence>
      </main>
    </div>
  );
};
