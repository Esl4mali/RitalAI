//! The functions exported to Android (and later macOS). Plain data in, plain data out.

#[uniffi::export]
fn is_valid_model_id(id: String) -> bool {
    crate::catalog::is_sane_model_id(&id)
}

#[uniffi::export]
fn detect_smart_context(text: String, ui_language: String) -> Option<crate::smart_context::SmartContextDetection> {
    crate::smart_context::detect_smart_context(&text, &ui_language)
}
