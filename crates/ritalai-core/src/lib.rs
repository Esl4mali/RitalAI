//! Pure logic shared by the RitalAI apps: no network, async or platform APIs.

pub mod ai_error;
pub mod auto_failover;
pub mod catalog;
pub mod prompt;
pub mod provider;
pub mod retry_after;
pub mod selection_text;
pub mod smart_context;
pub mod sse;
pub mod url_policy;

#[cfg(feature = "ffi")]
mod ffi;
#[cfg(feature = "ffi")]
uniffi::setup_scaffolding!();
