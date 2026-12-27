import { useCallback, useEffect, useRef, useState } from "react";
import { isArabicText } from "../lib/themes";

/**
 * Shared text-to-speech controller with automatic language detection,
 * clean cancel-on-hide, and readAloud toggle enforcement.
 */
export function useSpeech(enabled = true) {
  const [isSpeaking, setIsSpeaking] = useState(false);
  const utterRef = useRef<SpeechSynthesisUtterance | null>(null);

  const stop = useCallback(() => {
    utterRef.current = null;
    if (typeof window !== "undefined" && "speechSynthesis" in window) {
      try {
        window.speechSynthesis.cancel();
      } catch {
        // Ignore platform TTS cancel errors.
      }
    }
    setIsSpeaking(false);
  }, []);

  const speak = useCallback(
    (text: string) => {
      if (!enabled) return;
      const clean = text.trim();
      if (!clean || typeof window === "undefined" || !("speechSynthesis" in window)) return;
      try {
        window.speechSynthesis.cancel();
        const utter = new SpeechSynthesisUtterance(clean);
        utter.lang = isArabicText(clean) ? "ar-SA" : "en-US";
        utterRef.current = utter;
        utter.onend = () => {
          if (utterRef.current === utter) setIsSpeaking(false);
        };
        utter.onerror = () => {
          if (utterRef.current === utter) setIsSpeaking(false);
        };
        setIsSpeaking(true);
        window.speechSynthesis.speak(utter);
      } catch {
        setIsSpeaking(false);
      }
    },
    [enabled]
  );

  const toggle = useCallback(
    (text: string) => {
      if (!enabled) return;
      if (isSpeaking) {
        stop();
      } else {
        speak(text);
      }
    },
    [enabled, isSpeaking, speak, stop]
  );

  useEffect(() => {
    if (!enabled && isSpeaking) stop();
  }, [enabled, isSpeaking, stop]);

  useEffect(() => () => stop(), [stop]);

  return { isSpeaking, speak, stop, toggle };
}
