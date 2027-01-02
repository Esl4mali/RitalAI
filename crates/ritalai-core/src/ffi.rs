//! The functions exported to Android (and later macOS). Plain data in, plain data out.

use crate::ai_error::ErrorClass;
use crate::auto_failover::AutoHealth;
use std::sync::{Mutex, MutexGuard};

#[uniffi::export]
fn is_valid_model_id(id: String) -> bool {
    crate::catalog::is_sane_model_id(&id)
}

#[uniffi::export]
fn detect_smart_context(text: String, ui_language: String) -> Option<crate::smart_context::SmartContextDetection> {
    crate::smart_context::detect_smart_context(&text, &ui_language)
}

/// The free source's memory of which entries are worth trying. Keys name the entries.
#[derive(uniffi::Object, Default)]
pub struct FreeHealth(Mutex<AutoHealth>);

#[uniffi::export]
impl FreeHealth {
    #[uniffi::constructor]
    fn new() -> Self {
        Self::default()
    }

    fn order(&self, keys: Vec<String>, now_ms: u64) -> Vec<u32> {
        self.lock().order(&keys, now_ms).into_iter().map(|i| i as u32).collect()
    }

    /// `status` 0 stands for a network error, a timeout or an error without a code.
    fn record(&self, key: String, status: i32, retry_after_secs: Option<i64>, now_ms: u64) {
        let retry = retry_after_secs.map(|s| s.max(0) as u64);
        self.lock().record(&key, http_status(status), retry, now_ms);
    }

    fn skip(&self, keys: Vec<String>) {
        let mut health = self.lock();
        keys.iter().for_each(|k| health.skip(k));
    }

    fn all_skipped(&self, keys: Vec<String>) -> bool {
        self.lock().all_skipped(&keys)
    }
}

impl FreeHealth {
    fn lock(&self) -> MutexGuard<'_, AutoHealth> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }
}

fn http_status(status: i32) -> Option<u16> {
    u16::try_from(status).ok().filter(|s| *s > 0)
}

#[uniffi::export]
fn should_try_next(status: i32) -> bool {
    crate::auto_failover::should_try_next(http_status(status))
}

#[uniffi::export]
fn summarize_failures(classes: Vec<ErrorClass>) -> ErrorClass {
    crate::auto_failover::summarize(&classes)
}
