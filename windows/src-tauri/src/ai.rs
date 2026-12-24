//! Network side of the AI providers. Free of Tauri so it can be tested on any host:
//! callers pass a callback and forward the events to the UI themselves.

use crate::ai_error::{classify_http, extract_message, AiError, ErrorClass};
use crate::ai_request::{is_chat_model_id, is_local_server, AiRequest, Omit};
use crate::auto_engine::{exhausted_error, reword, AutoHealth};
use crate::catalog::{auto_source_base_url, Catalog, MAX_CATALOG_BYTES, REMOTE_URL};
use crate::models::{AIProvider, ModelInfo, TestConnectionResult};
use futures_util::StreamExt;
use std::collections::HashMap;
use std::ops::ControlFlow;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Duration;
use tokio::task::AbortHandle;
use tokio::time::{timeout, timeout_at, Instant};

const TEST_LIMIT: Duration = Duration::from_secs(8);
const AUTO_FIRST_TOKEN: Duration = Duration::from_secs(7);
const LIST_LIMIT: Duration = Duration::from_secs(12);

fn ai_client() -> Result<&'static reqwest::Client, AiError> {
    static CLIENT: OnceLock<Result<reqwest::Client, String>> = OnceLock::new();
    CLIENT
        .get_or_init(|| {
            // No overall timeout: every caller sets first-token and between-chunk limits instead.
            reqwest::Client::builder()
                .connect_timeout(Duration::from_secs(8))
                .build()
                .map_err(|e| e.to_string())
        })
        .as_ref()
        .map_err(|e| AiError::new(ErrorClass::Server, e.clone()))
}

fn network_error(e: reqwest::Error) -> AiError {
    let class = if e.is_timeout() {
        ErrorClass::Timeout
    } else {
        ErrorClass::Offline
    };
    AiError::new(class, e.without_url().to_string())
}

fn timed_out() -> AiError {
    AiError::new(ErrorClass::Timeout, "")
}

pub struct StreamRegistry {
    next_token: AtomicU64,
    handles: Mutex<HashMap<String, (u64, AbortHandle)>>,
}

impl StreamRegistry {
    pub fn new() -> Self {
        Self {
            next_token: AtomicU64::new(1),
            handles: Mutex::new(HashMap::new()),
        }
    }

    pub fn insert(&self, id: String, handle: AbortHandle) -> u64 {
        let token = self.next_token.fetch_add(1, Ordering::Relaxed);
        let mut map = self.handles.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((_, prev)) = map.insert(id, (token, handle)) {
            prev.abort();
        }
        token
    }

    pub fn cancel(&self, id: &str) {
        if let Some((_, handle)) = self
            .handles
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(id)
        {
            handle.abort();
        }
    }

    /// False when the entry was already cancelled or replaced.
    pub fn remove_if_token(&self, id: &str, token: u64) -> bool {
        let mut map = self.handles.lock().unwrap_or_else(|e| e.into_inner());
        let current = map.get(id).is_some_and(|(t, _)| *t == token);
        if current {
            map.remove(id);
        }
        current
    }
}

#[derive(Debug, Clone, Copy)]
pub struct Limits {
    pub first_token: Duration,
    pub between_chunks: Duration,
    pub require_text_before_first_token: bool,
}

impl Limits {
    pub fn for_server(provider: AIProvider, base_url: &str) -> Self {
        // A local server loads the model from disk on the first call, which can take a while.
        let first = if is_local_server(provider, base_url) {
            120
        } else {
            25
        };
        Self {
            first_token: Duration::from_secs(first),
            between_chunks: Duration::from_secs(30),
            require_text_before_first_token: false,
        }
    }
}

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
            if !finish_reason.is_empty() && finish_reason != "STOP" {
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

async fn send(req: &AiRequest, omit: Omit) -> Result<reqwest::Response, AiError> {
    let mut builder = ai_client()?.post(req.endpoint()).json(&req.body(omit));
    let key = req.api_key.trim();
    builder = match req.provider {
        AIProvider::Gemini => builder.header("x-goog-api-key", key),
        AIProvider::Anthropic => builder
            .header("x-api-key", key)
            .header("anthropic-version", "2023-06-01"),
        _ if key.is_empty() => builder,
        _ => builder.bearer_auth(key),
    };
    builder.send().await.map_err(network_error)
}

/// Opens the stream; a 400 that names an optional parameter is retried once without it.
async fn open_stream(req: &AiRequest) -> Result<reqwest::Response, AiError> {
    let mut omit = Omit::default();
    loop {
        let resp = send(req, omit).await?;
        let status = resp.status().as_u16();
        if resp.status().is_success() {
            return Ok(resp);
        }
        let retry_after_secs = resp
            .headers()
            .get(reqwest::header::RETRY_AFTER)
            .and_then(|v| v.to_str().ok())
            .and_then(|v| v.trim().parse().ok());
        let body = resp.text().await.unwrap_or_default();
        if status == 400 && omit == Omit::default() {
            if let Some(next) = Omit::from_rejection(&body) {
                omit = next;
                continue;
            }
        }
        return Err(AiError {
            retry_after_secs,
            ..classify_http(status, &body)
        });
    }
}

/// Streams one request. `on_event` may return `Break` to stop early (used by the connection test).
pub async fn stream_request<F>(
    req: &AiRequest,
    limits: Limits,
    on_event: &mut F,
) -> Result<(), AiError>
where
    F: FnMut(StreamEvent) -> ControlFlow<()> + Send,
{
    let deadline = Instant::now() + limits.first_token;
    let resp = timeout_at(deadline, open_stream(req))
        .await
        .map_err(|_| timed_out())??;
    let mut stream = resp.bytes_stream();
    // Raw bytes are buffered so multi-byte UTF-8 (Arabic) never splits across network chunks.
    let mut buf: Vec<u8> = Vec::new();
    let mut alive = false;
    let mut got_text = false;
    loop {
        let started = if limits.require_text_before_first_token {
            got_text
        } else {
            alive
        };
        let limit = if started {
            Instant::now() + limits.between_chunks
        } else {
            deadline
        };
        let chunk = timeout_at(limit, stream.next())
            .await
            .map_err(|_| timed_out())?;
        let ended = chunk.is_none();
        match chunk {
            Some(bytes) => buf.extend_from_slice(&bytes.map_err(network_error)?),
            None => buf.push(b'\n'),
        }
        while let Some(pos) = buf.iter().position(|&b| b == b'\n') {
            let raw: Vec<u8> = buf.drain(..=pos).collect();
            let line = String::from_utf8_lossy(&raw);
            let Some(payload) = line.trim().strip_prefix("data:").map(str::trim) else {
                continue;
            };
            let parsed = if payload == "[DONE]" {
                SseParsed::Done
            } else {
                parse_sse_payload(req.provider, payload)
            };
            match parsed {
                SseParsed::Event(event) => {
                    alive = true;
                    got_text |= matches!(event, StreamEvent::Text(_));
                    if on_event(event).is_break() {
                        return Ok(());
                    }
                }
                SseParsed::Error(e) => return Err(e),
                SseParsed::Done if got_text => return Ok(()),
                SseParsed::Done => return Err(AiError::new(ErrorClass::Server, "Empty response")),
                SseParsed::Ignore => {}
            }
        }
        if ended {
            return if got_text {
                Ok(())
            } else {
                Err(AiError::new(ErrorClass::Server, "Empty response"))
            };
        }
    }
}

fn auto_health() -> &'static Mutex<AutoHealth> {
    static HEALTH: OnceLock<Mutex<AutoHealth>> = OnceLock::new();
    HEALTH.get_or_init(|| Mutex::new(AutoHealth::default()))
}

fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as u64)
}

pub struct AutoPrompt<'a> {
    pub system: &'a str,
    pub user: &'a str,
    pub fast: bool,
}

/// Runs the keyless free source, moving to the next entry until something visible was produced.
/// `consent` is checked here, below every caller, so nothing can be sent before the user agrees.
/// Returns the model that answered.
pub async fn stream_auto<F>(
    catalog: &Catalog,
    consent: bool,
    prompt: AutoPrompt<'_>,
    on_event: &mut F,
) -> Result<String, AiError>
where
    F: FnMut(StreamEvent) -> ControlFlow<()> + Send,
{
    stream_auto_inner(catalog, consent, prompt, true, on_event).await
}

async fn stream_auto_inner<F>(
    catalog: &Catalog,
    consent: bool,
    prompt: AutoPrompt<'_>,
    require_text: bool,
    on_event: &mut F,
) -> Result<String, AiError>
where
    F: FnMut(StreamEvent) -> ControlFlow<()> + Send,
{
    if !consent {
        return Err(AiError::new(ErrorClass::ConsentRequired, ""));
    }
    let entries = auto_health()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .candidates(catalog, now_ms());
    let mut attempts = vec![];
    let health = || auto_health().lock().unwrap_or_else(|e| e.into_inner());
    for entry in entries {
        let Some(base_url) = auto_source_base_url(&entry.source) else {
            continue;
        };
        let req = AiRequest {
            provider: AIProvider::Auto,
            base_url: base_url.to_string(),
            api_key: String::new(),
            model: entry.model.clone(),
            system_prompt: prompt.system.to_string(),
            user_prompt: prompt.user.to_string(),
            fast: prompt.fast,
            reasoning_effort: entry.reasoning_effort.clone(),
        };
        let limits = Limits {
            first_token: AUTO_FIRST_TOKEN,
            between_chunks: Duration::from_secs(30),
            require_text_before_first_token: require_text,
        };
        let mut shown = false;
        let result = stream_request(&req, limits, &mut |event| {
            shown |= matches!(event, StreamEvent::Text(_));
            on_event(event)
        })
        .await;
        match result {
            Ok(()) => {
                health().record_success(&attempts);
                return Ok(entry.model);
            }
            Err(e) if shown => {
                health().record_success(&attempts);
                return Err(reword(e).with_model(&entry.model));
            }
            Err(e) => {
                health().record_failure(&entry, &e, now_ms());
                attempts.push((entry, e));
            }
        }
    }
    let cooling = health().is_cooling(catalog, now_ms());
    Err(exhausted_error(&attempts, cooling))
}

pub struct TestTarget<'a> {
    pub provider: AIProvider,
    pub api_key: String,
    pub model: String,
    pub base_url: String,
    pub catalog: &'a Catalog,
    pub free_source_consent: bool,
}

/// One streaming request that stops at the first sign of life; 8 s for the whole test.
pub async fn test_connection(target: TestTarget<'_>) -> TestConnectionResult {
    let started = Instant::now();
    let outcome = timeout(TEST_LIMIT, run_test(&target))
        .await
        .unwrap_or_else(|_| Err(timed_out()));
    let latency_ms = started.elapsed().as_millis().max(1) as u64;
    match outcome {
        Ok((resolved_model, used_default)) => TestConnectionResult {
            success: true,
            resolved_model,
            latency_ms,
            used_default,
            error: None,
        },
        Err(error) => TestConnectionResult {
            success: false,
            resolved_model: target.model.clone(),
            latency_ms,
            used_default: false,
            error: Some(error),
        },
    }
}

async fn run_test(t: &TestTarget<'_>) -> Result<(String, bool), AiError> {
    const PROMPT: &str = "Reply with OK.";
    let mut stop = |_: StreamEvent| ControlFlow::Break(());
    if t.provider == AIProvider::Auto {
        let prompt = AutoPrompt {
            system: "",
            user: PROMPT,
            fast: true,
        };
        return stream_auto_inner(t.catalog, t.free_source_consent, prompt, false, &mut stop)
            .await
            .map(|m| (m, false));
    }
    if t.provider.requires_api_key() && t.api_key.trim().is_empty() {
        return Err(AiError::new(ErrorClass::MissingKey, ""));
    }
    let mut req = AiRequest {
        provider: t.provider,
        base_url: t.base_url.clone(),
        api_key: t.api_key.clone(),
        model: resolve_local_model(t.provider, &t.model, &t.base_url, &t.api_key).await?,
        system_prompt: String::new(),
        user_prompt: PROMPT.into(),
        fast: true,
        reasoning_effort: None,
    };
    let limits = Limits {
        first_token: TEST_LIMIT,
        between_chunks: TEST_LIMIT,
        require_text_before_first_token: false,
    };
    match stream_request(&req, limits, &mut stop).await {
        Ok(()) => Ok((req.model, false)),
        Err(e) if e.class == ErrorClass::ModelUnavailable => {
            let fallback = t
                .catalog
                .default_model(t.provider)
                .filter(|d| *d != req.model);
            let Some(default) = fallback else {
                return Err(e.with_model(&req.model));
            };
            req.model = default.to_string();
            stream_request(&req, limits, &mut stop)
                .await
                .map_err(|e| e.with_model(&req.model))?;
            Ok((req.model, true))
        }
        Err(e) => Err(e.with_model(&req.model)),
    }
}

/// Ollama and Custom have no catalogue default, so a blank model means "first one the server lists".
pub async fn resolve_local_model(
    provider: AIProvider,
    model: &str,
    base_url: &str,
    api_key: &str,
) -> Result<String, AiError> {
    if !model.trim().is_empty() {
        return Ok(model.trim().to_string());
    }
    fetch_models(provider, api_key, base_url)
        .await?
        .into_iter()
        .next()
        .map(|m| m.id)
        .ok_or_else(|| AiError::new(ErrorClass::ModelUnavailable, "The server lists no models"))
}

pub async fn fetch_models(
    provider: AIProvider,
    api_key: &str,
    base_url: &str,
) -> Result<Vec<ModelInfo>, AiError> {
    let base = base_url.trim().trim_end_matches('/');
    let key = api_key.trim();
    let client = ai_client()?;
    let req = match provider {
        AIProvider::Auto => return Ok(vec![]),
        AIProvider::Gemini => client
            .get(format!("{base}/models?pageSize=200"))
            .header("x-goog-api-key", key),
        AIProvider::Anthropic => client
            .get(format!("{base}/models?limit=100"))
            .header("x-api-key", key)
            .header("anthropic-version", "2023-06-01"),
        AIProvider::Ollama => client.get(format!("{}/api/tags", base.trim_end_matches("/v1"))),
        _ if key.is_empty() => client.get(format!("{base}/models")),
        _ => client.get(format!("{base}/models")).bearer_auth(key),
    };
    let load = async {
        let resp = req.send().await.map_err(network_error)?;
        let status = resp.status();
        let body = resp.text().await.map_err(network_error)?;
        if !status.is_success() {
            return Err(classify_http(status.as_u16(), &body));
        }
        Ok(parse_model_list(provider, &body))
    };
    timeout(LIST_LIMIT, load).await.map_err(|_| timed_out())?
}

pub fn parse_model_list(provider: AIProvider, body: &str) -> Vec<ModelInfo> {
    let json: serde_json::Value = serde_json::from_str(body).unwrap_or_default();
    let (list, id_key) = match provider {
        AIProvider::Gemini | AIProvider::Ollama => (&json["models"], "name"),
        _ => (&json["data"], "id"),
    };
    let mut out: Vec<ModelInfo> = vec![];
    for item in list.as_array().into_iter().flatten() {
        let id = item[id_key]
            .as_str()
            .unwrap_or("")
            .trim_start_matches("models/");
        if id.is_empty() || !is_chat_model_id(id) || out.iter().any(|m| m.id == id) {
            continue;
        }
        if let Some(methods) = item["supportedGenerationMethods"].as_array() {
            if !methods.iter().any(|m| m == "generateContent") {
                continue;
            }
        }
        let display = item["displayName"]
            .as_str()
            .or(item["display_name"].as_str())
            .unwrap_or(id);
        // Only what the provider states: guessing "free" from a model name misled users before.
        let free_price = item["pricing"]["prompt"] == "0" && item["pricing"]["completion"] == "0";
        out.push(ModelInfo {
            id: id.to_string(),
            display_name: display.to_string(),
            is_free: provider == AIProvider::Ollama || id.ends_with(":free") || free_price,
            context_length: item["context_length"].as_u64(),
        });
    }
    out
}

/// Exchanges a one-time OpenRouter code for a key. Never include the response body in errors.
pub async fn exchange_openrouter_code(code: &str, verifier: &str) -> Result<String, AiError> {
    let body = serde_json::json!({
        "code": code.trim(),
        "code_verifier": verifier,
        "code_challenge_method": "S256",
    });
    let load = async {
        let resp = ai_client()?
            .post(crate::oauth::EXCHANGE_URL)
            .json(&body)
            .send()
            .await
            .map_err(network_error)?;
        let status = resp.status();
        if !status.is_success() {
            return Err(AiError::new(
                ErrorClass::SignInFailed,
                format!("HTTP {}", status.as_u16()),
            ));
        }
        let json: serde_json::Value = resp.json().await.map_err(network_error)?;
        json["key"]
            .as_str()
            .filter(|k| !k.is_empty())
            .map(str::to_string)
            .ok_or_else(|| AiError::new(ErrorClass::SignInFailed, "No key in response"))
    };
    timeout(Duration::from_secs(15), load)
        .await
        .map_err(|_| timed_out())?
}

/// Downloads the catalogue: 5 s limit and a hard size cap. The caller validates the content.
pub async fn download_catalog() -> Option<String> {
    let load = async {
        let resp = ai_client().ok()?.get(REMOTE_URL).send().await.ok()?;
        if !resp.status().is_success() {
            return None;
        }
        let mut out: Vec<u8> = vec![];
        let mut stream = resp.bytes_stream();
        while let Some(chunk) = stream.next().await {
            out.extend_from_slice(&chunk.ok()?);
            if out.len() > MAX_CATALOG_BYTES {
                return None;
            }
        }
        String::from_utf8(out).ok()
    };
    timeout(Duration::from_secs(5), load).await.ok().flatten()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::bundled;
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::sync::Arc;

    fn text(s: &str) -> SseParsed {
        SseParsed::Event(StreamEvent::Text(s.into()))
    }

    #[test]
    fn parses_sse_deltas_for_all_styles() {
        let openai = r#"{"choices":[{"delta":{"content":"مرحباً"}}]}"#;
        assert_eq!(parse_sse_payload(AIProvider::Openai, openai), text("مرحباً"));
        let gemini = r#"{"candidates":[{"content":{"parts":[{"text":"thinking...","thought":true},{"text":"Hello"}]}}]}"#;
        assert_eq!(parse_sse_payload(AIProvider::Gemini, gemini), text("Hello"));
        let anthropic = r#"{"type":"content_block_delta","delta":{"text":"أهلاً"}}"#;
        assert_eq!(
            parse_sse_payload(AIProvider::Anthropic, anthropic),
            text("أهلاً")
        );
    }

    #[test]
    fn reasoning_counts_as_a_sign_of_life_but_not_as_text() {
        let reasoning = SseParsed::Event(StreamEvent::Reasoning);
        let kilo = r#"{"choices":[{"delta":{"content":"","reasoning":"hmm"}}]}"#;
        assert_eq!(parse_sse_payload(AIProvider::Auto, kilo), reasoning);
        let gemini = r#"{"candidates":[{"content":{"parts":[{"text":"x","thought":true}]}}]}"#;
        assert_eq!(parse_sse_payload(AIProvider::Gemini, gemini), reasoning);
        let claude =
            r#"{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"x"}}"#;
        assert_eq!(parse_sse_payload(AIProvider::Anthropic, claude), reasoning);
    }

    #[test]
    fn surfaces_blocks_and_mid_stream_errors() {
        let class = |p, s| match parse_sse_payload(p, s) {
            SseParsed::Error(e) => Some(e.class),
            _ => None,
        };
        let blocked = r#"{"promptFeedback":{"blockReason":"SAFETY"}}"#;
        assert_eq!(
            class(AIProvider::Gemini, blocked),
            Some(ErrorClass::Blocked)
        );
        let finish = r#"{"candidates":[{"finishReason":"PROHIBITED_CONTENT"}]}"#;
        assert_eq!(class(AIProvider::Gemini, finish), Some(ErrorClass::Blocked));
        assert_eq!(
            class(
                AIProvider::Gemini,
                r#"{"candidates":[{"finishReason":"STOP"}]}"#
            ),
            None
        );
        let limited = r#"{"error":{"code":429,"message":"slow down"}}"#;
        assert_eq!(
            class(AIProvider::Openrouter, limited),
            Some(ErrorClass::RateLimited)
        );
    }

    #[test]
    fn model_list_keeps_chat_models_and_marks_only_stated_free_ones() {
        let body = r#"{"data":[{"id":"a/b:free"},{"id":"x/embed-1"},{"id":"p","pricing":{"prompt":"0","completion":"0"}},{"id":"paid-flash"}]}"#;
        let list = parse_model_list(AIProvider::Openrouter, body);
        let got: Vec<_> = list.iter().map(|m| (m.id.as_str(), m.is_free)).collect();
        assert_eq!(
            got,
            [("a/b:free", true), ("p", true), ("paid-flash", false)]
        );
    }

    /// Local HTTP server that answers each connection with the next canned response.
    /// Returns its base URL and the request bodies it received.
    fn serve(replies: Vec<&'static str>) -> (String, Arc<Mutex<Vec<String>>>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/v1", listener.local_addr().unwrap());
        let seen = Arc::new(Mutex::new(vec![]));
        let log = seen.clone();
        std::thread::spawn(move || {
            for reply in replies {
                let (mut s, _) = listener.accept().unwrap();
                let mut buf = vec![];
                let mut chunk = [0u8; 4096];
                loop {
                    let n = s.read(&mut chunk).unwrap_or(0);
                    buf.extend_from_slice(&chunk[..n]);
                    let all = String::from_utf8_lossy(&buf).into_owned();
                    if let Some((head, body)) = all.split_once("\r\n\r\n") {
                        let len = head
                            .lines()
                            .find_map(|l| {
                                l.to_lowercase()
                                    .strip_prefix("content-length:")
                                    .map(|v| v.trim().parse::<usize>().unwrap())
                            })
                            .unwrap_or(0);
                        if body.len() >= len {
                            log.lock().unwrap().push(all);
                            break;
                        }
                    }
                    if n == 0 {
                        break;
                    }
                }
                let _ = s.write_all(reply.as_bytes());
            }
        });
        (url, seen)
    }

    const OK: &str = "HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n: keepalive\n\ndata: {\"choices\":[{\"delta\":{\"content\":\"OK\"}}]}\n\ndata: [DONE]\n\n";
    const EMPTY: &str = "HTTP/1.1 200 OK\r\nConnection: close\r\n\r\ndata: [DONE]\n\n";
    const BAD_PARAM: &str = "HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n{\"error\":{\"message\":\"Unknown parameter reasoning_effort\"}}";
    const NO_MODEL: &str = "HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n{\"error\":{\"message\":\"model not found\"}}";
    const LIMITED: &str =
        "HTTP/1.1 429 Too Many Requests\r\nRetry-After: 120\r\nConnection: close\r\n\r\n{}";

    fn request(base_url: String, model: &str) -> AiRequest {
        AiRequest {
            provider: AIProvider::Openai,
            base_url,
            api_key: "secret-key".into(),
            model: model.into(),
            system_prompt: String::new(),
            user_prompt: "hi".into(),
            fast: true,
            reasoning_effort: None,
        }
    }

    async fn collect(req: &AiRequest) -> Result<String, AiError> {
        let mut out = String::new();
        let limits = Limits {
            first_token: Duration::from_secs(10),
            between_chunks: Duration::from_secs(10),
            require_text_before_first_token: false,
        };
        stream_request(req, limits, &mut |e| {
            if let StreamEvent::Text(t) = e {
                out.push_str(&t);
            }
            ControlFlow::Continue(())
        })
        .await?;
        Ok(out)
    }

    #[tokio::test]
    async fn rejected_parameter_is_dropped_and_retried_once() {
        let (url, seen) = serve(vec![BAD_PARAM, OK]);
        assert_eq!(collect(&request(url, "gpt-6-luna")).await.unwrap(), "OK");
        let seen = seen.lock().unwrap();
        assert!(seen[0].contains("reasoning_effort") && !seen[1].contains("reasoning_effort"));

        let (url, _) = serve(vec![BAD_PARAM, BAD_PARAM]);
        assert_eq!(
            collect(&request(url, "gpt-6-luna"))
                .await
                .unwrap_err()
                .class,
            ErrorClass::BadRequest
        );
    }

    #[tokio::test]
    async fn reports_empty_replies_retry_after_and_unreachable_servers() {
        let (url, _) = serve(vec![EMPTY]);
        assert_eq!(
            collect(&request(url, "m")).await.unwrap_err().class,
            ErrorClass::Server
        );

        let (url, _) = serve(vec![LIMITED]);
        let e = collect(&request(url, "m")).await.unwrap_err();
        assert_eq!(
            (e.class, e.retry_after_secs),
            (ErrorClass::RateLimited, Some(120))
        );

        let e = collect(&request("http://127.0.0.1:1/v1".into(), "m"))
            .await
            .unwrap_err();
        assert_eq!(e.class, ErrorClass::Offline);
        assert!(!e.detail.contains("secret-key"));
    }

    #[test]
    fn local_servers_get_time_to_load_the_model() {
        let first = |p, url| Limits::for_server(p, url).first_token.as_secs();
        assert_eq!(
            first(AIProvider::Ollama, "http://192.168.1.5:11434/v1"),
            120
        );
        assert_eq!(first(AIProvider::Custom, "http://localhost:3001/v1"), 120);
        assert_eq!(first(AIProvider::Custom, "https://api.example.com/v1"), 25);
        assert_eq!(first(AIProvider::Openai, "https://api.openai.com/v1"), 25);
    }

    #[tokio::test]
    async fn silent_server_times_out() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/v1", listener.local_addr().unwrap());
        let limits = Limits {
            first_token: Duration::from_millis(200),
            between_chunks: Duration::from_secs(1),
            require_text_before_first_token: false,
        };
        let e = stream_request(&request(url, "m"), limits, &mut |_| {
            ControlFlow::Continue(())
        })
        .await
        .unwrap_err();
        assert_eq!(e.class, ErrorClass::Timeout);
    }

    #[tokio::test]
    async fn connection_test_falls_back_to_the_default_model_and_says_so() {
        let cat = bundled();
        let target = |url: String| TestTarget {
            provider: AIProvider::Openai,
            api_key: "k".into(),
            model: "gone-model".into(),
            base_url: url,
            catalog: &cat,
            free_source_consent: false,
        };
        let (url, _) = serve(vec![NO_MODEL, OK]);
        let r = test_connection(target(url)).await;
        assert!(r.success && r.used_default);
        assert_eq!(
            r.resolved_model,
            cat.default_model(AIProvider::Openai).unwrap()
        );

        let (url, _) = serve(vec![NO_MODEL, NO_MODEL]);
        let r = test_connection(target(url)).await;
        assert_eq!(r.error.unwrap().class, ErrorClass::ModelUnavailable);
    }

    #[tokio::test]
    async fn free_source_sends_nothing_before_consent() {
        let cat = bundled();
        let prompt = AutoPrompt {
            system: "",
            user: "private",
            fast: true,
        };
        let mut events = 0;
        let e = stream_auto(&cat, false, prompt, &mut |_| {
            events += 1;
            ControlFlow::Continue(())
        })
        .await
        .unwrap_err();
        assert_eq!((e.class, events), (ErrorClass::ConsentRequired, 0));

        let r = test_connection(TestTarget {
            provider: AIProvider::Auto,
            api_key: String::new(),
            model: String::new(),
            base_url: String::new(),
            catalog: &cat,
            free_source_consent: false,
        })
        .await;
        assert_eq!(r.error.unwrap().class, ErrorClass::ConsentRequired);
    }
}
