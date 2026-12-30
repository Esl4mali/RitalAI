use crate::models::{AIProvider, AppSettings, HistoryItem};
use serde_json::Value;
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

const HISTORY_ITEMS: usize = 200;
/// Long enough to run the text again when it is opened from the list.
const HISTORY_INPUT_CHARS: usize = 10_000;

/// Formats a Unix epoch second timestamp as UTC RFC-3339 (`YYYY-MM-DDTHH:MM:SSZ`) using stdlib only.
pub fn format_utc_rfc3339(epoch_secs: u64) -> String {
    let secs_of_day = epoch_secs % 86_400;
    let hour = secs_of_day / 3_600;
    let minute = (secs_of_day % 3_600) / 60;
    let second = secs_of_day % 60;

    // Howard Hinnant's civil-from-days algorithm (days since 1970-01-01).
    let z = (epoch_secs / 86_400) as i64 + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64; // [0, 146096]
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365; // [0, 399]
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100); // [0, 365]
    let mp = (5 * doy + 2) / 153; // [0, 11]
    let d = doy - (153 * mp + 2) / 5 + 1; // [1, 31]
    let m = if mp < 10 { mp + 3 } else { mp - 9 }; // [1, 12]
    let year = y + if m <= 2 { 1 } else { 0 };
    format!("{year:04}-{m:02}-{d:02}T{hour:02}:{minute:02}:{second:02}Z")
}

pub fn utc_rfc3339_now() -> String {
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    format_utc_rfc3339(secs)
}

fn migrate_service_order(settings: &mut AppSettings) {
    if settings.service_order.is_empty() {
        return;
    }
    let has_paraphrase = settings.service_order.iter().any(|s| s == "paraphrase");
    let is_disabled = settings.disabled_services.iter().any(|s| s == "paraphrase");
    if has_paraphrase || is_disabled {
        return;
    }
    if let Some(idx) = settings.service_order.iter().position(|s| s == "rewrite") {
        settings.service_order.insert(idx + 1, "paraphrase".into());
    } else {
        settings.service_order.push("paraphrase".into());
    }
}

/// Up to 2.0.2 "improve" was in the menu by default; a saved copy of that list was never picked
/// by the user, so it moves to the new default.
fn migrate_menu_items(settings: &mut AppSettings) {
    if settings.menu_items == ["translate", "improve", "understand", "reply", "ask"] {
        settings.menu_items.remove(1);
    }
    // Up to 2.1.0 these two were tools of their own; now each is a choice inside another.
    let mut items: Vec<String> = Vec::new();
    for item in settings.menu_items.drain(..) {
        let item = match item.as_str() {
            "summarize" => "understand".to_string(),
            "fix" => "improve".to_string(),
            _ => item,
        };
        if !items.contains(&item) {
            items.push(item);
        }
    }
    settings.menu_items = items;
}

/// Reads settings field by field when needed: one unknown value (for example a provider added by a
/// newer version) must not reset everything else. The flag is false when something was dropped.
pub fn parse_settings(raw: &str) -> (AppSettings, bool) {
    if let Ok(mut settings) = serde_json::from_str::<AppSettings>(raw) {
        migrate_service_order(&mut settings);
        migrate_menu_items(&mut settings);
        return (settings, true);
    }
    let defaults = AppSettings::default();
    let (Ok(Value::Object(saved)), Ok(Value::Object(mut merged))) =
        (serde_json::from_str::<Value>(raw), serde_json::to_value(&defaults))
    else {
        return (defaults, false);
    };
    for (field, value) in saved {
        let accepts = |candidate: &Value| {
            let single = serde_json::json!({ field.as_str(): candidate });
            serde_json::from_value::<AppSettings>(single).is_ok()
        };
        if accepts(&value) {
            merged.insert(field, value);
        } else if let Value::Array(items) = value {
            // Keep the list entries that are still understood.
            let kept = items.into_iter().filter(|i| accepts(&serde_json::json!([i]))).collect();
            merged.insert(field, Value::Array(kept));
        }
    }
    let mut settings = serde_json::from_value(Value::Object(merged)).unwrap_or(defaults);
    migrate_service_order(&mut settings);
    migrate_menu_items(&mut settings);
    (settings, false)
}

pub struct SettingsManager {
    settings_path: PathBuf,
    history_path: PathBuf,
    pub settings: Mutex<AppSettings>,
    pub history: Mutex<Vec<HistoryItem>>,
    fallback_keys: Mutex<HashMap<String, String>>,
}

impl SettingsManager {
    pub fn new(config_dir: PathBuf) -> Self {
        let _ = fs::create_dir_all(&config_dir);
        let settings_path = config_dir.join("settings.json");
        let history_path = config_dir.join("history.json");

        let settings = match fs::read_to_string(&settings_path) {
            Ok(raw) => {
                let (settings, lossless) = parse_settings(&raw);
                if !lossless {
                    // Keep what we could not read, so nothing is lost for good.
                    let _ = Self::atomic_write(&config_dir.join("settings.backup.json"), &raw);
                }
                settings
            }
            Err(_) => AppSettings::default(),
        };

        let history = fs::read_to_string(&history_path)
            .ok()
            .and_then(|s| serde_json::from_str::<Vec<HistoryItem>>(&s).ok())
            .unwrap_or_default();

        Self {
            settings_path,
            history_path,
            settings: Mutex::new(settings),
            history: Mutex::new(history),
            fallback_keys: Mutex::new(HashMap::new()),
        }
    }

    fn atomic_write(path: &Path, contents: &str) -> Result<(), String> {
        let tmp = path.with_extension(format!("{}.tmp", uuid::Uuid::new_v4()));
        fs::write(&tmp, contents).map_err(|e| e.to_string())?;
        if let Err(rename_err) = fs::rename(&tmp, path) {
            let write_res = fs::write(path, contents);
            let _ = fs::remove_file(&tmp);
            write_res.map_err(|e| format!("{rename_err}; fallback write failed: {e}"))?;
        }
        Ok(())
    }

    pub fn get_settings(&self) -> AppSettings {
        self.settings.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }

    pub fn save_settings(&self, next: AppSettings) -> Result<(), String> {
        let mut guard = self.settings.lock().unwrap_or_else(|e| e.into_inner());
        let json = serde_json::to_string_pretty(&next).map_err(|e| e.to_string())?;
        Self::atomic_write(&self.settings_path, &json)?;
        *guard = next;
        Ok(())
    }

    /// Atomically reads, mutates, persists, and returns the updated settings under the settings lock.
    pub fn update_settings(&self, f: impl FnOnce(&mut AppSettings)) -> Result<AppSettings, String> {
        let mut guard = self.settings.lock().unwrap_or_else(|e| e.into_inner());
        let mut next = guard.clone();
        f(&mut next);
        let json = serde_json::to_string_pretty(&next).map_err(|e| e.to_string())?;
        Self::atomic_write(&self.settings_path, &json)?;
        *guard = next.clone();
        Ok(next)
    }

    pub fn get_history(&self) -> Vec<HistoryItem> {
        self.history.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }

    pub fn add_history(&self, action_title: String, input_text: String, output_text: String) -> Result<(), String> {
        let clean_out = output_text.trim().to_string();
        if clean_out.is_empty() {
            return Ok(());
        }
        let preview: String = input_text.trim().chars().take(HISTORY_INPUT_CHARS).collect();
        let item = HistoryItem {
            id: uuid::Uuid::new_v4().to_string(),
            action_title,
            input_preview: preview,
            output_text: clean_out,
            created_at: utc_rfc3339_now(),
        };
        let mut guard = self.history.lock().unwrap_or_else(|e| e.into_inner());
        let mut updated = guard.clone();
        updated.insert(0, item);
        updated.truncate(HISTORY_ITEMS);
        let json = serde_json::to_string_pretty(&updated).map_err(|e| e.to_string())?;
        Self::atomic_write(&self.history_path, &json)?;
        *guard = updated;
        Ok(())
    }

    pub fn delete_history_item(&self, id: &str) -> Result<(), String> {
        let mut guard = self.history.lock().unwrap_or_else(|e| e.into_inner());
        let mut next = guard.clone();
        next.retain(|item| item.id != id);
        let data = serde_json::to_string(&next).map_err(|e| e.to_string())?;
        Self::atomic_write(&self.history_path, &data)?;
        *guard = next;
        Ok(())
    }

    pub fn clear_history(&self) -> Result<(), String> {
        let mut guard = self.history.lock().unwrap_or_else(|e| e.into_inner());
        Self::atomic_write(&self.history_path, "[]")?;
        guard.clear();
        Ok(())
    }

    pub fn get_api_key(&self, account: &str) -> String {
        // Session fallback (including empty deletion tombstone) takes precedence over stale keyring entries.
        if let Some(session_val) = self
            .fallback_keys
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .get(account)
            .cloned()
        {
            return session_val;
        }
        if let Ok(entry) = keyring::Entry::new(crate::app_ids::identifier(), account) {
            if let Ok(secret) = entry.get_password() {
                if !secret.is_empty() {
                    return secret;
                }
            }
        }
        String::new()
    }

    /// First non-empty key among `accounts`.
    pub fn first_api_key(&self, accounts: &[String]) -> String {
        accounts.iter().map(|a| self.get_api_key(a)).find(|k| !k.is_empty()).unwrap_or_default()
    }

    /// True only when the secure store answered and has no key, so a broken store is not mistaken for that.
    fn is_key_definitely_missing(&self, account: &str) -> bool {
        if let Some(session_val) = self
            .fallback_keys
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .get(account)
            .cloned()
        {
            return session_val.is_empty();
        }
        self.get_api_key(account).is_empty()
            && matches!(
                keyring::Entry::new(crate::app_ids::identifier(), account).and_then(|e| e.get_password()),
                Err(keyring::Error::NoEntry)
            )
    }

    /// Keys saved before base URLs were recorded belong to the address configured now.
    pub fn remember_key_base_urls(&self) {
        let _ = self.update_settings(|settings| {
            for provider in [AIProvider::Ollama, AIProvider::Custom] {
                let id = provider.raw_id();
                if !settings.key_base_urls.contains_key(id) && !self.get_api_key(id).is_empty() {
                    let url = crate::ai_request::base_url_for(provider, settings);
                    settings.key_base_urls.insert(id.into(), url);
                }
            }
        });
    }

    /// Existing users whose provider needs a key they never saved move to "Automatic (free)".
    pub fn migrate_keyless_provider(&self, accounts: &[String]) {
        let _ = self.update_settings(|settings| {
            let provider = settings
                .active_saved_model_id
                .as_deref()
                .and_then(|id| settings.saved_models.iter().find(|m| m.id == id))
                .map_or(settings.selected_provider, |m| m.provider);
            if provider.requires_api_key() && accounts.iter().all(|a| self.is_key_definitely_missing(a)) {
                settings.selected_provider = AIProvider::Auto;
                settings.active_saved_model_id = None;
            }
        });
    }

    pub fn save_api_key(&self, account: &str, key: &str) -> Result<(), String> {
        let trimmed = key.trim();
        let keyring_res = keyring::Entry::new(crate::app_ids::identifier(), account).and_then(|entry| {
            if trimmed.is_empty() {
                match entry.delete_credential() {
                    Ok(()) | Err(keyring::Error::NoEntry) => Ok(()),
                    Err(e) => Err(e),
                }
            } else {
                entry.set_password(trimmed)
            }
        });
        match keyring_res {
            Ok(()) => {
                self.fallback_keys.lock().unwrap_or_else(|e| e.into_inner()).remove(account);
                Ok(())
            }
            Err(err) => {
                let mut fallback = self.fallback_keys.lock().unwrap_or_else(|e| e.into_inner());
                if trimmed.is_empty() {
                    fallback.insert(account.to_string(), String::new());
                    Err(format!("Deleted for this session only (OS Credential Manager error: {err})"))
                } else {
                    fallback.insert(account.to_string(), trimmed.to_string());
                    Err(format!("Saved in memory for this session only (OS Credential Manager unavailable): {err}"))
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_old_default_menu_drops_improve_but_a_choice_stays() {
        let (old, _) = parse_settings(r#"{"menuItems":["translate","improve","understand","reply","ask"]}"#);
        assert_eq!(old.menu_items, ["translate", "understand", "reply", "ask"]);
        let (chosen, _) = parse_settings(r#"{"menuItems":["translate","understand","reply","ask","improve"]}"#);
        assert_eq!(chosen.menu_items.len(), 5);
        let (merged, _) = parse_settings(r#"{"menuItems":["fix","ask","summarize","understand"]}"#);
        assert_eq!(merged.menu_items, ["improve", "ask", "understand"]);
    }

    #[test]
    fn unknown_values_do_not_reset_other_settings() {
        let raw = r#"{
            "selectedProvider": "futureProvider",
            "uiLanguage": "en",
            "bubbleVerticalRatio": 0.7,
            "pinnedTranslationLanguages": ["arabic", "klingon", "french"],
            "savedModels": [
                {"id":"1","name":"ok","provider":"groq","modelId":"m","baseUrl":null,"isAutoFree":false,"createdAt":""},
                {"id":"2","name":"new","provider":"futureProvider","modelId":"m","baseUrl":null,"isAutoFree":false,"createdAt":""}
            ]
        }"#;
        let (s, lossless) = parse_settings(raw);
        assert!(!lossless);
        assert_eq!(s.selected_provider, AIProvider::Auto);
        assert_eq!(s.ui_language, "en");
        assert_eq!(s.bubble_vertical_ratio, 0.7);
        assert_eq!(s.pinned_translation_languages.len(), 2);
        assert_eq!(s.saved_models.len(), 1);
    }

    #[test]
    fn valid_old_settings_load_unchanged_and_garbage_gives_defaults() {
        let (s, lossless) = parse_settings(r#"{"selectedProvider":"gemini","modelByProvider":{"gemini":"x"}}"#);
        assert!(lossless && !s.free_source_consent);
        assert_eq!(s.selected_provider, AIProvider::Gemini);
        assert!(!parse_settings("{broken").1);
    }

    #[test]
    fn formats_utc_rfc3339_without_chrono() {
        assert_eq!(format_utc_rfc3339(0), "1970-01-01T00:00:00Z");
        assert_eq!(format_utc_rfc3339(1798304587), "2026-12-26T17:03:07Z");
    }

    #[test]
    fn update_settings_mutates_and_persists_atomically() {
        let dir = std::env::temp_dir().join(format!("ritalai-set-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let mgr = SettingsManager::new(dir.clone());
        let updated = mgr.update_settings(|s| {
            s.ui_language = "en".into();
        }).unwrap();
        assert_eq!(updated.ui_language, "en");
        assert_eq!(SettingsManager::new(dir.clone()).get_settings().ui_language, "en");
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn session_fallback_takes_precedence_for_reads_and_deletions() {
        let dir = std::env::temp_dir().join(format!("ritalai-fb-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let mgr = SettingsManager::new(dir.clone());
        mgr.fallback_keys.lock().unwrap().insert("custom".into(), "session-secret".into());
        assert_eq!(mgr.get_api_key("custom"), "session-secret");
        mgr.fallback_keys.lock().unwrap().insert("custom".into(), String::new());
        assert_eq!(mgr.get_api_key("custom"), "");
        assert!(mgr.is_key_definitely_missing("custom"));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn provider_ids_match_their_serialized_names() {
        use AIProvider::*;
        for p in [Auto, Gemini, Openai, Anthropic, Openrouter, Deepseek, Xai, Groq, Mistral, Ollama, Custom] {
            assert_eq!(serde_json::to_value(p).unwrap(), p.raw_id());
        }
    }

    #[test]
    fn migrates_saved_service_order_to_include_paraphrase() {
        let (s, lossless) = parse_settings(
            r#"{"serviceOrder":["translate","fixGrammar","rewrite","summarize"],"disabledServices":[]}"#,
        );
        assert!(lossless);
        assert_eq!(s.service_order, vec!["translate", "fixGrammar", "rewrite", "paraphrase", "summarize"]);

        let (disabled, _) = parse_settings(
            r#"{"serviceOrder":["translate","rewrite"],"disabledServices":["paraphrase"]}"#,
        );
        assert!(!disabled.service_order.contains(&"paraphrase".to_string()));

        let (empty, _) = parse_settings(r#"{"serviceOrder":[]}"#);
        assert!(empty.service_order.is_empty());

        let (present, _) = parse_settings(r#"{"serviceOrder":["paraphrase","rewrite"]}"#);
        assert_eq!(present.service_order, vec!["paraphrase", "rewrite"]);
    }
}
