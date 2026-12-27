//! OpenRouter sign-in with PKCE (S256) and a loopback listener. No Tauri or Win32 dependencies.
//! Codes, verifiers and keys must never be logged or put into error text.

use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use sha2::{Digest, Sha256};
use std::io::{ErrorKind, Read, Write};
use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

const AUTH_URL: &str = "https://openrouter.ai/auth";
pub const EXCHANGE_URL: &str = "https://openrouter.ai/api/v1/auth/keys";
pub const SIGN_IN_TIMEOUT: Duration = Duration::from_secs(5 * 60);

pub fn random_token() -> Result<String, String> {
    let mut bytes = [0u8; 48];
    getrandom::fill(&mut bytes).map_err(|e| e.to_string())?;
    Ok(URL_SAFE_NO_PAD.encode(bytes))
}

pub fn challenge(verifier: &str) -> String {
    URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()))
}

/// With `callback` = (port, state) the browser returns to the app; without it the site shows a code.
pub fn authorize_url(verifier: &str, callback: Option<(u16, &str)>) -> String {
    let mut url = format!(
        "{AUTH_URL}?code_challenge={}&code_challenge_method=S256&key_label=RitalAI",
        challenge(verifier)
    );
    if let Some((port, state)) = callback {
        let cb = format!("http://localhost:{port}/callback");
        url.push_str(&format!(
            "&callback_url={}&state={state}",
            urlencoding::encode(&cb)
        ));
    }
    url
}

#[derive(Debug, PartialEq)]
pub enum Callback {
    Code(String),
    Denied,
    /// Not our callback, or the state does not match: answer with an error and keep waiting.
    Reject,
}

pub fn parse_callback(request_line: &str, expected_state: &str) -> Callback {
    let mut parts = request_line.split_whitespace();
    let (Some("GET"), Some(target)) = (parts.next(), parts.next()) else {
        return Callback::Reject;
    };
    let Some(query) = target.strip_prefix("/callback?") else {
        return Callback::Reject;
    };
    let get = |name: &str| {
        query.split('&').find_map(|pair| {
            let (k, v) = pair.split_once('=')?;
            (k == name).then(|| {
                urlencoding::decode(v)
                    .map(|s| s.into_owned())
                    .unwrap_or_default()
            })
        })
    };
    if get("state").as_deref() != Some(expected_state) {
        return Callback::Reject;
    }
    match get("code").filter(|c| !c.is_empty()) {
        Some(code) => Callback::Code(code),
        None => Callback::Denied,
    }
}

pub struct Loopback {
    listener: TcpListener,
    pub port: u16,
}

impl Loopback {
    pub fn bind() -> Result<Self, String> {
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).map_err(|e| e.to_string())?;
        listener.set_nonblocking(true).map_err(|e| e.to_string())?;
        let port = listener.local_addr().map_err(|e| e.to_string())?.port();
        Ok(Self { listener, port })
    }

    /// Blocks until the matching callback arrives. None = denied, cancelled or timed out.
    pub fn wait_for_code(
        self,
        state: &str,
        cancel: &AtomicBool,
        limit: Duration,
    ) -> Option<String> {
        let deadline = Instant::now() + limit;
        while Instant::now() < deadline && !cancel.load(Ordering::Relaxed) {
            match self.listener.accept() {
                Ok((stream, _)) => match serve(stream, state, cancel) {
                    Callback::Code(code) => return Some(code),
                    Callback::Denied => return None,
                    Callback::Reject => {}
                },
                Err(e) if e.kind() == ErrorKind::WouldBlock => {
                    std::thread::sleep(Duration::from_millis(50));
                }
                Err(_) => std::thread::sleep(Duration::from_millis(120)),
            }
        }
        None
    }
}

fn serve(mut stream: TcpStream, state: &str, cancel: &AtomicBool) -> Callback {
    let _ = stream.set_nonblocking(false);
    let _ = stream.set_write_timeout(Some(Duration::from_secs(2)));
    let read_deadline = Instant::now() + Duration::from_secs(2);
    let mut buf = Vec::with_capacity(2048);
    let mut chunk = [0u8; 1024];
    while buf.len() < 16 * 1024 && !buf.windows(4).any(|w| w == b"\r\n\r\n") {
        if cancel.load(Ordering::Relaxed) {
            return Callback::Reject;
        }
        let Some(remaining) = read_deadline.checked_duration_since(Instant::now()) else {
            break;
        };
        let _ = stream.set_read_timeout(Some(remaining.min(Duration::from_millis(250))));
        match stream.read(&mut chunk) {
            Ok(0) => break,
            Ok(n) => buf.extend_from_slice(&chunk[..n]),
            Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {
                if Instant::now() >= read_deadline {
                    break;
                }
            }
            Err(_) => break,
        }
    }
    let head = String::from_utf8_lossy(&buf);
    let result = parse_callback(head.lines().next().unwrap_or(""), state);
    let (status, text) = match result {
        Callback::Code(_) => (
            "200 OK",
            "تم استلام الموافقة. يمكنك إغلاق هذه الصفحة والعودة إلى RitalAI.<br>Approved. You can close this page and return to RitalAI.",
        ),
        Callback::Denied => ("200 OK", "لم يكتمل تسجيل الدخول.<br>Sign-in was not completed."),
        Callback::Reject => ("400 Bad Request", "Invalid request."),
    };
    let html = format!(
        "<!doctype html><meta charset=\"utf-8\"><title>RitalAI</title><body style=\"font:18px system-ui;text-align:center;padding:15vh 20px;background:#0b0f19;color:#f5f7fb\">{text}</body>"
    );
    let _ = write!(
        stream,
        "HTTP/1.1 {status}\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n{html}",
        html.len()
    );
    let _ = stream.flush();
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn challenge_matches_rfc7636_vector() {
        assert_eq!(
            challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
            "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        );
        let (a, b) = (random_token().unwrap(), random_token().unwrap());
        assert!(a.len() >= 43 && a != b);
        assert!(a
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_'));
    }

    #[test]
    fn urls_carry_callback_only_in_loopback_mode() {
        let url = authorize_url("v", Some((51423, "st")));
        assert!(url.contains("callback_url=http%3A%2F%2Flocalhost%3A51423%2Fcallback&state=st"));
        let manual = authorize_url("v", None);
        assert!(!manual.contains("callback_url") && !manual.contains("state="));
        assert!(manual.contains("code_challenge_method=S256"));
    }

    #[test]
    fn callback_requires_matching_state() {
        let parse = |line| parse_callback(line, "s");
        assert_eq!(
            parse("GET /callback?code=a%2Bb&state=s HTTP/1.1"),
            Callback::Code("a+b".into())
        );
        assert_eq!(
            parse("GET /callback?code=a&state=other HTTP/1.1"),
            Callback::Reject
        );
        assert_eq!(parse("GET /callback?code=a HTTP/1.1"), Callback::Reject);
        assert_eq!(parse("GET /favicon.ico HTTP/1.1"), Callback::Reject);
        assert_eq!(
            parse("POST /callback?code=a&state=s HTTP/1.1"),
            Callback::Reject
        );
        assert_eq!(
            parse("GET /callback?error=denied&state=s HTTP/1.1"),
            Callback::Denied
        );
    }

    #[test]
    fn loopback_ignores_forged_state_then_accepts_the_real_one() {
        let lb = Loopback::bind().unwrap();
        let port = lb.port;
        let client = std::thread::spawn(move || {
            let mut replies = vec![];
            for q in ["code=evil&state=bad", "code=good&state=ok"] {
                let mut s = TcpStream::connect((Ipv4Addr::LOCALHOST, port)).unwrap();
                write!(s, "GET /callback?{q} HTTP/1.1\r\nHost: localhost\r\n\r\n").unwrap();
                let mut out = String::new();
                let _ = s.read_to_string(&mut out);
                replies.push(out);
            }
            replies
        });
        let code = lb.wait_for_code("ok", &AtomicBool::new(false), Duration::from_secs(10));
        assert_eq!(code.as_deref(), Some("good"));
        let replies = client.join().unwrap();
        assert!(replies[0].starts_with("HTTP/1.1 400"));
        assert!(replies[1].starts_with("HTTP/1.1 200") && !replies[1].contains("good"));
    }

    #[test]
    fn slow_client_hits_2s_total_deadline() {
        let lb = Loopback::bind().unwrap();
        let port = lb.port;
        let client = std::thread::spawn(move || {
            let mut s = TcpStream::connect((Ipv4Addr::LOCALHOST, port)).unwrap();
            for _ in 0..8 {
                if write!(s, "G").is_err() {
                    break;
                }
                std::thread::sleep(Duration::from_millis(500));
            }
        });
        let started = Instant::now();
        let code = lb.wait_for_code("s", &AtomicBool::new(false), Duration::from_millis(2400));
        let elapsed = started.elapsed();
        assert_eq!(code, None);
        assert!(elapsed < Duration::from_millis(3200), "slow client exceeded 2s serve deadline: {elapsed:?}");
        let _ = client.join();
    }

    #[test]
    fn cancel_stops_waiting() {
        let lb = Loopback::bind().unwrap();
        assert_eq!(
            lb.wait_for_code("s", &AtomicBool::new(true), Duration::from_secs(60)),
            None
        );
    }
}
