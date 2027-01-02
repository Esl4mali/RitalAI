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
    if let Some(err) = val.get("error").filter(|e| !e.is_null()) {
        let status = err
            .get("code")
            .and_then(|c| c.as_u64())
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
                    return SseParsed::Error(AiError::new(ErrorClass::Blocked, reason));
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
                return SseParsed::Error(AiError::new(ErrorClass::Blocked, finish_reason));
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
            if thought {
                return SseParsed::Event(StreamEvent::Reasoning);
            }
            if finish_reason == "STOP" || finish_reason == "MAX_TOKENS" {
                return SseParsed::Done;
            }
            if !finish_reason.is_empty() {
                let detail = format!("Gemini stopped generating: {finish_reason}");
                return SseParsed::Error(AiError::new(ErrorClass::Server, detail));
            }
            SseParsed::Ignore
        }
        AIProvider::Anthropic => match val["type"].as_str().unwrap_or("") {
            "message_stop" => SseParsed::Done,
            "content_block_delta" => match val["delta"]["text"].as_str() {
                Some(t) => text_event(t),
                None if val["delta"]["type"] == "thinking_delta" => {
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
