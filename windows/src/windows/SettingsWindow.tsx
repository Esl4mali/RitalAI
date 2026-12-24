import React, { useEffect, useRef, useState } from "react";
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
import { useStrings } from "../lib/i18n";
import { activeModelLabel, useCatalog } from "../lib/providers";
import { ALL_LANGUAGES, ALL_SERVICES } from "../lib/languages";
import { ACCENT_THEMES, applyThemeToDocument, hexToRgb, resolveAccentColors, rgbToHex } from "../lib/themes";
import {
  checkForUpdates,
  DEFAULT_SETTINGS,
  getAppVersion,
  getHotkeyErrors,
  getLaunchAtLogin,
  getSettings,
  installUpdate,
  onEvent,
  openExternalUrl,
  saveSettings,
  setLaunchAtLogin,
} from "../lib/tauri";
import { clearPopupHabits } from "../lib/popup/storage";
import {
  AppearanceMode,
  AppSettings,
  BuiltInExtensionID,
  GlassStyle,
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
  const settingsRef = useRef<AppSettings>(settings);
  const catalog = useCatalog();
  const [tab, setTab] = useState<number>(0);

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
  const [installing, setInstalling] = useState(false);
  const [updateError, setUpdateError] = useState<string | null>(null);
  const [hotkeyErrors, setHotkeyErrors] = useState<string[]>([]);
  const [usageCleared, setUsageCleared] = useState(false);
  const [appVersion, setAppVersion] = useState("1.1.1");

  const t = useStrings(settings.uiLanguage);
  const colors = resolveAccentColors(settings);
  const primaryHex = rgbToHex(colors.primary);
  const secondaryHex = rgbToHex(colors.secondary);

  useEffect(() => {
    getAppVersion().then(setAppVersion).catch(() => {});
    getHotkeyErrors().then(setHotkeyErrors).catch(() => {});
    getSettings().then(async (s) => {
      const startup = await getLaunchAtLogin().catch(() => s.launchAtLogin);
      const merged = { ...s, launchAtLogin: startup };
      settingsRef.current = merged;
      setSettings(merged);
      applyThemeToDocument(merged);
    });
    const subs = [
      onEvent<AppSettings>("rital://settings-updated", (s) => {
        settingsRef.current = s;
        setSettings(s);
        applyThemeToDocument(s);
      }),
      onEvent<void>("rital://open-updates-tab", () => {
        setTab(1);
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

  const updateSettings = async (patch: Partial<AppSettings>) => {
    // From the ref, so a change made after an await never brings back older values.
    const next = { ...settingsRef.current, ...patch };
    settingsRef.current = next;
    setSettings(next);
    applyThemeToDocument(next);
    await saveSettings(next);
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
              {activeModelLabel(settings, catalog)}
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
          <ProvidersTab
            settings={settings}
            latestSettings={() => settingsRef.current}
            updateSettings={updateSettings}
            catalog={catalog}
            accent={`linear-gradient(135deg, ${primaryHex}, ${secondaryHex})`}
          />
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
                <span>{t.common.translateOnDropLabel}</span>
                <input
                  type="checkbox"
                  checked={settings.translateOnDrop}
                  onChange={(e) => updateSettings({ translateOnDrop: e.target.checked })}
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
              {hotkeyErrors.length > 0 && (
                <div className="rounded-lg px-2.5 py-1.5 bg-amber-500/12 border border-amber-500/30 text-[11px] text-amber-300 space-y-0.5">
                  <div>{t.common.hotkeyConflict}</div>
                  {hotkeyErrors.map((err, i) => (
                    <div key={i} dir="ltr" className="font-mono break-words">{err}</div>
                  ))}
                </div>
              )}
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
                            disabled={installing}
                            onClick={async () => {
                              setInstalling(true);
                              setUpdateError(null);
                              try {
                                await installUpdate(updateResult.downloadUrl!);
                              } catch (err) {
                                setUpdateError(
                                  settings.uiLanguage === "ar"
                                    ? `لم يكتمل التحديث. جرّب التنزيل من صفحة الإصدار. (${String(err)})`
                                    : `The update did not finish. Try the release page. (${String(err)})`
                                );
                              } finally {
                                setInstalling(false);
                              }
                            }}
                            className="px-3 py-1.5 rounded-lg text-xs font-semibold text-white border-0 cursor-pointer disabled:opacity-60"
                            style={{ background: `linear-gradient(135deg, ${primaryHex}, ${secondaryHex})` }}
                          >
                            {installing
                              ? settings.uiLanguage === "ar"
                                ? "جارٍ التنزيل..."
                                : "Downloading..."
                              : settings.uiLanguage === "ar"
                              ? "تنزيل وتثبيت"
                              : "Download & Install"}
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
              <div className="flex items-center justify-between gap-2 pt-2 border-t border-[var(--surface-border)]">
                <span className="text-[11px] text-[var(--text-muted)]">{t.common.useCountsHint}</span>
                <button
                  type="button"
                  onClick={() => {
                    clearPopupHabits();
                    setUsageCleared(true);
                    setTimeout(() => setUsageCleared(false), 1800);
                  }}
                  className="px-3 py-1 rounded-lg obsidian-card text-[11px] whitespace-nowrap cursor-pointer"
                >
                  {usageCleared ? t.common.useCountsCleared : t.common.clearUseCounts}
                </button>
              </div>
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

              {/* Bubble Controls */}
              <div className="space-y-3 pt-2 border-t border-[var(--surface-border)]">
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
