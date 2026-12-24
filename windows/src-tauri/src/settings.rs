use crate::models::{AIProvider, AppSettings, HistoryItem};
use serde_json::Value;
use std::collections::HashMap;
use std::fs;
use std::path::PathBuf;
use std::sync::Mutex;

const KEYRING_SERVICE: &str = "com.ritalai.windows";

/// Reads settings field by field when needed: one unknown value (for example a provider added by a
/// newer version) must not reset everything else. The flag is false when something was dropped.
pub fn parse_settings(raw: &str) -> (AppSettings, bool) {
    if let Ok(settings) = serde_json::from_str::<AppSettings>(raw) {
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
    (serde_json::from_value(Value::Object(merged)).unwrap_or(defaults), false)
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
                    let _ = fs::write(config_dir.join("settings.backup.json"), &raw);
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

    fn atomic_write(path: &PathBuf, contents: &str) -> Result<(), String> {
        let tmp = path.with_extension("tmp");
        fs::write(&tmp, contents).map_err(|e| e.to_string())?;
        if fs::rename(&tmp, path).is_err() {
            fs::write(path, contents).map_err(|e| e.to_string())?;
            let _ = fs::remove_file(&tmp);
        }
        Ok(())
    }

    pub fn get_settings(&self) -> AppSettings {
        self.settings.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }

    pub fn save_settings(&self, next: AppSettings) -> Result<(), String> {
        let json = serde_json::to_string_pretty(&next).map_err(|e| e.to_string())?;
        Self::atomic_write(&self.settings_path, &json)?;
        *self.settings.lock().unwrap_or_else(|e| e.into_inner()) = next;
        Ok(())
    }

    pub fn get_history(&self) -> Vec<HistoryItem> {
        self.history.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }

    pub fn add_history(&self, action_title: String, input_text: String, output_text: String) -> Result<(), String> {
        let clean_out = output_text.trim().to_string();
        if clean_out.is_empty() {
            return Ok(());
        }
        let preview: String = input_text.trim().chars().take(120).collect();
        let item = HistoryItem {
            id: uuid::Uuid::new_v4().to_string(),
            action_title,
            input_preview: preview,
            output_text: clean_out,
            created_at: chrono::Utc::now().to_rfc3339(),
        };
        let json = {
            let mut guard = self.history.lock().unwrap_or_else(|e| e.into_inner());
            guard.insert(0, item);
            if guard.len() > 30 {
                guard.truncate(30);
            }
            serde_json::to_string_pretty(&*guard).map_err(|e| e.to_string())?
        };
        Self::atomic_write(&self.history_path, &json)?;
        Ok(())
    }

    pub fn clear_history(&self) -> Result<(), String> {
        let mut guard = self.history.lock().unwrap_or_else(|e| e.into_inner());
        guard.clear();
        Self::atomic_write(&self.history_path, "[]")?;
        Ok(())
    }

    pub fn get_api_key(&self, account: &str) -> String {
        if let Ok(entry) = keyring::Entry::new(KEYRING_SERVICE, account) {
            if let Ok(secret) = entry.get_password() {
                if !secret.is_empty() {
                    return secret;
                }
            }
        }
        self.fallback_keys
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .get(account)
            .cloned()
            .unwrap_or_default()
    }

    /// First non-empty key among `accounts`.
    pub fn first_api_key(&self, accounts: &[String]) -> String {
        accounts.iter().map(|a| self.get_api_key(a)).find(|k| !k.is_empty()).unwrap_or_default()
    }

    /// True only when the secure store answered and has no key, so a broken store is not mistaken for that.
    fn is_key_definitely_missing(&self, account: &str) -> bool {
        self.get_api_key(account).is_empty()
            && matches!(
                keyring::Entry::new(KEYRING_SERVICE, account).and_then(|e| e.get_password()),
                Err(keyring::Error::NoEntry)
            )
    }

    /// Keys saved before base URLs were recorded belong to the address configured now.
    pub fn remember_key_base_urls(&self) {
        let mut settings = self.get_settings();
        let mut changed = false;
        for provider in [AIProvider::Ollama, AIProvider::Custom] {
            let id = provider.raw_id();
            if !settings.key_base_urls.contains_key(id) && !self.get_api_key(id).is_empty() {
                let url = crate::ai_request::base_url_for(provider, &settings);
                settings.key_base_urls.insert(id.into(), url);
                changed = true;
            }
        }
        if changed {
            let _ = self.save_settings(settings);
        }
    }

    /// Existing users whose provider needs a key they never saved move to "Automatic (free)".
    pub fn migrate_keyless_provider(&self, accounts: &[String]) {
        let mut settings = self.get_settings();
        let provider = settings
            .active_saved_model_id
            .as_deref()
            .and_then(|id| settings.saved_models.iter().find(|m| m.id == id))
            .map_or(settings.selected_provider, |m| m.provider);
        if provider.requires_api_key() && accounts.iter().all(|a| self.is_key_definitely_missing(a)) {
            settings.selected_provider = AIProvider::Auto;
            settings.active_saved_model_id = None;
            let _ = self.save_settings(settings);
        }
    }

    pub fn save_api_key(&self, account: &str, key: &str) -> Result<(), String> {
        let trimmed = key.trim();
        let keyring_res = keyring::Entry::new(KEYRING_SERVICE, account).and_then(|entry| {
            if trimmed.is_empty() {
                let _ = entry.delete_credential();
                Ok(())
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
                    fallback.remove(account);
                    Ok(())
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
    fn provider_ids_match_their_serialized_names() {
        use AIProvider::*;
        for p in [Auto, Gemini, Openai, Anthropic, Openrouter, Deepseek, Xai, Groq, Mistral, Ollama, Custom] {
            assert_eq!(serde_json::to_value(p).unwrap(), p.raw_id());
        }
    }
}
