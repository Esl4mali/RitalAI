use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AIProvider {
    /// "Automatic (free)": keyless, used only after the user agreed to the free source.
    Auto,
    Gemini,
    Openai,
    Anthropic,
    Openrouter,
    Deepseek,
    Xai,
    Groq,
    Mistral,
    Ollama,
    Custom,
}

impl AIProvider {
    pub fn default_base_url(self) -> &'static str {
        match self {
            // The free source's host is fixed in `catalog::auto_source_base_url`.
            AIProvider::Auto => "",
            AIProvider::Gemini => "https://generativelanguage.googleapis.com/v1beta",
            AIProvider::Openai => "https://api.openai.com/v1",
            AIProvider::Anthropic => "https://api.anthropic.com/v1",
            AIProvider::Openrouter => "https://openrouter.ai/api/v1",
            AIProvider::Deepseek => "https://api.deepseek.com/v1",
            AIProvider::Xai => "https://api.x.ai/v1",
            AIProvider::Groq => "https://api.groq.com/openai/v1",
            AIProvider::Mistral => "https://api.mistral.ai/v1",
            AIProvider::Ollama | AIProvider::Custom => "http://localhost:11434/v1",
        }
    }

    /// Id used in settings, the catalogue and the secure store. Matches the serde name.
    pub fn raw_id(self) -> &'static str {
        match self {
            AIProvider::Auto => "auto",
            AIProvider::Gemini => "gemini",
            AIProvider::Openai => "openai",
            AIProvider::Anthropic => "anthropic",
            AIProvider::Openrouter => "openrouter",
            AIProvider::Deepseek => "deepseek",
            AIProvider::Xai => "xai",
            AIProvider::Groq => "groq",
            AIProvider::Mistral => "mistral",
            AIProvider::Ollama => "ollama",
            AIProvider::Custom => "custom",
        }
    }

    pub fn requires_api_key(self) -> bool {
        !matches!(self, AIProvider::Auto | AIProvider::Ollama | AIProvider::Custom)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TranslationEngine {
    GoogleDirect,
    MyMemory,
    LibreTranslate,
    AiModel,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TranslationLanguage {
    Auto,
    Arabic,
    English,
    French,
    Spanish,
    German,
    Turkish,
    Italian,
    Portuguese,
    Russian,
    Chinese,
    Japanese,
    Korean,
    Hindi,
    Urdu,
    Persian,
    Dutch,
    Indonesian,
    Polish,
    Swedish,
    Greek,
    Ukrainian,
}

impl TranslationLanguage {
    pub fn iso_code(self) -> &'static str {
        match self {
            TranslationLanguage::Auto => "auto",
            TranslationLanguage::Arabic => "ar",
            TranslationLanguage::English => "en",
            TranslationLanguage::French => "fr",
            TranslationLanguage::Spanish => "es",
            TranslationLanguage::German => "de",
            TranslationLanguage::Turkish => "tr",
            TranslationLanguage::Italian => "it",
            TranslationLanguage::Portuguese => "pt",
            TranslationLanguage::Russian => "ru",
            TranslationLanguage::Chinese => "zh-CN",
            TranslationLanguage::Japanese => "ja",
            TranslationLanguage::Korean => "ko",
            TranslationLanguage::Hindi => "hi",
            TranslationLanguage::Urdu => "ur",
            TranslationLanguage::Persian => "fa",
            TranslationLanguage::Dutch => "nl",
            TranslationLanguage::Indonesian => "id",
            TranslationLanguage::Polish => "pl",
            TranslationLanguage::Swedish => "sv",
            TranslationLanguage::Greek => "el",
            TranslationLanguage::Ukrainian => "uk",
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RGBColor {
    pub r: f64,
    pub g: f64,
    pub b: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SavedModelProfile {
    pub id: String,
    pub name: String,
    pub provider: AIProvider,
    pub model_id: String,
    pub base_url: Option<String>,
    pub is_auto_free: bool,
    pub created_at: String,
    /// The profile's own key is a copy of the OpenRouter sign-in key, so signing out deletes it.
    #[serde(default)]
    pub key_from_sign_in: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ModelInfo {
    pub id: String,
    pub display_name: String,
    pub is_free: bool,
    pub context_length: Option<u64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CustomPrompt {
    pub id: String,
    pub title: String,
    pub instruction: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryItem {
    pub id: String,
    pub action_title: String,
    pub input_preview: String,
    pub output_text: String,
    pub created_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExternalExtension {
    pub id: String,
    pub name: String,
    pub subtitle: String,
    pub symbol_name: String,
    pub kind: String,
    pub endpoint: String,
    pub json_response_path: Option<String>,
    pub is_enabled: bool,
    pub show_in_dock: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CustomGlossaryEntry {
    pub id: String,
    pub term: String,
    pub definition: String,
    pub category: Option<String>,
    pub example: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DictionaryEntry {
    pub part_of_speech: String,
    pub definitions: Vec<String>,
    pub synonyms: Vec<String>,
    pub examples: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DictionaryResult {
    pub word: String,
    pub phonetic: Option<String>,
    pub source_name: String,
    pub entries: Vec<DictionaryEntry>,
    pub summary_text: Option<String>,
    pub external_url: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CurrencyConversionItem {
    pub code: String,
    pub formatted: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "camelCase")]
pub enum SmartContextKind {
    HexColor { hex: String, r: f64, g: f64, b: f64, hsl_text: String },
    Currency { source_formatted: String, conversions: Vec<CurrencyConversionItem> },
    UnitConversion { source_formatted: String, target_formatted: String },
    MathResult { expression: String, result: String },
    FormattedJSON { pretty: String },
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SmartContextDetection {
    pub title: String,
    pub subtitle: String,
    pub formatted_result: String,
    #[serde(rename = "inlinePreview", default)]
    pub inline_preview: String,
    pub kind: SmartContextKind,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct AppSettings {
    pub selected_provider: AIProvider,
    /// The user agreed to send text to the keyless free source, which may store it.
    pub free_source_consent: bool,
    /// Base URL each user-set server's key was saved for. The key is never sent elsewhere.
    pub key_base_urls: HashMap<String, String>,
    /// The stored OpenRouter key came from the browser sign-in, not from pasting.
    pub openrouter_signed_in: bool,
    pub model_by_provider: HashMap<String, String>,
    pub custom_base_url: String,
    pub ollama_base_url: String,
    pub ui_language: String,
    pub default_translate_target: TranslationLanguage,
    pub show_floating_bubble: bool,
    pub bubble_edge: String,
    #[serde(default = "default_bubble_ratio")]
    pub bubble_vertical_ratio: f64,
    pub quick_panel_hotkey: String,
    pub radial_hotkey: String,
    /// Reads the text in a part of the screen; empty turns it off.
    #[serde(default = "default_ocr_hotkey")]
    pub ocr_hotkey: String,
    pub drag_bubble_to_select_text: bool,
    /// Off by default: a drop only opens the popup and sends nothing.
    pub translate_on_drop: bool,
    pub auto_popup_on_text_selection: bool,
    pub appearance_mode: String,
    pub accent_theme: String,
    pub glass_style: String,
    pub custom_accent_rgb: RGBColor,
    pub radial_popup_scale: f64,
    pub translation_engine: TranslationEngine,
    pub enabled_translation_engines: Vec<TranslationEngine>,
    pub libre_translate_url: String,
    pub enabled_built_in_extensions: Vec<String>,
    pub external_extensions: Vec<ExternalExtension>,
    pub custom_glossaries: Vec<CustomGlossaryEntry>,
    pub custom_prompts: Vec<CustomPrompt>,
    pub saved_models: Vec<SavedModelProfile>,
    pub active_saved_model_id: Option<String>,
    #[serde(default = "default_pinned_languages")]
    pub pinned_translation_languages: Vec<TranslationLanguage>,
    #[serde(default = "default_service_order")]
    pub service_order: Vec<String>,
    #[serde(default)]
    pub disabled_services: Vec<String>,
    #[serde(default)]
    pub custom_service_titles: HashMap<String, String>,
    #[serde(default)]
    pub custom_service_prompts: HashMap<String, String>,
    #[serde(default = "default_true")]
    pub auto_check_updates: bool,
    #[serde(default)]
    pub launch_at_login: bool,
    /// Translate by itself when the menu opens.
    #[serde(default = "default_true")]
    pub auto_translate: bool,
    /// Auto translation goes between these two.
    #[serde(default = "default_my_language")]
    pub my_language: TranslationLanguage,
    #[serde(default = "default_other_language")]
    pub other_language: TranslationLanguage,
    /// Grid tiles before "More".
    #[serde(default = "default_menu_items")]
    pub menu_items: Vec<String>,
    /// Every tool in the user's order; empty until something is moved.
    #[serde(default)]
    pub tool_order: Vec<String>,
    /// Tools and choices the user hid that have no switch of their own elsewhere.
    #[serde(default)]
    pub hidden_tools: Vec<String>,
    /// "#rrggbb" for the floating icon; blank follows the accent theme.
    #[serde(default)]
    pub icon_color: String,
    /// Length of the icon motion, seconds.
    #[serde(default = "default_motion_seconds")]
    pub motion_seconds: f64,
    /// Opacity of the icon and the popups.
    #[serde(default = "default_opacity")]
    pub opacity: f64,
    #[serde(default = "default_true")]
    pub hide_bubble_when_idle: bool,
    /// A pinned free model id; blank switches between them by itself.
    #[serde(default)]
    pub free_model: String,
}

fn default_true() -> bool {
    true
}

fn default_my_language() -> TranslationLanguage {
    TranslationLanguage::Arabic
}

fn default_other_language() -> TranslationLanguage {
    TranslationLanguage::English
}

fn default_menu_items() -> Vec<String> {
    ["translate", "understand", "reply", "ask"].map(String::from).to_vec()
}

fn default_motion_seconds() -> f64 {
    0.9
}

fn default_opacity() -> f64 {
    1.0
}

fn default_ocr_hotkey() -> String {
    "Alt+Shift+O".into()
}

fn default_bubble_ratio() -> f64 {
    0.48
}

fn default_pinned_languages() -> Vec<TranslationLanguage> {
    vec![
        TranslationLanguage::Auto,
        TranslationLanguage::Arabic,
        TranslationLanguage::English,
        TranslationLanguage::French,
        TranslationLanguage::Spanish,
        TranslationLanguage::German,
        TranslationLanguage::Turkish,
    ]
}

pub fn default_service_order() -> Vec<String> {
    vec![
        "translate".into(),
        "fixGrammar".into(),
        "rewrite".into(),
        "paraphrase".into(),
        "summarize".into(),
        "expand".into(),
        "explain".into(),
        "smartReply".into(),
        "toneChange".into(),
    ]
}

impl Default for AppSettings {
    fn default() -> Self {
        Self {
            selected_provider: AIProvider::Auto,
            free_source_consent: false,
            key_base_urls: HashMap::new(),
            openrouter_signed_in: false,
            model_by_provider: HashMap::new(),
            custom_base_url: "http://localhost:11434/v1".into(),
            ollama_base_url: "http://localhost:11434/v1".into(),
            ui_language: "ar".into(),
            default_translate_target: TranslationLanguage::Auto,
            show_floating_bubble: true,
            bubble_edge: "right".into(),
            bubble_vertical_ratio: 0.48,
            quick_panel_hotkey: "Ctrl+Shift+Space".into(),
            radial_hotkey: "Alt+Shift+T".into(),
            ocr_hotkey: default_ocr_hotkey(),
            drag_bubble_to_select_text: true,
            translate_on_drop: false,
            auto_popup_on_text_selection: true,
            appearance_mode: "dark".into(),
            accent_theme: "aura".into(),
            glass_style: "liquidGlass".into(),
            custom_accent_rgb: RGBColor { r: 34.0, g: 211.0, b: 238.0 },
            radial_popup_scale: 1.0,
            translation_engine: TranslationEngine::GoogleDirect,
            enabled_translation_engines: vec![
                TranslationEngine::GoogleDirect,
                TranslationEngine::MyMemory,
                TranslationEngine::AiModel,
            ],
            libre_translate_url: "http://localhost:5000".into(),
            enabled_built_in_extensions: vec![
                "dictionary".into(),
                "wikipedia".into(),
                "readAloud".into(),
                "smartConverter".into(),
                "webSearch".into(),
            ],
            external_extensions: vec![
                ExternalExtension {
                    id: "A0100000-0000-0000-0000-000000000001".into(),
                    name: "معجم المعاني".into(),
                    subtitle: "قاموس عربي / إنجليزي".into(),
                    symbol_name: "book".into(),
                    kind: "urlTemplate".into(),
                    endpoint: "https://www.almaany.com/ar/dict/ar-en/{text}/".into(),
                    json_response_path: None,
                    is_enabled: true,
                    show_in_dock: false,
                },
                ExternalExtension {
                    id: "A0100000-0000-0000-0000-000000000002".into(),
                    name: "Reverso Context".into(),
                    subtitle: "أمثلة ترجمة في السياق".into(),
                    symbol_name: "search".into(),
                    kind: "urlTemplate".into(),
                    endpoint: "https://context.reverso.net/translation/english-arabic/{text}".into(),
                    json_response_path: None,
                    is_enabled: true,
                    show_in_dock: false,
                },
                ExternalExtension {
                    id: "A0100000-0000-0000-0000-000000000003".into(),
                    name: "Perplexity AI".into(),
                    subtitle: "بحث ذكي فوري".into(),
                    symbol_name: "sparkles".into(),
                    kind: "urlTemplate".into(),
                    endpoint: "https://www.perplexity.ai/search?q={text}".into(),
                    json_response_path: None,
                    is_enabled: true,
                    show_in_dock: false,
                },
            ],
            custom_glossaries: vec![],
            custom_prompts: vec![
                CustomPrompt {
                    id: "prompt-tashkeel".into(),
                    title: "تشكيل كامل للنص".into(),
                    instruction: "اضبط النص العربي التالي بالتشكيل الكامل الصحيح نحوياً وصرفياً مع الحفاظ على المعنى.".into(),
                },
                CustomPrompt {
                    id: "prompt-bullets".into(),
                    title: "تحويل لنقاط واضحة".into(),
                    instruction: "حوّل النص التالي إلى نقاط مختصرة ومرتبة يسهل قراءتها.".into(),
                },
            ],
            saved_models: vec![],
            active_saved_model_id: None,
            pinned_translation_languages: default_pinned_languages(),
            service_order: default_service_order(),
            disabled_services: vec![],
            custom_service_titles: HashMap::new(),
            custom_service_prompts: HashMap::new(),
            auto_translate: true,
            my_language: default_my_language(),
            other_language: default_other_language(),
            menu_items: default_menu_items(),
            tool_order: vec![],
            hidden_tools: vec![],
            icon_color: String::new(),
            motion_seconds: default_motion_seconds(),
            opacity: default_opacity(),
            hide_bubble_when_idle: true,
            free_model: String::new(),
            auto_check_updates: true,
            launch_at_login: false,
        }
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TestConnectionResult {
    pub success: bool,
    pub resolved_model: String,
    pub latency_ms: u64,
    /// The requested model was unavailable and the provider default answered instead.
    pub used_default: bool,
    pub error: Option<crate::ai_error::AiError>,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MorphFrom {
    pub dx: f64,
    pub dy: f64,
    pub size: f64,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MorphRect {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RadialClosingPayload {
    pub generation: u64,
    pub from_bubble: bool,
    pub reduce_motion: bool,
    /// How far below the bar's top the icon sits, logical pixels.
    pub bar_drop: f64,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OpenQuickPayload {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub text: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub output_text: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub last_was_translate: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub target_lang: Option<TranslationLanguage>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub action_title: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub editable: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub from_rect: Option<MorphRect>,
    pub reduce_motion: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OpenRadialPayload {
    pub text: String,
    pub x: i32,
    pub y: i32,
    pub smart_context: Option<SmartContextDetection>,
    /// Sent back with the measured size, so a late answer can't move a newer popup.
    pub session: u64,
    pub generation: u64,
    pub is_drop: bool,
    pub editable: Option<bool>,
    /// Largest logical size that fits this screen.
    pub max_width: f64,
    pub max_height: f64,
    pub edge: Option<String>,
    pub morph_from: Option<MorphFrom>,
    pub reduce_motion: bool,
    /// The icon was tapped: show the "ask or write" bar instead of the menu.
    pub bar: bool,
    /// Placed above its paragraph, so it grows upwards.
    pub grows_up: bool,
    /// Open straight into a translation.
    pub auto_translate: bool,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_service_order_includes_paraphrase_after_rewrite() {
        let order = default_service_order();
        assert_eq!(order.len(), 9);
        let rewrite_idx = order.iter().position(|s| s == "rewrite").expect("rewrite missing");
        assert_eq!(order.get(rewrite_idx + 1).map(String::as_str), Some("paraphrase"));
    }
}
