pub mod ai;
pub mod ai_error;
pub mod ai_request;
pub mod auto_engine;
pub mod catalog;
pub mod clipboard_watch;
pub mod extensions;
pub mod models;
pub mod oauth;
mod popup;
pub mod selection_text;
pub mod settings;
pub mod translate;
pub mod update;
pub mod url_policy;
pub mod win_system;

use ai::{StreamEvent, StreamRegistry};
use ai_error::{AiError, ErrorClass};
use ai_request::AiRequest;
use catalog::{Catalog, CatalogStore};
use models::{
    AIProvider, AppSettings, CustomGlossaryEntry, DictionaryResult, HistoryItem, ModelInfo,
    OpenRadialPayload, SmartContextDetection, TestConnectionResult, TranslationEngine,
    TranslationLanguage,
};
use settings::SettingsManager;
use std::ops::ControlFlow;
use std::sync::{
    atomic::{AtomicBool, AtomicIsize, AtomicU64, Ordering},
    Arc, Mutex,
};
use tauri::{
    menu::{CheckMenuItem, Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    AppHandle, Emitter, Listener, LogicalSize, Manager, PhysicalPosition, PhysicalSize, State,
    WindowEvent, Wry,
};
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};
use tauri_plugin_opener::OpenerExt;
use translate::TranslationCache;
use win_system::HookSharedState;

pub struct TrayControls {
    open_quick: MenuItem<Wry>,
    toggle_bubble: CheckMenuItem<Wry>,
    toggle_auto: CheckMenuItem<Wry>,
    toggle_startup: CheckMenuItem<Wry>,
    check_updates: MenuItem<Wry>,
    open_settings: MenuItem<Wry>,
    quit_item: MenuItem<Wry>,
}

pub struct AppState {
    pub settings_mgr: SettingsManager,
    pub cache: TranslationCache,
    pub streams: StreamRegistry,
    /// Connection tests live apart from user requests, so testing never cancels one.
    pub tests: StreamRegistry,
    pub catalog: CatalogStore,
    /// Cancel flag of the browser sign-in that is waiting right now.
    pub sign_in_cancel: Mutex<Arc<AtomicBool>>,
    /// PKCE verifier of the paste-a-code sign-in. Memory only, never logged.
    pub manual_verifier: Mutex<Option<String>>,
    pub hooks: HookSharedState,
    popup: Mutex<PopupSession>,
    /// Shortcuts that could not be registered, shown in settings.
    hotkey_errors: Mutex<Vec<String>>,
    tray: Mutex<Option<TrayControls>>,
}

/// The popup being shown. `generation` goes up on every open and hide, so late work is dropped.
#[derive(Default)]
struct PopupSession {
    generation: u64,
    shown: bool,
    from_bubble: bool,
    anchor: Option<popup::Anchor>,
    /// The bubble rectangle the popup grows out of (physical pixels).
    morph_from: Option<popup::Rect>,
    /// Where the popup is heading while the grow animation is still running.
    target: Option<popup::Rect>,
    morphing: bool,
}

struct TrayLabels {
    open_quick: &'static str,
    toggle_bubble: &'static str,
    toggle_auto: &'static str,
    toggle_startup: &'static str,
    check_updates: &'static str,
    open_settings: &'static str,
    quit: &'static str,
}

fn tray_labels(ui_language: &str) -> TrayLabels {
    if ui_language.trim().eq_ignore_ascii_case("ar") {
        TrayLabels {
            open_quick: "فتح اللوحة السريعة",
            toggle_bubble: "إظهار الأيقونة العائمة",
            toggle_auto: "البوب أب عند تحديد نص",
            toggle_startup: "التشغيل مع بدء النظام",
            check_updates: "التحقق من التحديثات...",
            open_settings: "الإعدادات",
            quit: "خروج",
        }
    } else {
        TrayLabels {
            open_quick: "Open Quick Panel",
            toggle_bubble: "Show Floating Bubble",
            toggle_auto: "Auto Popup on Selection",
            toggle_startup: "Launch at Login",
            check_updates: "Check for Updates...",
            open_settings: "Settings",
            quit: "Quit",
        }
    }
}

fn sync_tray_menu(app: &AppHandle, settings: &AppSettings) {
    let Some(state) = app.try_state::<AppState>() else {
        return;
    };
    let guard = state.tray.lock().unwrap_or_else(|e| e.into_inner());
    let Some(tray) = guard.as_ref() else {
        return;
    };
    let labels = tray_labels(&settings.ui_language);
    let _ = tray.open_quick.set_text(labels.open_quick);
    let _ = tray.toggle_bubble.set_text(labels.toggle_bubble);
    let _ = tray.toggle_auto.set_text(labels.toggle_auto);
    let _ = tray.toggle_startup.set_text(labels.toggle_startup);
    let _ = tray.check_updates.set_text(labels.check_updates);
    let _ = tray.open_settings.set_text(labels.open_settings);
    let _ = tray.quit_item.set_text(labels.quit);
    let _ = tray.toggle_bubble.set_checked(settings.show_floating_bubble);
    let _ = tray.toggle_auto.set_checked(settings.auto_popup_on_text_selection);
    let _ = tray.toggle_startup.set_checked(settings.launch_at_login);
}

fn work_area_for_point(x: i32, y: i32) -> (i32, i32, i32, i32) {
    win_system::get_monitor_work_area_for_point(x, y)
}

fn primary_monitor_bounds(app: &AppHandle) -> (i32, i32, i32, i32) {
    if let Some((cx, cy)) = win_system::get_cursor_pos() {
        return work_area_for_point(cx, cy);
    }
    if let Some(win) = app.get_webview_window("bubble") {
        if let Ok(Some(mon)) = win.primary_monitor() {
            let p = mon.position();
            let s = mon.size();
            return (p.x, p.y, s.width as i32, s.height as i32);
        }
    }
    (0, 0, 1920, 1080)
}

/// Scale factor of the monitor that holds the point (prefers Win32 per-monitor effective DPI).
fn scale_at(app: &AppHandle, x: i32, y: i32) -> f64 {
    if let Some(dpi_scale) = win_system::get_dpi_scale_for_point(x, y) {
        if dpi_scale.is_finite() && dpi_scale > 0.2 {
            return dpi_scale;
        }
    }
    app.available_monitors()
        .unwrap_or_default()
        .iter()
        .find(|m| {
            let (p, s) = (m.position(), m.size());
            x >= p.x && x < p.x + s.width as i32 && y >= p.y && y < p.y + s.height as i32
        })
        .map(|m| m.scale_factor())
        .unwrap_or(1.0)
}

fn window_rect(app: &AppHandle, label: &str) -> Option<popup::Rect> {
    let window = app.get_webview_window(label)?;
    let pos = window.outer_position().ok()?;
    let size = window.outer_size().ok()?;
    Some(popup::Rect {
        x: pos.x,
        y: pos.y,
        w: size.width as i32,
        h: size.height as i32,
    })
}

/// `on_screen` picks the monitor to dock on; without it the bubble stays on the one it is on.
/// Handles mixed-DPI monitor transitions by converting logical dimensions before clamping.
fn position_bubble_at_edge(
    app: &AppHandle,
    edge: &str,
    vertical_ratio: f64,
    visible: bool,
    on_screen: Option<(i32, i32)>,
) {
    let Some(bubble) = app.get_webview_window("bubble") else {
        return;
    };
    let centre = on_screen.or_else(|| window_rect(app, "bubble").map(|r| (r.x + r.w / 2, r.y + r.h / 2)));
    let (mx, my, mw, mh) = match centre {
        Some((x, y)) => work_area_for_point(x, y),
        None => primary_monitor_bounds(app),
    };
    let target_scale = scale_at(app, mx + mw / 2, my + mh / 2);
    let src_scale = bubble.scale_factor().ok().filter(|s| *s > 0.2).unwrap_or(target_scale);
    let cur_size = bubble.outer_size().unwrap_or(PhysicalSize { width: 96, height: 96 });
    let logical_w = (cur_size.width as f64 / src_scale).max(16.0);
    let logical_h = (cur_size.height as f64 / src_scale).max(16.0);
    let est_w = (logical_w * target_scale).round() as i32;
    let est_h = (logical_h * target_scale).round() as i32;

    let ratio = vertical_ratio.clamp(0.08, 0.90);
    let est_x = if edge == "left" {
        mx
    } else {
        (mx + mw - est_w).max(mx)
    };
    let est_y = (my + ((mh - est_h).max(0) as f64 * ratio).round() as i32)
        .clamp(my, (my + mh - est_h).max(my));

    // Move first so Windows fires WM_DPICHANGED on mixed-DPI transitions, then clamp with actual size.
    let _ = bubble.set_position(PhysicalPosition::new(est_x, est_y));
    let actual_size = bubble.outer_size().unwrap_or(PhysicalSize {
        width: est_w.max(1) as u32,
        height: est_h.max(1) as u32,
    });
    let ww = actual_size.width as i32;
    let wh = actual_size.height as i32;
    let x = if edge == "left" {
        mx
    } else {
        (mx + mw - ww).max(mx)
    };
    let y = (my + ((mh - wh).max(0) as f64 * ratio).round() as i32)
        .clamp(my, (my + mh - wh).max(my));
    let _ = bubble.set_position(PhysicalPosition::new(x, y));

    if visible {
        let _ = bubble.show();
    } else {
        let _ = bubble.hide();
    }
}

/// Reads the selection. Ctrl+C is sent only when the user explicitly asked (`allow_clipboard`):
/// a drag or double-click alone must never press keys in someone else's window.
/// Password fields are never read or copied.
fn capture_selected_text_safely(allow_clipboard: bool) -> String {
    if let Some(uia_text) = win_system::read_selected_text_via_uia() {
        let clean = uia_text.trim().to_string();
        if !clean.is_empty() {
            return clean;
        }
    }
    if !allow_clipboard
        || win_system::is_focused_password_field()
        || win_system::is_foreground_terminal_app()
        || win_system::is_focus_in_embedded_terminal()
        || win_system::foreground_is_creative_app()
        // Never send Ctrl+C unless the focused element is a real text control: in render
        // programs Ctrl+C copies scene objects (a camera) into the app's own buffer.
        || !win_system::focused_element_is_text_control()
    {
        return String::new();
    }
    win_system::copy_selection_preserving_clipboard(|| {}).unwrap_or_default()
}

/// Where a popup was asked from.
#[derive(Clone, Copy, PartialEq)]
enum Origin {
    Bubble,
    Cursor(i32, i32),
    Drop(i32, i32),
}

/// Opens the one popup. The window stays hidden until the page reports its measured size.
/// `editable` says whether Replace can work: None when Windows does not tell.
fn show_popup(app: &AppHandle, text: String, origin: Origin, editable: Option<bool>) {
    let Some(state) = app.try_state::<AppState>() else {
        return;
    };
    let is_drop = matches!(origin, Origin::Drop(..));
    if text.trim().is_empty() && !is_drop && state.hooks.radial_visible.load(Ordering::Relaxed) {
        return;
    }
    let fg = win_system::get_foreground_hwnd();
    if fg != 0 {
        state.hooks.prev_foreground_hwnd.store(fg, Ordering::Relaxed);
    }

    let settings = state.settings_mgr.get_settings();
    let bubble = window_rect(app, "bubble").filter(|_| origin == Origin::Bubble);
    let (x, y) = match origin {
        Origin::Cursor(x, y) | Origin::Drop(x, y) => (x, y),
        Origin::Bubble => bubble
            .map(|r| (r.x + r.w / 2, r.y + r.h / 2))
            .or_else(win_system::get_cursor_pos)
            .unwrap_or((600, 380)),
    };
    let (mx, my, mw, mh) = work_area_for_point(x, y);
    let work = popup::Rect { x: mx, y: my, w: mw, h: mh };
    let scale = scale_at(app, x, y);
    let anchor = match bubble {
        Some(rect) => popup::beside_bubble(rect, work, scale),
        None => popup::beside_cursor(x, y, work, scale, settings.ui_language == "ar"),
    };

    hide_radial_internal(app, false, false);
    let generation = {
        let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
        session.generation += 1;
        session.shown = false;
        session.from_bubble = origin == Origin::Bubble;
        session.anchor = Some(anchor);
        session.morph_from = bubble;
        session.target = None;
        session.morphing = false;
        session.generation
    };
    let edge = if origin == Origin::Bubble {
        Some(match anchor.x {
            popup::EdgeX::Left(_) => "left".to_string(),
            popup::EdgeX::Right(_) => "right".to_string(),
        })
    } else {
        None
    };
    let (max_width, max_height) = popup::max_size(&anchor);
    let smart_context = extensions::detect_smart_context(&text, &settings.ui_language);
    let _ = app.emit_to(
        "radial",
        "rital://open-radial",
        OpenRadialPayload {
            text,
            x,
            y,
            smart_context,
            session: generation,
            is_drop,
            editable,
            max_width,
            max_height,
            edge,
        },
    );

    let app = app.clone();
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(700));
        let shown = app
            .try_state::<AppState>()
            .map(|s| s.popup.lock().unwrap_or_else(|e| e.into_inner()).shown)
            .unwrap_or(true);
        if !shown {
            layout_popup(&app, generation, 360.0, 80.0);
        }
    });
}

/// Sizes and places the popup from its measured content, then shows it if it is new.
fn layout_popup(app: &AppHandle, generation: u64, width: f64, height: f64) {
    let (Some(state), Some(radial)) = (app.try_state::<AppState>(), app.get_webview_window("radial")) else {
        return;
    };
    let (anchor, first, from_bubble, morph_from, rect) = {
        let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
        let Some(anchor) = session.anchor.filter(|_| session.generation == generation) else {
            return;
        };
        let rect = popup::place(&anchor, width, height);
        if session.shown {
            // While the window is still growing out of the bubble, only move the destination:
            // the animation thread settles on the latest target.
            if session.morphing {
                session.target = Some(rect);
                return;
            }
            (anchor, false, false, None, rect)
        } else {
            let morph_from = if session.from_bubble { session.morph_from } else { None };
            if morph_from.is_some() {
                session.morphing = true;
                session.target = Some(rect);
            }
            session.shown = true;
            (anchor, true, session.from_bubble, morph_from, rect)
        }
    };

    let (mx, my) = (anchor.work.x, anchor.work.y);
    let (mw, mh) = (anchor.work.w, anchor.work.h);
    let (clamped_x, clamped_y);

    if let Some(from) = morph_from {
        // Show the window over the bubble first so the page can play its morph from frame one.
        let _ = radial.set_position(PhysicalPosition::new(from.x, from.y));
        let _ = radial.set_size(PhysicalSize::new(from.w.max(1) as u32, from.h.max(1) as u32));
        let margin = (8.0 * anchor.scale).round() as i32;
        clamped_x = rect.x.clamp(mx + margin, (mx + mw - rect.w - margin).max(mx + margin));
        clamped_y = rect.y.clamp(my + margin, (my + mh - rect.h - margin).max(my + margin));
    } else {
        let position = PhysicalPosition::new(rect.x, rect.y);
        let _ = radial.set_position(position);
        let _ = radial.set_size(PhysicalSize::new(rect.w as u32, rect.h as u32));
        // Re-clamp in case a mixed-DPI resize adjusted outer dimensions.
        let actual_size = radial.outer_size().unwrap_or(PhysicalSize {
            width: rect.w as u32,
            height: rect.h as u32,
        });
        let margin = (8.0 * anchor.scale).round() as i32;
        clamped_x = rect.x.clamp(mx + margin, (mx + mw - actual_size.width as i32 - margin).max(mx + margin));
        clamped_y = rect.y.clamp(my + margin, (my + mh - actual_size.height as i32 - margin).max(my + margin));
        let _ = radial.set_position(PhysicalPosition::new(clamped_x, clamped_y));
    }

    if first {
        state.hooks.radial_pinned.store(false, Ordering::Relaxed);
        state.hooks.radial_typing.store(false, Ordering::Relaxed);
        state
            .hooks
            .radial_shown_ms
            .store(win_system::now_epoch_ms(), Ordering::Relaxed);
        state.hooks.radial_visible.store(true, Ordering::Relaxed);
        let _ = radial.show();
        // Tell the page the window is really on screen now: CSS morph animations started
        // before `show()` finish unseen and the popup then appears fully grown.
        let _ = app.emit_to("radial", "rital://popup-shown", generation);
        if from_bubble {
            // Keep the bubble for a few frames while the popup paints its first frame in place,
            // then take it away so the two never show side by side.
            let app_clone = app.clone();
            std::thread::spawn(move || {
                std::thread::sleep(std::time::Duration::from_millis(70));
                let still_showing = app_clone
                    .try_state::<AppState>()
                    .map(|s| {
                        let session = s.popup.lock().unwrap_or_else(|e| e.into_inner());
                        session.generation == generation
                            && session.shown
                            && s.hooks.radial_visible.load(Ordering::Relaxed)
                    })
                    .unwrap_or(false);
                if still_showing {
                    if let Some(b) = app_clone.get_webview_window("bubble") {
                        let _ = b.hide();
                    }
                }
            });
        }
        if let Some(from) = morph_from {
            let target = popup::Rect { x: clamped_x, y: clamped_y, w: rect.w, h: rect.h };
            let app_clone = app.clone();
            std::thread::spawn(move || animate_popup_growth(&app_clone, generation, from, target));
        }
    }
}

/// Eases the popup window from the bubble rectangle to its final rectangle.
fn animate_popup_growth(app: &AppHandle, generation: u64, from: popup::Rect, fallback: popup::Rect) {
    const DURATION_MS: f64 = 280.0;
    const STEP_MS: u64 = 14;
    let started = std::time::Instant::now();
    loop {
        std::thread::sleep(std::time::Duration::from_millis(STEP_MS));
        let Some(state) = app.try_state::<AppState>() else {
            return;
        };
        let (target, done) = {
            let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
            if session.generation != generation || !session.morphing {
                return;
            }
            let target = session.target.unwrap_or(fallback);
            let progress = started.elapsed().as_millis() as f64 / DURATION_MS;
            if progress >= 1.0 {
                session.morphing = false;
                session.target = None;
                (target, true)
            } else {
                (target, false)
            }
        };
        let Some(radial) = app.get_webview_window("radial") else {
            return;
        };
        if done {
            let _ = radial.set_position(PhysicalPosition::new(target.x, target.y));
            let _ = radial.set_size(PhysicalSize::new(target.w.max(1) as u32, target.h.max(1) as u32));
            return;
        }
        let progress = (started.elapsed().as_millis() as f64 / DURATION_MS).min(1.0);
        // Ease-out cubic: quick departure from the bubble, gentle landing on the toolbar.
        let eased = 1.0 - (1.0 - progress).powi(3);
        let lerp = |a: i32, b: i32| (a as f64 + (b - a) as f64 * eased).round() as i32;
        let _ = radial.set_position(PhysicalPosition::new(lerp(from.x, target.x), lerp(from.y, target.y)));
        let _ = radial.set_size(PhysicalSize::new(
            lerp(from.w, target.w).max(1) as u32,
            lerp(from.h, target.h).max(1) as u32,
        ));
    }
}

fn hide_radial(app: &AppHandle) {
    hide_radial_internal(app, true, true);
}

fn hide_radial_internal(app: &AppHandle, animate: bool, restore_focus: bool) {
    let Some(state) = app.try_state::<AppState>() else {
        return;
    };
    let (generation, was_from_bubble) = {
        let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
        let was_from_bubble = session.from_bubble;
        session.generation += 1;
        session.shown = false;
        session.from_bubble = false;
        session.anchor = None;
        session.morph_from = None;
        session.target = None;
        session.morphing = false;
        (session.generation, was_from_bubble)
    };
    let hwnd_raw = state.hooks.radial_hwnd.load(Ordering::Relaxed);
    win_system::set_window_no_activate(hwnd_raw, true);
    state.hooks.radial_visible.store(false, Ordering::Relaxed);
    let was_typing = state.hooks.radial_typing.swap(false, Ordering::Relaxed);
    if was_typing && restore_focus {
        let prev_hwnd = state.hooks.prev_foreground_hwnd.load(Ordering::Relaxed);
        win_system::restore_foreground_hwnd(prev_hwnd);
    }
    if !animate && was_from_bubble && state.settings_mgr.get_settings().show_floating_bubble {
        let app_m = app.clone();
        let _ = app.run_on_main_thread(move || {
            if let Some(b) = app_m.get_webview_window("bubble") {
                let _ = b.show();
            }
        });
    }
    let _ = app.emit("rital://radial-hidden", ());
    let wait_ms = if !animate {
        32
    } else if was_from_bubble {
        140
    } else {
        115
    };
    let app = app.clone();
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(wait_ms));
        let app_m = app.clone();
        // Serialize hide/show transitions on the main thread and verify exact generation match.
        let _ = app.run_on_main_thread(move || {
            let Some(state) = app_m.try_state::<AppState>() else {
                return;
            };
            let same_generation = {
                let session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
                session.generation == generation
            };
            if same_generation {
                if let Some(radial) = app_m.get_webview_window("radial") {
                    let _ = radial.hide();
                }
                if animate && was_from_bubble && state.settings_mgr.get_settings().show_floating_bubble {
                    if let Some(b) = app_m.get_webview_window("bubble") {
                        let _ = b.show();
                    }
                }
            }
        });
    });
}

fn hide_quick(app: &AppHandle) {
    if let Some(quick) = app.get_webview_window("quick") {
        let _ = quick.hide();
    }
    let _ = app.emit("rital://quick-hidden", ());
}

fn register_global_hotkeys(app: &AppHandle, settings: &AppSettings) {
    let _ = app.global_shortcut().unregister_all();
    let mut failed = Vec::new();
    let mut registered = String::new();

    for key in [&settings.quick_panel_hotkey, &settings.radial_hotkey] {
        let key = key.trim().to_string();
        if key.is_empty() || key == registered {
            continue;
        }
        let app_for_hotkey = app.clone();
        let result = app.global_shortcut().on_shortcut(key.as_str(), move |_app, _sc, event| {
            if event.state == ShortcutState::Pressed {
                let app = app_for_hotkey.clone();
                std::thread::spawn(move || {
                    let text = capture_selected_text_safely(true);
                    let editable = win_system::focused_is_editable();
                    let (x, y) = win_system::get_cursor_pos().unwrap_or((600, 380));
                    show_popup(&app, text, Origin::Cursor(x, y), editable);
                });
            }
        });
        match result {
            Ok(()) => registered = key,
            Err(err) => failed.push(format!("{key}: {err}")),
        }
    }

    if let Some(state) = app.try_state::<AppState>() {
        *state.hotkey_errors.lock().unwrap_or_else(|e| e.into_inner()) = failed.clone();
    }
    let _ = app.emit("rital://hotkey-errors", failed);
}

fn merge_frontend_settings(prev: &AppSettings, mut next: AppSettings) -> AppSettings {
    // Preserve Rust-owned security & auth fields regardless of what a WebView submits.
    next.key_base_urls = prev.key_base_urls.clone();
    next.openrouter_signed_in = prev.openrouter_signed_in;
    next
}

#[tauri::command]
fn get_settings(state: State<'_, AppState>) -> AppSettings {
    state.settings_mgr.get_settings()
}

#[tauri::command]
fn save_settings(app: AppHandle, state: State<'_, AppState>, settings: AppSettings) -> Result<(), String> {
    let prev = state.settings_mgr.get_settings();
    let updated = state.settings_mgr.update_settings(|cur| {
        *cur = merge_frontend_settings(cur, settings);
    })?;

    state
        .hooks
        .auto_popup_enabled
        .store(updated.auto_popup_on_text_selection, Ordering::Relaxed);

    if prev.bubble_edge != updated.bubble_edge
        || (prev.bubble_vertical_ratio - updated.bubble_vertical_ratio).abs() > 0.005
        || prev.show_floating_bubble != updated.show_floating_bubble
    {
        position_bubble_at_edge(
            &app,
            &updated.bubble_edge,
            updated.bubble_vertical_ratio,
            updated.show_floating_bubble,
            None,
        );
    }

    if prev.quick_panel_hotkey != updated.quick_panel_hotkey
        || prev.radial_hotkey != updated.radial_hotkey
    {
        register_global_hotkeys(&app, &updated);
    }

    sync_tray_menu(&app, &updated);

    Ok(())
}

/// The provider's key, but only for the server it was saved for.
fn provider_key(state: &AppState, provider: AIProvider, base_url: &str) -> String {
    if ai_request::provider_key_fits(provider, base_url, &state.settings_mgr.get_settings()) {
        state.settings_mgr.get_api_key(provider.raw_id())
    } else {
        String::new()
    }
}

/// Stored keys never travel to the UI; it only learns whether a usable one exists.
#[tauri::command]
fn has_provider_key(state: State<'_, AppState>, provider: AIProvider) -> bool {
    let base_url = ai_request::base_url_for(provider, &state.settings_mgr.get_settings());
    !provider_key(&state, provider, &base_url).is_empty()
}

#[tauri::command]
fn delete_api_key(state: State<'_, AppState>, account: String) -> Result<(), String> {
    state.settings_mgr.save_api_key(&account, "")
}

/// Gives a saved model its own copy of the provider's current key.
#[tauri::command]
fn copy_key_to_profile(state: State<'_, AppState>, provider: AIProvider, profile_id: String) -> Result<(), String> {
    let base_url = ai_request::base_url_for(provider, &state.settings_mgr.get_settings());
    let key = provider_key(&state, provider, &base_url);
    if !key.is_empty() {
        state.settings_mgr.save_api_key(&format!("profile:{profile_id}"), &key)?;
    }
    Ok(())
}

#[tauri::command]
fn get_catalog(state: State<'_, AppState>) -> Catalog {
    state.catalog.get().as_ref().clone()
}

/// Saves settings changed on the Rust side, updates tray, and tells every window.
fn apply_settings(app: &AppHandle, change: impl FnOnce(&mut AppSettings)) {
    let state = app.state::<AppState>();
    if let Ok(settings) = state.settings_mgr.update_settings(change) {
        state
            .hooks
            .auto_popup_enabled
            .store(settings.auto_popup_on_text_selection, Ordering::Relaxed);
        sync_tray_menu(app, &settings);
        let _ = app.emit("rital://settings-updated", settings);
    }
}

#[tauri::command]
async fn fetch_models(
    state: State<'_, AppState>,
    provider: AIProvider,
) -> Result<Vec<ModelInfo>, AiError> {
    let base_url = ai_request::base_url_for(provider, &state.settings_mgr.get_settings());
    let key = provider_key(&state, provider, &base_url);
    ai::fetch_models(provider, &key, &base_url).await
}

/// Runs a test that `cancel_connection_test` can stop.
async fn run_tracked_test(
    state: &AppState,
    test_id: &str,
    provider: AIProvider,
    api_key: String,
    model: String,
    base_url: String,
) -> TestConnectionResult {
    let catalog = state.catalog.get();
    let free_source_consent = state.settings_mgr.get_settings().free_source_consent;
    let tested_model = model.clone();
    let task = tokio::spawn(async move {
        ai::test_connection(ai::TestTarget {
            provider,
            api_key,
            model,
            base_url,
            catalog: &catalog,
            free_source_consent,
        })
        .await
    });
    let token = state.tests.insert(test_id.to_string(), task.abort_handle());
    let result = task.await;
    match (state.tests.remove_if_token(test_id, token), result) {
        (true, Ok(result)) => result,
        _ => TestConnectionResult {
            success: false,
            resolved_model: tested_model,
            latency_ms: 0,
            used_default: false,
            error: Some(AiError::new(ErrorClass::Cancelled, "")),
        },
    }
}

fn configured_model(state: &AppState, provider: AIProvider) -> String {
    let settings = state.settings_mgr.get_settings();
    let requested = settings.model_by_provider.get(provider.raw_id()).cloned().unwrap_or_default();
    state.catalog.get().resolve_model(provider, &requested)
}

/// Tests the saved key and model of `provider`. Persists `used_default` model resolution.
#[tauri::command]
async fn test_connection(
    app: AppHandle,
    state: State<'_, AppState>,
    test_id: String,
    provider: AIProvider,
) -> Result<TestConnectionResult, String> {
    let base_url = ai_request::base_url_for(provider, &state.settings_mgr.get_settings());
    let api_key = provider_key(&state, provider, &base_url);
    let model = configured_model(&state, provider);
    let res = run_tracked_test(&state, &test_id, provider, api_key, model, base_url).await;
    if res.success && res.used_default {
        let resolved = res.resolved_model.clone();
        apply_settings(&app, |s| {
            s.model_by_provider.insert(provider.raw_id().into(), resolved);
        });
    }
    Ok(res)
}

/// Provider a pasted key belongs to. None = the user has to choose one.
#[tauri::command]
fn identify_key(key: String, selected: AIProvider) -> Option<AIProvider> {
    ai_request::provider_for_key(&key, selected)
}

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
struct PastedKeyOutcome {
    test: TestConnectionResult,
    saved: bool,
    /// False when Credential Manager refused the key, so it works for this session only.
    persisted: bool,
}

#[tauri::command]
async fn test_pasted_key(
    app: AppHandle,
    state: State<'_, AppState>,
    test_id: String,
    provider: AIProvider,
    key: String,
) -> Result<PastedKeyOutcome, String> {
    let key = key.trim().to_string();
    let is_free_llm_api = provider == AIProvider::Custom && key.starts_with("freellmapi-");
    let (base_url, model) = if is_free_llm_api {
        (ai_request::FREE_LLM_API_URL.to_string(), "auto".to_string())
    } else {
        (
            ai_request::base_url_for(provider, &state.settings_mgr.get_settings()),
            configured_model(&state, provider),
        )
    };
    let test =
        run_tracked_test(&state, &test_id, provider, key.clone(), model, base_url.clone()).await;
    let rejected = test
        .error
        .as_ref()
        .is_some_and(|e| matches!(e.class, ErrorClass::BadKey | ErrorClass::Cancelled));
    if rejected || key.is_empty() {
        return Ok(PastedKeyOutcome { test, saved: false, persisted: false });
    }
    let id = provider.raw_id();
    let persisted = state.settings_mgr.save_api_key(id, &key).is_ok();
    apply_settings(&app, |s| {
        s.selected_provider = provider;
        s.active_saved_model_id = None;
        if ai_request::has_user_base_url(provider) {
            s.key_base_urls.insert(id.into(), base_url.clone());
        }
        if is_free_llm_api {
            s.custom_base_url = base_url;
            s.model_by_provider.insert(id.into(), "auto".into());
        }
        if test.used_default {
            s.model_by_provider.insert(id.into(), test.resolved_model.clone());
        }
        if provider == AIProvider::Openrouter {
            s.openrouter_signed_in = false;
        }
    });
    Ok(PastedKeyOutcome { test, saved: true, persisted })
}

#[tauri::command]
fn cancel_connection_test(state: State<'_, AppState>, test_id: String) {
    state.tests.cancel(&test_id);
}

fn open_in_browser(app: &AppHandle, url: &str) -> Result<(), AiError> {
    if !url.starts_with("https://") {
        return Err(AiError::new(ErrorClass::SignInFailed, "Refusing non-HTTPS browser URL"));
    }
    app.opener()
        .open_url(url, None::<&str>)
        .map_err(|_| AiError::new(ErrorClass::SignInFailed, "Could not open the browser"))
}

fn stop_waiting_sign_in(state: &AppState) -> Arc<AtomicBool> {
    let fresh = Arc::new(AtomicBool::new(false));
    let mut current = state.sign_in_cancel.lock().unwrap_or_else(|e| e.into_inner());
    current.store(true, Ordering::Relaxed);
    *current = fresh.clone();
    fresh
}

async fn finish_openrouter_sign_in(
    app: &AppHandle,
    code: &str,
    verifier: &str,
    cancel: &AtomicBool,
) -> Result<bool, AiError> {
    let key = ai::exchange_openrouter_code(code, verifier).await?;
    if cancel.load(Ordering::Relaxed) {
        return Err(AiError::new(ErrorClass::Cancelled, ""));
    }
    let provider = AIProvider::Openrouter;
    let persisted = app.state::<AppState>().settings_mgr.save_api_key(provider.raw_id(), &key).is_ok();
    apply_settings(app, |s| {
        s.selected_provider = provider;
        s.active_saved_model_id = None;
        s.openrouter_signed_in = true;
    });
    Ok(persisted)
}

#[tauri::command]
async fn openrouter_sign_in(app: AppHandle, state: State<'_, AppState>) -> Result<bool, AiError> {
    let failed = |e: String| AiError::new(ErrorClass::SignInFailed, e);
    let cancel = stop_waiting_sign_in(&state);
    let verifier = oauth::random_token().map_err(failed)?;
    let expected_state = oauth::random_token().map_err(failed)?;
    let listener = oauth::Loopback::bind().map_err(failed)?;
    open_in_browser(&app, &oauth::authorize_url(&verifier, Some((listener.port, &expected_state))))?;
    let flag = cancel.clone();
    let code = tokio::task::spawn_blocking(move || {
        listener.wait_for_code(&expected_state, &flag, oauth::SIGN_IN_TIMEOUT)
    })
    .await
    .map_err(|e| failed(e.to_string()))?;
    if cancel.load(Ordering::Relaxed) {
        return Err(AiError::new(ErrorClass::Cancelled, ""));
    }
    let code = code.ok_or_else(|| failed(String::new()))?;
    finish_openrouter_sign_in(&app, &code, &verifier, &cancel).await
}

#[tauri::command]
fn openrouter_sign_in_cancel(state: State<'_, AppState>) {
    stop_waiting_sign_in(&state);
}

#[tauri::command]
fn openrouter_sign_in_manual_start(app: AppHandle, state: State<'_, AppState>) -> Result<(), AiError> {
    stop_waiting_sign_in(&state);
    let verifier = oauth::random_token().map_err(|e| AiError::new(ErrorClass::SignInFailed, e))?;
    let url = oauth::authorize_url(&verifier, None);
    *state.manual_verifier.lock().unwrap_or_else(|e| e.into_inner()) = Some(verifier);
    open_in_browser(&app, &url)
}

#[tauri::command]
async fn openrouter_sign_in_manual_finish(
    app: AppHandle,
    state: State<'_, AppState>,
    code: String,
) -> Result<bool, AiError> {
    let verifier = state.manual_verifier.lock().unwrap_or_else(|e| e.into_inner()).clone();
    let verifier = verifier.ok_or_else(|| AiError::new(ErrorClass::SignInFailed, "Start again"))?;
    let cancel = stop_waiting_sign_in(&state);
    let persisted = finish_openrouter_sign_in(&app, &code, &verifier, &cancel).await?;
    *state.manual_verifier.lock().unwrap_or_else(|e| e.into_inner()) = None;
    Ok(persisted)
}

#[tauri::command]
fn openrouter_sign_out(app: AppHandle, state: State<'_, AppState>) {
    let keys = &state.settings_mgr;
    let account = AIProvider::Openrouter.raw_id();
    let copies = ai_request::profiles_to_sign_out(
        &keys.get_settings(),
        &keys.get_api_key(account),
        |a| keys.get_api_key(a),
    );
    for id in &copies {
        let _ = keys.save_api_key(&format!("profile:{id}"), "");
    }
    let _ = keys.save_api_key(account, "");
    apply_settings(&app, |s| {
        s.openrouter_signed_in = false;
        for p in s.saved_models.iter_mut().filter(|p| copies.contains(&p.id)) {
            p.key_from_sign_in = false;
        }
        let active = s
            .active_saved_model_id
            .as_ref()
            .and_then(|id| s.saved_models.iter().find(|p| p.id == *id));
        let active_works = active.is_some_and(|p| {
            p.provider != AIProvider::Openrouter
                || !keys.get_api_key(&format!("profile:{}", p.id)).is_empty()
        });
        if !active_works {
            let was_openrouter = active.is_some() || s.selected_provider == AIProvider::Openrouter;
            s.active_saved_model_id = None;
            if was_openrouter {
                s.selected_provider = AIProvider::Auto;
            }
        }
    });
}

#[tauri::command]
async fn translate_free(
    state: State<'_, AppState>,
    text: String,
    target_lang: TranslationLanguage,
    engine: TranslationEngine,
    libre_url: Option<String>,
) -> Result<String, String> {
    translate::translate_free(&state.cache, &text, target_lang, engine, libre_url.as_deref()).await
}

struct StreamCleanupGuard {
    app: AppHandle,
    req_id: String,
    token: Arc<AtomicU64>,
}

impl Drop for StreamCleanupGuard {
    fn drop(&mut self) {
        let tok = self.token.load(Ordering::Acquire);
        if tok != 0 {
            if let Some(state) = self.app.try_state::<AppState>() {
                state.streams.remove_if_token(&self.req_id, tok);
            }
        }
    }
}

/// Runs one request with the provider, model and key from the saved settings.
/// Suppresses all chunk/done/error emissions if the stream was cancelled.
async fn execute_ai(
    app: &AppHandle,
    request_id: &str,
    token: &Arc<AtomicU64>,
    system_prompt: String,
    user_prompt: String,
    fast: bool,
) -> Result<(), AiError> {
    let state = app.state::<AppState>();
    let settings = state.settings_mgr.get_settings();
    let catalog = state.catalog.get();
    let target = ai_request::resolve_target(&settings, &catalog);
    let mut on_event = |event: StreamEvent| {
        let tok = token.load(Ordering::Acquire);
        if tok != 0 && state.streams.is_cancelled(request_id, tok) {
            return ControlFlow::Break(());
        }
        if let StreamEvent::Text(chunk) = event {
            let _ = app.emit(
                "rital://ai-chunk",
                serde_json::json!({ "requestId": request_id, "chunk": chunk }),
            );
        }
        ControlFlow::Continue(())
    };
    if target.provider == AIProvider::Auto {
        let prompt = ai::AutoPrompt { system: &system_prompt, user: &user_prompt, fast };
        ai::stream_auto(&catalog, settings.free_source_consent, prompt, &mut on_event).await?;
        return Ok(());
    }
    let api_key = state.settings_mgr.first_api_key(&target.key_accounts);
    if target.provider.requires_api_key() && api_key.is_empty() {
        return Err(AiError::new(ErrorClass::MissingKey, ""));
    }
    let model = ai::resolve_local_model(target.provider, &target.model, &target.base_url, &api_key).await?;
    let limits = ai::Limits::for_server(target.provider, &target.base_url);
    let request = AiRequest {
        provider: target.provider,
        base_url: target.base_url,
        api_key,
        model,
        system_prompt,
        user_prompt,
        fast,
        reasoning_effort: None,
    };
    ai::stream_request(&request, limits, &mut on_event)
        .await
        .map_err(|e| e.with_model(&request.model))
}

#[tauri::command]
async fn run_ai_stream(
    app: AppHandle,
    state: State<'_, AppState>,
    request_id: String,
    system_prompt: String,
    user_prompt: String,
    fast: bool,
) -> Result<(), String> {
    let app_clone = app.clone();
    let req_id = request_id.clone();
    let token_cell = Arc::new(AtomicU64::new(0));
    let token_for_task = token_cell.clone();
    let task = tokio::spawn(async move {
        let _cleanup = StreamCleanupGuard {
            app: app_clone.clone(),
            req_id: req_id.clone(),
            token: token_for_task.clone(),
        };
        let outcome = execute_ai(&app_clone, &req_id, &token_for_task, system_prompt, user_prompt, fast).await;
        let tok = token_for_task.load(Ordering::Acquire);
        let cancelled = tok != 0 && app_clone.state::<AppState>().streams.is_cancelled(&req_id, tok);
        if !cancelled {
            let _ = match outcome {
                Ok(()) => app_clone.emit("rital://ai-done", serde_json::json!({ "requestId": req_id })),
                Err(err) => app_clone.emit(
                    "rital://ai-error",
                    serde_json::json!({ "requestId": req_id, "error": err }),
                ),
            };
        }
    });
    let handle = task.abort_handle();
    let tok = state.streams.insert(request_id, handle.clone());
    token_cell.store(tok, Ordering::Release);
    if handle.is_finished() {
        drop(handle);
    }
    Ok(())
}

#[tauri::command]
fn cancel_ai_stream(state: State<'_, AppState>, request_id: String) {
    state.streams.cancel(&request_id);
}

#[tauri::command]
fn detect_smart_context_cmd(
    state: State<'_, AppState>,
    text: String,
    ui_language: Option<String>,
) -> Option<SmartContextDetection> {
    let lang = ui_language.unwrap_or_else(|| state.settings_mgr.get_settings().ui_language);
    extensions::detect_smart_context(&text, &lang)
}

#[tauri::command]
async fn lookup_dictionary_cmd(
    state: State<'_, AppState>,
    word: String,
) -> Result<DictionaryResult, String> {
    let glossaries = state.settings_mgr.get_settings().custom_glossaries;
    extensions::lookup_dictionary(&word, &glossaries).await
}

#[tauri::command]
async fn lookup_wikipedia_cmd(query: String) -> Result<DictionaryResult, String> {
    extensions::lookup_wikipedia(&query).await
}

/// Looks up a configured & enabled `jsonAPI` extension by its ID in saved settings (never trusts raw endpoints from IPC).
#[tauri::command]
async fn run_json_extension_cmd(
    state: State<'_, AppState>,
    extension_id: Option<String>,
    text: String,
) -> Result<String, String> {
    let id = extension_id
        .filter(|s| !s.trim().is_empty())
        .ok_or_else(|| "Extension ID is required.".to_string())?;
    let settings = state.settings_mgr.get_settings();
    let ext = settings
        .external_extensions
        .into_iter()
        .find(|e| e.id == id && e.is_enabled && e.kind == "jsonAPI")
        .ok_or_else(|| "Configured JSON extension not found or disabled.".to_string())?;
    extensions::run_json_api_extension(
        &ext.endpoint,
        ext.json_response_path.as_deref(),
        &text,
    )
    .await
}

#[tauri::command]
fn parse_glossary_cmd(content: String) -> Vec<CustomGlossaryEntry> {
    extensions::parse_glossary_csv_or_json(&content)
}

#[tauri::command]
fn get_history(state: State<'_, AppState>) -> Vec<HistoryItem> {
    state.settings_mgr.get_history()
}

#[tauri::command]
fn add_history(
    state: State<'_, AppState>,
    action_title: String,
    input_text: String,
    output_text: String,
) -> Result<(), String> {
    state
        .settings_mgr
        .add_history(action_title, input_text, output_text)
}

#[tauri::command]
fn clear_history(state: State<'_, AppState>) -> Result<(), String> {
    state.settings_mgr.clear_history()
}

#[tauri::command]
fn open_window(app: AppHandle, label: String) -> Result<(), String> {
    if let Some(win) = app.get_webview_window(&label) {
        let _ = win.show();
        let _ = win.set_focus();
    }
    Ok(())
}

#[tauri::command]
fn hide_window(app: AppHandle, label: String) -> Result<(), String> {
    if label == "radial" {
        hide_radial(&app);
        return Ok(());
    }
    if label == "quick" {
        hide_quick(&app);
        return Ok(());
    }
    if let Some(win) = app.get_webview_window(&label) {
        let _ = win.hide();
    }
    Ok(())
}

#[tauri::command]
fn get_app_version(app: AppHandle) -> String {
    app.package_info().version.to_string()
}

#[tauri::command]
async fn check_for_updates(app: AppHandle) -> Result<update::UpdateCheckResult, String> {
    let ver = app.package_info().version.to_string();
    update::check_github_updates(&ver).await
}

#[tauri::command]
async fn install_update(url: String) -> Result<(), String> {
    update::download_and_launch_update(&url).await
}

#[tauri::command]
fn get_launch_at_login() -> bool {
    win_system::get_launch_at_login()
}

#[tauri::command]
fn set_launch_at_login(app: AppHandle, enabled: bool) -> Result<bool, String> {
    let applied = win_system::set_launch_at_login(enabled)?;
    apply_settings(&app, |s| {
        s.launch_at_login = applied;
    });
    Ok(applied)
}

#[tauri::command]
fn set_radial_pinned(state: State<'_, AppState>, pinned: bool) {
    state.hooks.radial_pinned.store(pinned, Ordering::Relaxed);
}

#[tauri::command]
fn set_radial_typing(app: AppHandle, state: State<'_, AppState>, typing: bool) {
    state.hooks.radial_typing.store(typing, Ordering::Relaxed);
    let hwnd_raw = state.hooks.radial_hwnd.load(Ordering::Relaxed);
    win_system::set_window_no_activate(hwnd_raw, !typing);
    if typing {
        if let Some(radial) = app.get_webview_window("radial") {
            let _ = radial.set_focus();
        }
    }
}

#[tauri::command]
fn popup_layout(app: AppHandle, session: u64, width: f64, height: f64) {
    layout_popup(&app, session, width, height);
}

#[tauri::command]
fn get_hotkey_errors(state: State<'_, AppState>) -> Vec<String> {
    state.hotkey_errors.lock().unwrap_or_else(|e| e.into_inner()).clone()
}

/// Puts the full panel beside the point, inside that screen (mixed-DPI safe).
fn open_quick_near(app: &AppHandle, x: i32, y: i32, payload: serde_json::Value) {
    let Some(quick) = app.get_webview_window("quick") else {
        return;
    };
    let (mx, my, mw, mh) = work_area_for_point(x, y);
    let target_scale = scale_at(app, x, y);
    let src_scale = quick.scale_factor().ok().filter(|s| *s > 0.2).unwrap_or(target_scale);
    let cur_size = quick.outer_size().unwrap_or(PhysicalSize { width: 520, height: 600 });
    let logical_w = (cur_size.width as f64 / src_scale).min(mw as f64 / target_scale - 24.0).max(260.0);
    let logical_h = (cur_size.height as f64 / src_scale).min(mh as f64 / target_scale - 24.0).max(240.0);
    let est_w = (logical_w * target_scale).round() as i32;
    let est_h = (logical_h * target_scale).round() as i32;
    let est_px = (x - est_w / 2).clamp(mx + 12, (mx + mw - est_w - 12).max(mx + 12));
    let est_py = (y - 40).clamp(my + 12, (my + mh - est_h - 12).max(my + 12));

    let _ = quick.set_position(PhysicalPosition::new(est_px, est_py));
    let _ = quick.set_size(LogicalSize::new(logical_w, logical_h));

    let actual = quick.outer_size().unwrap_or(PhysicalSize {
        width: est_w.max(1) as u32,
        height: est_h.max(1) as u32,
    });
    let px = (x - actual.width as i32 / 2).clamp(
        mx + 12,
        (mx + mw - actual.width as i32 - 12).max(mx + 12),
    );
    let py = (y - 40).clamp(
        my + 12,
        (my + mh - actual.height as i32 - 12).max(my + 12),
    );
    let _ = quick.set_position(PhysicalPosition::new(px, py));
    let _ = quick.show();
    let _ = quick.set_focus();
    let _ = quick.emit("rital://open-quick", payload);
}

/// "Expand": the full panel takes over the popup's text and result.
#[tauri::command]
fn expand_popup(app: AppHandle, payload: serde_json::Value) {
    let (x, y) = window_rect(&app, "radial")
        .map(|r| (r.x + r.w / 2, r.y))
        .or_else(win_system::get_cursor_pos)
        .unwrap_or((600, 380));
    hide_radial_internal(&app, false, false);
    open_quick_near(&app, x, y, payload);
}

struct BubbleDragGuard {
    app: AppHandle,
    hooks: HookSharedState,
    ignored_cursor: bool,
}

impl Drop for BubbleDragGuard {
    fn drop(&mut self) {
        if self.ignored_cursor {
            if let Some(bubble) = self.app.get_webview_window("bubble") {
                let _ = bubble.set_ignore_cursor_events(false);
            }
        }
        self.hooks.bubble_dragging.store(false, Ordering::Release);
        self.hooks.bubble_drag_active.store(false, Ordering::Release);
    }
}

#[tauri::command]
fn begin_bubble_drag(app: AppHandle, state: State<'_, AppState>) -> Result<(), String> {
    if state
        .hooks
        .bubble_drag_active
        .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
        .is_err()
    {
        return Ok(());
    }
    let Some(start) = win_system::get_cursor_pos() else {
        state.hooks.bubble_drag_active.store(false, Ordering::Release);
        return Ok(());
    };
    let hooks = state.hooks.clone();
    let app_clone = app.clone();
    std::thread::spawn(move || {
        let mut guard = BubbleDragGuard {
            app: app_clone.clone(),
            hooks,
            ignored_cursor: false,
        };
        let Some(bubble) = app_clone.get_webview_window("bubble") else {
            return;
        };
        let win_size = bubble.outer_size().unwrap_or(PhysicalSize { width: 56, height: 56 });
        let mut half_w = win_size.width as i32 / 2;
        let mut half_h = win_size.height as i32 / 2;
        let mut dragged = false;
        let mut last = start;
        let mut last_probe_ms: u64 = 0;
        let mut last_has_target = false;

        let drag_to_select = app_clone
            .try_state::<AppState>()
            .map(|s| s.settings_mgr.get_settings().drag_bubble_to_select_text)
            .unwrap_or(true);

        loop {
            if !win_system::is_left_mouse_down() {
                break;
            }
            if let Some((cx, cy)) = win_system::get_cursor_pos() {
                last = (cx, cy);
                let dist = (((cx - start.0).pow(2) + (cy - start.1).pow(2)) as f64).sqrt();
                if !dragged && dist > 8.0 {
                    dragged = true;
                    guard.hooks.bubble_dragging.store(true, Ordering::Relaxed);
                    hide_radial(&app_clone);
                    let _ = bubble.set_ignore_cursor_events(true);
                    guard.ignored_cursor = true;
                    // Resize bubble window to 96x96 logical (scaled by DPI) BEFORE centering on cursor
                    // so the 44px crosshair stays centered under the cursor without snapping to an edge.
                    let drag_scale = scale_at(&app_clone, cx, cy);
                    let drag_px = (96.0 * drag_scale).round().max(48.0) as u32;
                    let _ = bubble.set_size(PhysicalSize::new(drag_px, drag_px));
                    let actual = bubble.outer_size().unwrap_or(PhysicalSize {
                        width: drag_px,
                        height: drag_px,
                    });
                    half_w = actual.width as i32 / 2;
                    half_h = actual.height as i32 / 2;
                    let _ = bubble.emit(
                        "rital://bubble-drag-state",
                        serde_json::json!({ "dragging": true, "targeting": drag_to_select, "hasTarget": false }),
                    );
                }
                if dragged {
                    let cur_scale = scale_at(&app_clone, cx, cy);
                    let desired_px = (96.0 * cur_scale).round().max(48.0) as u32;
                    if let Ok(cur_sz) = bubble.outer_size() {
                        if cur_sz.width.abs_diff(desired_px) > 2 || cur_sz.height.abs_diff(desired_px) > 2 {
                            let _ = bubble.set_size(PhysicalSize::new(desired_px, desired_px));
                            let updated = bubble.outer_size().unwrap_or(PhysicalSize {
                                width: desired_px,
                                height: desired_px,
                            });
                            half_w = updated.width as i32 / 2;
                            half_h = updated.height as i32 / 2;
                        }
                    }
                    let _ = bubble.set_position(PhysicalPosition::new(cx - half_w, cy - half_h));
                    if drag_to_select {
                        let now_ms = win_system::now_epoch_ms();
                        if now_ms.saturating_sub(last_probe_ms) >= 120 {
                            last_probe_ms = now_ms;
                            let preview = win_system::probe_hover_target_at_point(cx, cy);
                            let has_target = preview.is_some();
                            if has_target != last_has_target {
                                last_has_target = has_target;
                                let _ = bubble.emit(
                                    "rital://bubble-drag-state",
                                    serde_json::json!({
                                        "dragging": true,
                                        "targeting": true,
                                        "hasTarget": has_target,
                                        "preview": preview.unwrap_or_default()
                                    }),
                                );
                            }
                        }
                    }
                }
            }
            std::thread::sleep(std::time::Duration::from_millis(8));
        }

        if guard.ignored_cursor {
            let _ = bubble.set_ignore_cursor_events(false);
            guard.ignored_cursor = false;
        }
        guard.hooks.bubble_dragging.store(false, Ordering::Relaxed);
        let _ = bubble.emit(
            "rital://bubble-drag-state",
            serde_json::json!({ "dragging": false, "targeting": false, "hasTarget": false }),
        );

        let (rx, ry) = last;
        let (mx, my, mw, mh) = work_area_for_point(rx, ry);

        if !dragged {
            let open = guard.hooks.radial_visible.load(Ordering::Relaxed);
            if open {
                hide_radial(&app_clone);
                return;
            }
            let selected = capture_selected_text_safely(true);
            let editable = win_system::focused_is_editable();
            show_popup(&app_clone, selected, Origin::Bubble, editable);
            return;
        }

        // Dropped near left or right screen edge -> re-dock bubble and save position
        let near_left = rx <= mx + 76;
        let near_right = rx >= mx + mw - 76;
        if near_left || near_right || !drag_to_select {
            let new_edge = if rx < mx + mw / 2 { "left" } else { "right" };
            let new_ratio = ((ry - my) as f64 / mh.max(1) as f64).clamp(0.08, 0.90);
            let restore_scale = scale_at(&app_clone, rx, ry);
            let restore_px = (56.0 * restore_scale).round().max(24.0) as u32;
            let _ = bubble.set_size(PhysicalSize::new(restore_px, restore_px));
            apply_settings(&app_clone, |s| {
                s.bubble_edge = new_edge.to_string();
                s.bubble_vertical_ratio = new_ratio;
            });
            position_bubble_at_edge(&app_clone, new_edge, new_ratio, true, Some((rx, ry)));
            return;
        }

        // Dropped over text -> hide bubble briefly so ElementFromPoint hits underlying app
        let _ = bubble.hide();
        std::thread::sleep(std::time::Duration::from_millis(24));

        let mut captured = win_system::capture_paragraph_at_point(rx, ry).unwrap_or_default();
        let mut editable = Some(false);
        // Inspect the window at (rx, ry) AND embedded terminal / password guards BEFORE triple-click / Ctrl+C.
        let safe_to_triple_click = captured.trim().is_empty()
            && !win_system::is_point_interactive_control(rx, ry)
            && !win_system::is_point_password_field(rx, ry)
            && !win_system::is_focused_password_field()
            && !win_system::is_point_terminal_app(rx, ry)
            && !win_system::is_point_embedded_terminal(rx, ry)
            && !win_system::is_foreground_terminal_app()
            && !win_system::is_focus_in_embedded_terminal()
            && !win_system::point_is_creative_app(rx, ry)
            && !win_system::foreground_is_creative_app()
            // Triple-click + Ctrl+C is only safe over a real text control.
            && win_system::point_is_text_control(rx, ry);

        if safe_to_triple_click {
            captured = win_system::copy_selection_preserving_clipboard(|| {
                win_system::send_triple_click_at(rx, ry);
                std::thread::sleep(std::time::Duration::from_millis(60));
            })
            .unwrap_or_default();
            editable = win_system::focused_is_editable();
        }

        let restore_scale = scale_at(&app_clone, start.0, start.1);
        let restore_px = (56.0 * restore_scale).round().max(24.0) as u32;
        let _ = bubble.set_size(PhysicalSize::new(restore_px, restore_px));
        if let Some(state) = app_clone.try_state::<AppState>() {
            let s = state.settings_mgr.get_settings();
            position_bubble_at_edge(
                &app_clone,
                &s.bubble_edge,
                s.bubble_vertical_ratio,
                s.show_floating_bubble,
                Some(start),
            );
        }

        show_popup(&app_clone, captured, Origin::Drop(rx, ry), editable);
    });
    Ok(())
}

#[tauri::command]
async fn capture_paragraph_at_cursor(app: AppHandle, x: i32, y: i32) -> Result<(), String> {
    let (text, editable) = tokio::task::spawn_blocking(move || {
        let mut t = win_system::capture_paragraph_at_point(x, y).unwrap_or_default();
        if t.trim().is_empty() {
            t = capture_selected_text_safely(true);
        }
        let ed = win_system::focused_is_editable();
        (t, ed)
    })
    .await
    .map_err(|e| e.to_string())?;
    if !text.trim().is_empty() {
        show_popup(&app, text, Origin::Cursor(x, y), editable);
    }
    Ok(())
}

#[tauri::command]
async fn replace_selected_text(app: AppHandle, state: State<'_, AppState>, text: String) -> Result<(), String> {
    let prev_hwnd = state.hooks.prev_foreground_hwnd.load(Ordering::Relaxed);
    if win_system::window_is_creative_app(prev_hwnd) {
        return Err("Replace is not available in this program.".into());
    }
    tokio::task::spawn_blocking(move || {
        win_system::paste_text_preserving_clipboard(&text, || {
            hide_radial_internal(&app, false, false);
            hide_quick(&app);
            win_system::restore_foreground_hwnd(prev_hwnd);
        })
    })
    .await
    .map_err(|e| e.to_string())?
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_global_shortcut::Builder::new().build())
        .plugin(tauri_plugin_clipboard_manager::init())
        .plugin(tauri_plugin_opener::init())
        .on_window_event(|window, event| {
            if let WindowEvent::CloseRequested { api, .. } = event {
                api.prevent_close();
                let label = window.label();
                if label == "radial" {
                    hide_radial(window.app_handle());
                } else if label == "quick" {
                    hide_quick(window.app_handle());
                } else {
                    let _ = window.hide();
                }
            }
        })
        .setup(|app| {
            let config_dir = app
                .path()
                .app_config_dir()
                .unwrap_or_else(|_| std::path::PathBuf::from("."));
            let is_first_run = !config_dir.join("settings.json").exists();
            let catalog = CatalogStore::new(config_dir.clone());
            let settings_mgr = SettingsManager::new(config_dir);
            settings_mgr.remember_key_base_urls();
            if !is_first_run {
                let target = ai_request::resolve_target(&settings_mgr.get_settings(), &catalog.get());
                settings_mgr.migrate_keyless_provider(&target.key_accounts);
            }
            let initial_settings = settings_mgr.get_settings();

            let hooks = HookSharedState {
                auto_popup_enabled: Arc::new(AtomicBool::new(initial_settings.auto_popup_on_text_selection)),
                bubble_dragging: Arc::new(AtomicBool::new(false)),
                bubble_drag_active: Arc::new(AtomicBool::new(false)),
                radial_visible: Arc::new(AtomicBool::new(false)),
                radial_pinned: Arc::new(AtomicBool::new(false)),
                radial_typing: Arc::new(AtomicBool::new(false)),
                radial_hwnd: Arc::new(AtomicIsize::new(0)),
                bubble_hwnd: Arc::new(AtomicIsize::new(0)),
                quick_hwnd: Arc::new(AtomicIsize::new(0)),
                settings_hwnd: Arc::new(AtomicIsize::new(0)),
                radial_shown_ms: Arc::new(AtomicU64::new(0)),
                prev_foreground_hwnd: Arc::new(AtomicIsize::new(0)),
            };

            app.manage(AppState {
                settings_mgr,
                cache: TranslationCache::new(300),
                streams: StreamRegistry::new(),
                tests: StreamRegistry::new(),
                catalog,
                sign_in_cancel: Mutex::new(Arc::new(AtomicBool::new(false))),
                manual_verifier: Mutex::new(None),
                hooks: hooks.clone(),
                popup: Mutex::new(PopupSession::default()),
                hotkey_errors: Mutex::new(Vec::new()),
                tray: Mutex::new(None),
            });

            // Apply Win32 overlay styles & record all window HWNDs for local hook hit-testing
            #[cfg(target_os = "windows")]
            for label in ["bubble", "radial", "quick", "settings"] {
                if let Some(win) = app.get_webview_window(label) {
                    if let Ok(hwnd) = win.hwnd() {
                        let raw = hwnd.0 as isize;
                        match label {
                            "bubble" => {
                                win_system::apply_overlay_styles(raw);
                                hooks.bubble_hwnd.store(raw, Ordering::Relaxed);
                            }
                            "radial" => {
                                win_system::apply_overlay_styles(raw);
                                hooks.radial_hwnd.store(raw, Ordering::Relaxed);
                            }
                            "quick" => hooks.quick_hwnd.store(raw, Ordering::Relaxed),
                            "settings" => hooks.settings_hwnd.store(raw, Ordering::Relaxed),
                            _ => {}
                        }
                    }
                }
            }

            position_bubble_at_edge(
                app.handle(),
                &initial_settings.bubble_edge,
                initial_settings.bubble_vertical_ratio,
                initial_settings.show_floating_bubble,
                None,
            );

            if is_first_run {
                if let Some(settings_win) = app.get_webview_window("settings") {
                    let _ = settings_win.show();
                    let _ = settings_win.set_focus();
                }
            }

            let app_sel = app.handle().clone();
            app.listen("rital://native-selection", move |ev| {
                let app_work = app_sel.clone();
                let payload = ev.payload().to_string();
                std::thread::spawn(move || {
                    let Ok(val) = serde_json::from_str::<serde_json::Value>(&payload) else {
                        return;
                    };
                    let x = val.get("x").and_then(|v| v.as_i64()).unwrap_or(500) as i32;
                    let y = val.get("y").and_then(|v| v.as_i64()).unwrap_or(320) as i32;
                    if let Some(st) = app_work.try_state::<AppState>() {
                        if !st.hooks.auto_popup_enabled.load(Ordering::Relaxed)
                            || st.hooks.bubble_dragging.load(Ordering::Relaxed)
                        {
                            return;
                        }
                    }
                    let text = capture_selected_text_safely(false);
                    if selection_text::is_meaningful_selection(&text) {
                        let editable = win_system::focused_is_editable();
                        show_popup(&app_work, text, Origin::Cursor(x, y), editable);
                    }
                });
            });

            let app_dismiss = app.handle().clone();
            app.listen("rital://native-dismiss-radial", move |_| {
                hide_radial(&app_dismiss);
            });

            // Localized System Tray with CheckMenuItems synced with ui_language and settings
            let labels = tray_labels(&initial_settings.ui_language);
            let open_quick = MenuItem::with_id(app, "open_quick", labels.open_quick, true, None::<&str>)?;
            let toggle_bubble = CheckMenuItem::with_id(
                app,
                "toggle_bubble",
                labels.toggle_bubble,
                true,
                initial_settings.show_floating_bubble,
                None::<&str>,
            )?;
            let toggle_auto = CheckMenuItem::with_id(
                app,
                "toggle_auto",
                labels.toggle_auto,
                true,
                initial_settings.auto_popup_on_text_selection,
                None::<&str>,
            )?;
            let toggle_startup = CheckMenuItem::with_id(
                app,
                "toggle_startup",
                labels.toggle_startup,
                true,
                win_system::get_launch_at_login(),
                None::<&str>,
            )?;
            let check_updates = MenuItem::with_id(app, "check_updates", labels.check_updates, true, None::<&str>)?;
            let open_settings = MenuItem::with_id(app, "open_settings", labels.open_settings, true, None::<&str>)?;
            let quit_item = MenuItem::with_id(app, "quit", labels.quit, true, None::<&str>)?;
            let menu = Menu::with_items(
                app,
                &[
                    &open_quick,
                    &toggle_bubble,
                    &toggle_auto,
                    &toggle_startup,
                    &check_updates,
                    &open_settings,
                    &quit_item,
                ],
            )?;
            *app.state::<AppState>().tray.lock().unwrap_or_else(|e| e.into_inner()) = Some(TrayControls {
                open_quick,
                toggle_bubble,
                toggle_auto,
                toggle_startup,
                check_updates,
                open_settings,
                quit_item,
            });

            let mut tray_builder = TrayIconBuilder::new()
                .tooltip("RitalAI Translate")
                .menu(&menu)
                .on_tray_icon_event(|tray, event| {
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        ..
                    } = event
                    {
                        let app = tray.app_handle();
                        if let Some(w) = app.get_webview_window("quick") {
                            let _ = w.show();
                            let _ = w.set_focus();
                        }
                    }
                })
                .on_menu_event(|app, event| match event.id().as_ref() {
                    "open_quick" => {
                        if let Some(w) = app.get_webview_window("quick") {
                            let _ = w.show();
                            let _ = w.set_focus();
                        }
                    }
                    "toggle_bubble" => {
                        if let Some(state) = app.try_state::<AppState>() {
                            if let Ok(s) = state.settings_mgr.update_settings(|s| {
                                s.show_floating_bubble = !s.show_floating_bubble;
                            }) {
                                position_bubble_at_edge(
                                    app,
                                    &s.bubble_edge,
                                    s.bubble_vertical_ratio,
                                    s.show_floating_bubble,
                                    None,
                                );
                                sync_tray_menu(app, &s);
                                let _ = app.emit("rital://settings-updated", s);
                            }
                        }
                    }
                    "toggle_auto" => {
                        apply_settings(app, |s| {
                            s.auto_popup_on_text_selection = !s.auto_popup_on_text_selection;
                        });
                    }
                    "toggle_startup" => {
                        let next = !win_system::get_launch_at_login();
                        let applied = win_system::set_launch_at_login(next).unwrap_or(next);
                        apply_settings(app, |s| {
                            s.launch_at_login = applied;
                        });
                    }
                    "check_updates" => {
                        if let Some(w) = app.get_webview_window("settings") {
                            let _ = w.show();
                            let _ = w.set_focus();
                            let _ = w.emit("rital://open-updates-tab", ());
                        }
                    }
                    "open_settings" => {
                        if let Some(w) = app.get_webview_window("settings") {
                            let _ = w.show();
                            let _ = w.set_focus();
                        }
                    }
                    "quit" => {
                        app.exit(0);
                    }
                    _ => {}
                });

            if let Some(icon) = app.default_window_icon() {
                tray_builder = tray_builder.icon(icon.clone());
            }
            let _ = tray_builder.build(app)?;

            register_global_hotkeys(app.handle(), &initial_settings);
            win_system::start_global_hooks(app.handle().clone(), hooks);

            let app_catalog = app.handle().clone();
            tauri::async_runtime::spawn(async move {
                tokio::time::sleep(std::time::Duration::from_secs(10)).await;
                loop {
                    let state = app_catalog.state::<AppState>();
                    let store = &state.catalog;
                    if store.begin_refresh(std::time::SystemTime::now()) {
                        if let Some(raw) = ai::download_catalog().await {
                            if store.accept_remote(&raw) {
                                let _ = app_catalog.emit("rital://catalog-updated", ());
                            }
                        }
                    }
                    tokio::time::sleep(std::time::Duration::from_secs(6 * 60 * 60)).await;
                }
            });

            if initial_settings.auto_check_updates {
                let app_upd = app.handle().clone();
                tauri::async_runtime::spawn(async move {
                    tokio::time::sleep(std::time::Duration::from_secs(5)).await;
                    let ver = app_upd.package_info().version.to_string();
                    if let Ok(res) = update::check_github_updates(&ver).await {
                        if res.has_update {
                            let _ = app_upd.emit("rital://update-available", res);
                        }
                    }
                });
            }

            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_settings,
            save_settings,
            has_provider_key,
            delete_api_key,
            copy_key_to_profile,
            identify_key,
            test_pasted_key,
            get_catalog,
            fetch_models,
            test_connection,
            cancel_connection_test,
            openrouter_sign_in,
            openrouter_sign_in_cancel,
            openrouter_sign_in_manual_start,
            openrouter_sign_in_manual_finish,
            openrouter_sign_out,
            translate_free,
            run_ai_stream,
            cancel_ai_stream,
            detect_smart_context_cmd,
            lookup_dictionary_cmd,
            lookup_wikipedia_cmd,
            run_json_extension_cmd,
            parse_glossary_cmd,
            get_history,
            add_history,
            clear_history,
            open_window,
            hide_window,
            get_app_version,
            set_radial_pinned,
            set_radial_typing,
            popup_layout,
            expand_popup,
            get_hotkey_errors,
            begin_bubble_drag,
            check_for_updates,
            install_update,
            get_launch_at_login,
            set_launch_at_login,
            capture_paragraph_at_cursor,
            replace_selected_text,
        ])
        .run(tauri::generate_context!())
        .expect("error while running RitalAI");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn merge_frontend_settings_preserves_rust_owned_fields() {
        let mut prev = AppSettings::default();
        prev.key_base_urls.insert("custom".into(), "https://vault.example/v1".into());
        prev.openrouter_signed_in = true;

        let mut submitted = AppSettings::default();
        submitted.key_base_urls.clear();
        submitted.openrouter_signed_in = false;
        submitted.ui_language = "en".into();

        let merged = merge_frontend_settings(&prev, submitted);
        assert_eq!(merged.key_base_urls.get("custom").map(String::as_str), Some("https://vault.example/v1"));
        assert!(merged.openrouter_signed_in);
        assert_eq!(merged.ui_language, "en");
    }

    #[test]
    fn tray_labels_localize_arabic_and_english() {
        let ar = tray_labels("ar");
        assert_eq!(ar.open_settings, "الإعدادات");
        let en = tray_labels("en");
        assert_eq!(en.open_settings, "Settings");
    }

    #[tokio::test]
    async fn stream_registry_suppresses_post_cancel_events_and_cleans_up() {
        let reg = StreamRegistry::new();
        let task = tokio::spawn(async {
            tokio::time::sleep(std::time::Duration::from_secs(10)).await;
        });
        let tok = reg.insert("req-1".into(), task.abort_handle());
        assert!(!reg.is_cancelled("req-1", tok));
        reg.cancel("req-1");
        assert!(reg.is_cancelled("req-1", tok));
        assert!(!reg.remove_if_token("req-1", tok));

        // Re-inserting the same ID clears the prior cancelled marker
        let task2 = tokio::spawn(async {});
        let tok2 = reg.insert("req-1".into(), task2.abort_handle());
        assert!(!reg.is_cancelled("req-1", tok2));
        assert!(reg.remove_if_token("req-1", tok2));
    }
}
