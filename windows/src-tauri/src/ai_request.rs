//! Builds provider requests and decides which provider/model/key account a run uses. Pure module.

use crate::catalog::Catalog;
use crate::models::{AIProvider, AppSettings};
use serde_json::{json, Value};

#[derive(Debug, Clone)]
pub struct AiRequest {
    pub provider: AIProvider,
    pub base_url: String,
    pub api_key: String,
    pub model: String,
    pub system_prompt: String,
    pub user_prompt: String,
    /// Translate / fix: turn reasoning down where supported.
    pub fast: bool,
    pub reasoning_effort: Option<String>,
}

/// Optional parameters left out after the server rejected them by name.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct Omit {
    pub reasoning: bool,
    pub temperature: bool,
}

impl Omit {
    /// What to drop for the single retry, or None when the 400 does not name an optional parameter.
    pub fn from_rejection(body: &str) -> Option<Omit> {
        let lower = body.to_lowercase();
        let next = Omit {
            reasoning: lower.contains("reasoning") || lower.contains("thinking"),
            temperature: lower.contains("temperature"),
        };
        (next != Omit::default()).then_some(next)
    }
}

fn bare_model(model: &str) -> String {
    model.rsplit('/').next().unwrap_or(model).to_lowercase()
}

fn major_version(rest: &str) -> Option<u32> {
    rest.chars()
        .take_while(char::is_ascii_digit)
        .collect::<String>()
        .parse()
        .ok()
}

/// `gpt-5` and later plus the o-series: reasoning models that reject a custom temperature.
fn is_openai_reasoning(model: &str) -> bool {
    let m = bare_model(model);
    if let Some(rest) = m.strip_prefix("gpt-") {
        return major_version(rest).map_or(false, |n| n >= 5);
    }
    ["o1", "o3", "o4"].iter().any(|p| m.starts_with(p))
}

fn gemini_thinking(model: &str) -> Option<Value> {
    let m = bare_model(model);
    if m.starts_with("gemini-2.5-flash") {
        return Some(json!({ "thinkingBudget": 0, "includeThoughts": false }));
    }
    let rest = m.strip_prefix("gemini-")?;
    let modern = major_version(rest).map_or(false, |n| n >= 3) || m.ends_with("-latest");
    modern.then(|| json!({ "thinkingLevel": "MINIMAL", "includeThoughts": false }))
}

impl AiRequest {
    pub fn endpoint(&self) -> String {
        let base = self.base_url.trim().trim_end_matches('/');
        match self.provider {
            AIProvider::Gemini => {
                let model =
                    urlencoding::encode(self.model.trim_start_matches("models/")).into_owned();
                format!("{base}/models/{model}:streamGenerateContent?alt=sse")
            }
            AIProvider::Anthropic => format!("{base}/messages"),
            _ => format!("{base}/chat/completions"),
        }
    }

    pub fn body(&self, omit: Omit) -> Value {
        let has_system = !self.system_prompt.trim().is_empty();
        match self.provider {
            AIProvider::Gemini => {
                let mut body = json!({
                    "contents": [{ "role": "user", "parts": [{ "text": self.user_prompt }] }]
                });
                if has_system {
                    body["systemInstruction"] =
                        json!({ "parts": [{ "text": self.system_prompt }] });
                }
                if self.fast {
                    let mut config = json!({});
                    if !omit.temperature {
                        config["temperature"] = json!(0.1);
                    }
                    if let (Some(thinking), false) = (gemini_thinking(&self.model), omit.reasoning)
                    {
                        config["thinkingConfig"] = thinking;
                    }
                    body["generationConfig"] = config;
                }
                body
            }
            AIProvider::Anthropic => {
                let mut body = json!({
                    "model": self.model,
                    "max_tokens": 4096,
                    "stream": true,
                    "messages": [{ "role": "user", "content": self.user_prompt }]
                });
                if has_system {
                    body["system"] = json!(self.system_prompt);
                }
                body
            }
            _ => {
                let mut messages = vec![];
                if has_system {
                    messages.push(json!({ "role": "system", "content": self.system_prompt }));
                }
                messages.push(json!({ "role": "user", "content": self.user_prompt }));
                let mut body = json!({ "model": self.model, "stream": true, "messages": messages });

                let openai_reasoning = is_openai_reasoning(&self.model);
                let low_effort = self.fast
                    && (openai_reasoning || bare_model(&self.model).starts_with("gpt-oss"));
                let effort = self
                    .reasoning_effort
                    .clone()
                    .or_else(|| low_effort.then(|| "low".to_string()));
                if let (Some(effort), false) = (effort, omit.reasoning) {
                    body["reasoning_effort"] = json!(effort);
                }
                if self.fast && !openai_reasoning && !omit.temperature {
                    body["temperature"] = json!(0.1);
                }
                body
            }
        }
    }
}

/// Provider, model and key accounts for the next run, taken from saved settings.
#[derive(Debug, Clone, PartialEq)]
pub struct Target {
    pub provider: AIProvider,
    pub model: String,
    pub base_url: String,
    /// Secure-store accounts to try in order.
    pub key_accounts: Vec<String>,
}

pub fn base_url_for(provider: AIProvider, settings: &AppSettings) -> String {
    let custom = match provider {
        AIProvider::Ollama => settings.ollama_base_url.trim(),
        AIProvider::Custom => settings.custom_base_url.trim(),
        _ => "",
    };
    if custom.is_empty() {
        provider.default_base_url()
    } else {
        custom
    }
    .to_string()
}

pub fn resolve_target(settings: &AppSettings, catalog: &Catalog) -> Target {
    let profile = settings
        .active_saved_model_id
        .as_deref()
        .and_then(|id| settings.saved_models.iter().find(|m| m.id == id));
    let provider = profile.map_or(settings.selected_provider, |p| p.provider);
    let requested = profile.map_or_else(
        || {
            settings
                .model_by_provider
                .get(provider.raw_id())
                .cloned()
                .unwrap_or_default()
        },
        |p| p.model_id.clone(),
    );
    let base_url = profile
        .and_then(|p| p.base_url.clone())
        .filter(|u| !u.trim().is_empty())
        .unwrap_or_else(|| base_url_for(provider, settings));
    let mut key_accounts = vec![];
    if let Some(p) = profile {
        key_accounts.push(format!("profile:{}", p.id));
    }
    key_accounts.push(provider.raw_id().to_string());
    Target {
        provider,
        model: catalog.resolve_model(provider, &requested),
        base_url,
        key_accounts,
    }
}

/// Provider guessed from a pasted key. Plain `sk-` is ambiguous, so it returns None.
pub fn detect_provider_from_key(key: &str) -> Option<AIProvider> {
    let k = key.trim();
    [
        ("sk-or-", AIProvider::Openrouter),
        ("sk-ant-", AIProvider::Anthropic),
        ("sk-proj-", AIProvider::Openai),
        ("gsk_", AIProvider::Groq),
        ("AIza", AIProvider::Gemini),
        ("xai-", AIProvider::Xai),
        ("freellmapi-", AIProvider::Custom),
    ]
    .iter()
    .find(|(prefix, _)| k.starts_with(prefix))
    .map(|(_, p)| *p)
}

/// Drops ids that cannot answer a chat request (embeddings, speech, images...).
pub fn is_chat_model_id(id: &str) -> bool {
    let lower = id.to_lowercase();
    ![
        "embed",
        "tts",
        "whisper",
        "dall-e",
        "moderation",
        "transcribe",
        "realtime",
        "sora",
        "imagen",
        "lyria",
        "veo-",
        "-image",
        "nano-banana",
        "aqa",
        "robotics",
        "computer-use",
        "prompt-guard",
        "safeguard",
        "orpheus",
        "-live",
        ":batch",
        ":tee",
    ]
    .iter()
    .any(|x| lower.contains(x))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::bundled;
    use crate::models::SavedModelProfile;

    fn req(provider: AIProvider, model: &str, fast: bool) -> AiRequest {
        AiRequest {
            provider,
            base_url: "https://example.com/v1/".into(),
            api_key: String::new(),
            model: model.into(),
            system_prompt: "sys".into(),
            user_prompt: "hi".into(),
            fast,
            reasoning_effort: None,
        }
    }

    #[test]
    fn fast_requests_turn_reasoning_down_only_where_supported() {
        let b = req(AIProvider::Openai, "gpt-6-luna", true).body(Omit::default());
        assert_eq!(b["reasoning_effort"], "low");
        assert!(b.get("temperature").is_none());

        let b = req(AIProvider::Groq, "openai/gpt-oss-20b", true).body(Omit::default());
        assert_eq!(b["reasoning_effort"], "low");
        assert_eq!(b["temperature"], 0.1);

        let b = req(AIProvider::Openai, "gpt-4.1-mini", true).body(Omit::default());
        assert!(b.get("reasoning_effort").is_none());
        assert_eq!(b["temperature"], 0.1);

        let b = req(AIProvider::Openai, "gpt-6-luna", false).body(Omit::default());
        assert!(b.get("reasoning_effort").is_none());
    }

    #[test]
    fn gemini_thinking_is_minimal_and_can_be_omitted() {
        let r = req(AIProvider::Gemini, "gemini-3.6-flash", true);
        assert_eq!(
            r.body(Omit::default())["generationConfig"]["thinkingConfig"]["thinkingLevel"],
            "MINIMAL"
        );
        let omit = Omit::from_rejection("Unknown name \"thinkingLevel\"").unwrap();
        assert!(r.body(omit)["generationConfig"]
            .get("thinkingConfig")
            .is_none());
        let gemma = req(AIProvider::Gemini, "gemma-4-31b-it", true).body(Omit::default());
        assert!(gemma["generationConfig"].get("thinkingConfig").is_none());
        assert!(r
            .endpoint()
            .ends_with("/v1/models/gemini-3.6-flash:streamGenerateContent?alt=sse"));
    }

    #[test]
    fn retry_only_drops_the_named_parameter() {
        assert_eq!(Omit::from_rejection("messages is required"), None);
        assert_eq!(
            Omit::from_rejection("'temperature' is not supported"),
            Some(Omit {
                reasoning: false,
                temperature: true
            })
        );
    }

    #[test]
    fn target_uses_active_profile_then_provider_and_maps_retired_models() {
        let cat = bundled();
        let mut s = AppSettings::default();
        assert_eq!(resolve_target(&s, &cat).provider, AIProvider::Auto);

        s.selected_provider = AIProvider::Groq;
        s.model_by_provider
            .insert("groq".into(), "llama-3.3-70b-versatile".into());
        let t = resolve_target(&s, &cat);
        assert_eq!(t.model, cat.default_model(AIProvider::Groq).unwrap());
        assert_eq!(t.key_accounts, ["groq"]);

        s.saved_models.push(SavedModelProfile {
            id: "p1".into(),
            name: "x".into(),
            provider: AIProvider::Custom,
            model_id: "auto".into(),
            base_url: Some("http://localhost:3001/v1".into()),
            is_auto_free: false,
            created_at: String::new(),
        });
        s.active_saved_model_id = Some("p1".into());
        let t = resolve_target(&s, &cat);
        assert_eq!((t.provider, t.model.as_str()), (AIProvider::Custom, "auto"));
        assert_eq!(t.base_url, "http://localhost:3001/v1");
        assert_eq!(t.key_accounts, ["profile:p1", "custom"]);
    }

    #[test]
    fn detects_provider_from_key_prefix() {
        assert_eq!(
            detect_provider_from_key(" sk-or-v1-abc "),
            Some(AIProvider::Openrouter)
        );
        assert_eq!(
            detect_provider_from_key("sk-ant-api03"),
            Some(AIProvider::Anthropic)
        );
        assert_eq!(
            detect_provider_from_key("sk-proj-x"),
            Some(AIProvider::Openai)
        );
        assert_eq!(detect_provider_from_key("gsk_x"), Some(AIProvider::Groq));
        assert_eq!(detect_provider_from_key("AIzaSy"), Some(AIProvider::Gemini));
        assert_eq!(detect_provider_from_key("xai-1"), Some(AIProvider::Xai));
        assert_eq!(detect_provider_from_key("sk-1234"), None);
    }

    #[test]
    fn filters_non_chat_models() {
        assert!(is_chat_model_id("gemini-3.6-flash"));
        assert!(!is_chat_model_id("gemini-embedding-001"));
        assert!(!is_chat_model_id("whisper-large-v3"));
        assert!(!is_chat_model_id("google/gemini-4-neon:batch"));
    }
}
