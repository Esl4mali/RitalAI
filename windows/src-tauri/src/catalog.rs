//! Shared model catalogue (`catalog/models.json` at the repository root).
//! Pure parsing/resolution plus a small on-disk cache. No Tauri or Win32 dependencies.

use crate::models::AIProvider;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime};

/// The only copy of the model ids in this app; the UI reads it through the `get_catalog` command.
const BUNDLED: &str = include_str!("../../../catalog/models.json");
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

pub struct CatalogStore {
    cache_path: PathBuf,
    /// Seconds since 1970 of the last download attempt, successful or not.
    attempt_path: PathBuf,
    last_attempt: Mutex<Option<SystemTime>>,
    current: Mutex<Arc<Catalog>>,
}

impl CatalogStore {
    pub fn new(config_dir: PathBuf) -> Self {
        let cache_path = config_dir.join("catalog.json");
        let attempt_path = config_dir.join("catalog.attempt");
        let last_attempt = std::fs::read_to_string(&attempt_path)
            .ok()
            .and_then(|raw| raw.trim().parse::<u64>().ok())
            .and_then(|secs| SystemTime::UNIX_EPOCH.checked_add(Duration::from_secs(secs)));
        let bundled = bundled();
        // After an app update the bundled copy can be newer than the cached download.
        let current = std::fs::read_to_string(&cache_path)
            .ok()
            .and_then(|raw| parse(&raw))
            .filter(|cached| cached.updated >= bundled.updated)
            .unwrap_or(bundled);
        Self {
            cache_path,
            attempt_path,
            last_attempt: Mutex::new(last_attempt),
            current: Mutex::new(Arc::new(current)),
        }
    }

    pub fn get(&self) -> Arc<Catalog> {
        self.current
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
    }

    /// True at most once per 24 h, also across launches: the attempt is recorded before the
    /// download starts, so failures do not cause retries either.
    pub fn begin_refresh(&self, now: SystemTime) -> bool {
        let mut last = self.last_attempt.lock().unwrap_or_else(|e| e.into_inner());
        // A time in the future means the clock was changed, so it says nothing.
        let recent = last
            .and_then(|t| now.duration_since(t).ok())
            .is_some_and(|age| age < REFRESH_INTERVAL);
        if recent {
            return false;
        }
        *last = Some(now);
        if let Ok(since_epoch) = now.duration_since(SystemTime::UNIX_EPOCH) {
            let tmp = self.attempt_path.with_extension(format!("{}.tmp", uuid::Uuid::new_v4()));
            if std::fs::write(&tmp, since_epoch.as_secs().to_string()).is_ok() {
                if std::fs::rename(&tmp, &self.attempt_path).is_err() {
                    let _ = std::fs::write(&self.attempt_path, since_epoch.as_secs().to_string());
                    let _ = std::fs::remove_file(&tmp);
                }
            }
        }
        true
    }

    /// Stores a downloaded catalogue. Returns true when the active catalogue changed.
    /// Never overwrites `catalog.json` on disk when rejecting an older or identical catalogue.
    pub fn accept_remote(&self, raw: &str) -> bool {
        let Some(next) = parse(raw) else {
            return false;
        };
        let mut cur = self.current.lock().unwrap_or_else(|e| e.into_inner());
        if next.updated < cur.updated || **cur == next {
            return false;
        }
        let tmp = self.cache_path.with_extension(format!("{}.tmp", uuid::Uuid::new_v4()));
        if std::fs::write(&tmp, raw).is_ok() {
            if std::fs::rename(&tmp, &self.cache_path).is_err() {
                let _ = std::fs::write(&self.cache_path, raw);
                let _ = std::fs::remove_file(&tmp);
            }
        }
        *cur = Arc::new(next);
        true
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
    fn store_keeps_last_good_copy_and_ignores_older_downloads() {
        let dir = std::env::temp_dir().join(format!("ritalai-cat-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let store = CatalogStore::new(dir.clone());
        assert!(!store.accept_remote("{}"));
        assert!(!store.accept_remote(&BUNDLED.replace(&bundled().updated, "2020-01-01")));
        assert_eq!(store.get().updated, bundled().updated);
        assert!(store.accept_remote(&BUNDLED.replace(&bundled().updated, "2099-01-01")));
        assert_eq!(CatalogStore::new(dir.clone()).get().updated, "2099-01-01");
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn reject_older_remote_does_not_overwrite_disk_cache() {
        let dir = std::env::temp_dir().join(format!("ritalai-cat-no-overwrite-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let store = CatalogStore::new(dir.clone());
        let newer = BUNDLED.replace(&bundled().updated, "2099-01-01");
        assert!(store.accept_remote(&newer));
        let older = BUNDLED.replace(&bundled().updated, "2020-01-01");
        assert!(!store.accept_remote(&older));
        let disk = std::fs::read_to_string(dir.join("catalog.json")).unwrap();
        assert!(disk.contains("2099-01-01"), "rejected older remote overwrote catalog.json on disk");
        let _ = std::fs::remove_dir_all(dir);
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

    #[test]
    fn refresh_is_attempted_once_a_day_even_after_failures_and_restarts() {
        let dir = std::env::temp_dir().join(format!("ritalai-cat-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let now = SystemTime::UNIX_EPOCH + Duration::from_secs(1_800_000_000);
        assert!(CatalogStore::new(dir.clone()).begin_refresh(now));
        let restarted = CatalogStore::new(dir.clone());
        assert!(!restarted.begin_refresh(now + REFRESH_INTERVAL - Duration::from_secs(1)));
        assert!(restarted.begin_refresh(now + REFRESH_INTERVAL));
        assert!(
            restarted.begin_refresh(now),
            "a clock set back must not block refreshes"
        );
        let _ = std::fs::remove_dir_all(dir);
    }
}
