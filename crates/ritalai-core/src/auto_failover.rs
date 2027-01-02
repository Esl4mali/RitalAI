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
    /// Entries worth trying now, in catalogue order, with transiently failing ones placed last.
    pub fn candidates(&self, catalog: &Catalog, now_ms: u64) -> Vec<AutoEntry> {
        let eligible: Vec<AutoEntry> = catalog
            .auto
            .iter()
            .filter(|e| !self.dead.contains(&key(e)))
            .filter(|e| {
                self.cooling_until_ms
                    .get(&key(e))
                    .map_or(true, |until| now_ms >= *until)
            })
            .cloned()
            .collect();
        let (mut healthy, demoted): (Vec<AutoEntry>, Vec<AutoEntry>) = eligible
            .into_iter()
            .partition(|e| {
                self.demoted_until_ms
                    .get(&key(e))
                    .map_or(true, |until| now_ms >= *until)
            });
        healthy.extend(demoted);
        healthy
    }

    pub fn record_failure(&mut self, entry: &AutoEntry, err: &AiError, now_ms: u64) {
        match err.status {
            Some(429) => {
                let secs = err
                    .retry_after_secs
                    .unwrap_or(DEFAULT_COOLDOWN_SECS)
                    .min(MAX_COOLDOWN_SECS);
                self.cooling_until_ms
                    .insert(key(entry), now_ms + secs * 1000);
            }
            // 401/403: the host stopped accepting keyless calls, so retrying cannot help.
            // A 400 waits for record_success: it may be the text's fault.
            Some(401) | Some(403) | Some(404) => {
                self.dead.insert(key(entry));
            }
            _ if matches!(err.class, ErrorClass::Timeout | ErrorClass::Server) => {
                self.demoted_until_ms
                    .insert(key(entry), now_ms + TRANSIENT_DEMOTE_SECS * 1000);
            }
            _ => {}
        }
    }

    /// Another entry accepted the same request, so the earlier 400s were not the text's fault.
    pub fn record_success(&mut self, earlier: &[(AutoEntry, AiError)]) {
        for (entry, err) in earlier {
            if err.status == Some(400) {
                self.dead.insert(key(entry));
            }
        }
    }

    /// Some entry is only waiting for its limit to reset.
    pub fn is_cooling(&self, catalog: &Catalog, now_ms: u64) -> bool {
        catalog.auto.iter().any(|e| {
            !self.dead.contains(&key(e))
                && self
                    .cooling_until_ms
                    .get(&key(e))
                    .is_some_and(|until| now_ms < *until)
        })
    }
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

/// Error shown when no entry answered. `cooling` = an entry is waiting for its limit to reset.
pub fn exhausted_error(attempts: &[(AutoEntry, AiError)], cooling: bool) -> AiError {
    let detail = attempts
        .iter()
        .map(|(e, err)| format!("{}: {}", e.model, err.detail))
        .collect::<Vec<_>>()
        .join("\n");
    let all = |class| !attempts.is_empty() && attempts.iter().all(|(_, e)| e.class == class);
    let class = if all(ErrorClass::Offline) {
        ErrorClass::Offline
    } else if all(ErrorClass::Timeout) {
        ErrorClass::Timeout
    } else if all(ErrorClass::BadRequest) {
        ErrorClass::BadRequest
    } else if !cooling
        && (all(ErrorClass::ModelUnavailable) || attempts.iter().any(|(_, e)| is_refusal(e)))
    {
        ErrorClass::FreeUnavailable
    } else if attempts.is_empty() && !cooling {
        // Everything was refused earlier in this session.
        ErrorClass::FreeUnavailable
    } else {
        ErrorClass::FreeExhausted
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
        let class = |statuses: &[AiError], cooling| {
            let e = catalog().auto[0].clone();
            let attempts: Vec<_> = statuses.iter().map(|s| (e.clone(), s.clone())).collect();
            exhausted_error(&attempts, cooling).class
        };
        let off = AiError::new(ErrorClass::Offline, "x");
        let slow = AiError::new(ErrorClass::Timeout, "");
        let http = |s| classify_http(s, "");
        assert_eq!(
            class(&[off.clone(), off.clone()], false),
            ErrorClass::Offline
        );
        assert_eq!(
            class(&[slow.clone(), slow.clone()], false),
            ErrorClass::Timeout
        );
        assert_eq!(
            class(&[http(400), http(400)], false),
            ErrorClass::BadRequest
        );
        for refused in [401, 402, 403] {
            assert_eq!(
                class(&[http(refused), slow.clone()], false),
                ErrorClass::FreeUnavailable
            );
            assert_eq!(reword(http(refused)).class, ErrorClass::FreeUnavailable);
        }
        assert_eq!(class(&[http(429), off], true), ErrorClass::FreeExhausted);
        assert_eq!(
            class(&[http(429), http(401)], true),
            ErrorClass::FreeExhausted
        );
        assert_eq!(class(&[], true), ErrorClass::FreeExhausted);
        assert_eq!(class(&[], false), ErrorClass::FreeUnavailable);
        assert_eq!(reword(slow).class, ErrorClass::Timeout);
    }

    #[test]
    fn cooling_ends_with_the_limit() {
        let mut h = AutoHealth::default();
        h.record_failure(&catalog().auto[0], &classify_http(429, ""), 0);
        assert!(h.is_cooling(&catalog(), 59_999));
        assert!(!h.is_cooling(&catalog(), 60_000));
    }

    #[test]
    fn transient_failures_demote_entry_behind_healthy_ones() {
        let mut h = AutoHealth::default();
        let all = catalog().auto;
        h.record_failure(&all[0], &classify_http(503, ""), 1_000);
        assert_eq!(models(&h, 30_000), ["b", "c", "a"]);
        assert!(!h.is_cooling(&catalog(), 30_000));
        assert_eq!(models(&h, 91_000), ["a", "b", "c"]);
        h.record_failure(&all[1], &AiError::new(ErrorClass::Timeout, ""), 100_000);
        assert_eq!(models(&h, 120_000), ["a", "c", "b"]);
    }
}
