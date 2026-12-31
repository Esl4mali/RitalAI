use crate::models::{TranslationEngine, TranslationLanguage};
use crate::url_policy;
use lru::LruCache;
use std::num::NonZeroUsize;
use std::sync::{Mutex, OnceLock};

fn translate_client() -> Result<&'static reqwest::Client, String> {
    static CLIENT: OnceLock<Result<reqwest::Client, String>> = OnceLock::new();
    CLIENT
        .get_or_init(|| {
            reqwest::Client::builder()
                .redirect(url_policy::no_redirect_policy())
                .connect_timeout(std::time::Duration::from_secs(8))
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
            || (0xFB50..=0xFDFF).contains(&code)
            || (0xFE70..=0xFEFF).contains(&code)
        {
            arabic += 1;
        } else if ch.is_ascii_alphabetic() {
            latin += 1;
        }
    }
    arabic > 0 && arabic >= latin
}

fn has_any_char(text: &str, chars: &str) -> bool {
    text.chars().any(|c| chars.contains(c))
}

fn has_codepoint_in_ranges(text: &str, ranges: &[(u32, u32)]) -> bool {
    text.chars().any(|c| {
        let code = c as u32;
        ranges.iter().any(|(lo, hi)| code >= *lo && code <= *hi)
    })
}

fn score_stopwords(words: &[&str], stopwords: &[&str]) -> i32 {
    words.iter().filter(|w| stopwords.contains(*w)).count() as i32
}

fn is_ar(ui_language: &str) -> bool {
    ui_language.trim().eq_ignore_ascii_case("ar")
}

fn detect_latin_language_opt(text: &str) -> Option<&'static str> {
    const FR: &[&str] = &[
        "le", "la", "les", "des", "est", "et", "un", "une", "pour", "dans", "que", "qui",
        "sur", "avec", "pas", "plus", "vous", "nous", "sont", "mais", "comme", "tout", "cette",
        "aux", "par", "au", "du", "de", "ce", "il", "elle", "je", "tu", "ne", "se", "son", "sa",
        "bonjour", "merci",
    ];
    const ES: &[&str] = &[
        "el", "la", "los", "las", "de", "del", "que", "y", "en", "un", "una", "por", "para",
        "con", "no", "se", "su", "es", "son", "al", "lo", "como", "más", "pero", "sus", "le",
        "ya", "este", "esta", "entre", "cuando", "muy", "sin", "sobre", "también", "hola",
        "gracias",
    ];
    const DE: &[&str] = &[
        "der", "die", "das", "und", "ist", "nicht", "ein", "eine", "mit", "für", "auf", "von",
        "zu", "den", "dem", "des", "im", "sich", "auch", "es", "werden", "aus", "er", "sie",
        "ich", "du", "wir", "ihr", "aber", "bei", "nach", "wie", "noch", "nur", "oder", "hallo",
        "danke",
    ];
    const TR: &[&str] = &[
        "ve", "bir", "bir", "bu", "için", "ile", "de", "da", "ne", "çok", "daha", "gibi", "ama",
        "ben", "sen", "biz", "siz", "var", "yok", "olan", "olarak", "merhaba", "nasıl",
        "neden", "şey", "kadar", "sonra", "önce", "her", "şu", "ya", "ki", "mi", "mı",
    ];
    const PT: &[&str] = &[
        "o", "a", "os", "as", "de", "do", "da", "dos", "das", "que", "e", "em", "um", "uma",
        "para", "com", "não", "por", "se", "na", "no", "nas", "nos", "como", "mais", "mas",
        "seu", "sua", "é", "são", "olá", "obrigado", "você", "eu", "ele", "ela",
    ];
    const IT: &[&str] = &[
        "il", "lo", "la", "i", "gli", "le", "di", "del", "della", "che", "e", "è", "un", "una",
        "per", "con", "non", "da", "in", "su", "sono", "come", "più", "ma", "anche", "questo",
        "questa", "ciao", "grazie", "io", "tu", "lui", "lei", "noi", "voi",
    ];
    const NL: &[&str] = &[
        "de", "het", "een", "en", "van", "is", "dat", "op", "te", "voor", "met", "niet", "zijn",
        "er", "maar", "om", "ook", "als", "aan", "bij", "tot", "je", "ik", "hij", "zij", "wij",
        "jullie", "hallo", "dank", "goedemorgen", "wat", "hoe", "waarom",
    ];
    const ID: &[&str] = &[
        "yang", "dan", "di", "itu", "ini", "dengan", "untuk", "tidak", "dari", "dalam", "akan",
        "pada", "juga", "saya", "kamu", "anda", "adalah", "ke", "bisa", "ada", "atau", "tetapi",
        "apa", "bagaimana", "terima", "kasih", "selamat", "pagi", "siang", "malam",
    ];
    const PL: &[&str] = &[
        "i", "w", "nie", "na", "z", "do", "że", "się", "jest", "to", "jak", "ale", "po", "co",
        "tak", "za", "od", "przez", "dla", "oraz", "czy", "ten", "ta", "te", "ja", "ty", "on",
        "ona", "my", "wy", "dzień", "dobry", "dziękuję", "cześć", "proszę",
    ];
    const SV: &[&str] = &[
        "och", "i", "att", "det", "som", "en", "ett", "på", "är", "av", "för", "med", "till",
        "den", "inte", "om", "har", "de", "men", "var", "jag", "du", "han", "hon", "vi", "ni",
        "hej", "tack", "god", "morgon", "vad", "hur", "varför",
    ];
    const EN: &[&str] = &[
        "the", "and", "is", "are", "was", "were", "this", "that", "with", "for", "from",
        "have", "has", "not", "but", "you", "your", "they", "will", "would", "can", "what",
        "how", "when", "where", "which", "there", "their", "been", "about", "into", "than",
        "hello", "thanks", "thank", "good", "morning", "please", "yes", "no", "my", "name",
    ];

    let lower = text.to_lowercase();
    let words_owned: Vec<String> = lower
        .split(|c: char| !c.is_alphabetic())
        .filter(|w| !w.is_empty())
        .map(|w| w.to_string())
        .collect();
    let words: Vec<&str> = words_owned.iter().map(|w| w.as_str()).collect();

    let mut scores: Vec<(&'static str, i32)> = vec![
        ("fr", score_stopwords(&words, FR)),
        ("es", score_stopwords(&words, ES)),
        ("de", score_stopwords(&words, DE)),
        ("tr", score_stopwords(&words, TR)),
        ("pt", score_stopwords(&words, PT)),
        ("it", score_stopwords(&words, IT)),
        ("nl", score_stopwords(&words, NL)),
        ("id", score_stopwords(&words, ID)),
        ("pl", score_stopwords(&words, PL)),
        ("sv", score_stopwords(&words, SV)),
        ("en", score_stopwords(&words, EN)),
    ];

    for (lang, bonus) in [
        ("fr", has_any_char(&lower, "àâçéèêëîïôùûüÿœæ")),
        ("es", has_any_char(&lower, "ñ¿¡áéíóúü")),
        ("de", has_any_char(&lower, "äöüß")),
        ("tr", has_any_char(&lower, "ğışçöü")),
        ("pt", has_any_char(&lower, "ãõçáéíóúâêôà")),
        ("it", has_any_char(&lower, "àèéìòù")),
        ("pl", has_any_char(&lower, "ąćęłńóśźż")),
        ("sv", has_any_char(&lower, "åäö")),
    ] {
        if bonus {
            if let Some(entry) = scores.iter_mut().find(|(code, _)| *code == lang) {
                entry.1 += if lang == "pl" { 4 } else if lang == "fr" || lang == "es" || lang == "de" || lang == "tr" || lang == "pt" { 3 } else { 2 };
            }
        }
    }
    if has_any_char(&lower, "ığş") {
        if let Some(entry) = scores.iter_mut().find(|(code, _)| *code == "tr") {
            entry.1 += 4;
        }
    }

    scores
        .into_iter()
        .max_by_key(|(_, score)| *score)
        .filter(|(_, score)| *score > 0)
        .map(|(lang, _)| lang)
}

/// Best-effort offline source-language detection shared by all free translation engines.
/// Returns `(code, confident)` where `confident` is `false` for short/unknown Latin words.
fn detect_source_language_with_confidence(text: &str) -> (&'static str, bool) {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return ("en", false);
    }
    if has_codepoint_in_ranges(trimmed, &[(0x3040, 0x309F), (0x30A0, 0x30FF), (0x31F0, 0x31FF)]) {
        return ("ja", true);
    }
    if has_codepoint_in_ranges(trimmed, &[(0xAC00, 0xD7AF)]) {
        return ("ko", true);
    }
    if has_codepoint_in_ranges(trimmed, &[(0x4E00, 0x9FFF), (0x3400, 0x4DBF)]) {
        return ("zh-CN", true);
    }
    if has_codepoint_in_ranges(trimmed, &[(0x0590, 0x05FF)]) {
        return ("he", true);
    }
    if has_codepoint_in_ranges(trimmed, &[(0x0E00, 0x0E7F)]) {
        return ("th", true);
    }
    if has_codepoint_in_ranges(trimmed, &[(0x0900, 0x097F)]) {
        return ("hi", true);
    }
    if has_codepoint_in_ranges(trimmed, &[(0x0370, 0x03FF)]) {
        return ("el", true);
    }
    if has_codepoint_in_ranges(trimmed, &[(0x0400, 0x04FF)]) {
        return (if has_any_char(trimmed, "іїєґІЇЄҐ") { "uk" } else { "ru" }, true);
    }
    if has_codepoint_in_ranges(
        trimmed,
        &[(0x0600, 0x06FF), (0x0750, 0x077F), (0x08A0, 0x08FF), (0xFB50, 0xFDFF), (0xFE70, 0xFEFF)],
    ) {
        if has_any_char(trimmed, "ٹڈڑںھہےۓ") {
            return ("ur", true);
        }
        if has_any_char(trimmed, "پچژگ") {
            return ("fa", true);
        }
        return ("ar", true);
    }
    match detect_latin_language_opt(trimmed) {
        Some(lang) => (lang, true),
        None => ("en", false),
    }
}

pub fn detect_source_language(text: &str) -> &'static str {
    detect_source_language_with_confidence(text).0
}

fn normalize_language_code(code: &str) -> String {
    let lower = code.trim().to_lowercase();
    if lower == "zh-tw" || lower.starts_with("zh-hant") {
        "zh-tw".to_string()
    } else if lower.starts_with("zh") {
        "zh".to_string()
    } else {
        lower
    }
}

pub fn same_language(source: &str, target: &str) -> bool {
    normalize_language_code(source) == normalize_language_code(target)
}

/// Google Direct and LibreTranslate use server-side `auto` detection (`sl=auto` / `source=auto`),
/// so short foreign words (e.g. `"maison"`, `"Bonjour"`, `"سلام دنیا"`) must NOT be short-circuited
/// by our offline heuristic.
pub fn should_short_circuit_same_language(
    engine: TranslationEngine,
    source: &str,
    target: &str,
) -> bool {
    match engine {
        TranslationEngine::GoogleDirect | TranslationEngine::LibreTranslate => false,
        TranslationEngine::MyMemory | TranslationEngine::AiModel => same_language(source, target),
    }
}

/// An unconfident guess (e.g. `"maison"` falling back to `en`) must never reach MyMemory.
fn resolve_mymemory_source(source: &str, confident: bool) -> &str {
    if confident {
        source
    } else {
        "Autodetect"
    }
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

/// Remote LibreTranslate servers must use HTTPS; plain HTTP is only allowed for loopback.
pub fn is_allowed_libre_url(base_url: &str) -> bool {
    url_policy::is_allowed_server_url(base_url)
}

pub async fn translate_free(
    cache: &TranslationCache,
    text: &str,
    target: TranslationLanguage,
    engine: TranslationEngine,
    libre_url: Option<&str>,
    ui_language: &str,
) -> Result<String, String> {
    let ar = is_ar(ui_language);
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
    let (source, confident) = detect_source_language_with_confidence(clean);
    if confident && should_short_circuit_same_language(engine, source, tl) {
        return Ok(clean.to_string());
    }
    let client = translate_client()?;

    let translated = match engine {
        TranslationEngine::GoogleDirect => translate_google_direct(client, clean, tl, ar).await?,
        TranslationEngine::MyMemory => {
            let effective_sl = resolve_mymemory_source(source, confident);
            translate_mymemory(client, clean, effective_sl, tl, confident, ar).await?
        }
        TranslationEngine::LibreTranslate => {
            let base = libre_url.unwrap_or("http://localhost:5000").trim_end_matches('/');
            if !is_allowed_libre_url(base) {
                return Err(if ar {
                    "يجب أن يستخدم خادم LibreTranslate بروتوكول HTTPS (يُسمح بـ HTTP للمضيف المحلي فقط)."
                } else {
                    "LibreTranslate server must use HTTPS (plain HTTP is only allowed for localhost)."
                }
                .into());
            }
            translate_libre(client, clean, tl, base, ar).await?
        }
        TranslationEngine::AiModel => {
            return Err(if ar {
                "تستخدم ترجمة الذكاء الاصطناعي نقطة البث المباشر."
            } else {
                "AI model translation uses streaming endpoint."
            }
            .into());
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
            let is_lang_tag = (2..=8).contains(&second.len())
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
    ar: bool,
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
        Err(if ar {
            "تعذر الحصول على ترجمة من Google."
        } else {
            "Could not get a translation from Google."
        }
        .into())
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

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TranslationTextChunk {
    pub text: String,
    pub separator_after: String,
}

fn split_word_by_bytes(word: &str, max_bytes: usize) -> Vec<String> {
    let mut out = Vec::new();
    let mut current = String::new();
    let mut bytes = 0usize;
    for ch in word.chars() {
        let len = ch.len_utf8();
        if bytes + len > max_bytes && !current.is_empty() {
            out.push(std::mem::take(&mut current));
            bytes = 0;
        }
        current.push(ch);
        bytes += len;
    }
    if !current.is_empty() {
        out.push(current);
    }
    out
}

pub fn chunk_text_by_bytes(text: &str, max_bytes: usize) -> Vec<TranslationTextChunk> {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    let paragraphs: Vec<&str> = trimmed.split('\n').collect();
    let mut chunks: Vec<TranslationTextChunk> = Vec::new();

    for (p_index, raw_paragraph) in paragraphs.iter().enumerate() {
        let is_last_paragraph = p_index + 1 == paragraphs.len();
        let words: Vec<&str> = raw_paragraph.split_whitespace().collect();
        if words.is_empty() {
            if let Some(last) = chunks.last_mut() {
                last.separator_after.push('\n');
            }
            continue;
        }

        let mut paragraph_chunks: Vec<String> = Vec::new();
        let mut current = String::new();
        for word in words {
            let candidate_len = if current.is_empty() {
                word.len()
            } else {
                current.len() + 1 + word.len()
            };
            if candidate_len <= max_bytes {
                if !current.is_empty() {
                    current.push(' ');
                }
                current.push_str(word);
            } else {
                if !current.is_empty() {
                    paragraph_chunks.push(std::mem::take(&mut current));
                }
                if word.len() <= max_bytes {
                    current = word.to_string();
                } else {
                    paragraph_chunks.extend(split_word_by_bytes(word, max_bytes));
                }
            }
        }
        if !current.is_empty() {
            paragraph_chunks.push(current);
        }

        let count = paragraph_chunks.len();
        for (c_index, chunk_text) in paragraph_chunks.into_iter().enumerate() {
            let separator = if c_index + 1 < count {
                " "
            } else if !is_last_paragraph {
                "\n"
            } else {
                ""
            };
            chunks.push(TranslationTextChunk {
                text: chunk_text,
                separator_after: separator.to_string(),
            });
        }
    }

    if let Some(last) = chunks.last_mut() {
        last.separator_after.clear();
    }
    chunks
}

async fn translate_mymemory(
    client: &reqwest::Client,
    text: &str,
    sl: &str,
    tl: &str,
    confident: bool,
    ar: bool,
) -> Result<String, String> {
    if confident && same_language(sl, tl) {
        return Ok(text.trim().to_string());
    }

    let chunks = chunk_text_by_bytes(text, 450);
    let mut out = String::new();
    for chunk in chunks {
        let encoded_q = urlencoding::encode(&chunk.text);
        let lang_pair = format!("{sl}|{tl}");
        let encoded_pair = urlencoding::encode(&lang_pair);
        let url = format!(
            "https://api.mymemory.translated.net/get?q={encoded_q}&langpair={encoded_pair}"
        );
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
            .ok_or_else(|| {
                if ar {
                    "MyMemory لم يُعد نصاً مترجماً."
                } else {
                    "MyMemory did not return translated text."
                }
                .to_string()
            })?;
        out.push_str(&part);
        out.push_str(&chunk.separator_after);
    }
    Ok(out.trim().to_string())
}

async fn translate_libre(
    client: &reqwest::Client,
    text: &str,
    tl: &str,
    base_url: &str,
    ar: bool,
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
        .ok_or_else(|| {
            if ar {
                "LibreTranslate لم يُعد ترجمة صالحة."
            } else {
                "LibreTranslate did not return a valid translation."
            }
            .into()
        })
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
    fn detects_source_language_beyond_arabic_and_english() {
        assert_eq!(detect_source_language("Bonjour tout le monde, comment allez-vous?"), "fr");
        assert_eq!(detect_source_language("Guten Morgen, ich bin nicht müde und das ist gut"), "de");
        assert_eq!(detect_source_language("Hola, ¿cómo estás? Muchas gracias por todo"), "es");
        assert_eq!(detect_source_language("Merhaba, bu nasıl bir şey? Çok güzel"), "tr");
        assert_eq!(detect_source_language("こんにちは世界"), "ja");
        assert_eq!(detect_source_language("안녕하세요"), "ko");
        assert_eq!(detect_source_language("中文测试"), "zh-CN");
        assert_eq!(detect_source_language("سلام دنیا، چطور هستید؟"), "fa");
        assert_eq!(detect_source_language("ہیلو دنیا"), "ur");
        assert_eq!(detect_source_language("Hello world from Windows"), "en");
    }

    #[test]
    fn mymemory_chunks_by_utf8_bytes_and_preserves_paragraphs() {
        let arabic = "مرحبا بالعالم هذا نص عربي طويل للاختبار ".repeat(30);
        let chunks = chunk_text_by_bytes(&arabic, 450);
        assert!(chunks.len() > 1);
        for chunk in &chunks {
            assert!(chunk.text.len() <= 450);
            assert!(!chunk.text.is_empty());
        }
        let last = chunks.last().unwrap();
        assert!(last.separator_after.is_empty());

        let paragraphs = chunk_text_by_bytes("First paragraph\n\nSecond paragraph", 450);
        let rebuilt: String = paragraphs
            .iter()
            .map(|c| format!("{}{}", c.text, c.separator_after))
            .collect();
        assert_eq!(rebuilt, "First paragraph\n\nSecond paragraph");
    }

    #[test]
    fn allows_libre_https_or_localhost_only() {
        assert!(is_allowed_libre_url("https://libretranslate.example.com"));
        assert!(is_allowed_libre_url("http://localhost:5000"));
        assert!(is_allowed_libre_url("http://127.0.0.1:5000"));
        assert!(is_allowed_libre_url("http://[::1]:5000"));
        assert!(!is_allowed_libre_url("http://libretranslate.example.com"));
        assert!(!is_allowed_libre_url("http://evil.example?@localhost"));
        assert!(!is_allowed_libre_url("http://evil.example\\@localhost"));
    }

    #[test]
    fn same_language_normalizes_chinese_variants() {
        assert!(same_language("zh-CN", "zh"));
        assert!(same_language("ar", "ar"));
        assert!(!same_language("en", "ar"));
        assert!(!same_language("zh-CN", "zh-TW"));
    }

    #[test]
    fn google_direct_does_not_short_circuit_short_foreign_words() {
        for word in ["maison", "Bonjour", "سلام دنیا"] {
            let src = detect_source_language(word);
            assert!(
                !should_short_circuit_same_language(TranslationEngine::GoogleDirect, src, "en"),
                "GoogleDirect must not short-circuit {word}"
            );
            assert!(
                !should_short_circuit_same_language(TranslationEngine::GoogleDirect, src, "ar"),
                "GoogleDirect must not short-circuit {word}"
            );
        }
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

    #[test]
    fn mymemory_does_not_short_circuit_uncertain_single_latin_word() {
        for word in ["maison", "katze", "gato", "köpek"] {
            let (src, confident) = detect_source_language_with_confidence(word);
            if word == "köpek" {
                assert!(confident && src == "tr", "diacritic identifies Turkish");
            } else {
                assert!(!confident, "expected uncertain for {word:?}");
                assert_eq!(resolve_mymemory_source(src, confident), "Autodetect");
            }
        }
        let (en_src, en_conf) = detect_source_language_with_confidence("Hello world from Windows");
        assert!(en_conf && en_src == "en");
        assert_eq!(resolve_mymemory_source(en_src, en_conf), "en");
        let (src, confident) = detect_source_language_with_confidence("maison");
        assert_eq!(resolve_mymemory_source(src, confident), "Autodetect");
    }
}
