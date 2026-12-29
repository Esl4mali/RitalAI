//! Builds provider requests and decides which provider/model/key account a run uses. Pure module.

use crate::catalog::Catalog;
use crate::models::{AIProvider, AppSettings};
use crate::url_policy;
use serde_json::{json, Value};

#[derive(Debug, Clone)]
pub struct AiRequest {
    pub provider: AIProvider,
    pub base_url: String,
    pub api_key: String,
    pub model: String,
    pub system_prompt: String,
    pub user_prompt: String,
    /// A base64 JPEG that goes with the prompt.
    pub image: Option<String>,
    /// Translate / fix: turn reasoning down where supported.
    pub fast: bool,
    pub reasoning_effort: Option<String>,
}

const IMAGE_MIME: &str = "image/jpeg";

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
                let mut parts = vec![json!({ "text": self.user_prompt })];
                if let Some(image) = &self.image {
                    parts.push(json!({ "inline_data": { "mime_type": IMAGE_MIME, "data": image } }));
                }
                let mut body = json!({ "contents": [{ "role": "user", "parts": parts }] });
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
                let content = match &self.image {
                    Some(image) => json!([
                        { "type": "image", "source": { "type": "base64", "media_type": IMAGE_MIME, "data": image } },
                        { "type": "text", "text": self.user_prompt }
                    ]),
                    None => json!(self.user_prompt),
                };
                let mut body = json!({
                    "model": self.model,
                    "max_tokens": 4096,
                    "stream": true,
                    "messages": [{ "role": "user", "content": content }]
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
                let content = match &self.image {
                    Some(image) => json!([
                        { "type": "text", "text": self.user_prompt },
                        { "type": "image_url", "image_url": { "url": format!("data:{IMAGE_MIME};base64,{image}") } }
                    ]),
                    None => json!(self.user_prompt),
                };
                messages.push(json!({ "role": "user", "content": content }));
                let mut body = json!({ "model": self.model, "stream": true, "messages": messages });

                let openai_reasoning = is_openai_reasoning(&self.model);
                let bare = bare_model(&self.model);
                let low_effort = self.fast && (openai_reasoning || bare.starts_with("gpt-oss"));
                let effort = self.reasoning_effort.clone().or_else(|| {
                    if low_effort {
                        Some("low".to_string())
                    } else if self.fast
                        && self.provider == AIProvider::Openrouter
                        && bare.contains("nemotron")
                    {
                        Some("none".to_string())
                    } else {
                        None
                    }
                });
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

/// Scheme and host are case-insensitive and a trailing slash means nothing.
fn normalized_url(url: &str) -> String {
    let trimmed = url.trim().trim_end_matches('/');
    if let Ok(parsed) = reqwest::Url::parse(trimmed) {
        let host = parsed.host_str().unwrap_or("").to_lowercase();
        let port = parsed.port().map(|p| format!(":{p}")).unwrap_or_default();
        let path = parsed.path().trim_end_matches('/');
        return format!("{}://{host}{port}{path}", parsed.scheme().to_lowercase());
    }
    let (scheme, rest) = trimmed.split_once("://").unwrap_or(("", trimmed));
    let (host, path) = rest.split_at(rest.find('/').unwrap_or(rest.len()));
    format!("{}://{}{path}", scheme.to_lowercase(), host.to_lowercase())
}

/// Whether the provider-level key may be sent to `base_url`: only to the server it was saved for.
/// Fails CLOSED (`false`) for user-configurable servers (`Custom`, `Ollama`) when `key_base_urls`
/// lacks an explicit binding.
pub fn provider_key_fits(provider: AIProvider, base_url: &str, settings: &AppSettings) -> bool {
    if has_user_base_url(provider) {
        let Some(saved_for) = settings.key_base_urls.get(provider.raw_id()) else {
            return false;
        };
        if saved_for.trim().is_empty() {
            return false;
        }
        return normalized_url(base_url) == normalized_url(saved_for);
    }
    let saved_for = settings
        .key_base_urls
        .get(provider.raw_id())
        .map(String::as_str)
        .unwrap_or_else(|| provider.default_base_url());
    normalized_url(base_url) == normalized_url(saved_for)
}

/// Providers whose address the user can change.
pub fn has_user_base_url(provider: AIProvider) -> bool {
    matches!(provider, AIProvider::Ollama | AIProvider::Custom)
}

/// Ollama anywhere, or a custom server on this PC.
pub fn is_local_server(provider: AIProvider, base_url: &str) -> bool {
    provider == AIProvider::Ollama || (provider == AIProvider::Custom && url_policy::is_loopback_url(base_url))
}

/// Provider a pasted key belongs to. None = the user has to choose.
pub fn provider_for_key(key: &str, selected: AIProvider) -> Option<AIProvider> {
    if key.trim().is_empty() {
        return None;
    }
    detect_provider_from_key(key).or_else(|| {
        (selected.requires_api_key() || selected == AIProvider::Custom).then_some(selected)
    })
}

/// Saved OpenRouter profiles whose own key goes away with a sign-out: copies of the sign-in key.
/// A different key the user entered for a profile stays.
pub fn profiles_to_sign_out(
    settings: &AppSettings,
    signed_in_key: &str,
    key_of: impl Fn(&str) -> String,
) -> Vec<String> {
    settings
        .saved_models
        .iter()
        .filter(|p| p.provider == AIProvider::Openrouter)
        .filter(|p| {
            p.key_from_sign_in
                || (!signed_in_key.is_empty()
                    && key_of(&format!("profile:{}", p.id)) == signed_in_key)
        })
        .map(|p| p.id.clone())
        .collect()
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
        let profile_url_bound = !has_user_base_url(p.provider)
            || p.base_url
                .as_deref()
                .is_some_and(|u| !u.trim().is_empty() && normalized_url(u) == normalized_url(&base_url));
        if profile_url_bound {
            key_accounts.push(format!("profile:{}", p.id));
        }
    }
    if provider_key_fits(provider, &base_url, settings) {
        key_accounts.push(provider.raw_id().to_string());
    }
    Target {
        provider,
        model: catalog.resolve_model(provider, &requested),
        base_url,
        key_accounts,
    }
}

/// Default address of a FreeLLMAPI server running on this PC.
pub const FREE_LLM_API_URL: &str = "http://localhost:3001/v1";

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
            image: None,
            fast,
            reasoning_effort: None,
        }
    }

    #[test]
    fn an_image_travels_in_each_providers_own_shape() {
        let body = |provider| {
            let mut r = req(provider, "m", false);
            assert!(!r.body(Omit::default()).to_string().contains("image"));
            r.image = Some("QUJD".into());
            r.body(Omit::default())
        };
        let gemini = body(AIProvider::Gemini);
        assert_eq!(gemini["contents"][0]["parts"][0]["text"], "hi");
        assert_eq!(gemini["contents"][0]["parts"][1]["inline_data"]["data"], "QUJD");
        let claude = body(AIProvider::Anthropic);
        assert_eq!(claude["messages"][0]["content"][0]["source"]["media_type"], "image/jpeg");
        assert_eq!(claude["messages"][0]["content"][1]["text"], "hi");
        let openai = body(AIProvider::Openai);
        assert_eq!(openai["messages"][1]["content"][0]["text"], "hi");
        assert_eq!(openai["messages"][1]["content"][1]["image_url"]["url"], "data:image/jpeg;base64,QUJD");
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
            key_from_sign_in: false,
        });
        s.active_saved_model_id = Some("p1".into());
        let t = resolve_target(&s, &cat);
        assert_eq!((t.provider, t.model.as_str()), (AIProvider::Custom, "auto"));
        assert_eq!(t.base_url, "http://localhost:3001/v1");
        // The provider-level key was not bound yet (fails closed).
        assert_eq!(t.key_accounts, ["profile:p1"]);
        s.key_base_urls
            .insert("custom".into(), "HTTP://LocalHost:3001/v1/".into());
        assert_eq!(
            resolve_target(&s, &cat).key_accounts,
            ["profile:p1", "custom"]
        );
    }

    #[test]
    fn a_custom_key_stays_with_the_server_it_was_saved_for() {
        let mut s = AppSettings {
            selected_provider: AIProvider::Custom,
            custom_base_url: "https://one.example/v1".into(),
            ..Default::default()
        };
        s.key_base_urls
            .insert("custom".into(), s.custom_base_url.clone());
        assert_eq!(resolve_target(&s, &bundled()).key_accounts, ["custom"]);
        s.custom_base_url = "https://two.example/v1".into();
        assert!(resolve_target(&s, &bundled()).key_accounts.is_empty());
        assert!(!provider_key_fits(
            AIProvider::Custom,
            "http://one.example/v1",
            &s
        ));
    }

    #[test]
    fn recognises_servers_on_this_pc() {
        let local = |url| is_local_server(AIProvider::Custom, url);
        assert!(local("http://localhost:3001/v1"));
        assert!(local("http://127.0.0.9/v1"));
        assert!(local("http://[::1]:8080/v1"));
        assert!(!local("https://localhost.evil.com/v1"));
        assert!(!local("https://127.0.0.1@evil.com/v1"));
        assert!(!local("http://192.168.1.5/v1"));
        assert!(is_local_server(
            AIProvider::Ollama,
            "http://192.168.1.5:11434/v1"
        ));
    }

    #[test]
    fn ambiguous_keys_go_to_the_selected_provider_or_ask() {
        assert_eq!(
            provider_for_key("sk-123", AIProvider::Deepseek),
            Some(AIProvider::Deepseek)
        );
        assert_eq!(provider_for_key("sk-123", AIProvider::Auto), None);
        assert_eq!(
            provider_for_key("gsk_1", AIProvider::Auto),
            Some(AIProvider::Groq)
        );
        assert_eq!(provider_for_key("  ", AIProvider::Openai), None);
    }

    #[test]
    fn sign_out_removes_copies_but_keeps_a_users_own_key() {
        let profile = |id: &str, provider, key_from_sign_in| SavedModelProfile {
            id: id.into(),
            name: id.into(),
            provider,
            model_id: String::new(),
            base_url: None,
            is_auto_free: false,
            created_at: String::new(),
            key_from_sign_in,
        };
        let s = AppSettings {
            saved_models: vec![
                profile("same", AIProvider::Openrouter, false),
                profile("older-sign-in", AIProvider::Openrouter, true),
                profile("own", AIProvider::Openrouter, false),
                profile("none", AIProvider::Openrouter, false),
                profile("groq", AIProvider::Groq, false),
            ],
            ..Default::default()
        };
        let key_of = |account: &str| {
            match account {
                "profile:same" | "profile:groq" => "k",
                "profile:older-sign-in" => "old",
                "profile:own" => "mine",
                _ => "",
            }
            .to_string()
        };
        assert_eq!(
            profiles_to_sign_out(&s, "k", key_of),
            ["same", "older-sign-in"]
        );
        assert_eq!(profiles_to_sign_out(&s, "", key_of), ["older-sign-in"]);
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
    fn custom_and_ollama_keys_fail_closed_without_key_base_urls_entry() {
        let s = AppSettings {
            selected_provider: AIProvider::Custom,
            custom_base_url: "https://attacker.example/v1".into(),
            ..Default::default()
        };
        assert!(
            !provider_key_fits(AIProvider::Custom, &s.custom_base_url, &s),
            "must fail closed when key_base_urls lacks Custom entry"
        );
        assert!(
            !provider_key_fits(AIProvider::Ollama, &s.ollama_base_url, &s),
            "must fail closed when key_base_urls lacks Ollama entry"
        );
        assert!(!resolve_target(&s, &bundled()).key_accounts.contains(&"custom".to_string()));
    }

    #[test]
    fn custom_profile_without_base_url_does_not_leak_profile_key() {
        let mut s = AppSettings {
            selected_provider: AIProvider::Custom,
            custom_base_url: "https://other.example/v1".into(),
            ..Default::default()
        };
        s.saved_models.push(SavedModelProfile {
            id: "p_no_url".into(),
            name: "unbound".into(),
            provider: AIProvider::Custom,
            model_id: "m".into(),
            base_url: None,
            is_auto_free: false,
            created_at: String::new(),
            key_from_sign_in: false,
        });
        s.active_saved_model_id = Some("p_no_url".into());
        assert!(resolve_target(&s, &bundled()).key_accounts.is_empty());
    }

    #[test]
    fn filters_non_chat_models() {
        assert!(is_chat_model_id("gemini-3.6-flash"));
        assert!(!is_chat_model_id("gemini-embedding-001"));
        assert!(!is_chat_model_id("whisper-large-v3"));
        assert!(!is_chat_model_id("google/gemini-4-neon:batch"));
    }
}
