use crate::models::{AppSettings, HistoryItem};
use std::collections::HashMap;
use std::fs;
use std::path::PathBuf;
use std::sync::Mutex;

const KEYRING_SERVICE: &str = "com.ritalai.windows";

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

        let settings = fs::read_to_string(&settings_path)
            .ok()
            .and_then(|s| serde_json::from_str::<AppSettings>(&s).ok())
            .unwrap_or_default();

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

    pub fn get_settings(&self) -> AppSettings {
        self.settings.lock().unwrap().clone()
    }

    pub fn save_settings(&self, next: AppSettings) -> Result<(), String> {
        let json = serde_json::to_string_pretty(&next).map_err(|e| e.to_string())?;
        fs::write(&self.settings_path, json).map_err(|e| e.to_string())?;
        *self.settings.lock().unwrap() = next;
        Ok(())
    }

    pub fn get_history(&self) -> Vec<HistoryItem> {
        self.history.lock().unwrap().clone()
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
        let mut guard = self.history.lock().unwrap();
        guard.insert(0, item);
        if guard.len() > 30 {
            guard.truncate(30);
        }
        let json = serde_json::to_string_pretty(&*guard).map_err(|e| e.to_string())?;
        fs::write(&self.history_path, json).map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn clear_history(&self) -> Result<(), String> {
        let mut guard = self.history.lock().unwrap();
        guard.clear();
        fs::write(&self.history_path, "[]").map_err(|e| e.to_string())?;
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
            .unwrap()
            .get(account)
            .cloned()
            .unwrap_or_default()
    }

    pub fn save_api_key(&self, account: &str, key: &str) -> Result<(), String> {
        let trimmed = key.trim();
        if let Ok(entry) = keyring::Entry::new(KEYRING_SERVICE, account) {
            if trimmed.is_empty() {
                let _ = entry.delete_credential();
            } else if entry.set_password(trimmed).is_ok() {
                return Ok(());
            }
        }
        let mut fallback = self.fallback_keys.lock().unwrap();
        if trimmed.is_empty() {
            fallback.remove(account);
        } else {
            fallback.insert(account.to_string(), trimmed.to_string());
        }
        Ok(())
    }
}
