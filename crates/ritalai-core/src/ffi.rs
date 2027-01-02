//! The functions exported to Android (and later macOS). Plain data in, plain data out.

use crate::ai_error::{self, ErrorClass};
use crate::prompt::{BuiltPrompt, PromptRequest};
use crate::provider::AIProvider;
use crate::sse::{self, SseParsed, StreamEvent};
use crate::auto_failover::AutoHealth;
use crate::catalog::{AutoEntry, ProviderCatalog};
use std::collections::HashMap;
use std::sync::{Mutex, MutexGuard};

#[uniffi::export]
fn is_allowed_server_url(url: String) -> bool {
    crate::url_policy::is_allowed_server_url(&url)
}

#[uniffi::export]
fn is_valid_model_id(id: String) -> bool {
    crate::catalog::is_sane_model_id(&id)
}

#[uniffi::export]
fn detect_smart_context(text: String, ui_language: String) -> Option<crate::smart_context::SmartContextDetection> {
    crate::smart_context::detect_smart_context(&text, &ui_language)
}

#[uniffi::export]
fn detect_smart_context_with_rates(
    text: String,
    ui_language: String,
    rates: HashMap<String, f64>,
) -> Option<crate::smart_context::SmartContextDetection> {
    crate::smart_context::detect_with_rates(&text, &ui_language, &|code| rates.get(code).copied())
}

#[uniffi::export]
fn is_meaningful_selection(raw: String) -> bool {
    crate::selection_text::is_meaningful_selection(&raw)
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

#[derive(uniffi::Enum)]
pub enum SseStyle {
    OpenAi,
    Gemini,
    Anthropic,
}

#[derive(uniffi::Enum)]
pub enum SseLine {
    Delta { text: String },
    Reasoning,
    Done,
    Ignore,
    /// `code` is 0 when the provider sent none.
    Error { message: String, code: i32, class: ErrorClass },
}

#[uniffi::export]
fn parse_sse_line(line: String, style: SseStyle) -> SseLine {
    let provider = match style {
        SseStyle::OpenAi => AIProvider::Openai,
        SseStyle::Gemini => AIProvider::Gemini,
        SseStyle::Anthropic => AIProvider::Anthropic,
    };
    match sse::parse_sse_line(provider, &line) {
        SseParsed::Event(StreamEvent::Text(text)) => SseLine::Delta { text },
        SseParsed::Event(StreamEvent::Reasoning) => SseLine::Reasoning,
        SseParsed::Done => SseLine::Done,
        SseParsed::Ignore => SseLine::Ignore,
        SseParsed::Error(e) => {
            // The app shows the status itself, so the message stays the provider's own words.
            let prefix = format!("HTTP {}: ", e.status.unwrap_or(0));
            SseLine::Error {
                message: e.detail.strip_prefix(&prefix).unwrap_or(&e.detail).to_string(),
                code: e.status.map_or(0, i32::from),
                class: e.class,
            }
        }
    }
}

#[derive(uniffi::Record)]
pub struct HttpFailure {
    pub class: ErrorClass,
    pub detail: String,
}

#[uniffi::export]
fn classify_http(status: i32, body: String, model: String) -> HttpFailure {
    let err = ai_error::classify_http_for(http_status(status).unwrap_or(0), &body, &model);
    HttpFailure { class: err.class, detail: err.detail }
}

#[uniffi::export]
fn names_tuning_parameter(body: String) -> bool {
    ai_error::names_tuning_parameter(&body)
}

#[derive(uniffi::Record)]
pub struct CatalogData {
    pub updated: String,
    pub auto: Vec<AutoEntry>,
    pub providers: HashMap<String, ProviderCatalog>,
}

/// `None` for anything that is not a usable catalogue.
#[uniffi::export]
fn parse_catalog(raw: String) -> Option<CatalogData> {
    crate::catalog::parse(&raw).map(|c| CatalogData {
        updated: c.updated,
        auto: c.auto,
        providers: c.providers.into_iter().collect(),
    })
}

#[uniffi::export]
fn build_prompt(request: PromptRequest) -> BuiltPrompt {
    crate::prompt::build_prompt(&request)
}
