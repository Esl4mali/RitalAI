import React from "react";
import ReactDOM from "react-dom/client";
import { MotionConfig } from "framer-motion";
import { getCurrentWebviewWindow } from "@tauri-apps/api/webviewWindow";
import "./index.css";
import { FloatingBubbleWindow } from "./windows/FloatingBubbleWindow";
import { OverlayWindow } from "./windows/OverlayWindow";
import { PopupWindow } from "./windows/PopupWindow";
import { QuickPanelWindow } from "./windows/QuickPanelWindow";
import { ScreenWindow } from "./windows/ScreenWindow";
import { ScreenshotWindow } from "./windows/ScreenshotWindow";
import { SettingsWindow } from "./windows/SettingsWindow";
import { isTauriRuntime } from "./lib/tauri";

function resolveWindowName(): string {
  const params = new URLSearchParams(window.location.search);
  const fromQuery = params.get("window");
  if (fromQuery) return fromQuery;
  if (isTauriRuntime()) {
    try {
      return getCurrentWebviewWindow().label;
    } catch {
      return "settings";
    }
  }
  return "settings";
}

function renderRoot() {
  const label = resolveWindowName();
  let element: React.ReactElement;
  switch (label) {
    case "bubble":
      element = <FloatingBubbleWindow />;
      break;
    case "overlay":
      element = <OverlayWindow />;
      break;
    case "radial":
      element = <PopupWindow />;
      break;
    case "quick":
      element = <QuickPanelWindow />;
      break;
    case "screen":
      element = <ScreenWindow />;
      break;
    case "shot":
      element = <ScreenshotWindow />;
      break;
    default:
      element = <SettingsWindow />;
      break;
  }

  ReactDOM.createRoot(document.getElementById("root")!).render(
    <React.StrictMode>
      <MotionConfig reducedMotion="user">{element}</MotionConfig>
    </React.StrictMode>
  );
}

renderRoot();
