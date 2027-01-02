//! Parses one server-sent-event payload of each provider style.

use crate::ai_error::{classify_http, extract_message, AiError, ErrorClass};
use crate::provider::AIProvider;

#[derive(Debug, PartialEq)]
pub enum StreamEvent {
    Text(String),
    /// The model is thinking: proves the connection works, never shown.
    Reasoning,
}

#[derive(Debug, PartialEq)]
pub enum SseParsed {
    Event(StreamEvent),
    Done,
    Error(AiError),
    Ignore,
}

fn text_event(text: &str) -> SseParsed {
    if text.is_empty() {
        SseParsed::Ignore
    } else {
        SseParsed::Event(StreamEvent::Text(text.to_string()))
    }
}

pub fn parse_sse_payload(provider: AIProvider, payload: &str) -> SseParsed {
    let val: serde_json::Value = match serde_json::from_str(payload) {
        Ok(v) => v,
        Err(_) => return SseParsed::Ignore,
    };
    let failed = |e: &&serde_json::Value| !(e.is_null() || e.as_bool() == Some(false) || e.as_str() == Some(""));
    if let Some(err) = val.get("error").filter(failed) {
        // Some hosts send the code as text.
        let status = err
            .get("code")
            .and_then(|c| c.as_u64().or_else(|| c.as_str()?.trim().parse().ok()))
            .filter(|c| (400..600).contains(c));
        return SseParsed::Error(match status {
            Some(code) => classify_http(code as u16, payload),
            None => AiError::new(ErrorClass::Server, extract_message(payload)),
        });
    }
    match provider {
        AIProvider::Gemini => {
            if let Some(reason) = val["promptFeedback"]["blockReason"].as_str() {
                if !reason.is_empty() && reason != "BLOCK_REASON_UNSPECIFIED" {
                    let detail = format!("Gemini blocked the request: {reason}");
                    return SseParsed::Error(AiError::new(ErrorClass::Blocked, detail));
                }
            }
            let candidate = &val["candidates"][0];
            let finish_reason = candidate["finishReason"].as_str().unwrap_or("");
            const BLOCKED_REASONS: &[&str] = &[
                "SAFETY",
                "RECITATION",
                "BLOCKLIST",
                "PROHIBITED_CONTENT",
                "SPII",
                "IMAGE_SAFETY",
            ];
            if BLOCKED_REASONS.contains(&finish_reason) {
                let detail = format!("Gemini stopped generating: {finish_reason}");
                return SseParsed::Error(AiError::new(ErrorClass::Blocked, detail));
            }
            let mut combined = String::new();
            let mut thought = false;
            for part in candidate["content"]["parts"]
                .as_array()
                .into_iter()
                .flatten()
            {
                if part["thought"].as_bool() == Some(true) {
                    thought = true;
                } else if let Some(t) = part["text"].as_str() {
                    combined.push_str(t);
                }
            }
            if !combined.is_empty() {
                return text_event(&combined);
            }
            match finish_reason {
                "MAX_TOKENS" => SseParsed::Done,
                "" | "STOP" if thought => SseParsed::Event(StreamEvent::Reasoning),
                // The stream closes by itself after STOP.
                "" | "STOP" => SseParsed::Ignore,
                reason => {
                    let detail = format!("Gemini stopped generating: {reason}");
                    SseParsed::Error(AiError::new(ErrorClass::Server, detail))
                }
            }
        }
        AIProvider::Anthropic => match val["type"].as_str().unwrap_or("") {
            "message_stop" => SseParsed::Done,
            "content_block_delta" => match val["delta"]["text"].as_str() {
                Some(t) => text_event(t),
                None if val["delta"]["type"] == "thinking_delta"
                    || val["delta"]["thinking"].as_str().is_some_and(|s| !s.is_empty()) =>
                {
                    SseParsed::Event(StreamEvent::Reasoning)
                }
                None => SseParsed::Ignore,
            },
            _ => SseParsed::Ignore,
        },
        _ => {
            let delta = &val["choices"][0]["delta"];
            if let Some(t) = delta["content"].as_str().filter(|t| !t.is_empty()) {
                return text_event(t);
            }
            let thinking = ["reasoning", "reasoning_content"]
                .iter()
                .any(|k| delta[*k].as_str().map_or(false, |s| !s.is_empty()));
            if thinking {
                SseParsed::Event(StreamEvent::Reasoning)
            } else {
                SseParsed::Ignore
            }
        }
    }
}

/// One raw line of the stream: only `data:` lines carry anything.
pub fn parse_sse_line(provider: AIProvider, line: &str) -> SseParsed {
    match line.trim().strip_prefix("data:").map(str::trim) {
        None | Some("") => SseParsed::Ignore,
        Some("[DONE]") => SseParsed::Done,
        Some(payload) => parse_sse_payload(provider, payload),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn class(payload: &str) -> Option<ErrorClass> {
        match parse_sse_payload(AIProvider::Openrouter, payload) {
            SseParsed::Error(e) => Some(e.class),
            _ => None,
        }
    }

    #[test]
    fn error_codes_may_be_text_and_plain_errors_are_reported() {
        assert_eq!(class(r#"{"error":{"code":"429","message":"x"}}"#), Some(ErrorClass::RateLimited));
        assert_eq!(class(r#"{"error":{"code":"overloaded","message":"x"}}"#), Some(ErrorClass::Server));
        assert_eq!(class(r#"{"error":"broken"}"#), Some(ErrorClass::Server));
        assert_eq!(class(r#"{"error":null,"choices":[]}"#), None);
    }

    #[test]
    fn only_data_lines_count() {
        let parse = |line| parse_sse_line(AIProvider::Openai, line);
        assert_eq!(parse("event: ping"), SseParsed::Ignore);
        assert_eq!(parse(": keep-alive"), SseParsed::Ignore);
        assert_eq!(parse("data: [DONE]"), SseParsed::Done);
        assert_eq!(parse(r#"data: {"choices":[{"delta":{"content":"a"}}]}"#), text_event("a"));
    }
}
