export type AIProvider =
  | "auto"
  | "gemini"
  | "openai"
  | "anthropic"
  | "openrouter"
  | "deepseek"
  | "xai"
  | "groq"
  | "mistral"
  | "ollama"
  | "custom";

export type TranslationEngine =
  | "googleDirect"
  | "myMemory"
  | "libreTranslate"
  | "aiModel";

/** The first languages have names of their own in the settings file. */
export type NamedLanguage =
  | "auto"
  | "arabic"
  | "english"
  | "french"
  | "spanish"
  | "german"
  | "turkish"
  | "italian"
  | "portuguese"
  | "russian"
  | "chinese"
  | "japanese"
  | "korean"
  | "hindi"
  | "urdu"
  | "persian"
  | "dutch"
  | "indonesian"
  | "polish"
  | "swedish"
  | "greek"
  | "ukrainian";

/** Any other language is its code, such as "bn" or one the user typed. */
export type TranslationLanguage = NamedLanguage | (string & {});

export type WritingAction =
  | "translate"
  | "fixGrammar"
  | "rewrite"
  | "paraphrase"
  | "summarize"
  | "expand"
  | "explain"
  | "smartReply"
  | "toneChange";

export type WritingTone =
  | "formal"
  | "professional"
  | "friendly"
  | "casual"
  | "engaging"
  | "confident"
  | "concise"
  | "humorous"
  | "compassionate"
  | "romantic"
  | "sarcastic";

export type AppearanceMode = "system" | "dark" | "light";
export type GlassStyle = "liquidGlass" | "glass" | "translucent" | "solid";
export type BubbleEdge = "right" | "left";
export type AppLanguage = "ar" | "en";

export type AccentTheme =
  | "aura"
  | "ocean"
  | "emerald"
  | "sunset"
  | "royal"
  | "graphite"
  | "pureWhite"
  | "pureBlack"
  | "custom";

export interface RGBColor {
  r: number;
  g: number;
  b: number;
}

export interface SavedModelProfile {
  id: string;
  name: string;
  provider: AIProvider;
  modelId: string;
  baseUrl?: string | null;
  isAutoFree: boolean;
  /** The profile's own key is a copy of the OpenRouter sign-in key. */
  keyFromSignIn?: boolean;
  createdAt: string;
}

export interface ModelInfo {
  id: string;
  displayName: string;
  isFree: boolean;
  contextLength?: number | null;
}

export interface CustomPrompt {
  id: string;
  title: string;
  instruction: string;
}

export interface HistoryItem {
  id: string;
  actionTitle: string;
  inputPreview: string;
  outputText: string;
  createdAt: string;
}

export type BuiltInExtensionID =
  | "dictionary"
  | "wikipedia"
  | "readAloud"
  | "smartConverter"
  | "webSearch";

export interface ExternalExtension {
  id: string;
  name: string;
  subtitle: string;
  symbolName: string;
  kind: "urlTemplate" | "jsonAPI";
  endpoint: string;
  jsonResponsePath?: string | null;
  isEnabled: boolean;
  showInDock: boolean;
}

export interface CustomGlossaryEntry {
  id: string;
  term: string;
  definition: string;
  category?: string | null;
  example?: string | null;
}

export interface DictionaryEntry {
  partOfSpeech: string;
  definitions: string[];
  synonyms: string[];
  examples: string[];
}

export interface DictionaryResult {
  word: string;
  phonetic?: string | null;
  sourceName: string;
  entries: DictionaryEntry[];
  summaryText?: string | null;
  externalUrl?: string | null;
}

export interface CurrencyConversionItem {
  code: string;
  formatted: string;
}

export interface SmartContextDetection {
  title: string;
  subtitle: string;
  formattedResult: string;
  inlinePreview?: string;
  kind:
    | { type: "hexColor"; hex: string; r: number; g: number; b: number; hslText: string }
    | { type: "currency"; sourceFormatted: string; conversions: CurrencyConversionItem[] }
    | { type: "unitConversion"; sourceFormatted: string; targetFormatted: string }
    | { type: "mathResult"; expression: string; result: string }
    | { type: "formattedJSON"; pretty: string };
}

export type MenuItem = "translate" | "improve" | "understand" | "reply" | "ask";

export interface AppSettings {
  selectedProvider: AIProvider;
  /** The user agreed that "auto" may send text to the free source. */
  freeSourceConsent: boolean;
  /** Base URL each user-set server's key was saved for. Maintained by Rust. */
  keyBaseUrls: Record<string, string>;
  /** The stored OpenRouter key came from the browser sign-in. Maintained by Rust. */
  openrouterSignedIn: boolean;
  modelByProvider: Record<string, string>;
  customBaseUrl: string;
  ollamaBaseUrl: string;
  uiLanguage: AppLanguage;
  defaultTranslateTarget: TranslationLanguage;
  showFloatingBubble: boolean;
  bubbleEdge: BubbleEdge;
  bubbleVerticalRatio: number;
  quickPanelHotkey: string;
  radialHotkey: string;
  /** Reads the text in a part of the screen; empty turns it off. */
  ocrHotkey: string;
  /** Translates a part of the screen in place; empty turns it off. */
  screenHotkey: string;
  dragBubbleToSelectText: boolean;
  translateOnDrop: boolean;
  autoPopupOnTextSelection: boolean;
  appearanceMode: AppearanceMode;
  accentTheme: AccentTheme;
  glassStyle: GlassStyle;
  customAccentRgb: RGBColor;
  radialPopupScale: number;
  translationEngine: TranslationEngine;
  enabledTranslationEngines: TranslationEngine[];
  libreTranslateUrl: string;
  enabledBuiltInExtensions: BuiltInExtensionID[];
  externalExtensions: ExternalExtension[];
  customGlossaries: CustomGlossaryEntry[];
  customPrompts: CustomPrompt[];
  savedModels: SavedModelProfile[];
  activeSavedModelId?: string | null;
  pinnedTranslationLanguages: TranslationLanguage[];
  serviceOrder: WritingAction[];
  disabledServices: WritingAction[];
  customServiceTitles: Record<string, string>;
  customServicePrompts: Record<string, string>;
  autoCheckUpdates: boolean;
  launchAtLogin: boolean;
  autoTranslate: boolean;
  myLanguage: TranslationLanguage;
  otherLanguage: TranslationLanguage;
  /** Ids of the tools in the menu itself; the rest are under "More". */
  menuItems: string[];
  /** Every tool in the user's order; empty until something is moved. */
  toolOrder: string[];
  /** Tools and choices the user hid that have no switch of their own elsewhere. */
  hiddenTools: string[];
  /** "#rrggbb" for the floating icon; blank follows the accent theme. */
  iconColor: string;
  motionSeconds: number;
  opacity: number;
  hideBubbleWhenIdle: boolean;
  /** A pinned free model id; blank switches between them by itself. */
  freeModel: string;
}

export interface UpdateCheckResult {
  hasUpdate: boolean;
  currentVersion: string;
  latestVersion: string;
  title: string;
  notes: string;
  htmlUrl: string;
  downloadUrl?: string | null;
}

export interface MorphFrom {
  dx: number;
  dy: number;
  size: number;
}

export interface MorphRect {
  x: number;
  y: number;
  w: number;
  h: number;
}

export interface OpenRadialPayload {
  text: string;
  x: number;
  y: number;
  smartContext?: SmartContextDetection | null;
  session: number;
  generation?: number;
  isDrop: boolean;
  editable?: boolean | null;
  maxWidth: number;
  maxHeight: number;
  edge?: "left" | "right" | null;
  morphFrom?: MorphFrom | null;
  reduceMotion?: boolean;
  /** The icon was tapped: show the "ask or write" bar instead of the menu. */
  bar?: boolean;
  /** Placed above its paragraph, so it grows upwards. */
  growsUp?: boolean;
  /** Open straight into a translation. */
  autoTranslate?: boolean;
}

export interface RadialClosingPayload {
  generation: number;
  fromBubble: boolean;
  reduceMotion: boolean;
  /** How far below the bar's top the icon sits. */
  barDrop?: number;
}

/** Text read from an image by Windows. */
export interface ImageText {
  text: string;
  /** Windows has no Arabic recogniser installed. */
  arabicMissing: boolean;
  /** It came from the screen snip, whose picture `getLastSnip` returns. */
  captured?: boolean;
  error?: string;
}

export interface OpenQuickPayload {
  /** Set when the text was read from the screen. */
  ocr?: ImageText;
  text?: string;
  outputText?: string;
  lastWasTranslate?: boolean;
  targetLang?: TranslationLanguage;
  actionTitle?: string;
  editable?: boolean | null;
  fromRect?: MorphRect | null;
  reduceMotion?: boolean;
}

export type ErrorClass =
  | "consentRequired"
  | "missingKey"
  | "badKey"
  | "rateLimited"
  | "noCredit"
  | "modelUnavailable"
  | "timeout"
  | "offline"
  | "server"
  | "badRequest"
  | "blocked"
  | "freeExhausted"
  | "freeUnavailable"
  | "imageUnsupported"
  | "cancelled"
  | "signInFailed";

export interface AiError {
  class: ErrorClass;
  /** Raw text from the provider, shown only under "details". */
  detail: string;
  model?: string | null;
}

export interface TestConnectionResult {
  success: boolean;
  resolvedModel: string;
  latencyMs: number;
  usedDefault: boolean;
  error?: AiError | null;
}

export interface PastedKeyOutcome {
  test: TestConnectionResult;
  saved: boolean;
  /** False when the key could only be kept for this session. */
  persisted: boolean;
}

export interface ProviderCatalog {
  default: string;
  suggested: string[];
  retired: string[];
}

export interface Catalog {
  updated: string;
  /** Free models tried by "automatic", in order. */
  auto?: { model: string }[];
  providers: Partial<Record<AIProvider, ProviderCatalog>>;
}
