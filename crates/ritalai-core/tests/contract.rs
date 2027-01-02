//! `catalog/contract-fixtures.json` is the behaviour every platform must agree on.

use ritalai_core::{ai_error, auto_failover, catalog, provider::AIProvider, retry_after, smart_context, url_policy};
use serde_json::Value;

fn fixtures() -> Value {
    serde_json::from_str(include_str!("../../../catalog/contract-fixtures.json")).unwrap()
}

fn list(v: &Value) -> &Vec<Value> {
    let items = v.as_array().expect("fixture list");
    assert!(!items.is_empty());
    items
}

fn text(v: &Value) -> &str {
    v.as_str().expect("fixture string")
}

#[test]
fn url_policy_cases() {
    let f = fixtures();
    for url in list(&f["urlPolicy"]["allowedServerUrls"]) {
        assert!(url_policy::is_allowed_server_url(text(url)), "should allow {url}");
    }
    for url in list(&f["urlPolicy"]["rejectedServerUrls"]) {
        assert!(!url_policy::is_allowed_server_url(text(url)), "should reject {url}");
    }
}

#[test]
fn retry_after_cases() {
    let f = fixtures();
    let cases = &f["retryAfter"];
    for case in list(&cases["numeric"]).iter().chain(list(&cases["httpDate"])) {
        let header = text(&case["header"]);
        let now = case["nowEpoch"].as_u64().unwrap_or(0);
        assert_eq!(retry_after::parse_retry_after_at(header, now), case["expectedSeconds"].as_u64(), "{header:?}");
    }
    for header in list(&cases["invalid"]) {
        assert_eq!(retry_after::parse_retry_after_at(text(header), 0), None, "{header}");
    }
}

#[test]
fn model_catalog_cases() {
    let f = fixtures();
    let rules = &f["modelCatalog"];
    let bundled = catalog::bundled();
    for id in list(&rules["requiredProviders"]) {
        assert!(bundled.providers.contains_key(text(id)), "missing provider {id}");
    }
    for id in list(&rules["validModelIds"]) {
        assert!(catalog::is_sane_model_id(text(id)), "should accept {id}");
    }
    for id in list(&rules["invalidModelIds"]) {
        assert!(!catalog::is_sane_model_id(text(id)), "should reject {id}");
    }
    for case in list(&rules["retiredCaseInsensitive"]) {
        let provider: AIProvider = serde_json::from_value(case["provider"].clone()).unwrap();
        assert_eq!(bundled.resolve_model(provider, text(&case["input"])), text(&case["expected"]));
    }
}

// `tryNextStatuses` and `firstVisibleTokenSeconds` belong to each client's request loop.
#[test]
fn auto_failover_cases() {
    let f = fixtures();
    let rules = &f["autoFailover"];
    let bundled = catalog::bundled();
    for status in list(&rules["sessionSkipStatuses"]) {
        let mut health = auto_failover::AutoHealth::default();
        let all = health.candidates(&bundled, 0);
        let error = ai_error::classify_http(status.as_u64().unwrap() as u16, "");
        health.record_failure(&all[0], &error, 0);
        assert_eq!(health.candidates(&bundled, u64::MAX / 2).len(), all.len() - 1, "status {status}");
    }
    assert_eq!(auto_failover::TRANSIENT_DEMOTE_SECS, rules["demoteSeconds"].as_u64().unwrap());
    assert_eq!(auto_failover::DEFAULT_COOLDOWN_SECS, rules["defaultCooldownSeconds"].as_u64().unwrap());
    assert_eq!(auto_failover::MAX_COOLDOWN_SECS, rules["maxCooldownSeconds"].as_u64().unwrap());
    assert_eq!(retry_after::MAX_RETRY_AFTER_SECS, rules["maxCooldownSeconds"].as_u64().unwrap());
}

#[test]
fn smart_context_cases() {
    let f = fixtures();
    for input in list(&f["smartContextDetector"]["shouldReject"]) {
        assert!(smart_context::detect_smart_context(text(input), "en").is_none(), "should reject {input}");
    }
    for case in list(&f["smartContextDetector"]["shouldAccept"]) {
        let found = smart_context::detect_smart_context(text(&case["input"]), "en").expect("detection");
        let kind = serde_json::to_value(&found.kind).unwrap();
        assert_eq!(kind["type"], case["kind"], "{}", case["input"]);
        // `formatted_result` differs between platforms; the computed value does not.
        if !case["expected"].is_null() {
            assert_eq!(kind["result"], case["expected"]);
        }
    }
}
