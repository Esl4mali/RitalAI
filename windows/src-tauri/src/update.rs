use base64::{engine::general_purpose::STANDARD, Engine};
use ed25519_dalek::{Signature, VerifyingKey};
use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::OnceLock;

/// Pinned raw 32-byte Ed25519 public key (matches `scripts/sign_release.mjs` & macOS `UpdateService`).
pub const PINNED_ED25519_PUBLIC_KEY_B64: &str = "/9Wgu0YVr+XQe81uDoHt8ou9AOfqbg0o6P30kTMNb4k=";

/// Upper bound for a downloaded installer (200 MB).
pub const MAX_UPDATE_BYTES: usize = 200 * 1024 * 1024;
/// Minimum viable installer size (100 KB).
pub const MIN_UPDATE_BYTES: usize = 100 * 1024;
/// Maximum allowed detached `.sig` asset size (4 KB).
pub const MAX_SIG_BYTES: usize = 4096;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateCheckResult {
    pub has_update: bool,
    pub current_version: String,
    pub latest_version: String,
    pub title: String,
    pub notes: String,
    pub html_url: String,
    pub download_url: Option<String>,
}

pub fn parse_semver(raw: &str) -> Vec<u32> {
    let trimmed = raw
        .trim()
        .trim_start_matches('v')
        .trim_start_matches('V');
    let core = trimmed
        .split('-')
        .next()
        .unwrap_or(trimmed)
        .split('+')
        .next()
        .unwrap_or(trimmed);
    let parts: Vec<u32> = core
        .split('.')
        .map(|s| s.parse::<u32>().unwrap_or(0))
        .collect();
    if parts.is_empty() {
        vec![0]
    } else {
        parts
    }
}

pub fn is_newer_version(candidate: &str, current: &str) -> bool {
    let a = parse_semver(candidate);
    let b = parse_semver(current);
    let len = a.len().max(b.len());
    for i in 0..len {
        let av = *a.get(i).unwrap_or(&0);
        let bv = *b.get(i).unwrap_or(&0);
        if av != bv {
            return av > bv;
        }
    }
    false
}

fn api_client() -> Result<&'static reqwest::Client, String> {
    static CLIENT: OnceLock<Result<reqwest::Client, String>> = OnceLock::new();
    CLIENT
        .get_or_init(|| {
            reqwest::Client::builder()
                .redirect(reqwest::redirect::Policy::none())
                .timeout(std::time::Duration::from_secs(20))
                .build()
                .map_err(|e| e.to_string())
        })
        .as_ref()
        .map_err(|e| e.clone())
}

fn update_client() -> Result<&'static reqwest::Client, String> {
    static CLIENT: OnceLock<Result<reqwest::Client, String>> = OnceLock::new();
    CLIENT
        .get_or_init(|| {
            let policy = reqwest::redirect::Policy::custom(|attempt| {
                if attempt.previous().len() > 5 {
                    return attempt.error("Too many redirects while downloading update");
                }
                if is_allowed_download_host(attempt.url().as_str()) {
                    attempt.follow()
                } else {
                    attempt.error("Update redirect pointed to an untrusted host")
                }
            });
            reqwest::Client::builder()
                .redirect(policy)
                .connect_timeout(std::time::Duration::from_secs(15))
                .timeout(std::time::Duration::from_secs(120))
                .build()
                .map_err(|e| e.to_string())
        })
        .as_ref()
        .map_err(|e| e.clone())
}

fn parse_release_download_url(raw: &str) -> Option<reqwest::Url> {
    let trimmed = raw.trim();
    if trimmed.contains('\\') || trimmed.chars().any(|c| c.is_control()) {
        return None;
    }
    let url = reqwest::Url::parse(trimmed).ok()?;
    if url.scheme() != "https" || !url.username().is_empty() || url.password().is_some() {
        return None;
    }
    let host = url.host_str()?.to_lowercase();
    if host != "github.com" {
        return None;
    }
    let path_lower = url.path().to_lowercase();
    if !path_lower.starts_with("/esl4mali/ritalai/releases/download/") {
        return None;
    }
    if url.path_segments()?.any(|seg| seg == ".." || seg == ".") {
        return None;
    }
    Some(url)
}

/// Installer links must point at this repository's own release downloads.
pub fn is_allowed_update_url(url: &str) -> bool {
    let Some(parsed) = parse_release_download_url(url) else {
        return false;
    };
    let path_lower = parsed.path().to_lowercase();
    path_lower.ends_with(".exe") || path_lower.ends_with(".msi")
}

/// Detached signature links must point at this repository's own release downloads and end with `.sig`.
pub fn is_allowed_sig_url(url: &str) -> bool {
    let Some(parsed) = parse_release_download_url(url) else {
        return false;
    };
    parsed.path().to_lowercase().ends_with(".sig")
}

/// GitHub redirects downloads to its asset storage. Those paths carry an id, not a file name.
pub fn is_allowed_download_host(url: &str) -> bool {
    if parse_release_download_url(url).is_some() {
        return true;
    }
    let Ok(parsed) = reqwest::Url::parse(url.trim()) else {
        return false;
    };
    if parsed.scheme() != "https" || !parsed.username().is_empty() || parsed.password().is_some() {
        return false;
    }
    matches!(
        parsed.host_str().map(|h| h.to_lowercase()).as_deref(),
        Some("release-assets.githubusercontent.com") | Some("objects.githubusercontent.com")
    )
}

/// SHA-256 GitHub publishes for the asset behind `url`, as lowercase hex.
pub fn expected_sha256(release: &serde_json::Value, url: &str) -> Option<String> {
    release["assets"]
        .as_array()?
        .iter()
        .find(|a| a["browser_download_url"].as_str() == Some(url))
        .and_then(|a| a["digest"].as_str())
        .and_then(|d| d.strip_prefix("sha256:"))
        .filter(|h| h.len() == 64 && h.chars().all(|c| c.is_ascii_hexdigit()))
        .map(|h| h.to_lowercase())
}

/// Discovers `<installer_filename>.sig` in `release["assets"]` and validates its URL.
/// - Returns `Ok(None)` ONLY when no matching `.sig` asset exists in the release.
/// - Returns `Err(...)` when a matching `.sig` asset exists but has a missing or untrusted URL
///   (strict abort; never silently falls back to SHA-256-only).
pub fn expected_sig_url(release: &serde_json::Value, installer_url: &str) -> Result<Option<String>, String> {
    let Some(assets) = release["assets"].as_array() else {
        return Ok(None);
    };
    let installer_asset = assets
        .iter()
        .find(|a| a["browser_download_url"].as_str() == Some(installer_url));
    let Some(installer_name) = installer_asset
        .and_then(|a| a["name"].as_str())
        .or_else(|| installer_url.split('?').next().and_then(|p| p.rsplit('/').next()))
    else {
        return Ok(None);
    };
    let sig_name = format!("{installer_name}.sig");
    let Some(sig_asset) = assets
        .iter()
        .find(|a| a["name"].as_str() == Some(sig_name.as_str()))
    else {
        return Ok(None);
    };
    let sig_url = sig_asset["browser_download_url"]
        .as_str()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "Release signature asset is missing a download URL.".to_string())?;
    if !is_allowed_sig_url(sig_url) {
        return Err("Release signature asset points to an untrusted URL.".into());
    }
    Ok(Some(sig_url.to_string()))
}

/// Verifies a base64-encoded 64-byte Ed25519 signature over the 32-byte raw SHA-256 digest
/// using the pinned public key.
pub fn verify_ed25519_digest(digest_bytes: &[u8; 32], sig_b64: &str) -> Result<(), String> {
    let pk_vec = STANDARD
        .decode(PINNED_ED25519_PUBLIC_KEY_B64)
        .map_err(|e| format!("Invalid pinned Ed25519 public key: {e}"))?;
    let pk_arr: [u8; 32] = pk_vec
        .try_into()
        .map_err(|_| "Pinned Ed25519 public key must be 32 bytes".to_string())?;
    let verifying_key = VerifyingKey::from_bytes(&pk_arr)
        .map_err(|e| format!("Invalid Ed25519 public key: {e}"))?;

    let sig_vec = STANDARD
        .decode(sig_b64.trim())
        .map_err(|e| format!("Invalid Ed25519 signature encoding: {e}"))?;
    let sig_arr: [u8; 64] = sig_vec
        .try_into()
        .map_err(|_| "Ed25519 signature must be 64 bytes".to_string())?;
    let signature = Signature::from_bytes(&sig_arr);
    verifying_key
        .verify_strict(digest_bytes, &signature)
        .map_err(|e| format!("Ed25519 signature verification failed: {e}"))
}

fn to_hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn private_updates_dir() -> Result<PathBuf, String> {
    #[cfg(target_os = "windows")]
    let base = std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    #[cfg(not(target_os = "windows"))]
    let base = std::env::temp_dir();
    let dir = base.join(crate::app_ids::identifier()).join("updates");
    std::fs::create_dir_all(&dir).map_err(|e| format!("Failed to create private updates dir: {e}"))?;
    Ok(dir)
}

fn cleanup_stale_updates(dir: &Path) {
    if let Ok(entries) = std::fs::read_dir(dir) {
        for entry in entries.flatten() {
            let path = entry.path();
            if path.is_file() {
                let _ = std::fs::remove_file(path);
            }
        }
    }
}

async fn fetch_latest_release() -> Result<serde_json::Value, String> {
    let resp = api_client()?
        .get("https://api.github.com/repos/Esl4mali/RitalAI/releases/latest")
        .header("Accept", "application/vnd.github+json")
        .header("User-Agent", "RitalAI-Windows")
        .send()
        .await
        .map_err(|e| e.to_string())?;
    if !resp.status().is_success() {
        return Err(format!("GitHub HTTP {}", resp.status().as_u16()));
    }
    resp.json().await.map_err(|e| e.to_string())
}

async fn fetch_signature_b64(sig_url: &str) -> Result<String, String> {
    if !is_allowed_sig_url(sig_url) {
        return Err("Refusing to download update signature from untrusted URL.".into());
    }
    let resp = update_client()?
        .get(sig_url)
        .timeout(std::time::Duration::from_secs(15))
        .header("User-Agent", "RitalAI-Windows")
        .send()
        .await
        .map_err(|e| format!("Signature download failed: {e}"))?;
    if !resp.status().is_success() {
        return Err(format!("Signature download failed (HTTP {})", resp.status().as_u16()));
    }
    if !is_allowed_download_host(resp.url().as_str()) {
        return Err("Signature redirect pointed to an untrusted URL.".into());
    }
    if let Some(len) = resp.content_length() {
        if len as usize > MAX_SIG_BYTES {
            return Err("Signature file exceeds 4 KB limit.".into());
        }
    }
    let mut buf = Vec::with_capacity(256);
    let mut stream = resp.bytes_stream();
    while let Some(chunk_res) = stream.next().await {
        let chunk = chunk_res.map_err(|e| format!("Signature read error: {e}"))?;
        if buf.len() + chunk.len() > MAX_SIG_BYTES {
            return Err("Signature file exceeds 4 KB limit.".into());
        }
        buf.extend_from_slice(&chunk);
    }
    String::from_utf8(buf).map_err(|_| "Signature file is not valid UTF-8.".into())
}

pub async fn check_github_updates(current_version: &str) -> Result<UpdateCheckResult, String> {
    // A test build must never install a release over the real app.
    if crate::app_ids::is_test_build() {
        return Err("Updates are turned off in the test build".into());
    }
    let json = fetch_latest_release().await?;
    let tag = json
        .get("tag_name")
        .and_then(|v| v.as_str())
        .ok_or("Missing tag_name")?;
    let latest = tag.trim_start_matches('v').trim_start_matches('V').to_string();
    let title = json
        .get("name")
        .and_then(|v| v.as_str())
        .unwrap_or(tag)
        .to_string();
    let notes = json
        .get("body")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let raw_html_url = json
        .get("html_url")
        .and_then(|v| v.as_str())
        .unwrap_or("https://github.com/Esl4mali/RitalAI/releases/latest");
    let html_url = if reqwest::Url::parse(raw_html_url)
        .is_ok_and(|u| u.scheme() == "https" && u.host_str().is_some_and(|h| h.eq_ignore_ascii_case("github.com")))
    {
        raw_html_url.to_string()
    } else {
        "https://github.com/Esl4mali/RitalAI/releases/latest".to_string()
    };

    let mut download_url: Option<String> = None;
    if let Some(assets) = json.get("assets").and_then(|v| v.as_array()) {
        for asset in assets {
            if let (Some(name), Some(dl)) = (
                asset.get("name").and_then(|v| v.as_str()),
                asset.get("browser_download_url").and_then(|v| v.as_str()),
            ) {
                if (name.ends_with("-setup.exe") || name.ends_with(".exe")) && is_allowed_update_url(dl) {
                    download_url = Some(dl.to_string());
                    break;
                }
            }
        }
        // Fall back to the MSI installer if a release only shipped MSI packages.
        if download_url.is_none() {
            for asset in assets {
                if let (Some(name), Some(dl)) = (
                    asset.get("name").and_then(|v| v.as_str()),
                    asset.get("browser_download_url").and_then(|v| v.as_str()),
                ) {
                    if name.ends_with(".msi") && is_allowed_update_url(dl) {
                        download_url = Some(dl.to_string());
                        break;
                    }
                }
            }
        }
    }

    Ok(UpdateCheckResult {
        has_update: is_newer_version(&latest, current_version),
        current_version: current_version.to_string(),
        latest_version: latest,
        title,
        notes,
        html_url,
        download_url,
    })
}

fn open_read_locked(path: &Path) -> Result<std::fs::File, String> {
    let mut opts = std::fs::OpenOptions::new();
    opts.read(true);
    #[cfg(target_os = "windows")]
    {
        use std::os::windows::fs::OpenOptionsExt;
        // FILE_SHARE_READ (1): prevents any other process from modifying or deleting the installer
        // between verification and launch while allowing the OS loader / msiexec to read it.
        opts.share_mode(1);
    }
    opts.open(path).map_err(|e| format!("Failed to lock update installer: {e}"))
}

fn hash_locked_file(file: &mut std::fs::File) -> Result<([u8; 32], usize), String> {
    let mut hasher = Sha256::new();
    let mut total = 0usize;
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buf).map_err(|e| e.to_string())?;
        if n == 0 {
            break;
        }
        total += n;
        if total > MAX_UPDATE_BYTES {
            return Err("Update file exceeded the maximum allowed size.".into());
        }
        hasher.update(&buf[..n]);
    }
    let digest: [u8; 32] = hasher.finalize().into();
    Ok((digest, total))
}

#[cfg(target_os = "windows")]
fn system_msiexec_path() -> PathBuf {
    let sys_root = std::env::var_os("SystemRoot")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(r"C:\Windows"));
    sys_root.join("System32").join("msiexec.exe")
}

pub async fn download_and_launch_update(url: &str) -> Result<(), String> {
    // A test build must never install a release over the real app.
    if crate::app_ids::is_test_build() {
        return Err("Updates are turned off in the test build".into());
    }
    if !is_allowed_update_url(url) {
        return Err("Refusing to download update from untrusted URL.".into());
    }
    // Checksum and optional detached .sig URL come from the GitHub API, never from the caller.
    let release = fetch_latest_release().await?;
    let expected = expected_sha256(&release, url)
        .ok_or("No checksum was published for this update. Download it from the release page instead.")?;
    let sig_b64 = match expected_sig_url(&release, url)? {
        Some(sig_url) => Some(fetch_signature_b64(&sig_url).await?),
        None => None,
    };

    let client = update_client()?;
    let resp = client
        .get(url)
        .header("User-Agent", "RitalAI-Windows")
        .send()
        .await
        .map_err(|e| e.to_string())?;
    if !resp.status().is_success() {
        return Err(format!("Download failed (HTTP {})", resp.status().as_u16()));
    }
    if !is_allowed_download_host(resp.url().as_str()) {
        return Err("Update redirect pointed to an untrusted URL.".into());
    }
    if let Some(len) = resp.content_length() {
        if len as usize > MAX_UPDATE_BYTES {
            return Err("Update file is unexpectedly large.".into());
        }
    }

    let ext = if url.split('?').next().unwrap_or(url).to_lowercase().ends_with(".msi") {
        "msi"
    } else {
        "exe"
    };
    let updates_dir = tokio::task::spawn_blocking(private_updates_dir)
        .await
        .map_err(|e| e.to_string())??;
    let cleanup_dir = updates_dir.clone();
    let _ = tokio::task::spawn_blocking(move || cleanup_stale_updates(&cleanup_dir)).await;

    let target = updates_dir.join(format!("RitalAI-Update-{}.{}", uuid::Uuid::new_v4(), ext));
    let target_for_write = target.clone();
    let mut file = tokio::task::spawn_blocking(move || std::fs::File::create(&target_for_write))
        .await
        .map_err(|e| e.to_string())?
        .map_err(|e| e.to_string())?;

    let mut total_bytes: usize = 0;
    let mut stream = resp.bytes_stream();
    while let Some(chunk_res) = stream.next().await {
        let chunk = chunk_res.map_err(|e| e.to_string())?;
        total_bytes += chunk.len();
        if total_bytes > MAX_UPDATE_BYTES {
            let cleanup_path = target.clone();
            let _ = tokio::task::spawn_blocking(move || {
                drop(file);
                let _ = std::fs::remove_file(&cleanup_path);
            })
            .await;
            return Err("Update file exceeded the maximum allowed size.".into());
        }
        file = tokio::task::spawn_blocking(move || -> Result<std::fs::File, String> {
            file.write_all(&chunk).map_err(|e| e.to_string())?;
            Ok(file)
        })
        .await
        .map_err(|e| e.to_string())??;
    }
    tokio::task::spawn_blocking(move || file.sync_all())
        .await
        .map_err(|e| e.to_string())?
        .map_err(|e| e.to_string())?;

    // Re-open with FILE_SHARE_READ lock and verify SHA-256 + Ed25519 directly from the locked handle
    // so the file cannot be swapped between verification and execution.
    let verify_target = target.clone();
    let expected_clone = expected.clone();
    let sig_clone = sig_b64.clone();
    let locked_file = tokio::task::spawn_blocking(move || -> Result<std::fs::File, String> {
        let mut locked = open_read_locked(&verify_target)?;
        let (digest, verified_len) = hash_locked_file(&mut locked)?;
        if verified_len < MIN_UPDATE_BYTES {
            return Err("Downloaded update file is incomplete or invalid.".into());
        }
        if to_hex(&digest) != expected_clone {
            return Err("The downloaded update does not match its published checksum.".into());
        }
        if let Some(ref sig) = sig_clone {
            verify_ed25519_digest(&digest, sig)?;
        }
        Ok(locked)
    })
    .await
    .map_err(|e| e.to_string())?;

    let locked_file = match locked_file {
        Ok(f) => f,
        Err(err) => {
            let _ = std::fs::remove_file(&target);
            return Err(err);
        }
    };

    #[cfg(target_os = "windows")]
    {
        let child = if ext == "msi" {
            let msiexec = system_msiexec_path();
            if !msiexec.is_file() {
                drop(locked_file);
                let _ = std::fs::remove_file(&target);
                return Err("System msiexec.exe was not found.".into());
            }
            std::process::Command::new(msiexec)
                .args(["/i", &target.to_string_lossy()])
                .spawn()
                .map_err(|e| e.to_string())?
        } else {
            std::process::Command::new(&target)
                .spawn()
                .map_err(|e| e.to_string())?
        };
        std::thread::spawn(move || {
            let mut child = child;
            let _ = child.wait();
            drop(locked_file);
        });
    }
    #[cfg(not(target_os = "windows"))]
    {
        drop(locked_file);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compares_semver_properly() {
        assert!(is_newer_version("1.0.1", "1.0.0"));
        assert!(is_newer_version("v1.1.0", "1.0.9"));
        assert!(is_newer_version("2.0.0", "1.9.9"));
        assert!(!is_newer_version("1.0.0", "1.0.0"));
        assert!(!is_newer_version("1.0.0", "1.0.1"));
        assert!(!is_newer_version("1.0.1-beta.1", "1.0.1"));
    }

    #[test]
    fn validates_update_download_urls() {
        assert!(is_allowed_update_url("https://github.com/Esl4mali/RitalAI/releases/download/v1.1.0/RitalAI_1.1.0_x64-setup.exe"));
        assert!(!is_allowed_update_url("https://github.com/Esl4mali/RitalAI/releases/download/../../../evil/a.exe"));
        assert!(!is_allowed_update_url("http://github.com/Esl4mali/RitalAI/releases/download/v1.1.0/a.exe"));
        assert!(!is_allowed_update_url("https://evil.example.com/setup.exe"));
        assert!(!is_allowed_update_url("https://github.com/Esl4mali/RitalAI/releases/download/v1.1.0/readme.txt"));
        assert!(!is_allowed_update_url("https://user@github.com/Esl4mali/RitalAI/releases/download/v1.1.0/a.exe"));
    }

    #[test]
    fn accepts_github_asset_storage_only_as_a_redirect_target() {
        let cdn = "https://release-assets.githubusercontent.com/github-production-release-asset/1/fc8f?sp=r";
        assert!(is_allowed_download_host(cdn));
        assert!(!is_allowed_update_url(cdn));
        assert!(!is_allowed_download_host("https://release-assets.githubusercontent.com.evil.com/x.exe"));
        assert!(!is_allowed_download_host("http://release-assets.githubusercontent.com/x"));
    }

    #[test]
    fn discovers_sig_url_and_verifies_ed25519_digest() {
        let exe_url = "https://github.com/Esl4mali/RitalAI/releases/download/v1.3.0/RitalAI_1.3.0_x64-setup.exe";
        let sig_url = "https://github.com/Esl4mali/RitalAI/releases/download/v1.3.0/RitalAI_1.3.0_x64-setup.exe.sig";
        let release = serde_json::json!({ "assets": [
            { "name": "RitalAI_1.3.0_x64-setup.exe", "browser_download_url": exe_url, "digest": "sha256:0000000000000000000000000000000000000000000000000000000000000000" },
            { "name": "RitalAI_1.3.0_x64-setup.exe.sig", "browser_download_url": sig_url },
        ]});
        let sig = expected_sig_url(&release, exe_url).unwrap();
        assert_eq!(sig.as_deref(), Some(sig_url));

        // No .sig asset -> Ok(None) (pre-rollout SHA-256-only fallback allowed)
        let no_sig_release = serde_json::json!({ "assets": [
            { "name": "RitalAI_1.3.0_x64-setup.exe", "browser_download_url": exe_url, "digest": "sha256:0000000000000000000000000000000000000000000000000000000000000000" },
        ]});
        assert_eq!(expected_sig_url(&no_sig_release, exe_url), Ok(None));

        // Present .sig asset with untrusted or missing URL -> Err(...) strict abort
        let untrusted_sig_release = serde_json::json!({ "assets": [
            { "name": "RitalAI_1.3.0_x64-setup.exe", "browser_download_url": exe_url },
            { "name": "RitalAI_1.3.0_x64-setup.exe.sig", "browser_download_url": "https://evil.example.com/RitalAI_1.3.0_x64-setup.exe.sig" },
        ]});
        assert!(expected_sig_url(&untrusted_sig_release, exe_url).is_err());

        let missing_url_sig_release = serde_json::json!({ "assets": [
            { "name": "RitalAI_1.3.0_x64-setup.exe", "browser_download_url": exe_url },
            { "name": "RitalAI_1.3.0_x64-setup.exe.sig", "browser_download_url": null },
        ]});
        assert!(expected_sig_url(&missing_url_sig_release, exe_url).is_err());
        let zero_digest = [0u8; 32];
        assert!(verify_ed25519_digest(&zero_digest, "invalid-b64").is_err());
        // Valid 64-byte zeroed sig must still fail cryptographic verification against pinned key
        let bad_sig = STANDARD.encode([0u8; 64]);
        assert!(verify_ed25519_digest(&zero_digest, &bad_sig).is_err());
        // Real Ed25519 signature vector generated by scripts/sign_release.mjs over [0x42; 32]
        let valid_sig = "BXu61l/6R+4b/HjTFNGZEoIw3xECUF4Y0QHrJ7jz/xJ0pN1NkibVf8frUKI/Z3LuDIoeT/BxTRVS/rl68t70Dg==";
        assert!(verify_ed25519_digest(&[0x42u8; 32], valid_sig).is_ok());
        assert!(verify_ed25519_digest(&[0x43u8; 32], valid_sig).is_err());
    }

    #[test]
    fn reads_the_checksum_of_the_matching_asset() {
        let hash = "AB".repeat(32);
        let release = serde_json::json!({ "assets": [
            { "browser_download_url": "u1", "digest": "sha256:zz" },
            { "browser_download_url": "u2", "digest": format!("sha256:{hash}") },
            { "browser_download_url": "u3", "digest": null },
        ]});
        assert_eq!(expected_sha256(&release, "u2"), Some(hash.to_lowercase()));
        assert_eq!(expected_sha256(&release, "u1"), None);
        assert_eq!(expected_sha256(&release, "u3"), None);
        assert_eq!(expected_sha256(&release, "other"), None);
        assert_eq!(to_hex(&Sha256::digest(b"abc"))[..8], *"ba7816bf");
    }
}
