use crate::models::{TranslationEngine, TranslationLanguage};
use lru::LruCache;
use std::num::NonZeroUsize;
use std::sync::Mutex;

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
        self.inner.lock().unwrap().get(key).cloned()
    }

    pub fn put(&self, key: String, val: String) {
        self.inner.lock().unwrap().put(key, val);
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

    let cache_key = TranslationCache::key(engine, target, clean);
    if let Some(hit) = cache.get(&cache_key) {
        return Ok(hit);
    }

    let tl = resolve_target_code(clean, target);
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(12))
        .build()
        .map_err(|e| e.to_string())?;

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

async fn translate_google_direct(
    client: &reqwest::Client,
    text: &str,
    tl: &str,
) -> Result<String, String> {
    let encoded = urlencoding::encode(text);
    let fast_url = format!(
        "https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=auto&tl={tl}&q={encoded}"
    );
    if let Ok(resp) = client
        .get(&fast_url)
        .header("User-Agent", "Mozilla/5.0")
        .send()
        .await
    {
        if resp.status().is_success() {
            if let Ok(json) = resp.json::<serde_json::Value>().await {
                if let Some(arr) = json.as_array() {
                    if let Some(first) = arr.first() {
                        if let Some(s) = first.as_str() {
                            return Ok(s.to_string());
                        }
                        if let Some(inner) = first.as_array().and_then(|a| a.first()).and_then(|v| v.as_str()) {
                            return Ok(inner.to_string());
                        }
                    }
                }
            }
        }
    }

    // Fallback endpoint
    let fallback_url = format!(
        "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl={tl}&dt=t&q={encoded}"
    );
    let resp = client.get(&fallback_url).send().await.map_err(|e| e.to_string())?;
    let json: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
    let mut out = String::new();
    if let Some(segs) = json.get(0).and_then(|v| v.as_array()) {
        for seg in segs {
            if let Some(part) = seg.get(0).and_then(|v| v.as_str()) {
                out.push_str(part);
            }
        }
    }
    if out.is_empty() {
        Err("تعذر الحصول على ترجمة من Google.".into())
    } else {
        Ok(out)
    }
}

async fn translate_mymemory(
    client: &reqwest::Client,
    text: &str,
    tl: &str,
) -> Result<String, String> {
    let sl = if detect_is_arabic(text) { "ar" } else { "en" };
    let encoded = urlencoding::encode(text);
    let url = format!("https://api.mymemory.translated.net/get?q={encoded}&langpair={sl}|{tl}");
    let json: serde_json::Value = client
        .get(&url)
        .send()
        .await
        .map_err(|e| e.to_string())?
        .json()
        .await
        .map_err(|e| e.to_string())?;
    json.get("responseData")
        .and_then(|d| d.get("translatedText"))
        .and_then(|s| s.as_str())
        .map(|s| s.to_string())
        .ok_or_else(|| "MyMemory لم يُعد نصاً مترجماً.".into())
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
    let json: serde_json::Value = client
        .post(&url)
        .json(&body)
        .send()
        .await
        .map_err(|e| e.to_string())?
        .json()
        .await
        .map_err(|e| e.to_string())?;
    json.get("translatedText")
        .and_then(|s| s.as_str())
        .map(|s| s.to_string())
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
}
