//! Bookkeeping for the keyless "Automatic (free)" provider: order, cooldowns, final error. Pure module.

use crate::ai_error::{AiError, ErrorClass};
use crate::catalog::{AutoEntry, Catalog};
use std::collections::{HashMap, HashSet};

pub const DEFAULT_COOLDOWN_SECS: u64 = 60;
pub const TRANSIENT_DEMOTE_SECS: u64 = 90;
pub const MAX_COOLDOWN_SECS: u64 = 24 * 60 * 60;

#[derive(Default)]
pub struct AutoHealth {
    cooling_until_ms: HashMap<String, u64>,
    demoted_until_ms: HashMap<String, u64>,
    dead: HashSet<String>,
}

fn key(entry: &AutoEntry) -> String {
    format!("{}/{}", entry.source, entry.model)
}

impl AutoHealth {
    /// Positions of the keys worth trying now, in the given order, with transiently failing ones last.
    pub fn order(&self, keys: &[String], now_ms: u64) -> Vec<usize> {
        let ready = |map: &HashMap<String, u64>, k: &str| map.get(k).map_or(true, |until| now_ms >= *until);
        let (mut healthy, demoted): (Vec<usize>, Vec<usize>) = (0..keys.len())
            .filter(|&i| !self.dead.contains(&keys[i]) && ready(&self.cooling_until_ms, &keys[i]))
            .partition(|&i| ready(&self.demoted_until_ms, &keys[i]));
        healthy.extend(demoted);
        healthy
    }

    /// `status` is `None` for a network error, a timeout or an error without a code.
    pub fn record(&mut self, key: &str, status: Option<u16>, retry_after_secs: Option<u64>, now_ms: u64) {
        match status {
            Some(429) => {
                let secs = retry_after_secs
                    .unwrap_or(DEFAULT_COOLDOWN_SECS)
                    .clamp(1, MAX_COOLDOWN_SECS);
                self.cooling_until_ms.insert(key.to_string(), now_ms + secs * 1000);
            }
            // The host refuses keyless calls or no longer has the model, so retrying cannot help.
            // A 400 waits for record_success: it may be the text's fault.
            Some(401..=404) => self.skip(key),
            None | Some(408) | Some(500..) => {
                self.demoted_until_ms
                    .insert(key.to_string(), now_ms + TRANSIENT_DEMOTE_SECS * 1000);
            }
            _ => {}
        }
    }

    pub fn skip(&mut self, key: &str) {
        self.dead.insert(key.to_string());
    }

    /// Nothing is left to try until the app restarts.
    pub fn all_skipped(&self, keys: &[String]) -> bool {
        !keys.is_empty() && keys.iter().all(|k| self.dead.contains(k))
    }

    /// Entries worth trying now, in catalogue order, with transiently failing ones placed last.
    pub fn candidates(&self, catalog: &Catalog, now_ms: u64) -> Vec<AutoEntry> {
        let keys: Vec<String> = catalog.auto.iter().map(key).collect();
        self.order(&keys, now_ms).into_iter().map(|i| catalog.auto[i].clone()).collect()
    }

    pub fn record_failure(&mut self, entry: &AutoEntry, err: &AiError, now_ms: u64) {
        self.record(&key(entry), err.status, err.retry_after_secs, now_ms);
    }

    /// Another entry accepted the same request, so the earlier 400s were not the text's fault.
    pub fn record_success(&mut self, earlier: &[(AutoEntry, AiError)]) {
        for (entry, err) in earlier {
            if err.status == Some(400) {
                self.skip(&key(entry));
            }
        }
    }

    pub fn all_entries_skipped(&self, catalog: &Catalog) -> bool {
        self.all_skipped(&catalog.auto.iter().map(key).collect::<Vec<_>>())
    }
}

/// Whether the next entry can do better than the one that just failed.
pub fn should_try_next(status: Option<u16>) -> bool {
    matches!(status, None | Some(400..=404) | Some(408) | Some(429) | Some(500..))
}

fn is_refusal(err: &AiError) -> bool {
    matches!(err.status, Some(401) | Some(402) | Some(403))
}

/// Rewords an error of a single entry: without a key, a refusal is not about keys or credit.
pub fn reword(err: AiError) -> AiError {
    if is_refusal(&err) {
        AiError {
            class: ErrorClass::FreeUnavailable,
            ..err
        }
    } else {
        err
    }
}

/// One class for all the failed attempts. Being offline or timing out everywhere is not a used-up free limit.
pub fn summarize(classes: &[ErrorClass]) -> ErrorClass {
    use ErrorClass::*;
    let all = |set: &[ErrorClass]| classes.iter().all(|c| set.contains(c));
    if classes.is_empty() {
        FreeExhausted
    // No key is involved here, so a refusal is about the source and never about the user's key.
    } else if classes.iter().any(|c| matches!(c, BadKey | NoCredit | FreeUnavailable))
        || all(&[ModelUnavailable])
    {
        FreeUnavailable
    // Rejected requests and empty answers have nothing to do with a limit.
    } else if all(&[BadRequest, Blocked]) {
        BadRequest
    } else if all(&[Offline]) {
        Offline
    } else if all(&[Timeout, Offline]) {
        Timeout
    } else {
        FreeExhausted
    }
}

/// Error shown when no entry answered.
pub fn exhausted_error(attempts: &[(AutoEntry, AiError)], all_skipped: bool) -> AiError {
    let detail = attempts
        .iter()
        .map(|(e, err)| format!("{}: {}", e.model, err.detail))
        .collect::<Vec<_>>()
        .join("\n");
    let class = if attempts.is_empty() && all_skipped {
        ErrorClass::FreeUnavailable
    } else {
        summarize(&attempts.iter().map(|(_, e)| e.class).collect::<Vec<_>>())
    };
    AiError::new(class, detail)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ai_error::classify_http;
    use crate::catalog::bundled;

    fn catalog() -> Catalog {
        let entry = |m: &str| AutoEntry {
            source: "kilo".into(),
            model: m.into(),
            reasoning_effort: None,
        };
        Catalog {
            auto: vec![entry("a"), entry("b"), entry("c")],
            ..bundled()
        }
    }

    fn models(h: &AutoHealth, now_ms: u64) -> Vec<String> {
        h.candidates(&catalog(), now_ms)
            .into_iter()
            .map(|e| e.model)
            .collect()
    }

    #[test]
    fn rate_limit_cools_down_and_missing_model_is_dropped() {
        let mut h = AutoHealth::default();
        let all = catalog().auto;
        h.record_failure(&all[0], &classify_http(429, ""), 1_000);
        h.record_failure(&all[1], &classify_http(404, ""), 1_000);
        h.record_failure(&all[2], &classify_http(503, ""), 1_000);
        assert_eq!(models(&h, 60_999), ["c"]);
        assert_eq!(models(&h, 61_000), ["a", "c"]);
    }

    #[test]
    fn retry_after_is_honoured_up_to_a_day() {
        let mut h = AutoHealth::default();
        let all = catalog().auto;
        let limited = |secs| AiError {
            retry_after_secs: Some(secs),
            ..classify_http(429, "")
        };
        h.record_failure(&all[0], &limited(300), 0);
        h.record_failure(&all[1], &limited(u64::MAX), 0);
        assert_eq!(models(&h, 299_999), ["c"]);
        assert_eq!(models(&h, 300_000), ["a", "c"]);
        assert_eq!(models(&h, MAX_COOLDOWN_SECS * 1000), ["a", "b", "c"]);
    }

    #[test]
    fn a_rejected_text_drops_an_entry_only_when_another_accepts_it() {
        let mut h = AutoHealth::default();
        let all = catalog().auto;
        let rejected = classify_http(400, "too long");
        for e in &all {
            h.record_failure(e, &rejected, 0);
        }
        assert_eq!(models(&h, 0), ["a", "b", "c"]);
        h.record_success(&[
            (all[0].clone(), rejected),
            (all[1].clone(), classify_http(503, "")),
        ]);
        assert_eq!(models(&h, 0), ["b", "c"]);
    }

    #[test]
    fn final_error_names_the_real_reason() {
        let class = |statuses: &[AiError], all_skipped| {
            let e = catalog().auto[0].clone();
            let attempts: Vec<_> = statuses.iter().map(|s| (e.clone(), s.clone())).collect();
            exhausted_error(&attempts, all_skipped).class
        };
        let off = AiError::new(ErrorClass::Offline, "x");
        let slow = AiError::new(ErrorClass::Timeout, "");
        let http = |s| classify_http(s, "");
        assert_eq!(class(&[off.clone(), off.clone()], false), ErrorClass::Offline);
        assert_eq!(class(&[slow.clone(), off.clone()], false), ErrorClass::Timeout);
        assert_eq!(class(&[http(400), http(400)], false), ErrorClass::BadRequest);
        assert_eq!(class(&[http(404), http(404)], false), ErrorClass::FreeUnavailable);
        for refused in [401, 402, 403] {
            assert_eq!(class(&[http(refused), slow.clone()], false), ErrorClass::FreeUnavailable);
            assert_eq!(reword(http(refused)).class, ErrorClass::FreeUnavailable);
        }
        assert_eq!(class(&[http(429), off], false), ErrorClass::FreeExhausted);
        assert_eq!(class(&[], false), ErrorClass::FreeExhausted);
        assert_eq!(class(&[], true), ErrorClass::FreeUnavailable);
        assert_eq!(reword(slow).class, ErrorClass::Timeout);
    }

    #[test]
    fn network_failures_demote_and_402_skips_for_the_session() {
        let mut h = AutoHealth::default();
        let all = catalog().auto;
        h.record_failure(&all[0], &AiError::new(ErrorClass::Offline, ""), 0);
        h.record_failure(&all[1], &classify_http(402, ""), 0);
        assert_eq!(models(&h, 1), ["c", "a"]);
        assert_eq!(models(&h, u64::MAX), ["a", "c"]);
        assert!(!h.all_entries_skipped(&catalog()));
    }

    #[test]
    fn a_zero_retry_after_still_cools_for_a_second() {
        let mut h = AutoHealth::default();
        let limited = AiError {
            retry_after_secs: Some(0),
            ..classify_http(429, "")
        };
        h.record_failure(&catalog().auto[0], &limited, 0);
        assert_eq!(models(&h, 999), ["b", "c"]);
        assert_eq!(models(&h, 1_000), ["a", "b", "c"]);
    }

    #[test]
    fn only_request_shaped_failures_stop_the_chain() {
        for status in [None, Some(400), Some(401), Some(402), Some(404), Some(408), Some(429), Some(503)] {
            assert!(should_try_next(status), "{status:?}");
        }
        for status in [405, 410, 413, 422] {
            assert!(!should_try_next(Some(status)), "{status}");
        }
    }

    #[test]
    fn transient_failures_demote_entry_behind_healthy_ones() {
        let mut h = AutoHealth::default();
        let all = catalog().auto;
        h.record_failure(&all[0], &classify_http(503, ""), 1_000);
        assert_eq!(models(&h, 30_000), ["b", "c", "a"]);
        assert_eq!(models(&h, 91_000), ["a", "b", "c"]);
        h.record_failure(&all[1], &AiError::new(ErrorClass::Timeout, ""), 100_000);
        assert_eq!(models(&h, 120_000), ["a", "c", "b"]);
    }
}
