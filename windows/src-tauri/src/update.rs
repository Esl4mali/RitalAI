use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use std::io::Write;
use std::sync::OnceLock;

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

fn update_client() -> Result<&'static reqwest::Client, String> {
    static CLIENT: OnceLock<Result<reqwest::Client, String>> = OnceLock::new();
    CLIENT
        .get_or_init(|| {
            reqwest::Client::builder()
                .timeout(std::time::Duration::from_secs(120))
                .build()
                .map_err(|e| e.to_string())
        })
        .as_ref()
        .map_err(|e| e.clone())
}

pub fn is_allowed_update_url(url: &str) -> bool {
    let trimmed = url.trim();
    if !trimmed.starts_with("https://") {
        return false;
    }
    let without_scheme = &trimmed["https://".len()..];
    let lower = without_scheme.to_lowercase();
    let allowed_host = lower.starts_with("github.com/esl4mali/ritalai/releases/download/")
        || lower.starts_with("objects.githubusercontent.com/");
    if !allowed_host {
        return false;
    }
    let path_part = lower.split('?').next().unwrap_or(&lower);
    path_part.ends_with(".exe") || path_part.ends_with(".msi")
}

pub async fn check_github_updates(current_version: &str) -> Result<UpdateCheckResult, String> {
    let url = "https://api.github.com/repos/Esl4mali/RitalAI/releases/latest";
    let client = update_client()?;
    let resp = client
        .get(url)
        .header("Accept", "application/vnd.github+json")
        .header("User-Agent", "RitalAI-Windows")
        .send()
        .await
        .map_err(|e| e.to_string())?;
    if !resp.status().is_success() {
        return Err(format!("GitHub HTTP {}", resp.status().as_u16()));
    }
    let json: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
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
    let html_url = json
        .get("html_url")
        .and_then(|v| v.as_str())
        .unwrap_or("https://github.com/Esl4mali/RitalAI/releases/latest")
        .to_string();

    let mut download_url: Option<String> = None;
    if let Some(assets) = json.get("assets").and_then(|v| v.as_array()) {
        for asset in assets {
            if let (Some(name), Some(dl)) = (
                asset.get("name").and_then(|v| v.as_str()),
                asset.get("browser_download_url").and_then(|v| v.as_str()),
            ) {
                if name.ends_with("-setup.exe") || name.ends_with(".exe") {
                    download_url = Some(dl.to_string());
                    break;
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

pub async fn download_and_launch_update(url: &str) -> Result<(), String> {
    if !is_allowed_update_url(url) {
        return Err("Refusing to download update from untrusted URL.".into());
    }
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
    if !is_allowed_update_url(resp.url().as_str()) {
        return Err("Update redirect pointed to an untrusted URL.".into());
    }

    let ext = if url.split('?').next().unwrap_or(url).to_lowercase().ends_with(".msi") {
        "msi"
    } else {
        "exe"
    };
    let target = std::env::temp_dir().join(format!("RitalAI-Update-{}.{}", uuid::Uuid::new_v4(), ext));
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
        file = tokio::task::spawn_blocking(move || -> Result<std::fs::File, String> {
            file.write_all(&chunk).map_err(|e| e.to_string())?;
            Ok(file)
        })
        .await
        .map_err(|e| e.to_string())??;
    }
    let _ = tokio::task::spawn_blocking(move || file.flush()).await;

    if total_bytes < 100 * 1024 {
        let _ = std::fs::remove_file(&target);
        return Err("Downloaded update file is incomplete or invalid.".into());
    }

    #[cfg(target_os = "windows")]
    {
        if ext == "msi" {
            std::process::Command::new("msiexec")
                .args(["/i", &target.to_string_lossy()])
                .spawn()
                .map_err(|e| e.to_string())?;
        } else {
            std::process::Command::new(&target)
                .spawn()
                .map_err(|e| e.to_string())?;
        }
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
        assert!(is_allowed_update_url("https://objects.githubusercontent.com/github-production-release-asset/foo/setup.msi?sig=abc"));
        assert!(!is_allowed_update_url("http://github.com/Esl4mali/RitalAI/releases/download/v1.1.0/a.exe"));
        assert!(!is_allowed_update_url("https://evil.example.com/setup.exe"));
        assert!(!is_allowed_update_url("https://github.com/Esl4mali/RitalAI/releases/download/v1.1.0/readme.txt"));
    }
}
