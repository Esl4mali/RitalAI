//! Shared URL validation and anti-SSRF / no-redirect policy using `reqwest::Url::parse`.

use reqwest::redirect::Policy;
use reqwest::Url;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};

/// Redirect policy that refuses all automatic HTTP redirects so auth headers and allowlists
/// cannot be bypassed via 30x responses.
pub fn no_redirect_policy() -> Policy {
    Policy::none()
}

fn strip_ipv6_brackets(host: &str) -> &str {
    host.strip_prefix('[')
        .and_then(|s| s.strip_suffix(']'))
        .unwrap_or(host)
}

fn is_loopback_ip(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => v4.is_loopback(),
        IpAddr::V6(v6) => {
            v6.is_loopback() || v6.to_ipv4_mapped().is_some_and(|v4| v4.is_loopback())
        }
    }
}

fn is_private_or_metadata_ip(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => is_private_or_metadata_v4(v4),
        IpAddr::V6(v6) => {
            if let Some(v4) = v6.to_ipv4_mapped() {
                return is_private_or_metadata_v4(v4);
            }
            v6.is_loopback()
                || v6.is_unspecified()
                || v6.is_multicast()
                || is_unique_local_v6(v6)
                || is_unicast_link_local_v6(v6)
        }
    }
}

fn is_private_or_metadata_v4(v4: Ipv4Addr) -> bool {
    v4.is_loopback()
        || v4.is_private()
        || v4.is_link_local()
        || v4.is_unspecified()
        || v4.is_broadcast()
        || v4.is_multicast()
        || (v4.octets()[0] == 100 && (v4.octets()[1] & 0b1100_0000) == 0b0100_0000) // CGNAT 100.64.0.0/10
}

fn is_unique_local_v6(v6: Ipv6Addr) -> bool {
    (v6.segments()[0] & 0xfe00) == 0xfc00
}

fn is_unicast_link_local_v6(v6: Ipv6Addr) -> bool {
    (v6.segments()[0] & 0xffc0) == 0xfe80
}

fn is_metadata_hostname(host_lower: &str) -> bool {
    host_lower == "metadata.google.internal"
        || host_lower == "metadata"
        || host_lower.ends_with(".internal")
}

fn is_loopback_hostname(host: &str) -> bool {
    let bare = strip_ipv6_brackets(host);
    bare.eq_ignore_ascii_case("localhost")
        || bare.parse::<IpAddr>().is_ok_and(is_loopback_ip)
}

fn parse_clean_http_url(raw: &str) -> Result<Url, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("URL cannot be empty.".into());
    }
    if trimmed.contains('\\') {
        return Err("Backslashes are not permitted in URLs.".into());
    }
    if trimmed.chars().any(|c| c.is_control()) {
        return Err("Control characters are not permitted in URLs.".into());
    }
    let parsed = Url::parse(trimmed).map_err(|e| format!("Invalid URL: {e}"))?;
    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err("Embedded credentials are not permitted in URLs.".into());
    }
    let host = parsed
        .host_str()
        .filter(|h| !h.is_empty())
        .ok_or_else(|| "URL must include a valid host.".to_string())?;
    let host_lower = strip_ipv6_brackets(host).to_lowercase();
    if is_metadata_hostname(&host_lower) {
        return Err("Metadata hostnames are not permitted.".into());
    }
    if let Ok(ip) = host_lower.parse::<IpAddr>() {
        let is_link_local = match ip {
            IpAddr::V4(v4) => v4.is_link_local() || v4.is_unspecified(),
            IpAddr::V6(v6) => {
                is_unicast_link_local_v6(v6)
                    || v6.is_unspecified()
                    || v6.to_ipv4_mapped().is_some_and(|v4| v4.is_link_local() || v4.is_unspecified())
            }
        };
        if is_link_local {
            return Err("Link-local or unspecified IP addresses are not permitted.".into());
        }
    }
    Ok(parsed)
}

/// Validates AI / translation server URLs:
/// - `https://` allowed for non-metadata public or LAN hosts.
/// - `http://` allowed ONLY for loopback (`localhost`, `127.0.0.1`, `[::1]`).
/// - Rejects parser-confusion tricks (`?@localhost`, `\@localhost`, embedded credentials),
///   non-HTTP(S) schemes (`file://`, `smb://`), and cloud metadata/link-local IPs.
pub fn validate_server_url(raw: &str) -> Result<Url, String> {
    let parsed = parse_clean_http_url(raw)?;
    let host = parsed.host_str().unwrap_or("");
    match parsed.scheme() {
        "https" => Ok(parsed),
        "http" if is_loopback_hostname(host) => Ok(parsed),
        "http" => Err("Remote servers must use HTTPS (plain HTTP is only allowed for localhost).".into()),
        other => Err(format!("Unsupported URL scheme: {other}")),
    }
}

pub fn is_allowed_server_url(raw: &str) -> bool {
    validate_server_url(raw).is_ok()
}

/// Validates extension `jsonAPI` endpoints:
/// - Requires `https://` only (no `http://`, `file://`, loopback, or private/link-local SSRF).
pub fn validate_extension_api_url(raw: &str) -> Result<Url, String> {
    let parsed = parse_clean_http_url(raw)?;
    if parsed.scheme() != "https" {
        return Err("Extension API endpoints must use HTTPS.".into());
    }
    let host = parsed.host_str().unwrap_or("");
    if is_loopback_hostname(host) {
        return Err("Extension API endpoints cannot target loopback hosts.".into());
    }
    let bare = strip_ipv6_brackets(host);
    if let Ok(ip) = bare.parse::<IpAddr>() {
        if is_private_or_metadata_ip(ip) {
            return Err("Extension API endpoints cannot target private or link-local IP ranges.".into());
        }
    }
    Ok(parsed)
}

pub fn is_allowed_extension_api_url(raw: &str) -> bool {
    validate_extension_api_url(raw).is_ok()
}

pub fn is_loopback_url(raw: &str) -> bool {
    parse_clean_http_url(raw)
        .ok()
        .and_then(|u| u.host_str().map(is_loopback_hostname))
        .unwrap_or(false)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn server_url_policy_accepts_https_and_loopback_only() {
        for allowed in [
            "https://api.example.com/v1",
            "http://localhost:11434/v1",
            "http://127.0.0.1:5000",
            "http://[::1]:11434/v1",
        ] {
            assert!(is_allowed_server_url(allowed), "expected allowed: {allowed}");
        }

        for rejected in [
            "",
            "http://evil.example?@localhost",
            "http://evil.example\\@localhost",
            "http://127.0.0.1@evil.example/v1",
            "http://evil.example/v1",
            "file:///etc/hosts",
            "smb://127.0.0.1/share",
            "http://169.254.169.254/latest/meta-data/",
            "https://169.254.169.254/latest/meta-data/",
            "http://localhost.evil.com/v1",
        ] {
            assert!(!is_allowed_server_url(rejected), "expected rejected: {rejected}");
        }
    }

    #[test]
    fn extension_api_url_requires_https_and_blocks_ssrf() {
        assert!(is_allowed_extension_api_url("https://api.dictionaryapi.dev/api/v2/entries/en/hello"));
        for rejected in [
            "http://api.example.com/lookup",
            "http://127.0.0.1:11434/api/tags",
            "https://127.0.0.1:8443/secret",
            "https://localhost/secret",
            "https://[::1]/secret",
            "https://169.254.169.254/latest/meta-data/",
            "https://10.0.0.1/internal",
            "https://192.168.1.1/admin",
            "file:///etc/hosts",
        ] {
            assert!(!is_allowed_extension_api_url(rejected), "expected rejected ext URL: {rejected}");
        }
    }
}
