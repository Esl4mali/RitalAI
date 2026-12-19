use crate::models::{AIProvider, ModelInfo, TestConnectionResult};
use futures_util::StreamExt;
use std::collections::HashMap;
use std::sync::Mutex;
use tauri::{AppHandle, Emitter};
use tokio::task::AbortHandle;

pub struct StreamRegistry {
    handles: Mutex<HashMap<String, AbortHandle>>,
}

impl StreamRegistry {
    pub fn new() -> Self {
        Self {
            handles: Mutex::new(HashMap::new()),
        }
    }

    pub fn insert(&self, id: String, handle: AbortHandle) {
        self.handles.lock().unwrap().insert(id, handle);
    }

    pub fn cancel(&self, id: &str) {
        if let Some(handle) = self.handles.lock().unwrap().remove(id) {
            handle.abort();
        }
    }

    pub fn remove(&self, id: &str) {
        self.handles.lock().unwrap().remove(id);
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

    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(12))
        .build()
        .map_err(|e| e.to_string())?;

    match provider {
        AIProvider::Gemini => {
            let url = format!("{base}/models?key={}", urlencoding::encode(api_key));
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
    let models = fetch_models(provider, api_key, base_url).await.unwrap_or_default();
    let resolved = if model_id.trim().is_empty() {
        select_best_free_model(provider, &models)
    } else {
        model_id.trim().to_string()
    };

    match run_one_shot(provider, api_key, &resolved, base_url, "Reply with OK.").await {
        Ok(_) => TestConnectionResult {
            success: true,
            resolved_model: resolved.clone(),
            message: format!("تم الاتصال بنجاح ✓ ({resolved})"),
        },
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

    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(20))
        .build()
        .map_err(|e| e.to_string())?;

    let resp = match provider {
        AIProvider::Gemini => {
            let url = format!("{base}/models/{model}:generateContent?key={}", urlencoding::encode(api_key));
            client
                .post(&url)
                .json(&serde_json::json!({
                    "contents": [{ "role": "user", "parts": [{ "text": prompt }] }],
                    "generationConfig": { "maxOutputTokens": 12 }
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
                    "max_tokens": 12,
                    "messages": [{ "role": "user", "content": prompt }]
                }))
                .send()
                .await
        }
        _ => {
            let url = format!("{base}/chat/completions");
            let mut req = client.post(&url).json(&serde_json::json!({
                "model": model,
                "max_tokens": 12,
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
    Ok(text)
}

pub fn extract_sse_delta(provider: AIProvider, json_line: &str) -> Option<String> {
    let val: serde_json::Value = serde_json::from_str(json_line).ok()?;
    match provider {
        AIProvider::Gemini => val
            .get("candidates")?
            .get(0)?
            .get("content")?
            .get("parts")?
            .get(0)?
            .get("text")?
            .as_str()
            .map(|s| s.to_string()),
        AIProvider::Anthropic => {
            if val.get("type").and_then(|v| v.as_str()) == Some("content_block_delta") {
                return val
                    .get("delta")?
                    .get("text")?
                    .as_str()
                    .map(|s| s.to_string());
            }
            None
        }
        _ => val
            .get("choices")?
            .get(0)?
            .get("delta")?
            .get("content")?
            .as_str()
            .map(|s| s.to_string()),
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

    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(90))
        .build()
        .map_err(|e| e.to_string())?;

    let resp = match provider {
        AIProvider::Gemini => {
            let url = format!("{base}/models/{model}:streamGenerateContent?alt=sse&key={}", urlencoding::encode(&api_key));
            client
                .post(&url)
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
    let mut buffer = String::new();
    while let Some(chunk_res) = stream.next().await {
        let bytes = chunk_res.map_err(|e| e.to_string())?;
        buffer.push_str(&String::from_utf8_lossy(&bytes));
        while let Some(newline_pos) = buffer.find('\n') {
            let line = buffer[..newline_pos].trim().to_string();
            buffer = buffer[newline_pos + 1..].to_string();
            if let Some(data) = line.strip_prefix("data:") {
                let payload = data.trim();
                if payload == "[DONE]" || payload.is_empty() {
                    continue;
                }
                if let Some(delta) = extract_sse_delta(provider, payload) {
                    let _ = app.emit(
                        "rital://ai-chunk",
                        serde_json::json!({ "requestId": request_id, "chunk": delta }),
                    );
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

        let gemini = r#"{"candidates":[{"content":{"parts":[{"text":"Hello"}]}}]}"#;
        assert_eq!(extract_sse_delta(AIProvider::Gemini, gemini).as_deref(), Some("Hello"));

        let anthropic = r#"{"type":"content_block_delta","delta":{"text":"أهلاً"}}"#;
        assert_eq!(extract_sse_delta(AIProvider::Anthropic, anthropic).as_deref(), Some("أهلاً"));
    }
}
