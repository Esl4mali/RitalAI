use crate::models::{TranslationEngine, TranslationLanguage};
use lru::LruCache;
use std::num::NonZeroUsize;
use std::sync::{Mutex, OnceLock};

fn translate_client() -> Result<&'static reqwest::Client, String> {
    static CLIENT: OnceLock<Result<reqwest::Client, String>> = OnceLock::new();
    CLIENT
        .get_or_init(|| {
            reqwest::Client::builder()
                .timeout(std::time::Duration::from_secs(12))
                .build()
                .map_err(|e| e.to_string())
        })
        .as_ref()
        .map_err(|e| e.clone())
}

pub struct TranslationCache {
    inner: Mutex<LruCache<String, String>>,
}

impl TranslationCache {
    pub fn new(capacity: usize) -> Self {
        let cap = NonZeroUsize::new(capacity.max(1)).unwrap();
        Self {
            inner: Mutex::new(LruCache::new(cap)),
        }
    }

    pub fn key(engine: TranslationEngine, target: TranslationLanguage, text: &str) -> String {
        format!("{:?}|{}|{}", engine, target.iso_code(), text.trim())
    }

    pub fn get(&self, key: &str) -> Option<String> {
        self.inner.lock().unwrap_or_else(|e| e.into_inner()).get(key).cloned()
    }

    pub fn put(&self, key: String, val: String) {
        self.inner.lock().unwrap_or_else(|e| e.into_inner()).put(key, val);
    }
}

pub fn detect_is_arabic(text: &str) -> bool {
    let mut arabic = 0usize;
    let mut latin = 0usize;
    for ch in text.chars() {
        let code = ch as u32;
        if (0x0600..=0x06FF).contains(&code)
            || (0x0750..=0x077F).contains(&code)
            || (0x08A0..=0x08FF).contains(&code)
        {
            arabic += 1;
        } else if ch.is_ascii_alphabetic() {
            latin += 1;
        }
    }
    arabic > 0 && arabic >= latin
}

pub fn resolve_target_code(text: &str, target: TranslationLanguage) -> &'static str {
    match target {
        TranslationLanguage::Auto => {
            if detect_is_arabic(text) {
                "en"
            } else {
                "ar"
            }
        }
        other => other.iso_code(),
    }
}

pub async fn translate_free(
    cache: &TranslationCache,
    text: &str,
    target: TranslationLanguage,
    engine: TranslationEngine,
    libre_url: Option<&str>,
) -> Result<String, String> {
    let clean = text.trim();
    if clean.is_empty() {
        return Ok(String::new());
    }

    let cache_key = match engine {
        TranslationEngine::LibreTranslate => {
            let base = libre_url.unwrap_or("http://localhost:5000").trim_end_matches('/');
            format!("{}|{}", TranslationCache::key(engine, target, clean), base)
        }
        _ => TranslationCache::key(engine, target, clean),
    };
    if let Some(hit) = cache.get(&cache_key) {
        return Ok(hit);
    }

    let tl = resolve_target_code(clean, target);
    let client = translate_client()?;

    let translated = match engine {
        TranslationEngine::GoogleDirect => translate_google_direct(&client, clean, tl).await?,
        TranslationEngine::MyMemory => translate_mymemory(&client, clean, tl).await?,
        TranslationEngine::LibreTranslate => {
            let base = libre_url.unwrap_or("http://localhost:5000").trim_end_matches('/');
            translate_libre(&client, clean, tl, base).await?
        }
        TranslationEngine::AiModel => {
            return Err("AI model translation uses streaming endpoint.".into());
        }
    };

    if !translated.trim().is_empty() {
        cache.put(cache_key, translated.clone());
    }
    Ok(translated)
}

pub fn parse_google_clients5_json(json: &serde_json::Value) -> Option<String> {
    let arr = json.as_array()?;
    let mut out = String::new();
    let has_nested = arr.iter().any(|item| item.is_array());
    if has_nested {
        for item in arr {
            if let Some(inner) = item.as_array().and_then(|a| a.first()).and_then(|v| v.as_str()) {
                out.push_str(inner);
            }
        }
    } else if arr.len() == 2 {
        if let (Some(first), Some(second)) = (arr[0].as_str(), arr[1].as_str()) {
            let is_lang_tag = (2..=5).contains(&second.len())
                && second.chars().all(|c| c.is_ascii_alphabetic() || c == '-');
            if is_lang_tag {
                out.push_str(first);
            } else {
                out.push_str(first);
                out.push_str(second);
            }
        }
    } else {
        for item in arr {
            if let Some(s) = item.as_str() {
                out.push_str(s);
            }
        }
    }
    let trimmed = out.trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

async fn translate_google_direct(
    client: &reqwest::Client,
    text: &str,
    tl: &str,
) -> Result<String, String> {
    let fast_url = format!(
        "https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=auto&tl={tl}"
    );
    if let Ok(resp) = client
        .post(&fast_url)
        .header("User-Agent", "Mozilla/5.0")
        .form(&[("q", text)])
        .send()
        .await
    {
        if resp.status().is_success() {
            if let Ok(json) = resp.json::<serde_json::Value>().await {
                if let Some(parsed) = parse_google_clients5_json(&json) {
                    return Ok(parsed);
                }
            }
        }
    }

    // Fallback endpoint (POST avoids HTTP 414 on long paragraphs)
    let fallback_url = format!(
        "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl={tl}&dt=t"
    );
    let resp = client
        .post(&fallback_url)
        .header("User-Agent", "Mozilla/5.0")
        .form(&[("q", text)])
        .send()
        .await
        .map_err(|e| e.to_string())?;
    if !resp.status().is_success() {
        return Err(format!("Google Translate HTTP {}", resp.status().as_u16()));
    }
    let json: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
    let mut out = String::new();
    if let Some(segs) = json.get(0).and_then(|v| v.as_array()) {
        for seg in segs {
            if let Some(part) = seg.get(0).and_then(|v| v.as_str()) {
                out.push_str(part);
            }
        }
    }
    if out.trim().is_empty() {
        Err("تعذر الحصول على ترجمة من Google.".into())
    } else {
        Ok(out.trim().to_string())
    }
}

fn decode_basic_html_entities(s: &str) -> String {
    s.replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&#x27;", "'")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&amp;", "&")
}

fn chunk_text(text: &str, max_len: usize) -> Vec<String> {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return vec![];
    }
    if trimmed.chars().count() <= max_len {
        return vec![trimmed.to_string()];
    }
    let mut chunks = Vec::new();
    let mut current = String::new();
    for para in trimmed.split('\n') {
        let candidate = if current.is_empty() {
            para.to_string()
        } else {
            format!("{current}\n{para}")
        };
        if candidate.chars().count() <= max_len {
            current = candidate;
            continue;
        }
        if !current.is_empty() {
            chunks.push(std::mem::take(&mut current));
        }
        if para.chars().count() <= max_len {
            current = para.to_string();
        } else {
            for word in para.split(' ') {
                let next = if current.is_empty() {
                    word.to_string()
                } else {
                    format!("{current} {word}")
                };
                if next.chars().count() <= max_len {
                    current = next;
                } else {
                    if !current.is_empty() {
                        chunks.push(std::mem::take(&mut current));
                    }
                    if word.chars().count() > max_len {
                        let chars: Vec<char> = word.chars().collect();
                        for part in chars.chunks(max_len) {
                            chunks.push(part.iter().collect());
                        }
                    } else {
                        current = word.to_string();
                    }
                }
            }
        }
    }
    if !current.is_empty() {
        chunks.push(current);
    }
    chunks
}

async fn translate_mymemory(
    client: &reqwest::Client,
    text: &str,
    tl: &str,
) -> Result<String, String> {
    let sl = if detect_is_arabic(text) {
        if tl == "ar" { "en" } else { "ar" }
    } else if tl == "en" {
        "autodetect"
    } else {
        "en"
    };

    let chunks = chunk_text(text, 450);
    let mut parts = Vec::with_capacity(chunks.len());
    for chunk in chunks {
        let encoded = urlencoding::encode(&chunk);
        let url = format!("https://api.mymemory.translated.net/get?q={encoded}&langpair={sl}|{tl}");
        let resp = client.get(&url).send().await.map_err(|e| e.to_string())?;
        if !resp.status().is_success() {
            return Err(format!("MyMemory HTTP {}", resp.status().as_u16()));
        }
        let json: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
        let status = match json.get("responseStatus") {
            Some(v) if v.is_i64() => v.as_i64().unwrap_or(200),
            Some(v) if v.is_f64() => v.as_f64().unwrap_or(200.0) as i64,
            Some(v) if v.is_string() => v.as_str().unwrap_or("200").trim().parse::<i64>().unwrap_or(200),
            _ => 200,
        };
        if status != 200 {
            let detail = json.get("responseDetails").and_then(|v| v.as_str()).unwrap_or("");
            return Err(format!("MyMemory ({status}): {detail}"));
        }
        let part = json
            .get("responseData")
            .and_then(|d| d.get("translatedText"))
            .and_then(|s| s.as_str())
            .map(|s| decode_basic_html_entities(s).trim().to_string())
            .filter(|s| !s.is_empty())
            .ok_or_else(|| "MyMemory لم يُعد نصاً مترجماً.".to_string())?;
        parts.push(part);
    }
    Ok(parts.join("\n"))
}

async fn translate_libre(
    client: &reqwest::Client,
    text: &str,
    tl: &str,
    base_url: &str,
) -> Result<String, String> {
    let url = format!("{base_url}/translate");
    let body = serde_json::json!({
        "q": text,
        "source": "auto",
        "target": tl,
        "format": "text"
    });
    let resp = client
        .post(&url)
        .json(&body)
        .send()
        .await
        .map_err(|e| e.to_string())?;
    let status = resp.status();
    let json: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
    if !status.is_success() {
        let err = json.get("error").and_then(|v| v.as_str()).unwrap_or("");
        return Err(format!("LibreTranslate HTTP {}: {err}", status.as_u16()));
    }
    if let Some(err) = json.get("error").and_then(|v| v.as_str()) {
        if !err.is_empty() {
            return Err(err.to_string());
        }
    }
    json.get("translatedText")
        .and_then(|s| s.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "LibreTranslate لم يُعد ترجمة صالحة.".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_arabic_and_auto_target() {
        assert!(detect_is_arabic("مرحباً بالعالم"));
        assert!(!detect_is_arabic("Hello world"));
        assert_eq!(resolve_target_code("السلام عليكم", TranslationLanguage::Auto), "en");
        assert_eq!(resolve_target_code("Good morning", TranslationLanguage::Auto), "ar");
        assert_eq!(resolve_target_code("Good morning", TranslationLanguage::French), "fr");
    }

    #[test]
    fn cache_stores_and_retrieves_entries() {
        let cache = TranslationCache::new(4);
        let key = TranslationCache::key(TranslationEngine::GoogleDirect, TranslationLanguage::Arabic, "Hello");
        assert_eq!(cache.get(&key), None);
        cache.put(key.clone(), "مرحباً".into());
        assert_eq!(cache.get(&key).as_deref(), Some("مرحباً"));
    }

    #[test]
    fn parses_clients5_flat_and_nested_without_trailing_lang_code() {
        let flat = serde_json::json!(["مرحبا", "en"]);
        assert_eq!(parse_google_clients5_json(&flat).as_deref(), Some("مرحبا"));

        let nested = serde_json::json!([["مرحبا ", "en"], ["بك", "en"]]);
        assert_eq!(parse_google_clients5_json(&nested).as_deref(), Some("مرحبا بك"));
    }
}
