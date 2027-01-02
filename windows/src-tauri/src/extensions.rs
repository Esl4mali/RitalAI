use crate::models::{
    CustomGlossaryEntry, DictionaryEntry, DictionaryResult,
};
use ritalai_core::smart_context::is_ar;
pub use ritalai_core::smart_context::{detect_smart_context, eval_math_expression};
use crate::translate::detect_is_arabic;
use crate::url_policy;
use futures_util::StreamExt;
use std::sync::OnceLock;

const MAX_EXTENSION_RESPONSE_BYTES: usize = 512 * 1024;

fn ext_client() -> Result<&'static reqwest::Client, String> {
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

/// Parses RFC-4180 CSV (supporting quoted commas, quoted newlines, escaped `""`, CRLF, and UTF-8 BOM)
/// or JSON array glossary payloads.
fn parse_rfc4180_csv(input: &str) -> Vec<Vec<String>> {
    let mut rows: Vec<Vec<String>> = Vec::new();
    let mut row: Vec<String> = Vec::new();
    let mut field = String::new();
    let mut in_quotes = false;
    let mut at_field_start = true;
    let mut chars = input.strip_prefix('\u{FEFF}').unwrap_or(input).chars().peekable();

    while let Some(c) = chars.next() {
        if in_quotes {
            if c == '"' {
                if chars.peek() == Some(&'"') {
                    chars.next();
                    field.push('"');
                } else {
                    in_quotes = false;
                }
            } else {
                field.push(c);
            }
        } else {
            match c {
                '"' if at_field_start => {
                    in_quotes = true;
                    at_field_start = false;
                }
                ',' => {
                    row.push(field.trim().to_string());
                    field.clear();
                    at_field_start = true;
                }
                '\r' => {
                    if chars.peek() == Some(&'\n') {
                        chars.next();
                    }
                    row.push(field.trim().to_string());
                    field.clear();
                    if row.iter().any(|f| !f.is_empty()) {
                        rows.push(std::mem::take(&mut row));
                    } else {
                        row.clear();
                    }
                    at_field_start = true;
                }
                '\n' => {
                    row.push(field.trim().to_string());
                    field.clear();
                    if row.iter().any(|f| !f.is_empty()) {
                        rows.push(std::mem::take(&mut row));
                    } else {
                        row.clear();
                    }
                    at_field_start = true;
                }
                ch if ch.is_whitespace() && at_field_start => {}
                ch => {
                    field.push(ch);
                    at_field_start = false;
                }
            }
        }
    }
    if !field.is_empty() || !row.is_empty() {
        row.push(field.trim().to_string());
        if row.iter().any(|f| !f.is_empty()) {
            rows.push(row);
        }
    }
    rows
}

pub fn parse_glossary_csv_or_json(content: &str) -> Vec<CustomGlossaryEntry> {
    let trimmed = content.trim();
    if trimmed.starts_with('[') {
        if let Ok(mut entries) = serde_json::from_str::<Vec<CustomGlossaryEntry>>(trimmed) {
            for e in &mut entries {
                if e.id.trim().is_empty() {
                    e.id = uuid::Uuid::new_v4().to_string();
                }
            }
            return entries;
        }
    }
    let mut out = vec![];
    for (idx, row) in parse_rfc4180_csv(trimmed).into_iter().enumerate() {
        if row.len() >= 2 {
            if idx == 0 && row[0].eq_ignore_ascii_case("term") {
                continue;
            }
            if row[0].is_empty() || row[1].is_empty() {
                continue;
            }
            out.push(CustomGlossaryEntry {
                id: uuid::Uuid::new_v4().to_string(),
                term: row[0].clone(),
                definition: row[1].clone(),
                category: row.get(2).cloned().filter(|s| !s.is_empty()),
                example: row.get(3).cloned().filter(|s| !s.is_empty()),
            });
        }
    }
    out
}

async fn read_bounded_body(resp: reqwest::Response, ar: bool) -> Result<Vec<u8>, String> {
    if let Some(len) = resp.content_length() {
        if len as usize > MAX_EXTENSION_RESPONSE_BYTES {
            return Err(if ar {
                "حجم استجابة الخدمة يتجاوز الحد الأقصى (512 كيلوبايت)."
            } else {
                "Extension response exceeds 512 KB limit."
            }
            .into());
        }
    }
    let mut body = Vec::new();
    let mut stream = resp.bytes_stream();
    while let Some(chunk_res) = stream.next().await {
        let chunk = chunk_res.map_err(|e| e.to_string())?;
        if body.len() + chunk.len() > MAX_EXTENSION_RESPONSE_BYTES {
            return Err(if ar {
                "حجم استجابة الخدمة يتجاوز الحد الأقصى (512 كيلوبايت)."
            } else {
                "Extension response exceeds 512 KB limit."
            }
            .into());
        }
        body.extend_from_slice(&chunk);
    }
    Ok(body)
}

fn parse_dictionary_entries(first: &serde_json::Value) -> Vec<DictionaryEntry> {
    let mut entries = vec![];
    if let Some(meanings) = first.get("meanings").and_then(|v| v.as_array()) {
        for m in meanings {
            let pos = m.get("partOfSpeech").and_then(|v| v.as_str()).unwrap_or("").to_string();
            let mut defs = vec![];
            let mut examples = vec![];
            let mut synonyms = vec![];

            if let Some(arr) = m.get("definitions").and_then(|v| v.as_array()) {
                for d in arr {
                    if defs.len() < 3 {
                        if let Some(def) = d.get("definition").and_then(|s| s.as_str()) {
                            defs.push(def.to_string());
                        }
                    }
                    if examples.len() < 3 {
                        if let Some(ex) = d.get("example").and_then(|s| s.as_str()).filter(|s| !s.trim().is_empty()) {
                            examples.push(ex.trim().to_string());
                        }
                    }
                    if let Some(syns) = d.get("synonyms").and_then(|s| s.as_array()) {
                        for syn in syns.iter().filter_map(|s| s.as_str()) {
                            let clean = syn.trim();
                            if !clean.is_empty() && !synonyms.iter().any(|x: &String| x.eq_ignore_ascii_case(clean)) {
                                synonyms.push(clean.to_string());
                                if synonyms.len() >= 8 {
                                    break;
                                }
                            }
                        }
                    }
                }
            }
            if synonyms.len() < 8 {
                if let Some(syns) = m.get("synonyms").and_then(|s| s.as_array()) {
                    for syn in syns.iter().filter_map(|s| s.as_str()) {
                        let clean = syn.trim();
                        if !clean.is_empty() && !synonyms.iter().any(|x: &String| x.eq_ignore_ascii_case(clean)) {
                            synonyms.push(clean.to_string());
                            if synonyms.len() >= 8 {
                                break;
                            }
                        }
                    }
                }
            }

            entries.push(DictionaryEntry {
                part_of_speech: pos,
                definitions: defs,
                synonyms,
                examples,
            });
        }
    }
    entries
}

pub async fn lookup_dictionary(
    word: &str,
    glossaries: &[CustomGlossaryEntry],
    ui_language: &str,
) -> Result<DictionaryResult, String> {
    let ar = is_ar(ui_language);
    let clean = word.trim();
    let lower = clean.to_lowercase();
    if let Some(local) = glossaries.iter().find(|g| g.term.trim().to_lowercase() == lower) {
        return Ok(DictionaryResult {
            word: local.term.clone(),
            phonetic: local.category.clone(),
            source_name: if ar { "القاموس المخصّص" } else { "Custom Glossary" }.into(),
            entries: vec![DictionaryEntry {
                part_of_speech: local
                    .category
                    .clone()
                    .unwrap_or_else(|| if ar { "مصطلح" } else { "term" }.into()),
                definitions: vec![local.definition.clone()],
                synonyms: vec![],
                examples: local.example.clone().into_iter().collect(),
            }],
            summary_text: Some(local.definition.clone()),
            external_url: None,
        });
    }

    let url = format!("https://api.dictionaryapi.dev/api/v2/entries/en/{}", urlencoding::encode(clean));
    let client = ext_client()?;
    let resp = client.get(&url).send().await.map_err(|e| e.to_string())?;
    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        return Err(if code == 404 {
            if ar {
                "لم يتم العثور على الكلمة في القاموس."
            } else {
                "Word not found in dictionary."
            }
            .into()
        } else if ar {
            format!("تعذر الاتصال بالقاموس (HTTP {code}).")
        } else {
            format!("Dictionary request failed (HTTP {code}).")
        });
    }
    let body = read_bounded_body(resp, ar).await?;
    let json: serde_json::Value = serde_json::from_slice(&body).map_err(|e| e.to_string())?;

    let first = json.as_array().and_then(|a| a.first()).ok_or_else(|| {
        if ar {
            "لم يتم العثور على الكلمة في القاموس."
        } else {
            "Word not found in dictionary."
        }
        .to_string()
    })?;
    let phonetic = first.get("phonetic").and_then(|v| v.as_str()).map(|s| s.to_string());
    let entries = parse_dictionary_entries(first);
    Ok(DictionaryResult {
        word: clean.to_string(),
        phonetic,
        source_name: "Free Dictionary API".into(),
        entries,
        summary_text: None,
        external_url: None,
    })
}

pub async fn lookup_wikipedia(query: &str, ui_language: &str) -> Result<DictionaryResult, String> {
    let ar = is_ar(ui_language);
    let clean = query.trim();
    let lang = if detect_is_arabic(clean) { "ar" } else { "en" };
    let url = format!("https://{lang}.wikipedia.org/api/rest_v1/page/summary/{}", urlencoding::encode(clean));
    let client = ext_client()?;
    let resp = client
        .get(&url)
        .header("User-Agent", "RitalAI/1.0")
        .send()
        .await
        .map_err(|e| e.to_string())?;
    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        return Err(if code == 404 {
            if ar {
                "لم يتم العثور على مقال في ويكيبيديا."
            } else {
                "No Wikipedia article found."
            }
            .into()
        } else if ar {
            format!("تعذر الاتصال بويكيبيديا (HTTP {code}).")
        } else {
            format!("Wikipedia request failed (HTTP {code}).")
        });
    }
    let body = read_bounded_body(resp, ar).await?;
    let json: serde_json::Value = serde_json::from_slice(&body).map_err(|e| e.to_string())?;
    let extract = json
        .get("extract")
        .and_then(|v| v.as_str())
        .ok_or_else(|| {
            if ar {
                "لم يتم العثور على مقال في ويكيبيديا."
            } else {
                "No Wikipedia article found."
            }
            .to_string()
        })?;
    let title = json.get("title").and_then(|v| v.as_str()).unwrap_or(clean);
    let page_url = json
        .get("content_urls")
        .and_then(|c| c.get("desktop"))
        .and_then(|d| d.get("page"))
        .and_then(|p| p.as_str())
        .map(|s| s.to_string());
    Ok(DictionaryResult {
        word: title.to_string(),
        phonetic: None,
        source_name: format!("Wikipedia ({lang})"),
        entries: vec![],
        summary_text: Some(extract.to_string()),
        external_url: page_url,
    })
}

pub async fn run_json_api_extension(endpoint: &str, json_path: Option<&str>, text: &str) -> Result<String, String> {
    let trimmed_ep = endpoint.trim();
    let substituted = trimmed_ep.replace("{text}", &urlencoding::encode(text.trim()));
    url_policy::validate_extension_api_url(&substituted)?;

    let client = ext_client()?;
    let resp = client
        .get(&substituted)
        .send()
        .await
        .map_err(|e| e.to_string())?;
    if !resp.status().is_success() {
        return Err(format!("Extension HTTP {}", resp.status().as_u16()));
    }
    let body = read_bounded_body(resp, false).await?;

    let json: serde_json::Value = serde_json::from_slice(&body).map_err(|e| e.to_string())?;
    if let Some(path) = json_path.filter(|s| !s.trim().is_empty()) {
        let mut cur = &json;
        for part in path.split('.') {
            cur = if let Ok(idx) = part.parse::<usize>() {
                cur.get(idx).ok_or_else(|| format!("المسار غير موجود: {part}"))?
            } else {
                cur.get(part).ok_or_else(|| format!("المسار غير موجود: {part}"))?
            };
        }
        return Ok(cur.as_str().map(|s| s.to_string()).unwrap_or_else(|| cur.to_string()));
    }
    serde_json::to_string_pretty(&json).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use ritalai_core::smart_context::SmartContextKind;

    #[test]
    fn evaluates_chained_subtraction_and_rejects_dates_ratios_and_overflow() {
        let math = detect_smart_context("100 - 20 - 30", "en").expect("100 - 20 - 30 must evaluate");
        match math.kind {
            SmartContextKind::MathResult { result, .. } => assert_eq!(result, "50"),
            _ => panic!("expected MathResult"),
        }
        for rejected in ["2026/12/26", "2026-12-26", "24/7", "120/80", "010-1234-5678", "-42"] {
            assert!(detect_smart_context(rejected, "en").is_none(), "should reject {rejected}");
        }
        assert!(detect_smart_context("1e30 + 1", "en").is_none(), "huge float must not saturate to i64::MAX");
        assert!(detect_smart_context("inf km", "en").is_none(), "inf unit must be rejected");
        assert!(detect_smart_context("inf C", "en").is_none(), "inf temp must be rejected");
    }

    #[test]
    fn parses_rfc4180_csv_with_quotes_commas_and_newlines() {
        let csv = "term,definition,category\n\"API, REST\",\"A \"\"web\"\" interface,\nline two\",tech";
        let entries = parse_glossary_csv_or_json(csv);
        assert_eq!(entries.len(), 1);
        assert_eq!(entries[0].term, "API, REST");
        assert_eq!(entries[0].definition, "A \"web\" interface,\nline two");
        assert_eq!(entries[0].category.as_deref(), Some("tech"));
    }

    #[test]
    fn detects_hex_currency_unit_math_and_json() {
        let hex = detect_smart_context("#22D3EE", "ar").unwrap();
        assert!(matches!(hex.kind, SmartContextKind::HexColor { .. }));
        assert_eq!(hex.title, "معاينة اللون");

        let hex_en = detect_smart_context("#22D3EE", "en").unwrap();
        assert_eq!(hex_en.title, "Color Preview");

        let cur = detect_smart_context("$100", "en").unwrap();
        assert!(matches!(cur.kind, SmartContextKind::Currency { .. }));
        assert!(cur.formatted_result.contains("375.00 SAR"));

        let temp = detect_smart_context("100F", "ar").unwrap();
        assert!(temp.formatted_result.contains("37.8°C"));

        let math = detect_smart_context("(12 + 8) * 3", "en").unwrap();
        assert!(math.formatted_result.contains("= 60"));

        let json = detect_smart_context(r#"{"app":"RitalAI","ok":true}"#, "en").unwrap();
        assert!(matches!(json.kind, SmartContextKind::FormattedJSON { .. }));
    }

    #[test]
    fn parses_glossary_csv_with_arabic() {
        let csv = "term,definition,category\nترتيل,القراءة بإتقان ووضوح,لغة\nRitalAI,مساعد ترجمة ذكي,تطبيق";
        let entries = parse_glossary_csv_or_json(csv);
        assert_eq!(entries.len(), 2);
        assert_eq!(entries[0].term, "ترتيل");
        assert_eq!(entries[1].term, "RitalAI");
    }

    #[test]
    fn rejects_deep_math_dates_phones_and_nan_currency() {
        let deep = format!("{}1{}", "(".repeat(80), ")".repeat(80));
        assert!(eval_math_expression(&deep).is_none());
        assert!(eval_math_expression("2026-12-22").is_none());
        assert!(eval_math_expression("010-1234-5678").is_none());
        assert!(detect_smart_context("$NaN", "en").is_none());
        assert!(detect_smart_context("$-50", "en").is_none());
    }

    #[test]
    fn formats_thousands_and_populates_inline_preview() {
        let cur = detect_smart_context("$250", "en").unwrap();
        assert!(cur.formatted_result.contains("12,375.00 EGP"), "{}", cur.formatted_result);
        assert_eq!(cur.inline_preview, "→ 937.5 SAR");

        let cur_100 = detect_smart_context("$100", "en").unwrap();
        assert_eq!(cur_100.inline_preview, "→ 375 SAR");

        let unit = detect_smart_context("1000km", "en").unwrap();
        assert!(unit.formatted_result.contains("1,000.00 km"));
        assert!(unit.inline_preview.starts_with("= "));

        let math = detect_smart_context("1000 * 12", "en").unwrap();
        assert_eq!(math.inline_preview, "= 12,000");
        assert!(math.formatted_result.contains("12,000"));

        let hex = detect_smart_context("#22d3ee", "en").unwrap();
        assert_eq!(hex.inline_preview, "#22D3EE");

        let json = detect_smart_context(r#"{"a":1}"#, "ar").unwrap();
        assert_eq!(json.inline_preview, "JSON صالح");
    }

    #[test]
    fn parses_dictionary_synonyms_and_examples() {
        let sample = serde_json::json!({
            "meanings": [{
                "partOfSpeech": "noun",
                "synonyms": ["home", "dwelling"],
                "definitions": [
                    {
                        "definition": "A building for human habitation.",
                        "example": "They built a house.",
                        "synonyms": ["residence", "home"]
                    }
                ]
            }]
        });
        let entries = parse_dictionary_entries(&sample);
        assert_eq!(entries.len(), 1);
        assert_eq!(entries[0].part_of_speech, "noun");
        assert_eq!(entries[0].examples, vec!["They built a house."]);
        assert_eq!(entries[0].synonyms, vec!["residence", "home", "dwelling"]);
    }
}
