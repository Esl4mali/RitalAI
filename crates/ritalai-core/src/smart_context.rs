//! Offline smart converter: colours, JSON, temperature, units, currencies and arithmetic.
//!
//! Follows the Android detector. The one extension is Arabic currency words.

use serde::{Deserialize, Serialize};
use serde_json::Value;

#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CurrencyConversionItem {
    pub code: String,
    pub formatted: String,
}

#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "camelCase")]
pub enum SmartContextKind {
    HexColor { hex: String, r: f64, g: f64, b: f64, hsl_text: String },
    Currency { source_formatted: String, conversions: Vec<CurrencyConversionItem> },
    UnitConversion { source_formatted: String, target_formatted: String },
    MathResult { expression: String, result: String },
    FormattedJSON { pretty: String },
}

#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SmartContextDetection {
    pub title: String,
    pub subtitle: String,
    pub formatted_result: String,
    pub kind: SmartContextKind,
}

pub fn is_ar(ui_language: &str) -> bool {
    ui_language.trim().eq_ignore_ascii_case("ar")
}

/// Offline rates per US dollar.
const RATES: [(&str, f64); 8] = [
    ("USD", 1.0),
    ("EUR", 0.92),
    ("GBP", 0.79),
    ("SAR", 3.75),
    ("AED", 3.67),
    ("EGP", 49.50),
    ("KWD", 0.31),
    ("TRY", 35.0),
];

const ARABIC_CURRENCIES: [(&str, &str); 4] =
    [("ريال", "SAR"), ("درهم", "AED"), ("جنيه", "EGP"), ("دينار", "KWD")];

/// Longer names first, so "miles" is not read as "mi" followed by junk.
const UNITS: [&str; 15] =
    ["miles", "mile", "mi", "km", "feet", "ft", "inch", "inches", "in", "cm", "lbs", "lb", "kg", "oz", "g"];

pub fn detect_smart_context(text: &str, ui_language: &str) -> Option<SmartContextDetection> {
    detect_with_rates(text, ui_language, &|code| RATES.iter().find(|(c, _)| *c == code).map(|(_, r)| *r))
}

/// Like [`detect_smart_context`], with the caller's rates per US dollar.
pub fn detect_with_rates(
    text: &str,
    ui_language: &str,
    rate: &dyn Fn(&str) -> Option<f64>,
) -> Option<SmartContextDetection> {
    let text = text.trim();
    // UTF-16 units, as Android and the desktop web view count them.
    if text.is_empty() || text.encode_utf16().count() > 2500 {
        return None;
    }
    let ar = is_ar(ui_language);
    hex_color(text, ar)
        .or_else(|| json(text, ar))
        .or_else(|| temperature(text, ar))
        .or_else(|| unit(text, ar))
        .or_else(|| currency(text, ar, rate))
        .or_else(|| math(text, ar))
}

fn detection(title: &str, subtitle: String, formatted_result: String, kind: SmartContextKind) -> SmartContextDetection {
    SmartContextDetection { title: title.into(), subtitle, formatted_result, kind }
}

fn hex_color(text: &str, ar: bool) -> Option<SmartContextDetection> {
    let body = text.strip_prefix('#')?;
    if !(body.len() == 3 || body.len() == 6) || !body.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let full: String = if body.len() == 3 {
        body.chars().flat_map(|c| [c, c]).collect::<String>()
    } else {
        body.to_string()
    }
    .to_ascii_uppercase();
    let value = u32::from_str_radix(&full, 16).ok()?;
    let (ri, gi, bi) = ((value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF);
    // f32, like Android: the rounded hue differs in f64 for some colours.
    let (r, g, b) = (ri as f32 / 255.0, gi as f32 / 255.0, bi as f32 / 255.0);
    let hsl = hsl_text(r, g, b);
    let hex = format!("#{full}");
    let rgb = format!("rgb({ri}, {gi}, {bi})");
    Some(detection(
        if ar { "معاينة اللون" } else { "Color Preview" },
        rgb.clone(),
        format!("{hex}\n{rgb}\n{hsl}"),
        SmartContextKind::HexColor { hex, r: r.into(), g: g.into(), b: b.into(), hsl_text: hsl },
    ))
}

fn hsl_text(r: f32, g: f32, b: f32) -> String {
    let max = r.max(g).max(b);
    let min = r.min(g).min(b);
    let delta = max - min;
    let l = (max + min) / 2.0;
    let (mut h, mut s) = (0.0f32, 0.0f32);
    if delta > 0.0001 {
        s = delta / (1.0 - (2.0 * l - 1.0).abs());
        h = if max == r {
            ((g - b) / delta) % 6.0
        } else if max == g {
            (b - r) / delta + 2.0
        } else {
            (r - g) / delta + 4.0
        } * 60.0;
        if h < 0.0 {
            h += 360.0;
        }
    }
    format!("hsl({}, {}%, {}%)", h.round(), (s * 100.0).round(), (l * 100.0).round())
}

fn json(text: &str, ar: bool) -> Option<SmartContextDetection> {
    let wrapped = (text.starts_with('{') && text.ends_with('}')) || (text.starts_with('[') && text.ends_with(']'));
    if !wrapped {
        return None;
    }
    let value: Value = serde_json::from_str(text).ok()?;
    let pretty = serde_json::to_string_pretty(&value).ok()?;
    Some(detection(
        if ar { "تنسيق JSON" } else { "Format JSON" },
        if ar { "بيانات صالحة ومرتّبة" } else { "Valid prettified JSON" }.into(),
        pretty.clone(),
        SmartContextKind::FormattedJSON { pretty },
    ))
}

/// Splits a leading `\d+(\.\d+)?` off `text`.
fn split_number(text: &str) -> Option<(&str, &str)> {
    let digits = |s: &str| s.bytes().take_while(u8::is_ascii_digit).count();
    let mut end = digits(text);
    if end == 0 {
        return None;
    }
    if let Some(fraction) = text[end..].strip_prefix('.') {
        let n = digits(fraction);
        if n > 0 {
            end += 1 + n;
        }
    }
    Some(text.split_at(end))
}

/// `\d+(,\d{3})*(\.\d+)?`, the whole of `text`.
fn grouped_amount(text: &str) -> Option<f64> {
    let (whole, fraction) = match text.split_once('.') {
        Some((w, f)) => (w, Some(f)),
        None => (text, None),
    };
    let all_digits = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit());
    let mut groups = whole.split(',');
    if !groups.next().is_some_and(all_digits)
        || !groups.all(|g| g.len() == 3 && all_digits(g))
        || !fraction.is_none_or(all_digits)
    {
        return None;
    }
    text.replace(',', "").parse().ok().filter(|v: &f64| v.is_finite())
}

fn conversion(title: &str, source: String, target: String) -> SmartContextDetection {
    let line = format!("{source} = {target}");
    detection(
        title,
        line.clone(),
        line,
        SmartContextKind::UnitConversion { source_formatted: source, target_formatted: target },
    )
}

fn temperature(text: &str, ar: bool) -> Option<SmartContextDetection> {
    let (negative, unsigned) = match text.strip_prefix('-') {
        Some(rest) => (true, rest),
        None => (false, text),
    };
    let (number, rest) = split_number(unsigned)?;
    let rest = rest.trim_start();
    let rest = rest.strip_prefix('°').unwrap_or(rest).trim_start();
    let value: f64 = number.parse().ok().filter(|v: &f64| v.is_finite())?;
    let value = if negative { -value } else { value };
    let (source, target) = match rest {
        "F" | "f" => (("°F", value), ("°C", (value - 32.0) * 5.0 / 9.0)),
        "C" | "c" => (("°C", value), ("°F", value * 9.0 / 5.0 + 32.0)),
        _ => return None,
    };
    Some(conversion(
        if ar { "تحويل الحرارة" } else { "Temperature" },
        format!("{}{}", format_number(source.1), source.0),
        format!("{}{}", format_number(target.1), target.0),
    ))
}

fn unit(text: &str, ar: bool) -> Option<SmartContextDetection> {
    let (number, rest) = split_number(text)?;
    let rest = rest.trim_start();
    let name = UNITS.into_iter().find(|u| rest.eq_ignore_ascii_case(u))?;
    let value: f64 = number.parse().ok().filter(|v: &f64| v.is_finite())?;
    let (from, to, converted) = match name {
        "mi" | "mile" | "miles" => ("mi", "km", value * 1.60934),
        "km" => ("km", "mi", value / 1.60934),
        "ft" | "feet" => ("ft", "m", value * 0.3048),
        "in" | "inch" | "inches" => ("in", "cm", value * 2.54),
        "cm" => ("cm", "in", value / 2.54),
        "lb" | "lbs" => ("lb", "kg", value * 0.453592),
        "kg" => ("kg", "lb", value / 0.453592),
        "oz" => ("oz", "g", value * 28.3495),
        _ => ("g", "oz", value / 28.3495),
    };
    Some(conversion(
        if ar { "تحويل الوحدات" } else { "Unit Conversion" },
        format!("{} {from}", format_number(value)),
        format!("{} {to}", format_number(converted)),
    ))
}

fn currency_code(word: &str) -> Option<&'static str> {
    RATES
        .iter()
        .find(|(code, _)| word.eq_ignore_ascii_case(code))
        .map(|(code, _)| *code)
        .or_else(|| ARABIC_CURRENCIES.iter().find(|(name, _)| word == *name).map(|(_, code)| *code))
}

fn currency(text: &str, ar: bool, rate: &dyn Fn(&str) -> Option<f64>) -> Option<SmartContextDetection> {
    let symbol = [('$', "USD"), ('€', "EUR"), ('£', "GBP")]
        .into_iter()
        .find_map(|(sign, code)| Some((grouped_amount(text.strip_prefix(sign)?.trim_start())?, code)));
    let (value, code) = symbol.or_else(|| {
        let split = text.find(|c: char| !(c.is_ascii_digit() || c == ',' || c == '.'))?;
        let (amount, word) = text.split_at(split);
        Some((grouped_amount(amount)?, currency_code(word.trim_start())?))
    })?;

    let usd = value / rate(code).filter(|r| *r > 0.0)?;
    let conversions: Vec<CurrencyConversionItem> = ["USD", "SAR", "AED", "EGP", "EUR"]
        .into_iter()
        .filter(|target| *target != code)
        .filter_map(|target| {
            Some(CurrencyConversionItem {
                code: target.into(),
                formatted: format!("{} {target}", format_number(usd * rate(target)?)),
            })
        })
        .collect();
    let source = format!("{} {code}", format_number(value));
    let list: Vec<&str> = conversions.iter().map(|c| c.formatted.as_str()).collect();
    Some(detection(
        if ar { "تحويل العملة" } else { "Currency" },
        source.clone(),
        format!("{source}\n{}", list.join("\n")),
        SmartContextKind::Currency { source_formatted: source, conversions },
    ))
}

/// Dates, ratios and phone numbers look like sums but are not.
fn is_date_ratio_or_phone(text: &str) -> bool {
    let run = |s: &str, min: usize, max: usize| {
        (min..=max).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_digit())
    };
    let slash: Vec<&str> = text.split('/').collect();
    match slash[..] {
        [a, b] if run(a, 1, 4) && run(b, 1, 4) => return true,
        [a, b, c] if run(a, 1, 4) && run(b, 1, 2) && run(c, 1, 4) => return true,
        _ => {}
    }
    let dash: Vec<&str> = text.split('-').collect();
    if matches!(dash[..], [a, b, c] if run(a, 2, 4) && run(b, 1, 2) && run(c, 2, 4)) {
        return true;
    }
    // Phone: `+` and 1-4 digits, or 2-4 digits, then at least two groups of 2-5.
    dash.len() >= 3
        && (dash[0].strip_prefix('+').is_some_and(|code| run(code, 1, 4)) || run(dash[0], 2, 4))
        && dash[1..].iter().all(|group| run(group, 2, 5))
}

fn math(text: &str, ar: bool) -> Option<SmartContextDetection> {
    let normalized = text.replace('×', "*").replace('÷', "/").replace(',', "");
    let normalized = normalized.trim();
    let is_operator = |c: char| "+-*/".contains(c);
    if !normalized.chars().all(|c| "0123456789+-*/(). ".contains(c))
        || !normalized.chars().any(|c| c.is_ascii_digit())
        || !normalized.chars().any(is_operator)
    {
        return None;
    }
    let lone_negative = normalized
        .strip_prefix('-')
        .and_then(split_number)
        .is_some_and(|(_, rest)| rest.is_empty());
    if lone_negative || is_date_ratio_or_phone(text) {
        return None;
    }
    // A lone negative number is not a sum.
    if normalized.strip_prefix('-').is_some_and(|n| n.parse::<f64>().is_ok()) {
        return None;
    }
    let result = format_number(eval_math_expression(normalized)?);
    Some(detection(
        if ar { "حساب رياضي" } else { "Calculator" },
        format!("{text} = {result}"),
        result.clone(),
        SmartContextKind::MathResult { expression: text.into(), result },
    ))
}

struct Parser<'a> {
    input: &'a [u8],
    pos: usize,
    depth: u32,
}

const MAX_DEPTH: u32 = 40;

impl Parser<'_> {
    fn peek(&mut self) -> Option<u8> {
        while self.input.get(self.pos).is_some_and(u8::is_ascii_whitespace) {
            self.pos += 1;
        }
        self.input.get(self.pos).copied()
    }

    fn nested(&mut self, parse: fn(&mut Self) -> Option<f64>) -> Option<f64> {
        if self.depth >= MAX_DEPTH {
            return None;
        }
        self.depth += 1;
        let value = parse(self);
        self.depth -= 1;
        value
    }

    fn expression(&mut self) -> Option<f64> {
        let mut total = self.term()?;
        while let Some(op @ (b'+' | b'-')) = self.peek() {
            self.pos += 1;
            let next = self.term()?;
            total = if op == b'+' { total + next } else { total - next };
        }
        Some(total)
    }

    fn term(&mut self) -> Option<f64> {
        let mut total = self.nested(Self::factor)?;
        while let Some(op @ (b'*' | b'/')) = self.peek() {
            self.pos += 1;
            let next = self.nested(Self::factor)?;
            if op == b'*' {
                total *= next;
            } else if next.abs() < 1e-12 {
                return None;
            } else {
                total /= next;
            }
        }
        Some(total)
    }

    fn factor(&mut self) -> Option<f64> {
        match self.peek()? {
            b'+' => {
                self.pos += 1;
                self.nested(Self::factor)
            }
            b'-' => {
                self.pos += 1;
                self.nested(Self::factor).map(|v| -v)
            }
            b'(' => {
                self.pos += 1;
                let inner = self.nested(Self::expression)?;
                if self.peek()? != b')' {
                    return None;
                }
                self.pos += 1;
                Some(inner)
            }
            _ => self.number(),
        }
    }

    fn number(&mut self) -> Option<f64> {
        let start = self.pos;
        let mut dot = false;
        while let Some(&b) = self.input.get(self.pos) {
            if b == b'.' && !dot {
                dot = true;
            } else if !b.is_ascii_digit() {
                break;
            }
            self.pos += 1;
        }
        std::str::from_utf8(&self.input[start..self.pos]).ok()?.parse().ok()
    }
}

pub fn eval_math_expression(expression: &str) -> Option<f64> {
    let mut parser = Parser { input: expression.as_bytes(), pos: 0, depth: 0 };
    let value = parser.expression()?;
    (parser.peek().is_none() && value.is_finite()).then_some(value)
}

/// Whole numbers without decimals, otherwise up to two; thousands separated.
fn format_number(value: f64) -> String {
    // No "-0".
    let value = if value.abs() < 0.0001 { 0.0 } else { value };
    let whole = value.round_ties_even();
    if (whole - value).abs() < 0.005 {
        return grouped(whole, 0);
    }
    grouped(value, 2).trim_end_matches('0').trim_end_matches('.').to_string()
}

/// Java's `%,.Nf`: half-up on the shortest decimal form of the number.
fn grouped(value: f64, decimals: usize) -> String {
    let shortest = value.abs().to_string();
    let (whole, fraction) = shortest.split_once('.').unwrap_or((&shortest, ""));
    let mut digits: Vec<u8> = whole
        .bytes()
        .chain(fraction.bytes().chain(std::iter::repeat(b'0')).take(decimals))
        .collect();
    if fraction.as_bytes().get(decimals).is_some_and(|&d| d >= b'5') {
        let mut i = digits.len();
        loop {
            if i == 0 {
                digits.insert(0, b'1');
                break;
            }
            i -= 1;
            if digits[i] == b'9' {
                digits[i] = b'0';
            } else {
                digits[i] += 1;
                break;
            }
        }
    }
    let point = digits.len() - decimals;
    let mut out = String::from(if value.is_sign_negative() { "-" } else { "" });
    for (i, &d) in digits.iter().enumerate() {
        if i == point {
            out.push('.');
        } else if i > 0 && i < point && (point - i) % 3 == 0 {
            out.push(',');
        }
        out.push(char::from(d));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn result(input: &str) -> Option<String> {
        detect_smart_context(input, "en").map(|d| d.formatted_result)
    }

    #[test]
    fn converts_like_the_android_detector() {
        for (input, expected) in [
            ("2+3", "5"),
            ("8÷2", "4"),
            ("10-5-2", "3"),
            ("1,000+5", "1,005"),
            ("+5+1", "6"),
            ("1.0/3", "0.33"),
            ("1.005+0", "1"),
            ("2.125+0", "2.13"),
            ("100C", "100°C = 212°F"),
            ("100° F", "100°F = 37.78°C"),
            ("10km", "10 km = 6.21 mi"),
            ("2 INCHES", "2 in = 5.08 cm"),
        ] {
            assert_eq!(result(input).as_deref(), Some(expected), "{input}");
        }
        for input in ["$100", "100usd", "100 ريال", "1,000 EGP"] {
            assert!(result(input).is_some(), "{input}");
        }
        assert_eq!(result("$100").unwrap(), "100 USD\n375 SAR\n367 AED\n4,950 EGP\n92 EUR");
    }

    #[test]
    fn rejects_what_is_not_a_sum_or_an_amount() {
        for input in [
            "$1,00", "$1e3", "2026/12/26", "2026-12-26", "22-12-2026", "24/7", "120/80",
            "010-1234-5678", "+20-100-2000", "-42", "1/0", "{not json}", "inf km", "#abcd", ".5c",
        ] {
            assert_eq!(result(input), None, "{input}");
        }
        assert_eq!(result(&format!("{}1{}", "(".repeat(100), ")".repeat(100))), None);
    }

    #[test]
    fn colours_and_json_keep_their_shape() {
        assert_eq!(result("#000108").unwrap(), "#000108\nrgb(0, 1, 8)\nhsl(233, 100%, 2%)");
        assert_eq!(result("{\"b\":1,\"a\":2}").unwrap(), "{\n  \"b\": 1,\n  \"a\": 2\n}");
        assert_eq!(detect_smart_context("100F", "ar").unwrap().title, "تحويل الحرارة");
    }

    #[test]
    fn length_is_counted_in_utf16_units() {
        let arabic = format!("[\"{}\"]", "م".repeat(2000));
        assert!(result(&arabic).is_some());
    }

    #[test]
    fn large_numbers_are_grouped() {
        assert_eq!(grouped(1e21, 0), "1,000,000,000,000,000,000,000");
        assert_eq!(grouped(999.995, 2), "1,000.00");
        assert_eq!(grouped(-1234567.5, 2), "-1,234,567.50");
    }

    #[test]
    fn no_negative_zero_lone_negatives_or_international_phones() {
        assert_eq!(result("-0 * 5").as_deref(), Some("0"));
        assert_eq!(result("-5"), None);
        assert_eq!(result("+1-555-123-4567"), None);
    }
}
