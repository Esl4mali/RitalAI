//! `Retry-After`: seconds or an RFC-7231 HTTP date, capped at a day.

pub const MAX_RETRY_AFTER_SECS: u64 = 86_400;

/// Parses `Retry-After` as either integer seconds or an RFC-7231 HTTP-date relative to `now_epoch_secs`.
pub fn parse_retry_after_at(raw: &str, now_epoch_secs: u64) -> Option<u64> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Ok(secs) = trimmed.parse::<u64>() {
        return Some(secs.min(MAX_RETRY_AFTER_SECS));
    }
    parse_http_date_epoch(trimmed)
        .map(|target| target.saturating_sub(now_epoch_secs).min(MAX_RETRY_AFTER_SECS))
}

fn parse_month(m: &str) -> Option<u32> {
    match m {
        "Jan" => Some(1),
        "Feb" => Some(2),
        "Mar" => Some(3),
        "Apr" => Some(4),
        "May" => Some(5),
        "Jun" => Some(6),
        "Jul" => Some(7),
        "Aug" => Some(8),
        "Sep" => Some(9),
        "Oct" => Some(10),
        "Nov" => Some(11),
        "Dec" => Some(12),
        _ => None,
    }
}

/// Converts civil UTC date to Unix epoch seconds using Howard Hinnant's algorithm.
fn civil_to_epoch(year: i64, month: u32, day: u32, hour: u32, min: u32, sec: u32) -> Option<u64> {
    if !(1..=12).contains(&month) || !(1..=31).contains(&day) || hour >= 24 || min >= 60 || sec >= 60 {
        return None;
    }
    let y = year - if month <= 2 { 1 } else { 0 };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = (y - era * 400) as u64;
    let m = month as u64;
    let d = day as u64;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + (doe as i64) - 719_468;
    if days < 0 {
        return None;
    }
    Some((days as u64) * 86_400 + (hour as u64) * 3_600 + (min as u64) * 60 + (sec as u64))
}

fn parse_hms(hms: &str) -> Option<(u32, u32, u32)> {
    let mut parts = hms.split(':');
    let h = parts.next()?.parse::<u32>().ok()?;
    let m = parts.next()?.parse::<u32>().ok()?;
    let s = parts.next()?.parse::<u32>().ok()?;
    if parts.next().is_some() {
        return None;
    }
    Some((h, m, s))
}

fn parse_http_date_epoch(s: &str) -> Option<u64> {
    // IMF-fixdate: "Wed, 21 Oct 2015 07:28:00 GMT"
    let parts: Vec<&str> = s.split_whitespace().collect();
    if parts.len() == 6 && parts[5] == "GMT" && parts[0].ends_with(',') {
        let day = parts[1].parse::<u32>().ok()?;
        let month = parse_month(parts[2])?;
        let year = parts[3].parse::<i64>().ok()?;
        let (h, m, sec) = parse_hms(parts[4])?;
        return civil_to_epoch(year, month, day, h, m, sec);
    }
    // RFC 850: "Sunday, 06-Nov-94 08:49:37 GMT"
    if parts.len() == 4 && parts[3] == "GMT" && parts[0].ends_with(',') {
        let mut dmy = parts[1].split('-');
        let day = dmy.next()?.parse::<u32>().ok()?;
        let month = parse_month(dmy.next()?)?;
        let yr2 = dmy.next()?.parse::<i64>().ok()?;
        let year = if yr2 >= 70 { 1900 + yr2 } else { 2000 + yr2 };
        let (h, m, sec) = parse_hms(parts[2])?;
        return civil_to_epoch(year, month, day, h, m, sec);
    }
    // asctime: "Sun Nov  6 08:49:37 1994"
    if parts.len() == 5 {
        let month = parse_month(parts[1])?;
        let day = parts[2].parse::<u32>().ok()?;
        let (h, m, sec) = parse_hms(parts[3])?;
        let year = parts[4].parse::<i64>().ok()?;
        return civil_to_epoch(year, month, day, h, m, sec);
    }
    None
}
