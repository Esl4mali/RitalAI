import { useCallback, useEffect, useRef, useState } from "react";
import { applyThemeToDocument, subscribeSystemTheme } from "../lib/themes";
import { DEFAULT_SETTINGS, getSettings, onEvent, saveSettings } from "../lib/tauri";
import type { AppSettings } from "../types/rital";

interface UseSyncedSettingsOptions {
  getTitle?: (settings: AppSettings) => string | undefined;
  onLoaded?: (settings: AppSettings) => Promise<Partial<AppSettings> | void> | void;
  onExternalUpdate?: (settings: AppSettings) => void;
}

/** The windows open before the app has its settings ready, and an early request is refused. */
async function loadSettings(wanted: () => boolean): Promise<AppSettings> {
  for (let attempt = 1; ; attempt++) {
    try {
      return await getSettings();
    } catch (err) {
      if (attempt === 50 || !wanted()) throw err;
      await new Promise((resolve) => setTimeout(resolve, 200));
    }
  }
}

/**
 * Keeps AppSettings in sync across Tauri windows while serializing writes with
 * revision tracking so rapid edits never drop keystrokes from self-echoes.
 */
export function useSyncedSettings(options: UseSyncedSettingsOptions = {}) {
  const [settings, setSettings] = useState<AppSettings>(DEFAULT_SETTINGS);
  const settingsRef = useRef<AppSettings>(DEFAULT_SETTINGS);
  const localRevisionRef = useRef(0);
  const inFlightWritesRef = useRef(0);
  const writeChainRef = useRef<Promise<void>>(Promise.resolve());
  const optionsRef = useRef(options);
  optionsRef.current = options;

  const applyLocally = useCallback((next: AppSettings) => {
    settingsRef.current = next;
    setSettings(next);
    applyThemeToDocument(next, optionsRef.current.getTitle?.(next));
  }, []);

  useEffect(() => {
    let alive = true;
    loadSettings(() => alive)
      .then(async (loaded) => {
        if (!alive) return;
        const extra = await optionsRef.current.onLoaded?.(loaded);
        if (!alive) return;
        const merged = extra ? { ...loaded, ...extra } : loaded;
        // Only apply if no local edits occurred while initial load was in flight
        if (localRevisionRef.current === 0) {
          applyLocally(merged);
        }
      })
      .catch(() => {});

    const unlistenPromise = onEvent<AppSettings>("rital://settings-updated", (incoming) => {
      if (!alive) return;
      if (inFlightWritesRef.current > 0) {
        // Merge Rust-owned security/auth fields without clobbering newer in-flight local edits
        const merged: AppSettings = {
          ...settingsRef.current,
          keyBaseUrls: incoming.keyBaseUrls,
          openrouterSignedIn: incoming.openrouterSignedIn,
        };
        applyLocally(merged);
        optionsRef.current.onExternalUpdate?.(merged);
        return;
      }
      applyLocally(incoming);
      optionsRef.current.onExternalUpdate?.(incoming);
    });

    const unsubTheme = subscribeSystemTheme(
      () => settingsRef.current,
      () => optionsRef.current.getTitle?.(settingsRef.current)
    );

    return () => {
      alive = false;
      unsubTheme();
      void unlistenPromise.then((fn) => fn());
    };
  }, [applyLocally]);

  const updateSettings = useCallback(
    (patch: Partial<AppSettings>): Promise<void> => {
      localRevisionRef.current += 1;
      const snapshot: AppSettings = { ...settingsRef.current, ...patch };
      applyLocally(snapshot);

      inFlightWritesRef.current += 1;
      const run = writeChainRef.current
        .catch(() => {})
        .then(async () => {
          // Always save the latest state if subsequent patches superseded snapshot
          await saveSettings(settingsRef.current);
        })
        .finally(() => {
          inFlightWritesRef.current = Math.max(0, inFlightWritesRef.current - 1);
        });
      writeChainRef.current = run;
      return run;
    },
    [applyLocally]
  );

  const latestSettings = useCallback(() => settingsRef.current, []);

  return {
    settings,
    settingsRef,
    latestSettings,
    updateSettings,
    applyLocally,
  };
}
