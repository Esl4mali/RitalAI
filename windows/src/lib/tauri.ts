import { invoke } from "@tauri-apps/api/core";
import { emit, listen, UnlistenFn } from "@tauri-apps/api/event";
import {
  readText as tauriReadClipboard,
  writeText as tauriWriteClipboard,
} from "@tauri-apps/plugin-clipboard-manager";
import { openUrl } from "@tauri-apps/plugin-opener";
import type {
  AiError,
  AIProvider,
  AppLanguage,
  AppSettings,
  Catalog,
  CustomGlossaryEntry,
  DictionaryResult,
  HistoryItem,
  ModelInfo,
  OpenQuickPayload,
  PastedKeyOutcome,
  SmartContextDetection,
  TestConnectionResult,
  TranslationEngine,
  TranslationLanguage,
  UpdateCheckResult,
  ImageText,
} from "../types/rital";
export type { OpenQuickPayload };
import { ALL_SERVICES, DEFAULT_PINNED_LANGUAGES, getLanguageMeta } from "./languages";
import type { Rect, ScreenBlock, TextLine } from "./screen";

export function isTauriRuntime(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

export const DEFAULT_SETTINGS: AppSettings = {
  selectedProvider: "auto",
  freeSourceConsent: false,
  keyBaseUrls: {},
  openrouterSignedIn: false,
  modelByProvider: {},
  customBaseUrl: "http://localhost:11434/v1",
  ollamaBaseUrl: "http://localhost:11434/v1",
  uiLanguage: "ar",
  defaultTranslateTarget: "auto",
  showFloatingBubble: true,
  bubbleEdge: "right",
  bubbleVerticalRatio: 0.48,
  quickPanelHotkey: "Ctrl+Shift+Space",
  radialHotkey: "Alt+Shift+T",
  ocrHotkey: "Alt+Shift+O",
  screenHotkey: "Alt+Shift+S",
  dragBubbleToSelectText: true,
  translateOnDrop: false,
  autoPopupOnTextSelection: true,
  appearanceMode: "dark",
  accentTheme: "aura",
  glassStyle: "liquidGlass",
  customAccentRgb: { r: 34, g: 211, b: 238 },
  radialPopupScale: 1.0,
  autoTranslate: true,
  myLanguage: "arabic",
  otherLanguage: "english",
  menuItems: ["translate", "understand", "reply", "ask"],
  toolOrder: [],
  hiddenTools: [],
  iconColor: "",
  motionSeconds: 0.9,
  opacity: 1,
  hideBubbleWhenIdle: true,
  freeModel: "",
  translationEngine: "googleDirect",
  enabledTranslationEngines: ["googleDirect", "myMemory", "aiModel"],
  libreTranslateUrl: "http://localhost:5000",
  enabledBuiltInExtensions: ["dictionary", "wikipedia", "readAloud", "smartConverter", "webSearch"],
  externalExtensions: [
    {
      id: "A0100000-0000-0000-0000-000000000001",
      name: "معجم المعاني",
      subtitle: "قاموس عربي / إنجليزي",
      symbolName: "book",
      kind: "urlTemplate",
      endpoint: "https://www.almaany.com/ar/dict/ar-en/{text}/",
      isEnabled: true,
      showInDock: false,
    },
    {
      id: "A0100000-0000-0000-0000-000000000002",
      name: "Reverso Context",
      subtitle: "أمثلة ترجمة في السياق",
      symbolName: "search",
      kind: "urlTemplate",
      endpoint: "https://context.reverso.net/translation/english-arabic/{text}",
      isEnabled: true,
      showInDock: false,
    },
    {
      id: "A0100000-0000-0000-0000-000000000003",
      name: "Perplexity AI",
      subtitle: "بحث ذكي فوري",
      symbolName: "sparkles",
      kind: "urlTemplate",
      endpoint: "https://www.perplexity.ai/search?q={text}",
      isEnabled: true,
      showInDock: false,
    },
  ],
  customGlossaries: [],
  customPrompts: [
    {
      id: "prompt-tashkeel",
      title: "تشكيل كامل للنص",
      instruction: "اضبط النص العربي التالي بالتشكيل الكامل الصحيح نحوياً وصرفياً مع الحفاظ على المعنى.",
    },
    {
      id: "prompt-bullets",
      title: "تحويل لنقاط واضحة",
      instruction: "حوّل النص التالي إلى نقاط مختصرة ومرتبة يسهل قراءتها.",
    },
  ],
  savedModels: [],
  activeSavedModelId: null,
  pinnedTranslationLanguages: DEFAULT_PINNED_LANGUAGES,
  serviceOrder: ALL_SERVICES,
  disabledServices: [],
  customServiceTitles: {},
  customServicePrompts: {},
  autoCheckUpdates: true,
  launchAtLogin: false,
};

export async function getSettings(): Promise<AppSettings> {
  if (!isTauriRuntime()) return DEFAULT_SETTINGS;
  return invoke<AppSettings>("get_settings");
}

export async function saveSettings(settings: AppSettings): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("save_settings", { settings });
  await emit("rital://settings-updated", settings);
}

/** Commands reject with an AiError or a plain string. */
export function toAiError(err: unknown): AiError {
  if (err && typeof err === "object" && "class" in err) return err as AiError;
  return { class: "server", detail: String(err) };
}

/** Whether a key is stored that may be used with the provider's current address. */
export async function hasProviderKey(provider: AIProvider): Promise<boolean> {
  if (!isTauriRuntime()) return false;
  return invoke<boolean>("has_provider_key", { provider });
}

export async function deleteApiKey(account: string): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("delete_api_key", { account });
}

/** Gives a saved model its own copy of the provider's current key. */
export async function copyKeyToProfile(provider: AIProvider, profileId: string): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("copy_key_to_profile", { provider, profileId });
}

/** Provider a pasted key belongs to. null = the user has to choose one. */
export async function identifyKey(key: string, selected: AIProvider): Promise<AIProvider | null> {
  if (!isTauriRuntime()) return null;
  return invoke<AIProvider | null>("identify_key", { key, selected });
}

/** Tests the key first; saves it and selects its provider unless it is wrong or the test was cancelled. */
export async function testPastedKey(testId: string, provider: AIProvider, key: string): Promise<PastedKeyOutcome> {
  return invoke<PastedKeyOutcome>("test_pasted_key", { testId, provider, key });
}

export async function getCatalog(): Promise<Catalog> {
  if (!isTauriRuntime()) return { updated: "", providers: {} };
  return invoke<Catalog>("get_catalog");
}

export async function fetchModels(provider: AIProvider): Promise<ModelInfo[]> {
  if (!isTauriRuntime()) return [];
  return invoke<ModelInfo[]>("fetch_models", { provider });
}

/** Tests the saved key and model of `provider`. */
export async function testConnection(testId: string, provider: AIProvider): Promise<TestConnectionResult> {
  if (!isTauriRuntime()) {
    return { success: true, resolvedModel: "preview", latencyMs: 1, usedDefault: false };
  }
  return invoke<TestConnectionResult>("test_connection", { testId, provider });
}

export async function cancelConnectionTest(testId: string): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("cancel_connection_test", { testId });
}

/** Opens the browser and waits for approval (5 min at most). Resolves to whether the key was stored for good. */
export async function openRouterSignIn(): Promise<boolean> {
  return invoke<boolean>("openrouter_sign_in");
}

export async function openRouterSignInCancel(): Promise<void> {
  await invoke("openrouter_sign_in_cancel");
}

export async function openRouterManualStart(): Promise<void> {
  await invoke("openrouter_sign_in_manual_start");
}

export async function openRouterManualFinish(code: string): Promise<boolean> {
  return invoke<boolean>("openrouter_sign_in_manual_finish", { code });
}

export async function openRouterSignOut(): Promise<void> {
  await invoke("openrouter_sign_out");
}

export async function translateFree(
  text: string,
  targetLang: TranslationLanguage,
  engine: TranslationEngine,
  libreUrl?: string
): Promise<string> {
  if (!isTauriRuntime()) {
    return `[Preview ${engine}] ${text}`;
  }
  return invoke<string>("translate_free", {
    text,
    targetLang,
    engine,
    libreUrl: libreUrl ?? null,
  });
}

/** Provider, model and key come from the saved settings on the Rust side. */
export async function runAiStream(params: {
  requestId: string;
  systemPrompt: string;
  userPrompt: string;
  /** A base64 JPEG that goes with the prompt. */
  image?: string;
  /** Translate and fix need no long reasoning. */
  fast: boolean;
}): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("run_ai_stream", params);
}

export async function cancelAiStream(requestId: string): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("cancel_ai_stream", { requestId });
}

export async function detectSmartContext(
  text: string,
  uiLanguage?: AppLanguage
): Promise<SmartContextDetection | null> {
  if (!isTauriRuntime()) return null;
  return invoke<SmartContextDetection | null>("detect_smart_context_cmd", { text, uiLanguage });
}

/** Reads the text in an image with the engine built into Windows. */
export async function readImageText(image: Blob): Promise<ImageText> {
  const url = await new Promise<string>((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result));
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(image);
  });
  return invoke<ImageText>("read_image_text", { image: url.slice(url.indexOf(",") + 1) });
}

export async function getLastSnip(): Promise<Blob> {
  return new Blob([await invoke<ArrayBuffer>("last_snip")], { type: "image/bmp" });
}

/** Hides the app's windows and opens the Windows screen snip; its picture opens in the viewer. */
export async function startScreenshot(): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("start_screenshot");
}

export async function readSnip(): Promise<{ lines: TextLine[]; blocks: ScreenBlock[] }> {
  return invoke("read_snip");
}

export async function copySnip(): Promise<void> {
  await invoke("copy_snip");
}

export async function askAboutSnip(text: string): Promise<void> {
  await invoke("ask_about_snip", { text });
}

/** Hides the app's windows and lets the user pick a part of the screen to translate in place. */
export async function startScreenTranslation(): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("start_screen_translation");
}

export async function closeScreenTranslation(): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("close_screen_translation");
}

/** The captured screen (0: none), and why capturing it failed. */
export async function getScreenSession(): Promise<[number, string | null]> {
  if (!isTauriRuntime()) return [0, null];
  return invoke<[number, string | null]>("screen_session");
}

export async function readScreenText(id: number, { x, y, w, h }: Rect): Promise<ScreenBlock[]> {
  return invoke<ScreenBlock[]>("read_screen_text", { id, x, y, width: w, height: h });
}

export async function lookupDictionary(word: string): Promise<DictionaryResult> {
  return invoke<DictionaryResult>("lookup_dictionary_cmd", { word });
}

export async function lookupWikipedia(query: string): Promise<DictionaryResult> {
  return invoke<DictionaryResult>("lookup_wikipedia_cmd", { query });
}

export async function runJsonExtension(extensionId: string, text: string): Promise<string> {
  return invoke<string>("run_json_extension_cmd", { extensionId, text });
}

export async function parseGlossary(content: string): Promise<CustomGlossaryEntry[]> {
  if (!isTauriRuntime()) {
    const trimmed = content.trim();
    if (trimmed.startsWith("[")) {
      try {
        const parsed = JSON.parse(trimmed);
        if (Array.isArray(parsed)) {
          return parsed
            .filter((item) => item?.term && item?.definition)
            .map((item) => ({
              id: typeof item.id === "string" && item.id.trim() ? item.id : crypto.randomUUID(),
              term: String(item.term),
              definition: String(item.definition),
              category: item.category ? String(item.category) : null,
              example: item.example ? String(item.example) : null,
            }));
        }
      } catch {
        return [];
      }
    }
    return [];
  }
  return invoke<CustomGlossaryEntry[]>("parse_glossary_cmd", { content });
}

export async function getHistory(): Promise<HistoryItem[]> {
  if (!isTauriRuntime()) return [];
  return invoke<HistoryItem[]>("get_history");
}

export async function addHistory(actionTitle: string, inputText: string, outputText: string): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("add_history", { actionTitle, inputText, outputText });
}

export async function deleteHistoryItem(id: string): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("delete_history_item", { id });
}

export async function clearHistory(): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("clear_history");
}

export async function openAppWindow(label: "bubble" | "radial" | "quick" | "settings"): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("open_window", { label });
}

/** The main window, on the AI page. */
export async function openProviderSettings(): Promise<void> {
  await openAppWindow("settings");
  if (isTauriRuntime()) await emit("rital://open-providers");
}

export async function hideCurrentWindow(label: string): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("hide_window", { label });
}

export async function replaceSelectedText(text: string): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("replace_selected_text", { text });
}

export async function readFromClipboard(): Promise<string> {
  if (isTauriRuntime()) {
    return (await tauriReadClipboard()) ?? "";
  }
  return (await navigator.clipboard?.readText()) ?? "";
}

export async function copyToClipboard(text: string): Promise<void> {
  if (!text) return;
  if (isTauriRuntime()) {
    await tauriWriteClipboard(text);
    return;
  }
  await navigator.clipboard?.writeText(text);
}

export async function openExternalUrl(url: string): Promise<void> {
  const trimmed = url.trim();
  if (!/^https?:\/\//i.test(trimmed)) return;
  if (isTauriRuntime()) {
    await openUrl(trimmed);
  } else {
    window.open(trimmed, "_blank", "noopener,noreferrer");
  }
}

export async function checkForUpdates(): Promise<UpdateCheckResult> {
  if (!isTauriRuntime()) {
    return {
      hasUpdate: false,
      currentVersion: "1.0.1",
      latestVersion: "1.0.1",
      title: "RitalAI Translate v1.0.1",
      notes: "",
      htmlUrl: "https://github.com/Esl4mali/RitalAI/releases/latest",
      downloadUrl: null,
    };
  }
  return invoke<UpdateCheckResult>("check_for_updates");
}

export async function installUpdate(url: string): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("install_update", { url });
}

export async function getLaunchAtLogin(): Promise<boolean> {
  if (!isTauriRuntime()) return false;
  return invoke<boolean>("get_launch_at_login");
}

export async function setLaunchAtLogin(enabled: boolean): Promise<boolean> {
  if (!isTauriRuntime()) return enabled;
  return invoke<boolean>("set_launch_at_login", { enabled });
}

export async function beginBubbleDrag(wasHidden: boolean): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("begin_bubble_drag", { wasHidden });
}

export async function showBubbleMenu(): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("show_bubble_menu");
}

/** Opens Windows' dictation on the focused field. */
export async function startDictation(): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("start_dictation");
}

export async function setRadialPinned(pinned: boolean): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("set_radial_pinned", { pinned });
}

export async function setRadialTyping(typing: boolean): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("set_radial_typing", { typing });
}

export async function popupLayout(session: number, width: number, height: number): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("popup_layout", { session, width, height });
}

export async function popupPainted(generation: number): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("popup_painted", { generation });
}

export async function popupClosed(generation: number): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("popup_closed", { generation });
}

export async function quickPainted(): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("quick_painted");
}

export async function collapseQuickToPopup(text: string): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("collapse_quick_to_popup", { text });
}

export async function getSystemReduceMotion(): Promise<boolean> {
  if (!isTauriRuntime()) return false;
  return invoke<boolean>("get_system_reduce_motion").catch(() => false);
}

export interface ExpandPopupPayload {
  text: string;
  outputText?: string;
  lastWasTranslate?: boolean;
  targetLang?: TranslationLanguage;
  actionTitle?: string;
}

export async function expandPopup(payload: ExpandPopupPayload): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("expand_popup", { payload });
}

export async function getHotkeyErrors(): Promise<string[]> {
  if (!isTauriRuntime()) return [];
  return invoke<string[]>("get_hotkey_errors");
}

export async function getAppVersion(): Promise<string> {
  if (!isTauriRuntime()) return "1.3.1";
  return invoke<string>("get_app_version");
}

export async function onEvent<T>(event: string, handler: (payload: T) => void): Promise<UnlistenFn> {
  if (!isTauriRuntime()) return () => {};
  return listen<T>(event, (e) => handler(e.payload));
}

/** A language as a model understands it. */
function promptLanguage(id: TranslationLanguage): string {
  const { en, iso } = getLanguageMeta(id);
  return en === `Code ${iso}` ? `the language with the code "${iso}"` : en;
}

export function buildSystemPrompt(action: string, targetLang: TranslationLanguage, tone = "professional"): string {
  const langLabel =
    targetLang === "auto"
      ? "if the input is Arabic translate to clear natural English; otherwise translate to clear, natural Arabic"
      : `translate strictly into ${promptLanguage(targetLang)}`;
  switch (action) {
    case "translate":
      return `You are RitalAI, an elite translator. Task: ${langLabel}. Output ONLY the translation with no preamble or notes.`;
    case "fixGrammar":
      return "You are RitalAI, an expert Arabic & English editor. Fix spelling, grammar, punctuation, and clarity while preserving the original language and meaning. Output ONLY the corrected text.";
    case "rewrite":
      return "You are RitalAI. Rewrite the text so it reads naturally, fluently, and elegantly in the same language. Output ONLY the rewritten text.";
    case "paraphrase":
      return "You are a skilled editor. Paraphrase the user's text using fresh wording and sentence structures while keeping the exact same meaning and language. Output ONLY the paraphrased text. Do not add quotes or explanations.";
    case "summarize":
      return "You are RitalAI. Summarize the text concisely into key bullet points or a sharp short paragraph in the same language.";
    case "expand":
      return "You are RitalAI. Expand the text thoughtfully with clear supporting details while matching its language and tone.";
    case "explain":
      return "You are RitalAI. Explain the meaning clearly and simply in the user's language (Arabic if Arabic text or unclear).";
    case "smartReply":
      return "You are RitalAI. Draft a polite, concise, ready-to-send reply matching the language and context.";
    case "toneChange":
      return `You are RitalAI. Rewrite the text in a ${tone} tone while preserving its original language and core meaning. Output ONLY the rewritten text.`;
    default:
      return "You are RitalAI, a concise, accurate bilingual Arabic/English writing and translation assistant.";
  }
}
