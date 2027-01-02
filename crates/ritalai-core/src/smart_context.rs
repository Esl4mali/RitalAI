//! Offline smart converter: colours, JSON, units, currencies and arithmetic.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CurrencyConversionItem {
    pub code: String,
    pub formatted: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "camelCase")]
pub enum SmartContextKind {
    HexColor { hex: String, r: f64, g: f64, b: f64, hsl_text: String },
    Currency { source_formatted: String, conversions: Vec<CurrencyConversionItem> },
    UnitConversion { source_formatted: String, target_formatted: String },
    MathResult { expression: String, result: String },
    FormattedJSON { pretty: String },
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SmartContextDetection {
    pub title: String,
    pub subtitle: String,
    pub formatted_result: String,
    #[serde(rename = "inlinePreview", default)]
    pub inline_preview: String,
    pub kind: SmartContextKind,
}

pub fn is_ar(ui_language: &str) -> bool {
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
