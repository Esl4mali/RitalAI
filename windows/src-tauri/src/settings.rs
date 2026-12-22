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
