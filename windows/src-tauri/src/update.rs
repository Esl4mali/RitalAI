use serde::{Deserialize, Serialize};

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

pub async fn check_github_updates(current_version: &str) -> Result<UpdateCheckResult, String> {
    let url = "https://api.github.com/repos/Esl4mali/RitalAI/releases/latest";
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(12))
        .build()
        .map_err(|e| e.to_string())?;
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
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(120))
        .build()
        .map_err(|e| e.to_string())?;
    let resp = client
        .get(url)
        .header("User-Agent", "RitalAI-Windows")
        .send()
        .await
        .map_err(|e| e.to_string())?;
    if !resp.status().is_success() {
        return Err(format!("Download failed (HTTP {})", resp.status().as_u16()));
    }
    let bytes = resp.bytes().await.map_err(|e| e.to_string())?;
    if bytes.is_empty() {
        return Err("Downloaded update file is empty.".into());
    }

    let target = std::env::temp_dir().join("RitalAI-Update-Setup.exe");
    std::fs::write(&target, &bytes).map_err(|e| e.to_string())?;

    #[cfg(target_os = "windows")]
    {
        std::process::Command::new(&target)
            .spawn()
            .map_err(|e| e.to_string())?;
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
}
