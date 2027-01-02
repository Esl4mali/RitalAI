//! The functions exported to Android (and later macOS). Plain data in, plain data out.

#[uniffi::export]
fn is_valid_model_id(id: String) -> bool {
    crate::catalog::is_sane_model_id(&id)
}
