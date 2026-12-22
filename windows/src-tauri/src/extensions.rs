use crate::models::{
    CurrencyConversionItem, CustomGlossaryEntry, DictionaryEntry, DictionaryResult,
    SmartContextDetection, SmartContextKind,
};
use crate::translate::detect_is_arabic;
use std::sync::OnceLock;

fn ext_client() -> Result<&'static reqwest::Client, String> {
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

pub fn detect_smart_context(text: &str) -> Option<SmartContextDetection> {
    let trimmed = text.trim();
    if trimmed.is_empty() || trimmed.len() > 2000 {
        return None;
    }

    // 1. HEX Color (#RGB or #RRGGBB)
    if let Some(hex_body) = trimmed.strip_prefix('#') {
        if (hex_body.len() == 3 || hex_body.len() == 6) && hex_body.chars().all(|c| c.is_ascii_hexdigit()) {
            let expanded = if hex_body.len() == 3 {
                hex_body.chars().flat_map(|c| [c, c]).collect::<String>()
            } else {
                hex_body.to_uppercase()
            };
            let r = u8::from_str_radix(&expanded[0..2], 16).ok()?;
            let g = u8::from_str_radix(&expanded[2..4], 16).ok()?;
            let b = u8::from_str_radix(&expanded[4..6], 16).ok()?;
            let (h, s, l) = rgb_to_hsl(r, g, b);
            let hsl = format!("hsl({h:.0}, {s:.0}%, {l:.0}%)");
            let formatted = format!("#{expanded}\nrgb({r}, {g}, {b})\n{hsl}");
            return Some(SmartContextDetection {
                title: "معاينة اللون".into(),
                subtitle: format!("rgb({r}, {g}, {b})"),
                formatted_result: formatted,
                kind: SmartContextKind::HexColor {
                    hex: format!("#{expanded}"),
                    r: r as f64 / 255.0,
                    g: g as f64 / 255.0,
                    b: b as f64 / 255.0,
                    hsl_text: hsl,
                },
            });
        }
    }

    // 2. JSON Pretty-Printer
    if (trimmed.starts_with('{') && trimmed.ends_with('}'))
        || (trimmed.starts_with('[') && trimmed.ends_with(']'))
    {
        if let Ok(val) = serde_json::from_str::<serde_json::Value>(trimmed) {
            if let Ok(pretty) = serde_json::to_string_pretty(&val) {
                return Some(SmartContextDetection {
                    title: "تنسيق JSON".into(),
                    subtitle: "JSON صالح".into(),
                    formatted_result: pretty.clone(),
                    kind: SmartContextKind::FormattedJSON { pretty },
                });
            }
        }
    }

    // 3. Currency ($100, 50 EUR, 200 SAR, 1000 EGP)
    if let Some(curr) = detect_currency(trimmed) {
        return Some(curr);
    }

    // 4. Units & Temperature (100F, 37C, 10km, 5kg)
    if let Some(unit) = detect_unit(trimmed) {
        return Some(unit);
    }

    // 5. Safe Arithmetic Expression
    if let Some(result) = eval_math_expression(trimmed) {
        let formatted = if (result.fract()).abs() < 1e-9 {
            format!("{}", result.round() as i64)
        } else {
            format!("{result:.4}").trim_end_matches('0').trim_end_matches('.').to_string()
        };
        return Some(SmartContextDetection {
            title: "نتيجة حسابية".into(),
            subtitle: trimmed.into(),
            formatted_result: format!("{trimmed} = {formatted}"),
            kind: SmartContextKind::MathResult {
                expression: trimmed.into(),
                result: formatted,
            },
        });
    }

    None
}

fn rgb_to_hsl(r: u8, g: u8, b: u8) -> (f64, f64, f64) {
    let rf = r as f64 / 255.0;
    let gf = g as f64 / 255.0;
    let bf = b as f64 / 255.0;
    let max = rf.max(gf).max(bf);
    let min = rf.min(gf).min(bf);
    let l = (max + min) / 2.0;
    if (max - min).abs() < 1e-9 {
        return (0.0, 0.0, l * 100.0);
    }
    let d = max - min;
    let s = if l > 0.5 { d / (2.0 - max - min) } else { d / (max + min) };
    let h = if (max - rf).abs() < 1e-9 {
        ((gf - bf) / d + if gf < bf { 6.0 } else { 0.0 }) / 6.0
    } else if (max - gf).abs() < 1e-9 {
        ((bf - rf) / d + 2.0) / 6.0
    } else {
        ((rf - gf) / d + 4.0) / 6.0
    };
    (h * 360.0, s * 100.0, l * 100.0)
}

fn detect_currency(text: &str) -> Option<SmartContextDetection> {
    let lower = text.to_lowercase();
    let (amount, code) = if let Some(rest) = lower.strip_prefix('$') {
        (rest.trim().replace(',', "").parse::<f64>().ok()?, "USD")
    } else if let Some(rest) = lower.strip_prefix('€') {
        (rest.trim().replace(',', "").parse::<f64>().ok()?, "EUR")
    } else {
        let parts: Vec<&str> = lower.split_whitespace().collect();
        if parts.len() != 2 {
            return None;
        }
        let num = parts[0].replace(',', "").parse::<f64>().ok()?;
        let cur = match parts[1] {
            "usd" => "USD",
            "eur" => "EUR",
            "sar" | "ريال" => "SAR",
            "egp" | "جنيه" => "EGP",
            "aed" => "AED",
            "gbp" => "GBP",
            _ => return None,
        };
        (num, cur)
    };

    // Offline reference rates against USD
    if !amount.is_finite() || amount < 0.0 {
        return None;
    }
    let rate_to_usd = match code {
        "USD" => 1.0,
        "EUR" => 1.08,
        "GBP" => 1.27,
        "SAR" => 0.2666,
        "AED" => 0.2723,
        "EGP" => 0.0204,
        _ => return None,
    };
    let usd = amount * rate_to_usd;
    let targets = [("USD", 1.0), ("EUR", 1.08), ("SAR", 0.2666), ("AED", 0.2723), ("EGP", 0.0204)];
    let mut conversions = vec![];
    let mut lines = vec![];
    for (t_code, t_rate) in targets {
        if t_code == code {
            continue;
        }
        let converted = usd / t_rate;
        let formatted = format!("{converted:.2} {t_code}");
        lines.push(formatted.clone());
        conversions.push(CurrencyConversionItem {
            code: t_code.into(),
            formatted,
        });
    }
    let source_formatted = format!("{amount:.2} {code}");
    Some(SmartContextDetection {
        title: "تحويل عملات".into(),
        subtitle: source_formatted.clone(),
        formatted_result: format!("{source_formatted} ≈\n{}", lines.join("\n")),
        kind: SmartContextKind::Currency {
            source_formatted,
            conversions,
        },
    })
}

fn detect_unit(text: &str) -> Option<SmartContextDetection> {
    let clean = text.trim().to_lowercase();
    let split_idx = clean.find(|c: char| !(c.is_ascii_digit() || c == '.' || c == '-'))?;
    if split_idx == 0 {
        return None;
    }
    let num = clean[..split_idx].trim().parse::<f64>().ok()?;
    let unit = clean[split_idx..].trim();
    let (src, dst) = match unit {
        "f" | "°f" => (format!("{num:.1}°F"), format!("{:.1}°C", (num - 32.0) * 5.0 / 9.0)),
        "c" | "°c" => (format!("{num:.1}°C"), format!("{:.1}°F", num * 9.0 / 5.0 + 32.0)),
        "km" => (format!("{num:.2} km"), format!("{:.2} mi", num * 0.621371)),
        "mi" => (format!("{num:.2} mi"), format!("{:.2} km", num * 1.60934)),
        "kg" => (format!("{num:.2} kg"), format!("{:.2} lb", num * 2.20462)),
        "lb" | "lbs" => (format!("{num:.2} lb"), format!("{:.2} kg", num * 0.453592)),
        "cm" => (format!("{num:.2} cm"), format!("{:.2} in", num / 2.54)),
        "in" => (format!("{num:.2} in"), format!("{:.2} cm", num * 2.54)),
        _ => return None,
    };
    Some(SmartContextDetection {
        title: "تحويل وحدات".into(),
        subtitle: src.clone(),
        formatted_result: format!("{src} = {dst}"),
        kind: SmartContextKind::UnitConversion {
            source_formatted: src,
            target_formatted: dst,
        },
    })
}

// Safe recursive-descent arithmetic parser (+ - * / parentheses) with recursion depth cap
struct MathParser<'a> {
    bytes: &'a [u8],
    pos: usize,
    depth: usize,
}

impl<'a> MathParser<'a> {
    const MAX_DEPTH: usize = 40;

    fn skip_ws(&mut self) {
        while self.pos < self.bytes.len() && self.bytes[self.pos].is_ascii_whitespace() {
            self.pos += 1;
        }
    }
    fn parse_expr(&mut self) -> Option<f64> {
        self.depth += 1;
        if self.depth > Self::MAX_DEPTH {
            self.depth -= 1;
            return None;
        }
        let res = (|| {
            let mut left = self.parse_term()?;
            loop {
                self.skip_ws();
                if self.pos >= self.bytes.len() {
                    break;
                }
                match self.bytes[self.pos] {
                    b'+' => { self.pos += 1; left += self.parse_term()?; }
                    b'-' => { self.pos += 1; left -= self.parse_term()?; }
                    _ => break,
                }
            }
            Some(left)
        })();
        self.depth -= 1;
        res
    }
    fn parse_term(&mut self) -> Option<f64> {
        let mut left = self.parse_factor()?;
        loop {
            self.skip_ws();
            if self.pos >= self.bytes.len() {
                break;
            }
            match self.bytes[self.pos] {
                b'*' => { self.pos += 1; left *= self.parse_factor()?; }
                b'/' => {
                    self.pos += 1;
                    let r = self.parse_factor()?;
                    if r.abs() < 1e-12 { return None; }
                    left /= r;
                }
                _ => break,
            }
        }
        Some(left)
    }
    fn parse_factor(&mut self) -> Option<f64> {
        self.depth += 1;
        if self.depth > Self::MAX_DEPTH {
            self.depth -= 1;
            return None;
        }
        let res = (|| {
            self.skip_ws();
            if self.pos >= self.bytes.len() { return None; }
            if self.bytes[self.pos] == b'(' {
                self.pos += 1;
                let val = self.parse_expr()?;
                self.skip_ws();
                if self.pos < self.bytes.len() && self.bytes[self.pos] == b')' {
                    self.pos += 1;
                    return Some(val);
                }
                return None;
            }
            if self.bytes[self.pos] == b'-' {
                self.pos += 1;
                return Some(-self.parse_factor()?);
            }
            let start = self.pos;
            while self.pos < self.bytes.len() && (self.bytes[self.pos].is_ascii_digit() || self.bytes[self.pos] == b'.') {
                self.pos += 1;
            }
            if self.pos == start { return None; }
            std::str::from_utf8(&self.bytes[start..self.pos]).ok()?.parse::<f64>().ok()
        })();
        self.depth -= 1;
        res
    }
}

fn is_date_or_phone_like(s: &str) -> bool {
    let compact: String = s.chars().filter(|c| !c.is_whitespace()).collect();
    if compact.starts_with('-') && compact[1..].chars().all(|c| c.is_ascii_digit() || c == '.') {
        return true;
    }
    let body = compact.strip_prefix('+').unwrap_or(&compact);
    let parts: Vec<&str> = body.split('-').collect();
    parts.len() >= 3 && parts.iter().all(|p| !p.is_empty() && p.chars().all(|c| c.is_ascii_digit()))
}

pub fn eval_math_expression(expr: &str) -> Option<f64> {
    let trimmed = expr.trim().replace('×', "*").replace('÷', "/");
    if !trimmed.chars().any(|c| matches!(c, '+' | '-' | '*' | '/')) {
        return None;
    }
    if is_date_or_phone_like(&trimmed) {
        return None;
    }
    let mut parser = MathParser { bytes: trimmed.as_bytes(), pos: 0, depth: 0 };
    let val = parser.parse_expr()?;
    parser.skip_ws();
    if parser.pos == parser.bytes.len() && val.is_finite() {
        Some(val)
    } else {
        None
    }
}

pub fn parse_glossary_csv_or_json(content: &str) -> Vec<CustomGlossaryEntry> {
    let trimmed = content.trim();
    if trimmed.starts_with('[') {
        if let Ok(entries) = serde_json::from_str::<Vec<CustomGlossaryEntry>>(trimmed) {
            return entries;
        }
    }
    let mut out = vec![];
    for (idx, line) in trimmed.lines().enumerate() {
        let l = line.trim();
        if l.is_empty() {
            continue;
        }
        let parts: Vec<&str> = l.splitn(3, ',').map(|s| s.trim().trim_matches('"')).collect();
        if parts.len() >= 2 {
            if idx == 0 && parts[0].eq_ignore_ascii_case("term") {
                continue;
            }
            out.push(CustomGlossaryEntry {
                id: uuid::Uuid::new_v4().to_string(),
                term: parts[0].to_string(),
                definition: parts[1].to_string(),
                category: parts.get(2).map(|s| s.to_string()).filter(|s| !s.is_empty()),
                example: None,
            });
        }
    }
    out
}

pub async fn lookup_dictionary(word: &str, glossaries: &[CustomGlossaryEntry]) -> Result<DictionaryResult, String> {
    let clean = word.trim();
    let lower = clean.to_lowercase();
    if let Some(local) = glossaries.iter().find(|g| g.term.trim().to_lowercase() == lower) {
        return Ok(DictionaryResult {
            word: local.term.clone(),
            phonetic: local.category.clone(),
            source_name: "القاموس المخصّص".into(),
            entries: vec![DictionaryEntry {
                part_of_speech: local.category.clone().unwrap_or_else(|| "مصطلح".into()),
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
    let json: serde_json::Value = client
        .get(&url)
        .send()
        .await
        .map_err(|e| e.to_string())?
        .json()
        .await
        .map_err(|e| e.to_string())?;

    let first = json.as_array().and_then(|a| a.first()).ok_or("لم يتم العثور على الكلمة في القاموس.")?;
    let phonetic = first.get("phonetic").and_then(|v| v.as_str()).map(|s| s.to_string());
    let mut entries = vec![];
    if let Some(meanings) = first.get("meanings").and_then(|v| v.as_array()) {
        for m in meanings {
            let pos = m.get("partOfSpeech").and_then(|v| v.as_str()).unwrap_or("").to_string();
            let defs = m
                .get("definitions")
                .and_then(|v| v.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|d| d.get("definition").and_then(|s| s.as_str()).map(|s| s.to_string()))
                        .take(3)
                        .collect::<Vec<_>>()
                })
                .unwrap_or_default();
            entries.push(DictionaryEntry {
                part_of_speech: pos,
                definitions: defs,
                synonyms: vec![],
                examples: vec![],
            });
        }
    }
    Ok(DictionaryResult {
        word: clean.to_string(),
        phonetic,
        source_name: "Free Dictionary API".into(),
        entries,
        summary_text: None,
        external_url: None,
    })
}

pub async fn lookup_wikipedia(query: &str) -> Result<DictionaryResult, String> {
    let clean = query.trim();
    let lang = if detect_is_arabic(clean) { "ar" } else { "en" };
    let url = format!("https://{lang}.wikipedia.org/api/rest_v1/page/summary/{}", urlencoding::encode(clean));
    let client = ext_client()?;
    let json: serde_json::Value = client
        .get(&url)
        .header("User-Agent", "RitalAI/1.0")
        .send()
        .await
        .map_err(|e| e.to_string())?
        .json()
        .await
        .map_err(|e| e.to_string())?;
    let extract = json
        .get("extract")
        .and_then(|v| v.as_str())
        .ok_or("لم يتم العثور على مقال في ويكيبيديا.")?;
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
    if !(trimmed_ep.starts_with("http://") || trimmed_ep.starts_with("https://")) {
        return Err("Only http:// and https:// extension URLs are allowed.".into());
    }
    let url = trimmed_ep.replace("{text}", &urlencoding::encode(text.trim()));
    let client = ext_client()?;
    let json: serde_json::Value = client
        .get(&url)
        .send()
        .await
        .map_err(|e| e.to_string())?
        .json()
        .await
        .map_err(|e| e.to_string())?;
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

    #[test]
    fn detects_hex_currency_unit_math_and_json() {
        let hex = detect_smart_context("#22D3EE").unwrap();
        assert!(matches!(hex.kind, SmartContextKind::HexColor { .. }));

        let cur = detect_smart_context("$100").unwrap();
        assert!(matches!(cur.kind, SmartContextKind::Currency { .. }));

        let temp = detect_smart_context("100F").unwrap();
        assert!(temp.formatted_result.contains("37.8°C"));

        let math = detect_smart_context("(12 + 8) * 3").unwrap();
        assert!(math.formatted_result.contains("= 60"));

        let json = detect_smart_context(r#"{"app":"RitalAI","ok":true}"#).unwrap();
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
        assert!(detect_smart_context("$NaN").is_none());
        assert!(detect_smart_context("$-50").is_none());
    }
}
