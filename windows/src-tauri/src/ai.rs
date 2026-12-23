use crate::models::{AIProvider, ModelInfo, TestConnectionResult};
use futures_util::StreamExt;
use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use tauri::{AppHandle, Emitter};
use tokio::task::AbortHandle;

fn ai_client() -> Result<&'static reqwest::Client, String> {
    static CLIENT: OnceLock<Result<reqwest::Client, String>> = OnceLock::new();
    CLIENT
        .get_or_init(|| {
            reqwest::Client::builder()
                .timeout(std::time::Duration::from_secs(90))
                .build()
                .map_err(|e| e.to_string())
        })
        .as_ref()
        .map_err(|e| e.clone())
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
        if let Some((_, handle)) = self.handles.lock().unwrap_or_else(|e| e.into_inner()).remove(id) {
            handle.abort();
        }
    }

    pub fn remove_if_token(&self, id: &str, token: u64) {
        let mut map = self.handles.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((cur_token, _)) = map.get(id) {
            if *cur_token == token {
                map.remove(id);
            }
        }
    }
}

pub fn select_best_free_model(provider: AIProvider, models: &[ModelInfo]) -> String {
    if models.is_empty() {
        return provider.best_free_default_model().to_string();
    }
    match provider {
        AIProvider::Openrouter => {
            if let Some(m) = models
                .iter()
                .find(|m| m.is_free && (m.id.contains("gemini") || m.id.contains("llama-3.3") || m.id.contains("deepseek")))
            {
                return m.id.clone();
            }
            if let Some(m) = models.iter().find(|m| m.is_free || m.id.ends_with(":free")) {
                return m.id.clone();
            }
        }
        AIProvider::Gemini => {
            for needle in ["gemini-2.5-flash", "gemini-2.5-flash-lite", "gemini-2.0-flash", "flash"] {
                if let Some(m) = models.iter().find(|m| m.id.contains(needle) && !m.id.contains("image") && !m.id.contains("tts")) {
                    return m.id.clone();
                }
            }
        }
        AIProvider::Groq => {
            for needle in ["llama-3.3-70b-versatile", "llama-3.1-8b-instant", "gemma2"] {
                if let Some(m) = models.iter().find(|m| m.id.contains(needle)) {
                    return m.id.clone();
                }
            }
        }
        AIProvider::Ollama | AIProvider::Custom => {
            return models[0].id.clone();
        }
        _ => {
            let def = provider.best_free_default_model();
            if models.iter().any(|m| m.id == def) {
                return def.to_string();
            }
        }
    }
    models
        .iter()
        .find(|m| m.is_free)
        .map(|m| m.id.clone())
        .unwrap_or_else(|| provider.best_free_default_model().to_string())
}

pub async fn fetch_models(
    provider: AIProvider,
    api_key: &str,
    base_url: Option<&str>,
) -> Result<Vec<ModelInfo>, String> {
    let base = base_url
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| provider.default_base_url())
        .trim_end_matches('/');

    let client = ai_client()?;

    match provider {
        AIProvider::Gemini => {
            let url = format!("{base}/models?pageSize=100");
            let resp = client
                .get(&url)
                .header("x-goog-api-key", api_key.trim())
                .send()
                .await
                .map_err(|e| e.to_string())?;
            if !resp.status().is_success() {
                let code = resp.status().as_u16();
                let body = resp.text().await.unwrap_or_default();
                return Err(format!("HTTP {code}: {}", body.chars().take(180).collect::<String>()));
            }
            let json: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
            let mut list = vec![];
            if let Some(arr) = json.get("models").and_then(|v| v.as_array()) {
                for item in arr {
                    let raw_name = item.get("name").and_then(|v| v.as_str()).unwrap_or("");
                    let id = raw_name.trim_start_matches("models/").to_string();
                    if id.is_empty() {
                        continue;
                    }
                    let methods = item
                        .get("supportedGenerationMethods")
                        .and_then(|v| v.as_array())
                        .map(|a| a.iter().filter_map(|x| x.as_str()).collect::<Vec<_>>())
                        .unwrap_or_default();
                    if !methods.is_empty() && !methods.contains(&"generateContent") {
                        continue;
                    }
                    let display = item
                        .get("displayName")
                        .and_then(|v| v.as_str())
                        .unwrap_or(&id)
                        .to_string();
                    let is_free = id.contains("flash");
                    list.push(ModelInfo {
                        id,
                        display_name: display,
                        is_free,
                        context_length: None,
                    });
                }
            }
            Ok(list)
        }
        AIProvider::Anthropic => {
            let url = format!("{base}/models");
            let json: serde_json::Value = client
                .get(&url)
                .header("x-api-key", api_key)
                .header("anthropic-version", "2023-06-01")
                .send()
                .await
                .map_err(|e| e.to_string())?
                .json()
                .await
                .map_err(|e| e.to_string())?;
            let mut list = vec![];
            if let Some(arr) = json.get("data").and_then(|v| v.as_array()) {
                for item in arr {
                    if let Some(id) = item.get("id").and_then(|v| v.as_str()) {
                        list.push(ModelInfo {
                            id: id.to_string(),
                            display_name: item
                                .get("display_name")
                                .and_then(|v| v.as_str())
                                .unwrap_or(id)
                                .to_string(),
                            is_free: id.contains("haiku"),
                            context_length: None,
                        });
                    }
                }
            }
            Ok(list)
        }
        AIProvider::Ollama => {
            let root = base.trim_end_matches("/v1");
            let url = format!("{root}/api/tags");
            let json: serde_json::Value = client
                .get(&url)
                .send()
                .await
                .map_err(|e| e.to_string())?
                .json()
                .await
                .map_err(|e| e.to_string())?;
            let mut list = vec![];
            if let Some(arr) = json.get("models").and_then(|v| v.as_array()) {
                for item in arr {
                    if let Some(name) = item.get("name").and_then(|v| v.as_str()) {
                        list.push(ModelInfo {
                            id: name.to_string(),
                            display_name: name.to_string(),
                            is_free: true,
                            context_length: None,
                        });
                    }
                }
            }
            Ok(list)
        }
        _ => {
            let url = format!("{base}/models");
            let mut req = client.get(&url);
            if !api_key.trim().is_empty() {
                req = req.bearer_auth(api_key.trim());
            }
            let json: serde_json::Value = req
                .send()
                .await
                .map_err(|e| e.to_string())?
                .json()
                .await
                .map_err(|e| e.to_string())?;
            let mut list = vec![];
            if let Some(arr) = json.get("data").and_then(|v| v.as_array()) {
                for item in arr {
                    if let Some(id) = item.get("id").and_then(|v| v.as_str()) {
                        let is_free = id.ends_with(":free")
                            || item
                                .get("pricing")
                                .and_then(|p| p.get("prompt"))
                                .and_then(|s| s.as_str())
                                == Some("0");
                        let ctx = item.get("context_length").and_then(|v| v.as_u64());
                        list.push(ModelInfo {
                            id: id.to_string(),
                            display_name: id.to_string(),
                            is_free,
                            context_length: ctx,
                        });
                    }
                }
            }
            Ok(list)
        }
    }
}

pub async fn test_provider_connection(
    provider: AIProvider,
    api_key: &str,
    model_id: &str,
    base_url: Option<&str>,
) -> TestConnectionResult {
    let resolved = if model_id.trim().is_empty() {
        let models = fetch_models(provider, api_key, base_url).await.unwrap_or_default();
        select_best_free_model(provider, &models)
    } else {
        model_id.trim().to_string()
    };

    let started = std::time::Instant::now();
    match run_one_shot(provider, api_key, &resolved, base_url, "Reply with OK.").await {
        Ok(_) => {
            let ms = started.elapsed().as_millis().max(1);
            TestConnectionResult {
                success: true,
                resolved_model: resolved.clone(),
                message: format!("تم الاتصال بنجاح ✓ ({resolved} • {ms} ms)"),
            }
        }
        Err(err) => TestConnectionResult {
            success: false,
            resolved_model: resolved,
            message: format!("فشل الاتصال: {err}"),
        },
    }
}

async fn run_one_shot(
    provider: AIProvider,
    api_key: &str,
    model: &str,
    base_url: Option<&str>,
    prompt: &str,
) -> Result<String, String> {
    let base = base_url
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| provider.default_base_url())
        .trim_end_matches('/');

    let client = ai_client()?;

    let resp = match provider {
        AIProvider::Gemini => {
            let clean_model = model.trim_start_matches("models/");
            let encoded_model = urlencoding::encode(clean_model);
            let url = format!("{base}/models/{encoded_model}:generateContent");
            client
                .post(&url)
                .header("x-goog-api-key", api_key.trim())
                .json(&serde_json::json!({
                    "contents": [{ "role": "user", "parts": [{ "text": prompt }] }]
                }))
                .send()
                .await
        }
        AIProvider::Anthropic => {
            let url = format!("{base}/messages");
            client
                .post(&url)
                .header("x-api-key", api_key)
                .header("anthropic-version", "2023-06-01")
                .json(&serde_json::json!({
                    "model": model,
                    "max_tokens": 64,
                    "messages": [{ "role": "user", "content": prompt }]
                }))
                .send()
                .await
        }
        _ => {
            let url = format!("{base}/chat/completions");
            let mut req = client.post(&url).json(&serde_json::json!({
                "model": model,
                "messages": [{ "role": "user", "content": prompt }]
            }));
            if !api_key.trim().is_empty() {
                req = req.bearer_auth(api_key.trim());
            }
            req.send().await
        }
    }
    .map_err(|e| e.to_string())?;

    let status = resp.status();
    let text = resp.text().await.map_err(|e| e.to_string())?;
    if !status.is_success() {
        return Err(format!("HTTP {}: {}", status.as_u16(), text.chars().take(180).collect::<String>()));
    }
    if let Ok(json) = serde_json::from_str::<serde_json::Value>(&text) {
        if let Some(msg) = json.get("error").and_then(|e| e.get("message")).and_then(|m| m.as_str()) {
            if !msg.is_empty() {
                return Err(msg.to_string());
            }
        }
    }
    Ok(text)
}

pub enum SseParsed {
    Delta(String),
    Done,
    Error(String),
    Ignore,
}

pub fn parse_sse_payload(provider: AIProvider, json_line: &str) -> SseParsed {
    let val: serde_json::Value = match serde_json::from_str(json_line) {
        Ok(v) => v,
        Err(_) => return SseParsed::Ignore,
    };
    if let Some(msg) = val.get("error").and_then(|e| e.get("message")).and_then(|m| m.as_str()) {
        if !msg.is_empty() {
            return SseParsed::Error(msg.to_string());
        }
    }
    match provider {
        AIProvider::Gemini => {
            if let Some(reason) = val
                .get("promptFeedback")
                .and_then(|f| f.get("blockReason"))
                .and_then(|r| r.as_str())
            {
                if !reason.is_empty() && reason != "BLOCK_REASON_UNSPECIFIED" {
                    return SseParsed::Error(format!("Gemini blocked the request: {reason}"));
                }
            }
            let candidate = val.get("candidates").and_then(|c| c.get(0));
            let finish_reason = candidate
                .and_then(|c| c.get("finishReason"))
                .and_then(|r| r.as_str())
                .unwrap_or("");
            const BLOCKED_REASONS: &[&str] = &[
                "SAFETY",
                "RECITATION",
                "BLOCKLIST",
                "PROHIBITED_CONTENT",
                "SPII",
                "IMAGE_SAFETY",
            ];
            if BLOCKED_REASONS.contains(&finish_reason) {
                return SseParsed::Error(format!("Gemini stopped generating: {finish_reason}"));
            }
            let parts = candidate
                .and_then(|c| c.get("content"))
                .and_then(|c| c.get("parts"))
                .and_then(|p| p.as_array());
            if let Some(arr) = parts {
                let mut combined = String::new();
                for p in arr {
                    if p.get("thought").and_then(|v| v.as_bool()) == Some(true) {
                        continue;
                    }
                    if let Some(t) = p.get("text").and_then(|v| v.as_str()) {
                        combined.push_str(t);
                    }
                }
                if !combined.is_empty() {
                    return SseParsed::Delta(combined);
                }
            }
            if !finish_reason.is_empty() && finish_reason != "STOP" {
                return SseParsed::Error(format!("Gemini stopped generating: {finish_reason}"));
            }
            SseParsed::Ignore
        }
        AIProvider::Anthropic => {
            let typ = val.get("type").and_then(|v| v.as_str()).unwrap_or("");
            if typ == "message_stop" {
                return SseParsed::Done;
            }
            if typ == "content_block_delta" {
                if let Some(t) = val.get("delta").and_then(|d| d.get("text")).and_then(|v| v.as_str()) {
                    if !t.is_empty() {
                        return SseParsed::Delta(t.to_string());
                    }
                }
            }
            SseParsed::Ignore
        }
        _ => {
            if let Some(t) = val
                .get("choices")
                .and_then(|c| c.get(0))
                .and_then(|c| c.get("delta"))
                .and_then(|d| d.get("content"))
                .and_then(|v| v.as_str())
            {
                if !t.is_empty() {
                    return SseParsed::Delta(t.to_string());
                }
            }
            SseParsed::Ignore
        }
    }
}

pub fn extract_sse_delta(provider: AIProvider, json_line: &str) -> Option<String> {
    match parse_sse_payload(provider, json_line) {
        SseParsed::Delta(t) => Some(t),
        _ => None,
    }
}

pub async fn stream_ai_request(
    app: AppHandle,
    request_id: String,
    provider: AIProvider,
    api_key: String,
    model_id: String,
    base_url: Option<String>,
    system_prompt: String,
    user_prompt: String,
) -> Result<(), String> {
    let model = if model_id.trim().is_empty() {
        let fetched = fetch_models(provider, &api_key, base_url.as_deref()).await.unwrap_or_default();
        select_best_free_model(provider, &fetched)
    } else {
        model_id.trim().to_string()
    };

    let base = base_url
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| provider.default_base_url())
        .trim_end_matches('/');

    let client = ai_client()?;

    let resp = match provider {
        AIProvider::Gemini => {
            let clean_model = model.trim_start_matches("models/");
            let encoded_model = urlencoding::encode(clean_model);
            let url = format!("{base}/models/{encoded_model}:streamGenerateContent?alt=sse");
            client
                .post(&url)
                .header("x-goog-api-key", api_key.trim())
                .json(&serde_json::json!({
                    "systemInstruction": { "parts": [{ "text": system_prompt }] },
                    "contents": [{ "role": "user", "parts": [{ "text": user_prompt }] }]
                }))
                .send()
                .await
        }
        AIProvider::Anthropic => {
            let url = format!("{base}/messages");
            client
                .post(&url)
                .header("x-api-key", &api_key)
                .header("anthropic-version", "2023-06-01")
                .json(&serde_json::json!({
                    "model": model,
                    "max_tokens": 2048,
                    "stream": true,
                    "system": system_prompt,
                    "messages": [{ "role": "user", "content": user_prompt }]
                }))
                .send()
                .await
        }
        _ => {
            let url = format!("{base}/chat/completions");
            let mut req = client.post(&url).json(&serde_json::json!({
                "model": model,
                "stream": true,
                "messages": [
                    { "role": "system", "content": system_prompt },
                    { "role": "user", "content": user_prompt }
                ]
            }));
            if !api_key.trim().is_empty() {
                req = req.bearer_auth(api_key.trim());
            }
            req.send().await
        }
    }
    .map_err(|e| e.to_string())?;

    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        let body = resp.text().await.unwrap_or_default();
        return Err(format!("HTTP {code}: {}", body.chars().take(240).collect::<String>()));
    }

    let mut stream = resp.bytes_stream();
    // Accumulate raw bytes so multi-byte UTF-8 (Arabic) never splits mid-character across TCP chunks
    let mut byte_buf: Vec<u8> = Vec::new();
    while let Some(chunk_res) = stream.next().await {
        let bytes = chunk_res.map_err(|e| e.to_string())?;
        byte_buf.extend_from_slice(&bytes);
        while let Some(newline_pos) = byte_buf.iter().position(|&b| b == b'\n') {
            let raw_line: Vec<u8> = byte_buf.drain(..=newline_pos).collect();
            let line = String::from_utf8_lossy(&raw_line).trim().to_string();
            if let Some(data) = line.strip_prefix("data:") {
                let payload = data.trim();
                if payload.is_empty() {
                    continue;
                }
                if payload == "[DONE]" {
                    let _ = app.emit("rital://ai-done", serde_json::json!({ "requestId": request_id }));
                    return Ok(());
                }
                match parse_sse_payload(provider, payload) {
                    SseParsed::Delta(delta) => {
                        let _ = app.emit(
                            "rital://ai-chunk",
                            serde_json::json!({ "requestId": request_id, "chunk": delta }),
                        );
                    }
                    SseParsed::Done => {
                        let _ = app.emit("rital://ai-done", serde_json::json!({ "requestId": request_id }));
                        return Ok(());
                    }
                    SseParsed::Error(msg) => {
                        return Err(msg);
                    }
                    SseParsed::Ignore => {}
                }
            }
        }
    }
    let _ = app.emit("rital://ai-done", serde_json::json!({ "requestId": request_id }));
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn picks_best_free_model_openrouter_and_gemini() {
        let or_models = vec![
            ModelInfo { id: "openai/gpt-4o".into(), display_name: "GPT-4o".into(), is_free: false, context_length: None },
            ModelInfo { id: "meta-llama/llama-3.3-70b-instruct:free".into(), display_name: "Llama Free".into(), is_free: true, context_length: None },
        ];
        assert_eq!(select_best_free_model(AIProvider::Openrouter, &or_models), "meta-llama/llama-3.3-70b-instruct:free");

        let gem_models = vec![
            ModelInfo { id: "gemini-2.5-pro".into(), display_name: "Pro".into(), is_free: false, context_length: None },
            ModelInfo { id: "gemini-2.5-flash".into(), display_name: "Flash".into(), is_free: true, context_length: None },
        ];
        assert_eq!(select_best_free_model(AIProvider::Gemini, &gem_models), "gemini-2.5-flash");
    }

    #[test]
    fn parses_sse_deltas_for_all_styles() {
        let openai = r#"{"choices":[{"delta":{"content":"مرحباً"}}]}"#;
        assert_eq!(extract_sse_delta(AIProvider::Openai, openai).as_deref(), Some("مرحباً"));

        let gemini = r#"{"candidates":[{"content":{"parts":[{"text":"thinking...","thought":true},{"text":"Hello"}]}}]}"#;
        assert_eq!(extract_sse_delta(AIProvider::Gemini, gemini).as_deref(), Some("Hello"));

        let anthropic = r#"{"type":"content_block_delta","delta":{"text":"أهلاً"}}"#;
        assert_eq!(extract_sse_delta(AIProvider::Anthropic, anthropic).as_deref(), Some("أهلاً"));
    }

    #[test]
    fn surfaces_gemini_block_reasons_instead_of_silent_ignore() {
        let blocked = r#"{"promptFeedback":{"blockReason":"SAFETY"}}"#;
        assert!(matches!(parse_sse_payload(AIProvider::Gemini, blocked), SseParsed::Error(_)));

        let finish_blocked = r#"{"candidates":[{"finishReason":"PROHIBITED_CONTENT"}]}"#;
        assert!(matches!(parse_sse_payload(AIProvider::Gemini, finish_blocked), SseParsed::Error(_)));

        let normal_stop = r#"{"candidates":[{"finishReason":"STOP"}]}"#;
        assert!(matches!(parse_sse_payload(AIProvider::Gemini, normal_stop), SseParsed::Ignore));
    }
}
