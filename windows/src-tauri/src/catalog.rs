//! On-disk cache of the shared catalogue; parsing lives in `ritalai-core`.

pub use ritalai_core::catalog::*;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime};

pub struct CatalogStore {
    cache_path: PathBuf,
    /// Seconds since 1970 of the last download attempt, successful or not.
    attempt_path: PathBuf,
    last_attempt: Mutex<Option<SystemTime>>,
    current: Mutex<Arc<Catalog>>,
}

impl CatalogStore {
    pub fn new(config_dir: PathBuf) -> Self {
        let cache_path = config_dir.join("catalog.json");
        let attempt_path = config_dir.join("catalog.attempt");
        let last_attempt = std::fs::read_to_string(&attempt_path)
            .ok()
            .and_then(|raw| raw.trim().parse::<u64>().ok())
            .and_then(|secs| SystemTime::UNIX_EPOCH.checked_add(Duration::from_secs(secs)));
        let bundled = bundled();
        // After an app update the bundled copy can be newer than the cached download.
        let current = std::fs::read_to_string(&cache_path)
            .ok()
            .and_then(|raw| parse(&raw))
            .filter(|cached| cached.updated >= bundled.updated)
            .unwrap_or(bundled);
        Self {
            cache_path,
            attempt_path,
            last_attempt: Mutex::new(last_attempt),
            current: Mutex::new(Arc::new(current)),
        }
    }

    pub fn get(&self) -> Arc<Catalog> {
        self.current
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
    }

    /// True at most once per 24 h, also across launches: the attempt is recorded before the
    /// download starts, so failures do not cause retries either.
    pub fn begin_refresh(&self, now: SystemTime) -> bool {
        let mut last = self.last_attempt.lock().unwrap_or_else(|e| e.into_inner());
        // A time in the future means the clock was changed, so it says nothing.
        let recent = last
            .and_then(|t| now.duration_since(t).ok())
            .is_some_and(|age| age < REFRESH_INTERVAL);
        if recent {
            return false;
        }
        *last = Some(now);
        if let Ok(since_epoch) = now.duration_since(SystemTime::UNIX_EPOCH) {
            let tmp = self.attempt_path.with_extension(format!("{}.tmp", uuid::Uuid::new_v4()));
            if std::fs::write(&tmp, since_epoch.as_secs().to_string()).is_ok() {
                if std::fs::rename(&tmp, &self.attempt_path).is_err() {
                    let _ = std::fs::write(&self.attempt_path, since_epoch.as_secs().to_string());
                    let _ = std::fs::remove_file(&tmp);
                }
            }
        }
        true
    }

    /// Stores a downloaded catalogue. Returns true when the active catalogue changed.
    /// Never overwrites `catalog.json` on disk when rejecting an older or identical catalogue.
    pub fn accept_remote(&self, raw: &str) -> bool {
        let Some(next) = parse(raw) else {
            return false;
        };
        let mut cur = self.current.lock().unwrap_or_else(|e| e.into_inner());
        if next.updated < cur.updated || **cur == next {
            return false;
        }
        let tmp = self.cache_path.with_extension(format!("{}.tmp", uuid::Uuid::new_v4()));
        if std::fs::write(&tmp, raw).is_ok() {
            if std::fs::rename(&tmp, &self.cache_path).is_err() {
                let _ = std::fs::write(&self.cache_path, raw);
                let _ = std::fs::remove_file(&tmp);
            }
        }
        *cur = Arc::new(next);
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn store_keeps_last_good_copy_and_ignores_older_downloads() {
        let dir = std::env::temp_dir().join(format!("ritalai-cat-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let store = CatalogStore::new(dir.clone());
        assert!(!store.accept_remote("{}"));
        assert!(!store.accept_remote(&BUNDLED.replace(&bundled().updated, "2020-01-01")));
        assert_eq!(store.get().updated, bundled().updated);
        assert!(store.accept_remote(&BUNDLED.replace(&bundled().updated, "2099-01-01")));
        assert_eq!(CatalogStore::new(dir.clone()).get().updated, "2099-01-01");
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn reject_older_remote_does_not_overwrite_disk_cache() {
        let dir = std::env::temp_dir().join(format!("ritalai-cat-no-overwrite-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let store = CatalogStore::new(dir.clone());
        let newer = BUNDLED.replace(&bundled().updated, "2099-01-01");
        assert!(store.accept_remote(&newer));
        let older = BUNDLED.replace(&bundled().updated, "2020-01-01");
        assert!(!store.accept_remote(&older));
        let disk = std::fs::read_to_string(dir.join("catalog.json")).unwrap();
        assert!(disk.contains("2099-01-01"), "rejected older remote overwrote catalog.json on disk");
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn refresh_is_attempted_once_a_day_even_after_failures_and_restarts() {
        let dir = std::env::temp_dir().join(format!("ritalai-cat-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let now = SystemTime::UNIX_EPOCH + Duration::from_secs(1_800_000_000);
        assert!(CatalogStore::new(dir.clone()).begin_refresh(now));
        let restarted = CatalogStore::new(dir.clone());
        assert!(!restarted.begin_refresh(now + REFRESH_INTERVAL - Duration::from_secs(1)));
        assert!(restarted.begin_refresh(now + REFRESH_INTERVAL));
        assert!(
            restarted.begin_refresh(now),
            "a clock set back must not block refreshes"
        );
        let _ = std::fs::remove_dir_all(dir);
    }
}
