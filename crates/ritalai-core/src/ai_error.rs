//! Error classes shared by streaming and the connection test. The UI localizes `class`;
//! `detail` is the raw text shown under "details". Pure module.

use serde::Serialize;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum ErrorClass {
    /// The free source was picked but the user has not agreed to it yet. Nothing was sent.
    ConsentRequired,
    MissingKey,
    BadKey,
    RateLimited,
    NoCredit,
    ModelUnavailable,
    Timeout,
    Offline,
    Server,
    BadRequest,
    Blocked,
    FreeExhausted,
    /// The keyless source refused us. There is no key, so this is never "wrong key".
    FreeUnavailable,
    /// The keyless source reads text only. Nothing was sent.
    ImageUnsupported,
    Cancelled,
    SignInFailed,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AiError {
    pub class: ErrorClass,
    pub detail: String,
    pub model: Option<String>,
    #[serde(skip)]
    pub status: Option<u16>,
    #[serde(skip)]
    pub retry_after_secs: Option<u64>,
}

impl AiError {
    pub fn new(class: ErrorClass, detail: impl Into<String>) -> Self {
        Self {
            class,
            detail: detail.into(),
            model: None,
            status: None,
            retry_after_secs: None,
        }
    }

    pub fn with_model(mut self, model: &str) -> Self {
        if !model.is_empty() {
            self.model = Some(model.to_string());
        }
        self
    }
}

/// Pulls the human-readable message out of the error shapes the providers use.
pub fn extract_message(body: &str) -> String {
    let from_json = serde_json::from_str::<serde_json::Value>(body)
        .ok()
        .and_then(|v| {
            // Gemini wraps streaming errors in a one-element array.
            let v = v.get(0).cloned().unwrap_or(v);
            let err = v.get("error");
            err.and_then(|e| e.get("message"))
                .or(err)
                .or_else(|| v.get("message"))
                .or_else(|| v.get("detail"))
                .and_then(|m| m.as_str())
                .map(str::to_string)
        });
    from_json
        .filter(|m| !m.trim().is_empty())
        .unwrap_or_else(|| body.trim().to_string())
        .chars()
        .take(400)
        .collect()
}

/// True when an error complains about an optional speed parameter, not about the model or the text.
pub fn names_tuning_parameter(body: &str) -> bool {
    let lower = body.to_lowercase();
    ["reasoning_effort", "reasoning effort", "reasoningeffort", "temperature", "thinking"]
        .iter()
        .any(|n| lower.contains(n))
}

fn names_missing_model(lower: &str, model: &str) -> bool {
    let id = model.trim().to_lowercase();
    let named = id.len() > 3 && lower.contains(&id);
    let phrases = [
        "not found",
        "not exist",
        "no such model",
        "no longer",
        "decommissioned",
        "deprecated",
        "invalid model",
        "unknown model",
        "not a valid model",
        "model_not_found",
        "not supported for generatecontent",
        "unavailable model",
    ];
    !names_tuning_parameter(lower)
        && ((named && lower.contains("not available"))
            || ((named || lower.contains("model")) && phrases.iter().any(|n| lower.contains(n))))
}

pub fn classify_http(status: u16, body: &str) -> AiError {
    classify_http_for(status, body, "")
}

/// Like [`classify_http`], for a request whose model id is known.
pub fn classify_http_for(status: u16, body: &str, model: &str) -> AiError {
    let message = extract_message(body);
    let lower = body.to_lowercase();
    let class = match status {
        401 | 403 => ErrorClass::BadKey,
        402 => ErrorClass::NoCredit,
        404 => ErrorClass::ModelUnavailable,
        408 | 504 => ErrorClass::Timeout,
        429 if lower.contains("insufficient_quota") => ErrorClass::NoCredit,
        429 => ErrorClass::RateLimited,
        // Gemini answers a wrong key with 400 instead of 401.
        400 if lower.contains("api key not valid") || lower.contains("api_key_invalid") => {
            ErrorClass::BadKey
        }
        400 | 410 | 422 if names_missing_model(&lower, model) => ErrorClass::ModelUnavailable,
        400..=499 => ErrorClass::BadRequest,
        _ => ErrorClass::Server,
    };
    let detail = if message.is_empty() {
        format!("HTTP {status}")
    } else {
        format!("HTTP {status}: {message}")
    };
    AiError {
        status: Some(status),
        ..AiError::new(class, detail)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_status_codes_to_classes() {
        let class = |s, b| classify_http(s, b).class;
        assert_eq!(class(401, ""), ErrorClass::BadKey);
        assert_eq!(class(403, ""), ErrorClass::BadKey);
        assert_eq!(class(402, ""), ErrorClass::NoCredit);
        assert_eq!(class(429, "slow down"), ErrorClass::RateLimited);
        assert_eq!(
            class(429, r#"{"error":{"code":"insufficient_quota"}}"#),
            ErrorClass::NoCredit
        );
        assert_eq!(class(404, ""), ErrorClass::ModelUnavailable);
        assert_eq!(class(503, ""), ErrorClass::Server);
        assert_eq!(
            class(400, r#"{"error":{"message":"API key not valid."}}"#),
            ErrorClass::BadKey
        );
        assert_eq!(
            class(400, "The model `x` has been decommissioned"),
            ErrorClass::ModelUnavailable
        );
        assert_eq!(
            class(400, "messages must not be empty"),
            ErrorClass::BadRequest
        );
    }

    #[test]
    fn missing_models_and_rejected_parameters_are_told_apart() {
        let class = |s, b| classify_http_for(s, b, "gpt-x").class;
        assert_eq!(class(400, "gpt-x does not exist"), ErrorClass::ModelUnavailable);
        assert_eq!(class(400, "No such model"), ErrorClass::ModelUnavailable);
        assert_eq!(class(410, "this model is deprecated"), ErrorClass::ModelUnavailable);
        assert_eq!(class(400, "max_tokens is too large for gpt-x"), ErrorClass::BadRequest);
        assert_eq!(class(400, "temperature is deprecated for this model"), ErrorClass::BadRequest);
        assert_eq!(class(422, "unknown model setting: reasoning_effort"), ErrorClass::BadRequest);
        assert_eq!(class(504, ""), ErrorClass::Timeout);
    }

    #[test]
    fn extracts_messages_from_known_shapes() {
        assert_eq!(extract_message(r#"{"error":{"message":"nope"}}"#), "nope");
        assert_eq!(extract_message(r#"[{"error":{"message":"gem"}}]"#), "gem");
        assert_eq!(extract_message(r#"{"message":"top"}"#), "top");
        assert_eq!(extract_message(r#"{"error":"plain"}"#), "plain");
        assert_eq!(extract_message("  text  "), "text");
        assert_eq!(classify_http(500, "").detail, "HTTP 500");
    }
}
