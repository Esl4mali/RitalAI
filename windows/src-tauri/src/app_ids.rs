//! Names that must differ between the installed app and a side-by-side test build.

use std::sync::OnceLock;

const PRODUCTION: &str = "com.ritalai.windows";

static IDENTIFIER: OnceLock<String> = OnceLock::new();

/// Called once at startup with the identifier from the Tauri config.
pub fn init(identifier: &str) {
    let _ = IDENTIFIER.set(identifier.to_string());
}

/// Names the key store entries and the updates folder.
pub fn identifier() -> &'static str {
    IDENTIFIER.get().map_or(PRODUCTION, String::as_str)
}

pub fn is_test_build() -> bool {
    identifier().ends_with(".test")
}

/// The "run at sign-in" registry value.
pub fn run_value() -> &'static str {
    if is_test_build() {
        "RitalAI Test"
    } else {
        "RitalAI"
    }
}
