//! Shared model catalogue (`catalog/models.json` at the repository root).
//! Pure parsing/resolution plus a small on-disk cache. No Tauri or Win32 dependencies.

use crate::provider::AIProvider;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::time::Duration;

/// The only copy of the model ids in this app; the UI reads it through the `get_catalog` command.
pub const BUNDLED: &str = include_str!("../../../catalog/models.json");
pub const REMOTE_URL: &str =
    "https://raw.githubusercontent.com/Esl4mali/RitalAI/main/catalog/models.json";
pub const MAX_CATALOG_BYTES: usize = 256 * 1024;
pub const REFRESH_INTERVAL: Duration = Duration::from_secs(24 * 60 * 60);

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AutoEntry {
    pub source: String,
    pub model: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reasoning_effort: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ProviderCatalog {
    pub default: String,
    #[serde(default)]
    pub suggested: Vec<String>,
    #[serde(default)]
    pub retired: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Catalog {
    pub schema: u32,
    pub updated: String,
    pub auto: Vec<AutoEntry>,
    pub providers: BTreeMap<String, ProviderCatalog>,
}

/// Hosts are hard-coded on purpose: a remote catalogue may change model ids, never where text goes.
pub fn auto_source_base_url(source: &str) -> Option<&'static str> {
    match source {
        "kilo" => Some("https://ai-gateway.kilo.ai/api/v1"),
        _ => None,
    }
}

/// Matches `^[A-Za-z0-9~][A-Za-z0-9._:/~@-]{0,159}$` and rejects `..` path traversal.
pub fn is_sane_model_id(id: &str) -> bool {
    let bytes = id.as_bytes();
    if bytes.is_empty() || bytes.len() > 160 || id.contains("..") {
        return false;
    }
    let first = bytes[0];
    let first_ok = first.is_ascii_alphanumeric() || first == b'~';
    first_ok
        && bytes[1..].iter().all(|&b| {
            b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b':' | b'/' | b'~' | b'@' | b'-')
        })
}

fn parse_raw(raw: &str) -> Option<Catalog> {
    if raw.len() > MAX_CATALOG_BYTES {
        return None;
    }
    let mut cat: Catalog = serde_json::from_str(raw).ok()?;
    if cat.schema != 1 {
        return None;
    }
    cat.auto.retain(|e| {
        auto_source_base_url(&e.source).is_some()
            && is_sane_model_id(&e.model)
            && e.reasoning_effort.as_deref().map_or(true, |r| {
                matches!(r, "none" | "minimal" | "low" | "medium" | "high")
            })
    });
    if cat
        .providers
        .values()
        .any(|p| !is_sane_model_id(&p.default))
    {
        return None;
    }
    for p in cat.providers.values_mut() {
        p.suggested.retain(|m| is_sane_model_id(m));
    }
    Some(cat)
}

pub fn bundled() -> Catalog {
    parse_raw(BUNDLED).expect("bundled catalog/models.json must be valid")
}

/// Parses an untrusted catalogue; it must still describe every provider the bundled one does.
pub fn parse(raw: &str) -> Option<Catalog> {
    let cat = parse_raw(raw)?;
    bundled()
        .providers
        .keys()
        .all(|k| cat.providers.contains_key(k))
        .then_some(cat)
}

impl Catalog {
    /// Blank or retired ids resolve to the provider default; anything else the user picked is kept.
    /// Returns an empty string for providers without a catalogue entry (Ollama, Custom).
    pub fn resolve_model(&self, provider: AIProvider, requested: &str) -> String {
        let wanted = requested.trim();
        match self.providers.get(provider.raw_id()) {
            Some(p) => {
                let bare = wanted.trim_start_matches("models/");
                if wanted.is_empty()
                    || p.retired.iter().any(|r| r.eq_ignore_ascii_case(bare))
                {
                    p.default.clone()
                } else {
                    wanted.to_string()
                }
            }
            None => wanted.to_string(),
        }
    }

    pub fn default_model(&self, provider: AIProvider) -> Option<&str> {
        self.providers
            .get(provider.raw_id())
            .map(|p| p.default.as_str())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bundled_catalogue_is_complete_and_never_offers_a_retired_model() {
        let cat = bundled();
        for id in [
            "gemini",
            "openai",
            "anthropic",
            "openrouter",
            "deepseek",
            "xai",
            "groq",
            "mistral",
        ] {
            let p = cat
                .providers
                .get(id)
                .unwrap_or_else(|| panic!("missing {id}"));
            assert!(
                !p.retired.contains(&p.default),
                "{id} defaults to a retired model"
            );
            assert!(
                p.suggested.iter().all(|m| !p.retired.contains(m)),
                "{id} suggests a retired model"
            );
        }
        assert!(!cat.auto.is_empty());
    }

    #[test]
    fn blank_and_retired_models_resolve_to_default_but_user_choice_is_kept() {
        let cat = bundled();
        let def = cat.default_model(AIProvider::Gemini).unwrap().to_string();
        assert_eq!(cat.resolve_model(AIProvider::Gemini, "  "), def);
        assert_eq!(
            cat.resolve_model(AIProvider::Gemini, "gemini-2.5-flash"),
            def
        );
        assert_eq!(
            cat.resolve_model(AIProvider::Gemini, "models/gemini-2.5-flash"),
            def
        );
        assert_eq!(
            cat.resolve_model(AIProvider::Gemini, "my-tuned-model"),
            "my-tuned-model"
        );
        assert_eq!(cat.resolve_model(AIProvider::Ollama, ""), "");
    }

    #[test]
    fn rejects_bad_schema_and_missing_providers_and_skips_unknown_sources() {
        assert!(parse("not json").is_none());
        assert!(parse(&BUNDLED.replace("\"schema\": 1", "\"schema\": 2")).is_none());
        assert!(parse(r#"{"schema":1,"updated":"2027-01-01","auto":[],"providers":{}}"#).is_none());
        let cat =
            parse(&BUNDLED.replacen("\"source\": \"kilo\"", "\"source\": \"evil\"", 1)).unwrap();
        assert!(cat.auto.iter().all(|e| e.source != "evil"));
        assert_eq!(cat.auto.len(), bundled().auto.len() - 1);
    }

    #[test]
    fn enforces_model_id_regex_and_case_insensitive_retired() {
        let cat = bundled();
        let def = cat.default_model(AIProvider::Gemini).unwrap().to_string();
        assert_eq!(cat.resolve_model(AIProvider::Gemini, "models/GEMINI-2.5-FLASH"), def);
        for bad in ["../v1/files?x=1", "model?foo=bar", "model#frag", "bad model"] {
            let injected = BUNDLED.replace("gpt-6-luna", bad);
            if let Some(parsed) = parse(&injected) {
                assert!(
                    !parsed.providers["openai"].suggested.contains(&bad.to_string()),
                    "bad model id {bad} was not filtered"
                );
            }
        }
    }
}
