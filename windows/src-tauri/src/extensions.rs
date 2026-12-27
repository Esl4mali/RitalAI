use crate::models::{
    CurrencyConversionItem, CustomGlossaryEntry, DictionaryEntry, DictionaryResult,
    SmartContextDetection, SmartContextKind,
};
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

fn is_ar(ui_language: &str) -> bool {
    ui_language.trim().eq_ignore_ascii_case("ar")
}

pub fn detect_smart_context(text: &str, ui_language: &str) -> Option<SmartContextDetection> {
    let trimmed = text.trim();
    if trimmed.is_empty() || trimmed.len() > 2500 {
        return None;
    }
    let ar = is_ar(ui_language);

    // 1. HEX Color (#RGB or #RRGGBB)
    if let Some(hex_body) = trimmed.strip_prefix('#') {
        if (hex_body.len() == 3 || hex_body.len() == 6)
            && hex_body.chars().all(|c| c.is_ascii_hexdigit())
        {
            let expanded = if hex_body.len() == 3 {
                hex_body.chars().flat_map(|c| [c, c]).collect::<String>().to_uppercase()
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
                title: if ar { "معاينة اللون" } else { "Color Preview" }.into(),
                subtitle: format!("rgb({r}, {g}, {b})"),
                formatted_result: formatted,
                inline_preview: format!("#{expanded}"),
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
                    title: if ar { "تنسيق JSON" } else { "Format JSON" }.into(),
                    subtitle: if ar { "JSON صالح" } else { "Valid prettified JSON" }.into(),
                    formatted_result: pretty.clone(),
                    inline_preview: if ar { "JSON صالح" } else { "Valid JSON" }.into(),
                    kind: SmartContextKind::FormattedJSON { pretty },
                });
            }
        }
    }

    // 3. Currency ($100, 50 EUR, 200 SAR, 1000 EGP, ...)
    if let Some(curr) = detect_currency(trimmed, ar) {
        return Some(curr);
    }

    // 4. Units & Temperature (100F, 37C, 10km, 5kg, ...)
    if let Some(unit) = detect_unit(trimmed, ar) {
        return Some(unit);
    }

    // 5. Safe Arithmetic Expression
    if let Some(result) = eval_math_expression(trimmed) {
        if !result.is_finite() || result.abs() > 1e15 {
            return None;
        }
        let formatted = format_number_clean(result);
        return Some(SmartContextDetection {
            title: if ar { "نتيجة حسابية" } else { "Calculator" }.into(),
            subtitle: format!("{trimmed} = {formatted}"),
            formatted_result: format!("{trimmed} = {formatted}"),
            inline_preview: format!("= {formatted}"),
            kind: SmartContextKind::MathResult {
                expression: trimmed.into(),
                result: formatted,
            },
        });
    }

    None
}

fn insert_thousands(int_digits: &str) -> String {
    let mut out = String::with_capacity(int_digits.len() + int_digits.len() / 3);
    let len = int_digits.len();
    for (i, ch) in int_digits.chars().enumerate() {
        if i > 0 && (len - i) % 3 == 0 {
            out.push(',');
        }
        out.push(ch);
    }
    out
}

fn format_with_thousands(value: f64, decimals: usize) -> String {
    if !value.is_finite() {
        return String::new();
    }
    let raw = format!("{:.prec$}", value.abs(), prec = decimals);
    let (int_part, frac_part) = match raw.split_once('.') {
        Some((i, f)) => (i, Some(f)),
        None => (raw.as_str(), None),
    };
    let is_zero = int_part.chars().all(|c| c == '0')
        && frac_part.map(|f| f.chars().all(|c| c == '0')).unwrap_or(true);
    let mut out = String::new();
    if value < 0.0 && !is_zero {
        out.push('-');
    }
    out.push_str(&insert_thousands(int_part));
    if let Some(frac) = frac_part {
        if !frac.is_empty() {
            out.push('.');
            out.push_str(frac);
        }
    }
    out
}

fn format_compact_with_thousands(value: f64, max_decimals: usize) -> String {
    let s = format_with_thousands(value, max_decimals);
    if s.contains('.') {
        s.trim_end_matches('0').trim_end_matches('.').to_string()
    } else {
        s
    }
}

fn format_number_clean(value: f64) -> String {
    if !value.is_finite() {
        return String::new();
    }
    if (value - value.round()).abs() < 1e-9 && value.abs() <= 9e15 {
        return format_with_thousands(value.round(), 0);
    }
    format_compact_with_thousands(value, 4)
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

/// USD-referenced baseline rates aligned with macOS `SmartContextDetector.defaultUSDRates`.
fn usd_rate_for(code: &str) -> Option<f64> {
    match code {
        "USD" => Some(1.0),
        "EUR" => Some(0.92),
        "GBP" => Some(0.79),
        "SAR" => Some(3.75),
        "AED" => Some(3.67),
        "EGP" => Some(49.50),
        "KWD" => Some(0.31),
        "TRY" => Some(35.0),
        _ => None,
    }
}

fn detect_currency(text: &str, ar: bool) -> Option<SmartContextDetection> {
    let lower = text.trim().to_lowercase();
    let (amount, code) = if let Some(rest) = lower.strip_prefix('$') {
        (rest.trim().replace(',', "").parse::<f64>().ok()?, "USD")
    } else if let Some(rest) = lower.strip_prefix('€') {
        (rest.trim().replace(',', "").parse::<f64>().ok()?, "EUR")
    } else if let Some(rest) = lower.strip_prefix('£') {
        (rest.trim().replace(',', "").parse::<f64>().ok()?, "GBP")
    } else {
        let parts: Vec<&str> = lower.split_whitespace().collect();
        if parts.len() != 2 {
            return None;
        }
        let num = parts[0].replace(',', "").parse::<f64>().ok()?;
        let cur = match parts[1] {
            "usd" => "USD",
            "eur" => "EUR",
            "gbp" => "GBP",
            "sar" | "ريال" => "SAR",
            "aed" | "درهم" => "AED",
            "egp" | "جنيه" => "EGP",
            "kwd" | "دينار" => "KWD",
            "try" => "TRY",
            _ => return None,
        };
        (num, cur)
    };

    if !amount.is_finite() || amount < 0.0 || amount > 1e15 {
        return None;
    }
    let src_rate = usd_rate_for(code)?;
    let usd = amount / src_rate;
    let targets = ["USD", "SAR", "AED", "EGP", "EUR"];
    let mut conversions = vec![];
    let mut lines = vec![];
    let mut preview_target: Option<String> = None;
    for t_code in targets {
        if t_code == code {
            continue;
        }
        let t_rate = usd_rate_for(t_code)?;
        let converted = usd * t_rate;
        let formatted = format!("{} {t_code}", format_with_thousands(converted, 2));
        if preview_target.is_none() {
            preview_target = Some(format!("{} {t_code}", format_compact_with_thousands(converted, 2)));
        }
        lines.push(formatted.clone());
        conversions.push(CurrencyConversionItem {
            code: t_code.into(),
            formatted,
        });
    }
    let source_formatted = format!("{} {code}", format_with_thousands(amount, 2));
    let approx_label = if ar { "تقريبي" } else { "approx." };
    let inline_preview = preview_target
        .map(|p| format!("→ {p}"))
        .unwrap_or_else(|| source_formatted.clone());
    Some(SmartContextDetection {
        title: if ar { "تحويل العملة" } else { "Currency" }.into(),
        subtitle: format!("{source_formatted} ({approx_label})"),
        formatted_result: format!("{source_formatted} ≈\n{}", lines.join("\n")),
        inline_preview,
        kind: SmartContextKind::Currency {
            source_formatted,
            conversions,
        },
    })
}

fn detect_unit(text: &str, ar: bool) -> Option<SmartContextDetection> {
    let clean = text.trim().to_lowercase();
    let split_idx = clean.find(|c: char| !(c.is_ascii_digit() || c == '.' || c == '-'))?;
    if split_idx == 0 {
        return None;
    }
    let num = clean[..split_idx].trim().parse::<f64>().ok()?;
    if !num.is_finite() || num.abs() > 1e12 {
        return None;
    }
    let unit = clean[split_idx..].trim();
    let (is_temp, src, dst) = match unit {
        "f" | "°f" => (
            true,
            format!("{}°F", format_with_thousands(num, 1)),
            format!("{}°C", format_with_thousands((num - 32.0) * 5.0 / 9.0, 1)),
        ),
        "c" | "°c" => (
            true,
            format!("{}°C", format_with_thousands(num, 1)),
            format!("{}°F", format_with_thousands(num * 9.0 / 5.0 + 32.0, 1)),
        ),
        "km" if num >= 0.0 => (
            false,
            format!("{} km", format_with_thousands(num, 2)),
            format!("{} mi", format_with_thousands(num / 1.60934, 2)),
        ),
        "mi" | "mile" | "miles" if num >= 0.0 => (
            false,
            format!("{} mi", format_with_thousands(num, 2)),
            format!("{} km", format_with_thousands(num * 1.60934, 2)),
        ),
        "ft" | "feet" if num >= 0.0 => (
            false,
            format!("{} ft", format_with_thousands(num, 2)),
            format!("{} m", format_with_thousands(num * 0.3048, 2)),
        ),
        "kg" if num >= 0.0 => (
            false,
            format!("{} kg", format_with_thousands(num, 2)),
            format!("{} lb", format_with_thousands(num / 0.453592, 2)),
        ),
        "lb" | "lbs" if num >= 0.0 => (
            false,
            format!("{} lb", format_with_thousands(num, 2)),
            format!("{} kg", format_with_thousands(num * 0.453592, 2)),
        ),
        "oz" if num >= 0.0 => (
            false,
            format!("{} oz", format_with_thousands(num, 2)),
            format!("{} g", format_with_thousands(num * 28.3495, 2)),
        ),
        "g" if num >= 0.0 => (
            false,
            format!("{} g", format_with_thousands(num, 2)),
            format!("{} oz", format_with_thousands(num / 28.3495, 2)),
        ),
        "cm" if num >= 0.0 => (
            false,
            format!("{} cm", format_with_thousands(num, 2)),
            format!("{} in", format_with_thousands(num / 2.54, 2)),
        ),
        "in" | "inch" | "inches" if num >= 0.0 => (
            false,
            format!("{} in", format_with_thousands(num, 2)),
            format!("{} cm", format_with_thousands(num * 2.54, 2)),
        ),
        _ => return None,
    };
    let title = if is_temp {
        if ar { "تحويل الحرارة" } else { "Temperature" }
    } else if ar {
        "تحويل الوحدات"
    } else {
        "Unit Conversion"
    };
    Some(SmartContextDetection {
        title: title.into(),
        subtitle: format!("{src} = {dst}"),
        formatted_result: format!("{src} = {dst}"),
        inline_preview: format!("= {dst}"),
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

fn is_date_ratio_or_phone_like(s: &str) -> bool {
    let trimmed = s.trim();
    // Single negative literal like "-42" or "-3.14"
    if let Some(rest) = trimmed.strip_prefix('-') {
        if !rest.is_empty() && rest.chars().all(|c| c.is_ascii_digit() || c == '.') {
            return true;
        }
    }
    // Tightly hyphenated dates/phones without spaces around '-': "2026-12-26", "010-1234-5678"
    if !trimmed.chars().any(char::is_whitespace) {
        let body = trimmed.strip_prefix('+').unwrap_or(trimmed);
        let hyphen_parts: Vec<&str> = body.split('-').collect();
        if hyphen_parts.len() >= 3
            && hyphen_parts.iter().all(|p| !p.is_empty() && p.chars().all(|c| c.is_ascii_digit()))
        {
            return true;
        }
        // Tightly slashed dates/ratios without spaces around '/': "2026/12/26", "24/7", "120/80"
        let slash_parts: Vec<&str> = trimmed.split('/').collect();
        if slash_parts.len() >= 2
            && slash_parts.iter().all(|p| !p.is_empty() && p.chars().all(|c| c.is_ascii_digit()))
        {
            return true;
        }
    }
    false
}

pub fn eval_math_expression(expr: &str) -> Option<f64> {
    let trimmed = expr.trim().replace('×', "*").replace('÷', "/");
    if !trimmed.chars().any(|c| matches!(c, '+' | '-' | '*' | '/')) {
        return None;
    }
    if is_date_ratio_or_phone_like(&trimmed) {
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
