pub use ritalai_core::url_policy::*;
use reqwest::redirect::Policy;

/// Redirect policy that refuses all automatic HTTP redirects so auth headers and allowlists
/// cannot be bypassed via 30x responses.
pub fn no_redirect_policy() -> Policy {
    Policy::none()
}
