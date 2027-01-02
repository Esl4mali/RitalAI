pub mod ai;
pub mod app_ids;
pub use ritalai_core::ai_error;
pub mod ai_request;
pub use ritalai_core::auto_failover as auto_engine;
mod bubble;
pub mod catalog;
pub mod clipboard_watch;
pub mod extensions;
pub mod models;
pub mod oauth;
mod ocr;
mod popup;
mod screen;
pub use ritalai_core::selection_text;
pub mod settings;
#[cfg(target_os = "windows")]
mod single_instance;
pub mod translate;
pub mod update;
pub mod url_policy;
pub mod win_system;

use ai::{StreamEvent, StreamRegistry};
use ai_error::{AiError, ErrorClass};
use ai_request::AiRequest;
use catalog::{Catalog, CatalogStore};
use ritalai_core::prompt::{BuiltPrompt, PromptRequest};
use models::{
    AIProvider, AppSettings, CustomGlossaryEntry, DictionaryResult, HistoryItem, ModelInfo,
    MorphRect, OpenQuickPayload, OpenRadialPayload, RadialClosingPayload, SmartContextDetection,
    TestConnectionResult, TranslationEngine, TranslationLanguage,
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
    screenshot: MenuItem<Wry>,
    translate_screen: MenuItem<Wry>,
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
    pub streams: Arc<StreamRegistry>,
    /// Connection tests live apart from user requests, so testing never cancels one.
    pub tests: StreamRegistry,
    pub catalog: CatalogStore,
    /// Cancel flag of the browser sign-in that is waiting right now.
    pub sign_in_cancel: Mutex<Arc<AtomicBool>>,
    /// PKCE verifier of the paste-a-code sign-in. Memory only, never logged.
    pub manual_verifier: Mutex<Option<String>>,
    pub hooks: HookSharedState,
    popup: Mutex<PopupSession>,
    /// Pending `expand_popup` -> `quick_painted` handoff.
    quick_handoff_pending: Mutex<Option<u64>>,
    quick_handoff_seq: AtomicU64,
    /// The newest screen capture waiting for its picture; an older one stops waiting.
    ocr_capture_gen: AtomicU64,
    last_snip: Mutex<Option<Vec<u8>>>,
    /// The screen being translated. Memory only, and gone when its window closes.
    screen: Mutex<ScreenSession>,
    /// Monotonic drag ID so stale hover probes never emit after release.
    bubble_drag_gen: AtomicU64,
    /// Shortcuts that could not be registered, shown in settings.
    hotkey_errors: Mutex<Vec<String>>,
    tray: Mutex<Option<TrayControls>>,
}

/// The picture that screen translation reads from. `id` goes up on every capture.
#[derive(Default)]
struct ScreenSession {
    id: u64,
    picture: Option<screen::Picture>,
    error: Option<String>,
    /// Gets the keyboard back when the window closes.
    previous: isize,
}

/// The popup being shown. `generation` goes up on every open and hide, so late work is dropped.
#[derive(Default)]
struct PopupSession {
    generation: u64,
    shown: bool,
    from_bubble: bool,
    anchor: Option<popup::Anchor>,
    /// The bubble rectangle the popup grows out of (physical pixels).
    morph_from_bubble: Option<popup::Rect>,
    /// Logical offset of the bubble orb relative to `radial`'s top-left.
    morph_from: Option<models::MorphFrom>,
    reduce_motion: bool,
    bubble_hidden: bool,
    closing: bool,
    /// The icon itself turned into the bar, and folds back into it.
    bar: bool,
}

struct TrayLabels {
    open_quick: &'static str,
    screenshot: &'static str,
    translate_screen: &'static str,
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
            screenshot: "لقطة شاشة",
            translate_screen: "ترجمة الشاشة",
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
            screenshot: "Screenshot",
            translate_screen: "Translate Screen",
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
    let _ = tray.screenshot.set_text(labels.screenshot);
    let _ = tray.translate_screen.set_text(labels.translate_screen);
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
    // The icon's own size, never the window's: Windows may report a wider one.
    let side = (bubble::SIZE * scale_at(app, mx + mw / 2, my + mh / 2)).round() as i32;
    let ratio = vertical_ratio.clamp(0.08, 0.90);
    let x = if edge == "left" { mx } else { (mx + mw - side).max(mx) };
    let y = (my + ((mh - side).max(0) as f64 * ratio).round() as i32).clamp(my, (my + mh - side).max(my));
    let position = PhysicalPosition::new(x, y);

    // Moving first lets Windows switch to that monitor's scale, which may resize and shift it.
    let _ = bubble.set_position(position);
    let _ = bubble.set_size(PhysicalSize::new(side as u32, side as u32));
    let _ = bubble.set_position(position);

    if visible {
        let _ = bubble.show();
        // Showing a window resets these styles, and another topmost window may be above it by now.
        if let Some(state) = app.try_state::<AppState>() {
            win_system::apply_overlay_styles(state.hooks.bubble_hwnd.load(Ordering::Relaxed));
        }
    } else {
        let _ = bubble.hide();
    }
}

/// Puts the icon back on its edge after any popup, unless a popup it opened is still up.
/// Asks the window itself, so an icon that got lost on the way always returns.
fn bring_back_bubble(app: &AppHandle, land: bool) {
    let app_m = app.clone();
    let _ = app.run_on_main_thread(move || {
        let (Some(state), Some(icon)) = (app_m.try_state::<AppState>(), app_m.get_webview_window("bubble")) else {
            return;
        };
        let settings = state.settings_mgr.get_settings();
        let replaced = state.popup.lock().unwrap_or_else(|e| e.into_inner()).bubble_hidden;
        // A drag moves and shows the icon by itself.
        if !settings.show_floating_bubble || replaced || state.hooks.bubble_drag_active.load(Ordering::Relaxed) {
            return;
        }
        if !icon.is_visible().unwrap_or(false) {
            position_bubble_at_edge(&app_m, &settings.bubble_edge, settings.bubble_vertical_ratio, true, None);
        }
        if land {
            let _ = icon.emit("rital://bubble-land", ());
        }
    });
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
    /// Text merely got selected somewhere; nothing is sent until the user picks an action.
    Selection(i32, i32),
    /// Dropped on a paragraph; the popup opens under it when Windows tells where it is.
    Drop(i32, i32, Option<bubble::Area>),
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
        Origin::Cursor(x, y) | Origin::Selection(x, y) | Origin::Drop(x, y, _) => (x, y),
        Origin::Bubble => bubble
            .map(|r| (r.x + r.w / 2, r.y + r.h / 2))
            .or_else(win_system::get_cursor_pos)
            .unwrap_or((600, 380)),
    };
    let (mx, my, mw, mh) = work_area_for_point(x, y);
    let work = popup::Rect { x: mx, y: my, w: mw, h: mh };
    let scale = scale_at(app, x, y);
    let anchor = match (bubble, origin) {
        (Some(rect), _) => popup::bar_at_bubble(rect, work, scale),
        (None, Origin::Drop(_, _, Some((left, top, w, h)))) => {
            popup::under_target(popup::Rect { x: left, y: top, w, h }, work, scale)
        }
        _ => popup::beside_cursor(x, y, work, scale, settings.ui_language == "ar"),
    };

    hide_radial_internal(app, false, false);
    let reduce_motion = win_system::get_system_reduce_motion();
    let initial_morph_from = bubble.map(|b| {
        let est_rect = popup::place(&anchor, 360.0, 72.0);
        popup::morph_from_bubble(b, est_rect, scale)
    });
    let generation = {
        let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
        session.generation += 1;
        session.shown = false;
        // The icon leaves the screen while a popup it opened is up.
        session.from_bubble = origin == Origin::Bubble || is_drop;
        session.anchor = Some(anchor);
        session.morph_from_bubble = bubble;
        session.morph_from = initial_morph_from;
        session.reduce_motion = reduce_motion;
        session.bubble_hidden = false;
        session.closing = false;
        session.bar = origin == Origin::Bubble;
        session.generation
    };
    // The side of the window the card grows from; centred under a paragraph.
    let edge = match anchor.x {
        popup::EdgeX::Left(_) => Some("left".to_string()),
        popup::EdgeX::Right(_) => Some("right".to_string()),
        popup::EdgeX::Center(_) => None,
    };
    let (max_width, max_height) = popup::max_size(&anchor);
    let auto_translate = settings.auto_translate
        && !text.trim().is_empty()
        && !matches!(origin, Origin::Bubble | Origin::Selection(..));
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
            generation,
            is_drop,
            editable,
            max_width,
            max_height,
            edge,
            morph_from: initial_morph_from,
            reduce_motion,
            bar: origin == Origin::Bubble,
            grows_up: matches!(anchor.y, popup::EdgeY::Bottom(_)),
            auto_translate,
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

fn hide_bubble_after_paint(app: &AppHandle, generation: u64) {
    let app_m = app.clone();
    let _ = app.run_on_main_thread(move || {
        let Some(state) = app_m.try_state::<AppState>() else {
            return;
        };
        let should_hide = {
            let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
            // Every popup reports its first paint; only one opened from the icon replaces it.
            if session.generation == generation
                && session.from_bubble
                && session.shown
                && !session.closing
                && !session.bubble_hidden
                && state.hooks.radial_visible.load(Ordering::Relaxed)
            {
                session.bubble_hidden = true;
                true
            } else {
                false
            }
        };
        if should_hide {
            if let Some(b) = app_m.get_webview_window("bubble") {
                let _ = b.hide();
                let _ = b.emit("rital://bubble-away", ());
            }
        }
    });
}

fn finalize_popup_close(app: &AppHandle, generation: u64) {
    let app_m = app.clone();
    let _ = app.run_on_main_thread(move || {
        let Some(state) = app_m.try_state::<AppState>() else {
            return;
        };
        let (from_bubble, was_bar) = {
            let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
            if session.generation != generation || !session.closing {
                return;
            }
            let was_from_bubble = session.from_bubble;
            let was_bar = std::mem::take(&mut session.bar);
            session.closing = false;
            session.from_bubble = false;
            session.bubble_hidden = false;
            (was_from_bubble, was_bar)
        };
        // The bar has already folded into the icon; only the menu's icon hops.
        bring_back_bubble(&app_m, from_bubble && !was_bar);
        if let Some(radial) = app_m.get_webview_window("radial") {
            let _ = radial.hide();
        }
        let _ = app_m.emit("rital://radial-hidden", ());
    });
}

fn finish_quick_handoff(app: &AppHandle, expected_id: Option<u64>) {
    let app_m = app.clone();
    let _ = app.run_on_main_thread(move || {
        let Some(state) = app_m.try_state::<AppState>() else {
            return;
        };
        let pending = {
            let mut guard = state.quick_handoff_pending.lock().unwrap_or_else(|e| e.into_inner());
            match (*guard, expected_id) {
                (Some(id), Some(exp)) if id != exp => None,
                (Some(entry), _) => {
                    *guard = None;
                    Some(entry)
                }
                (None, _) => None,
            }
        };
        if pending.is_some() {
            bring_back_bubble(&app_m, false);
            if let Some(radial) = app_m.get_webview_window("radial") {
                let _ = radial.hide();
            }
            let _ = app_m.emit("rital://radial-hidden", ());
        }
    });
}

/// Sizes and places the popup ONCE at its final rect, then shows it if it is new.
fn layout_popup(app: &AppHandle, generation: u64, width: f64, height: f64) {
    let (Some(state), Some(radial)) = (app.try_state::<AppState>(), app.get_webview_window("radial")) else {
        return;
    };
    let (anchor, first, from_bubble, bubble_rect, rect) = {
        let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
        let Some(anchor) = session.anchor.filter(|_| session.generation == generation) else {
            return;
        };
        let rect = popup::place(&anchor, width, height);
        if session.shown {
            (anchor, false, false, None, rect)
        } else {
            session.shown = true;
            (anchor, true, session.from_bubble, session.morph_from_bubble, rect)
        }
    };

    let (mx, my) = (anchor.work.x, anchor.work.y);
    let (mw, mh) = (anchor.work.w, anchor.work.h);
    let position = PhysicalPosition::new(rect.x, rect.y);
    let _ = radial.set_position(position);
    let _ = radial.set_size(PhysicalSize::new(rect.w.max(1) as u32, rect.h.max(1) as u32));
    // Re-clamp in case a mixed-DPI resize adjusted outer dimensions.
    let actual_size = radial.outer_size().unwrap_or(PhysicalSize {
        width: rect.w.max(1) as u32,
        height: rect.h.max(1) as u32,
    });
    // None for the bar, which starts on the icon at the very edge.
    let margin = (anchor.margin * anchor.scale).round() as i32;
    let clamped_x = rect
        .x
        .clamp(mx + margin, (mx + mw - actual_size.width as i32 - margin).max(mx + margin));
    let clamped_y = rect
        .y
        .clamp(my + margin, (my + mh - actual_size.height as i32 - margin).max(my + margin));
    let _ = radial.set_position(PhysicalPosition::new(clamped_x, clamped_y));

    if let Some(b) = bubble_rect {
        let final_rect = popup::Rect {
            x: clamped_x,
            y: clamped_y,
            w: actual_size.width as i32,
            h: actual_size.height as i32,
        };
        let morph = popup::morph_from_bubble(b, final_rect, anchor.scale);
        let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
        if session.generation == generation {
            session.morph_from = Some(morph);
        }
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
        // Tell the page the window is really on screen now with the exact bubble-relative morph
        // offset so the GPU morph starts at frame 0 with zero drift.
        let (exact_morph_from, reduce_motion) = {
            let session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
            (session.morph_from, session.reduce_motion)
        };
        let _ = app.emit_to(
            "radial",
            "rital://popup-shown",
            serde_json::json!({
                "generation": generation,
                "morphFrom": exact_morph_from,
                "reduceMotion": reduce_motion,
            }),
        );
        if from_bubble {
            // JS calls `popup_painted(generation)` on rAF; 350ms fallback ensures bubble hides
            // even if the webview stalls.
            let app_clone = app.clone();
            std::thread::spawn(move || {
                std::thread::sleep(std::time::Duration::from_millis(350));
                hide_bubble_after_paint(&app_clone, generation);
            });
        }
    }
}

fn hide_radial(app: &AppHandle) {
    hide_radial_internal(app, true, true);
}

fn hide_radial_internal(app: &AppHandle, animate: bool, restore_focus: bool) {
    let Some(state) = app.try_state::<AppState>() else {
        return;
    };
    let reduce_motion = win_system::get_system_reduce_motion();
    let window_y = window_rect(app, "radial").map(|r| r.y);
    let (generation, was_from_bubble, was_bar, bar_drop) = {
        let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
        // Already on its way out; starting over would only keep the icon away for longer.
        if animate && session.closing {
            return;
        }
        let was_from_bubble = session.from_bubble;
        let was_bar = session.bar;
        let bar_drop = match (session.morph_from_bubble, session.anchor, window_y) {
            (Some(icon), Some(anchor), Some(y)) if was_bar => popup::bar_drop(icon, y, anchor.scale),
            _ => 0.0,
        };
        session.generation += 1;
        session.shown = false;
        session.anchor = None;
        session.morph_from_bubble = None;
        session.morph_from = None;
        session.bubble_hidden = false;
        if animate {
            session.closing = true;
        } else {
            session.closing = false;
            session.from_bubble = false;
            session.bar = false;
        }
        (session.generation, was_from_bubble, was_bar, bar_drop)
    };
    let hwnd_raw = state.hooks.radial_hwnd.load(Ordering::Relaxed);
    win_system::set_window_no_activate(hwnd_raw, true);
    state.hooks.radial_visible.store(false, Ordering::Relaxed);
    let was_typing = state.hooks.radial_typing.swap(false, Ordering::Relaxed);
    if was_typing && restore_focus {
        let prev_hwnd = state.hooks.prev_foreground_hwnd.load(Ordering::Relaxed);
        win_system::restore_foreground_hwnd(prev_hwnd);
    }
    if !animate {
        bring_back_bubble(app, was_from_bubble);
        if let Some(radial) = app.get_webview_window("radial") {
            let _ = radial.hide();
        }
        let _ = app.emit("rital://radial-hidden", ());
        return;
    }

    let _ = app.emit_to(
        "radial",
        "rital://radial-closing",
        RadialClosingPayload {
            generation,
            from_bubble: was_from_bubble,
            reduce_motion,
            bar_drop,
        },
    );
    // The close motion is a fraction of the one in the settings; the bar folds for longer than the menu.
    let share = if was_bar && !reduce_motion { 700.0 } else { 220.0 };
    let close_ms = (state.settings_mgr.get_settings().motion_seconds.clamp(0.5, 1.5) * share) as u64 + 120;
    // `rital://radial-hidden` is emitted inside `finalize_popup_close` alongside `radial.hide()`.
    // JS invokes `popup_closed(generation)` after its closing motion; the timed fallback guarantees
    // bubble re-shows and radial hides even if the webview drops the animation callback.
    let app_clone = app.clone();
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(close_ms));
        finalize_popup_close(&app_clone, generation);
    });
}

fn hide_quick(app: &AppHandle) {
    if let Some(quick) = app.get_webview_window("quick") {
        let _ = quick.hide();
    }
    let _ = app.emit("rital://quick-hidden", ());
}

fn open_quick_from_shortcut(app: &AppHandle) {
    if let Some(state) = app.try_state::<AppState>() {
        let fg = win_system::get_foreground_hwnd();
        if fg != 0 {
            state.hooks.prev_foreground_hwnd.store(fg, Ordering::Relaxed);
        }
    }
    let text = capture_selected_text_safely(true);
    let editable = win_system::focused_is_editable();
    let (x, y) = win_system::get_cursor_pos().unwrap_or((600, 380));
    let payload = serde_json::to_value(OpenQuickPayload {
        text: (!text.is_empty()).then_some(text),
        editable,
        from_rect: None,
        reduce_motion: win_system::get_system_reduce_motion(),
        ..Default::default()
    })
    .unwrap_or_else(|_| serde_json::json!({}));
    open_quick_near(app, x, y, None, payload);
}

fn open_menu_from_shortcut(app: &AppHandle) {
    let text = capture_selected_text_safely(true);
    let editable = win_system::focused_is_editable();
    let (x, y) = win_system::get_cursor_pos().unwrap_or((600, 380));
    show_popup(app, text, Origin::Cursor(x, y), editable);
}

const SHOT: &str = "shot";

/// Starts the Windows screen snip and shows its picture in the viewer. Blocks: never on the main thread.
fn take_screenshot(app: &AppHandle) {
    let Some(state) = app.try_state::<AppState>() else {
        return;
    };
    let capture = state.ocr_capture_gen.fetch_add(1, Ordering::Relaxed) + 1;
    let waiting = || state.ocr_capture_gen.load(Ordering::Relaxed) == capture;
    hide_radial(app);
    let viewer = app.get_webview_window(SHOT);
    let was_open = viewer.as_ref().is_some_and(|w| w.is_visible().unwrap_or(false));
    if let Some(viewer) = viewer.as_ref().filter(|_| was_open) {
        let _ = viewer.hide();
        std::thread::sleep(std::time::Duration::from_millis(180));
    }
    let picture = match win_system::snip_screen(waiting) {
        Ok(Some(dib)) => ocr::dib_to_bmp(&dib),
        Ok(None) => {
            // Cancelled, so the last picture comes back.
            if let Some(viewer) = viewer.filter(|_| was_open && waiting()) {
                let _ = viewer.show();
            }
            return;
        }
        Err(err) => {
            eprintln!("screen snip: {err}");
            None
        }
    };
    // Without a picture the viewer says that it failed.
    *state.last_snip.lock().unwrap_or_else(|e| e.into_inner()) = picture;
    show_screenshot(app, &state);
}

fn show_screenshot(app: &AppHandle, state: &AppState) {
    let window = match app.get_webview_window(SHOT) {
        Some(window) => window,
        None => {
            let built = tauri::WebviewWindowBuilder::new(app, SHOT, tauri::WebviewUrl::App("index.html".into()))
                .title("RitalAI")
                .min_inner_size(560.0, 320.0)
                .visible(false)
                .build();
            match built {
                Ok(window) => window,
                Err(err) => {
                    eprintln!("screenshot window: {err}");
                    return;
                }
            }
        }
    };
    // Selecting text in the picture must not open the menu for it.
    #[cfg(target_os = "windows")]
    if let Ok(hwnd) = window.hwnd() {
        state.hooks.shot_hwnd.store(hwnd.0 as isize, Ordering::Relaxed);
    }
    let picture = {
        let snip = state.last_snip.lock().unwrap_or_else(|e| e.into_inner());
        snip.as_deref().and_then(ocr::bmp_size).unwrap_or((0, 0))
    };
    let (x, y) = win_system::get_cursor_pos().unwrap_or((600, 380));
    let (left, top, width, height) = work_area_for_point(x, y);
    let scale = scale_at(app, x, y);
    // The picture at its own size with the bar above it, as far as the screen allows.
    let side = |picture: u32, extra: f64, least: f64, room: i32| {
        (f64::from(picture) + extra * scale).max(least * scale).min(f64::from(room) * 0.88) as i32
    };
    let (w, h) = (side(picture.0, 28.0, 640.0, width), side(picture.1, 84.0, 360.0, height));
    let place = PhysicalPosition::new(left + (width - w) / 2, top + (height - h) / 2);
    let size = PhysicalSize::new(w.max(1) as u32, h.max(1) as u32);
    let _ = window.unminimize();
    // Moving first lets Windows switch to that screen's scale, which may resize the window.
    let _ = window.set_position(place);
    let _ = window.set_size(size);
    let _ = window.emit("rital://shot-open", ());
    let _ = window.show();
    let _ = window.set_focus();
}

/// Takes a screenshot from a button or a menu, once our own windows are out of the way.
#[tauri::command]
fn start_screenshot(app: AppHandle) {
    std::thread::spawn(move || {
        for label in ["settings", "quick"] {
            if let Some(window) = app.get_webview_window(label) {
                let _ = window.hide();
            }
        }
        std::thread::sleep(std::time::Duration::from_millis(220));
        take_screenshot(&app);
    });
}

/// What is written in the last screenshot, and where.
#[tauri::command]
async fn read_snip(state: State<'_, AppState>) -> Result<ocr::ImageReading, String> {
    let bmp = state.last_snip.lock().unwrap_or_else(|e| e.into_inner()).clone().ok_or("No screenshot")?;
    tokio::task::spawn_blocking(move || ocr::read_places(bmp)).await.map_err(|e| e.to_string())?
}

#[tauri::command]
fn copy_snip(state: State<'_, AppState>) -> Result<(), String> {
    let snip = state.last_snip.lock().unwrap_or_else(|e| e.into_inner());
    // A BMP file is the clipboard format after a 14 byte header.
    let dib = snip.as_deref().and_then(|bmp| bmp.get(14..)).ok_or("No screenshot")?;
    if win_system::copy_picture(dib) { Ok(()) } else { Err("The clipboard is busy".into()) }
}

/// Opens the chat page with the last screenshot attached.
#[tauri::command]
fn ask_about_snip(app: AppHandle, text: String) {
    let (x, y) = win_system::get_cursor_pos().unwrap_or((600, 380));
    let ocr = serde_json::json!({ "text": text, "arabicMissing": false, "captured": true });
    open_quick_near(&app, x, y, None, serde_json::json!({ "text": text, "ocr": ocr }));
}

const SCREEN: &str = "screen";

/// Takes a picture of the screen under the pointer and covers it with the window that lets the user
/// pick a part and shows the translation over the original. Blocks: never call it on the main thread.
fn translate_screen(app: &AppHandle) {
    let Some(state) = app.try_state::<AppState>() else {
        return;
    };
    // Held or pressed twice quickly, a second capture would photograph our own window.
    static OPENING: AtomicBool = AtomicBool::new(false);
    struct Opening;
    impl Drop for Opening {
        fn drop(&mut self) {
            OPENING.store(false, Ordering::Release);
        }
    }
    if OPENING.swap(true, Ordering::AcqRel) {
        return;
    }
    let _opening = Opening;
    // The shortcut pressed again closes it.
    if app.get_webview_window(SCREEN).is_some_and(|w| w.is_visible().unwrap_or(false)) {
        close_screen(app);
        return;
    }
    let previous = win_system::get_foreground_hwnd();
    hide_radial_internal(app, false, false);
    let bubble = app.get_webview_window("bubble").filter(|b| b.is_visible().unwrap_or(false));
    // Our own icon is not part of what the user wants translated.
    if let Some(bubble) = &bubble {
        let _ = bubble.hide();
    }
    std::thread::sleep(std::time::Duration::from_millis(90));
    let (x, y) = win_system::get_cursor_pos().unwrap_or((0, 0));
    let captured = win_system::capture_monitor(x, y);
    let still_wanted = state.settings_mgr.get_settings().show_floating_bubble;
    if let Some(bubble) = bubble.filter(|_| still_wanted) {
        let _ = bubble.show();
    }
    let (place, size, picture, error) = match captured {
        Ok((place, picture)) => (place, (picture.width as u32, picture.height as u32), Some(picture), None),
        Err(err) => {
            let (l, t, w, h) = work_area_for_point(x, y);
            ((l, t), (w.max(1) as u32, h.max(1) as u32), None, Some(err))
        }
    };
    let id = {
        let mut session = state.screen.lock().unwrap_or_else(|e| e.into_inner());
        *session = ScreenSession { id: session.id + 1, picture, error, previous };
        session.id
    };
    // Built on first use, so whoever never translates the screen never pays for the window.
    let window = match app.get_webview_window(SCREEN) {
        Some(window) => window,
        None => {
            let built = tauri::WebviewWindowBuilder::new(app, SCREEN, tauri::WebviewUrl::App("index.html".into()))
                .title("RitalAI Screen")
                .decorations(false)
                .transparent(true)
                .always_on_top(true)
                .skip_taskbar(true)
                .resizable(false)
                .shadow(false)
                .visible(false)
                .build();
            match built {
                Ok(window) => window,
                Err(err) => {
                    eprintln!("screen window: {err}");
                    drop_screen_picture(&state);
                    return;
                }
            }
        }
    };
    // Dragging over our own window must not count as selecting text.
    #[cfg(target_os = "windows")]
    if let Ok(hwnd) = window.hwnd() {
        state.hooks.screen_hwnd.store(hwnd.0 as isize, Ordering::Relaxed);
    }
    let place = PhysicalPosition::new(place.0, place.1);
    // Moving first lets Windows switch to that screen's scale, which may resize the window.
    let _ = window.set_position(place);
    let _ = window.set_size(PhysicalSize::new(size.0, size.1));
    let _ = window.set_position(place);
    let _ = window.set_size(PhysicalSize::new(size.0, size.1));
    let _ = window.emit("rital://screen-open", id);
    let _ = window.show();
    let _ = window.set_focus();
}

fn drop_screen_picture(state: &AppState) -> isize {
    let mut session = state.screen.lock().unwrap_or_else(|e| e.into_inner());
    session.picture = None;
    session.error = None;
    std::mem::take(&mut session.previous)
}

fn close_screen(app: &AppHandle) {
    if let Some(window) = app.get_webview_window(SCREEN) {
        let _ = window.hide();
    }
    if let Some(state) = app.try_state::<AppState>() {
        let previous = drop_screen_picture(&state);
        if previous != 0 {
            win_system::restore_foreground_hwnd(previous);
        }
    }
    let _ = app.emit_to(SCREEN, "rital://screen-open", 0u64);
}

/// Opens screen translation from a button or the tray, once the window with the button is out of the way.
#[tauri::command]
fn start_screen_translation(app: AppHandle) {
    std::thread::spawn(move || {
        for label in ["settings", "quick"] {
            if let Some(window) = app.get_webview_window(label) {
                let _ = window.hide();
            }
        }
        std::thread::sleep(std::time::Duration::from_millis(220));
        translate_screen(&app);
    });
}

#[tauri::command]
fn close_screen_translation(app: AppHandle) {
    close_screen(&app);
}

/// The capture the window works on (0: none), and why it failed.
#[tauri::command]
fn screen_session(state: State<'_, AppState>) -> (u64, Option<String>) {
    let session = state.screen.lock().unwrap_or_else(|e| e.into_inner());
    let open = session.picture.is_some() || session.error.is_some();
    (if open { session.id } else { 0 }, session.error.clone())
}

/// The texts inside a part of the captured screen, in the pixels of that screen.
#[tauri::command]
async fn read_screen_text(
    state: State<'_, AppState>,
    id: u64,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
) -> Result<Vec<screen::Block>, String> {
    let part = {
        let session = state.screen.lock().unwrap_or_else(|e| e.into_inner());
        let picture = session.picture.as_ref().filter(|_| session.id == id).ok_or("The capture is gone")?;
        screen::crop(picture, x, y, width, height).ok_or("Nothing was selected")?
    };
    let mut blocks = tokio::task::spawn_blocking(move || ocr::read_screen(part))
        .await
        .map_err(|e| e.to_string())??;
    for block in &mut blocks {
        block.x += x.max(0) as f32;
        block.y += y.max(0) as f32;
    }
    Ok(blocks)
}

fn reading_json(reading: Result<ocr::Reading, String>) -> serde_json::Value {
    match reading {
        Ok(r) => serde_json::json!({ "text": r.text, "arabicMissing": r.arabic_missing }),
        Err(err) => serde_json::json!({ "text": "", "arabicMissing": false, "error": err }),
    }
}

/// The picture of the last screen snip (BMP), for the user to have analysed. Memory only.
#[tauri::command]
fn last_snip(state: State<'_, AppState>) -> Result<tauri::ipc::Response, String> {
    let snip = state.last_snip.lock().unwrap_or_else(|e| e.into_inner());
    snip.clone().map(tauri::ipc::Response::new).ok_or_else(|| "No screen snip".into())
}

/// The text in an image the user picked or pasted, given as base64.
#[tauri::command]
async fn read_image_text(image: String) -> Result<serde_json::Value, String> {
    use base64::Engine;
    tokio::task::spawn_blocking(move || {
        let bytes = base64::engine::general_purpose::STANDARD
            .decode(image)
            .map_err(|e| e.to_string())?;
        Ok(reading_json(ocr::read_image(&bytes)))
    })
    .await
    .map_err(|e| e.to_string())?
}

fn register_global_hotkeys(app: &AppHandle, settings: &AppSettings) {
    let _ = app.global_shortcut().unregister_all();
    let mut failed = Vec::new();
    let mut registered: Vec<String> = Vec::new();
    let shortcuts: [(&str, fn(&AppHandle)); 4] = [
        (&settings.quick_panel_hotkey, open_quick_from_shortcut),
        (&settings.radial_hotkey, open_menu_from_shortcut),
        (&settings.ocr_hotkey, take_screenshot),
        (&settings.screen_hotkey, translate_screen),
    ];
    for (key, run) in shortcuts {
        let key = key.trim().to_string();
        if key.is_empty() {
            continue;
        }
        if registered.iter().any(|r| r.eq_ignore_ascii_case(&key)) {
            failed.push(format!("{key}: already used by another RitalAI shortcut"));
            continue;
        }
        let app_for_key = app.clone();
        let result = app.global_shortcut().on_shortcut(key.as_str(), move |_app, _sc, event| {
            if event.state == ShortcutState::Pressed {
                let app = app_for_key.clone();
                std::thread::spawn(move || run(&app));
            }
        });
        match result {
            Ok(()) => registered.push(key),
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
        || prev.ocr_hotkey != updated.ocr_hotkey
        || prev.screen_hotkey != updated.screen_hotkey
    {
        register_global_hotkeys(&app, &updated);
    }

    if prev.appearance_mode != updated.appearance_mode || prev.glass_style != updated.glass_style {
        apply_backdrops_to_windows(&state, &updated.appearance_mode, &updated.glass_style);
    }

    sync_tray_menu(&app, &updated);

    Ok(())
}

fn apply_backdrops_to_windows(state: &AppState, appearance_mode: &str, glass_style: &str) {
    for (label, hwnd) in [
        ("radial", state.hooks.radial_hwnd.load(Ordering::Relaxed)),
        ("quick", state.hooks.quick_hwnd.load(Ordering::Relaxed)),
        ("settings", state.hooks.settings_hwnd.load(Ordering::Relaxed)),
    ] {
        win_system::apply_window_backdrop(hwnd, label, appearance_mode, glass_style);
    }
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

/// The wording of every action lives in the shared core.
#[tauri::command]
fn build_prompt(mut request: PromptRequest) -> BuiltPrompt {
    request.platform = "Windows desktop".into();
    ritalai_core::prompt::build_prompt(&request)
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
    let ui_language = state.settings_mgr.get_settings().ui_language;
    translate::translate_free(
        &state.cache,
        &text,
        target_lang,
        engine,
        libre_url.as_deref(),
        &ui_language,
    )
    .await
}

struct StreamCleanupGuard {
    streams: Arc<StreamRegistry>,
    req_id: String,
    token: u64,
}

impl Drop for StreamCleanupGuard {
    fn drop(&mut self) {
        self.streams.remove_if_token(&self.req_id, self.token);
    }
}

/// Inserts the task's `AbortHandle` into `streams` BEFORE the future executes, so an immediate
/// return or error can never race ahead of registration and leak the handle.
fn spawn_tracked_stream<F, Fut>(streams: Arc<StreamRegistry>, req_id: String, make_fut: F) -> u64
where
    F: FnOnce(u64) -> Fut + Send + 'static,
    Fut: std::future::Future<Output = ()> + Send + 'static,
{
    let (tok_tx, tok_rx) = tokio::sync::oneshot::channel::<u64>();
    let cleanup_streams = streams.clone();
    let task_req_id = req_id.clone();
    let task = tokio::spawn(async move {
        let Ok(tok) = tok_rx.await else {
            return;
        };
        let _cleanup = StreamCleanupGuard {
            streams: cleanup_streams,
            req_id: task_req_id,
            token: tok,
        };
        make_fut(tok).await;
    });
    let handle = task.abort_handle();
    let tok = streams.insert(req_id.clone(), handle);
    if tok_tx.send(tok).is_err() {
        streams.remove_if_token(&req_id, tok);
    }
    tok
}

/// Runs one request with the provider, model and key from the saved settings.
/// Suppresses all chunk/done/error emissions if the stream was cancelled.
async fn execute_ai(
    app: &AppHandle,
    request_id: &str,
    tok: u64,
    system_prompt: String,
    user_prompt: String,
    image: Option<String>,
    fast: bool,
) -> Result<(), AiError> {
    let state = app.state::<AppState>();
    let settings = state.settings_mgr.get_settings();
    let catalog = state.catalog.get();
    let target = ai_request::resolve_target(&settings, &catalog);
    let mut on_event = |event: StreamEvent| {
        if state.streams.is_cancelled(request_id, tok) {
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
        if image.is_some() {
            return Err(AiError::new(ErrorClass::ImageUnsupported, ""));
        }
        let prompt = ai::AutoPrompt { system: &system_prompt, user: &user_prompt, fast };
        ai::stream_auto(&catalog, settings.free_source_consent, prompt, &settings.free_model, &mut on_event).await?;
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
        image,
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
    image: Option<String>,
    fast: bool,
) -> Result<(), String> {
    let app_clone = app.clone();
    let req_id = request_id.clone();
    spawn_tracked_stream(state.streams.clone(), request_id, move |tok| async move {
        let outcome = execute_ai(&app_clone, &req_id, tok, system_prompt, user_prompt, image, fast).await;
        let cancelled = app_clone.state::<AppState>().streams.is_cancelled(&req_id, tok);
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
    let settings = state.settings_mgr.get_settings();
    extensions::lookup_dictionary(&word, &settings.custom_glossaries, &settings.ui_language).await
}

#[tauri::command]
async fn lookup_wikipedia_cmd(
    state: State<'_, AppState>,
    query: String,
) -> Result<DictionaryResult, String> {
    let ui_language = state.settings_mgr.get_settings().ui_language;
    extensions::lookup_wikipedia(&query, &ui_language).await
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
fn delete_history_item(state: State<'_, AppState>, id: String) -> Result<(), String> {
    state.settings_mgr.delete_history_item(&id)
}

#[tauri::command]
fn clear_history(state: State<'_, AppState>) -> Result<(), String> {
    state.settings_mgr.clear_history()
}

#[tauri::command]
fn open_window(app: AppHandle, label: String) -> Result<(), String> {
    if label == "quick" {
        open_quick_from_trigger(&app);
        return Ok(());
    }
    if let Some(win) = app.get_webview_window(&label) {
        let _ = win.unminimize();
        let _ = win.show();
        let _ = win.set_focus();
    }
    Ok(())
}

/// The app's window on its home page, as double click and "Open RitalAI" show it.
fn open_app(app: &AppHandle) {
    let _ = open_window(app.clone(), "settings".into());
    let _ = app.emit_to("settings", "rital://open-home", ());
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

/// Windows dictation types into the focused field (Win+H), so the window must hold the focus first.
#[tauri::command]
async fn start_dictation() {
    tokio::time::sleep(std::time::Duration::from_millis(120)).await;
    win_system::send_dictation();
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
fn popup_painted(app: AppHandle, generation: u64) {
    hide_bubble_after_paint(&app, generation);
}

#[tauri::command]
fn popup_closed(app: AppHandle, generation: u64) {
    finalize_popup_close(&app, generation);
}

#[tauri::command]
fn quick_painted(app: AppHandle) {
    finish_quick_handoff(&app, None);
}

#[tauri::command]
fn collapse_quick_to_popup(app: AppHandle, text: String) {
    let (x, y) = window_rect(&app, "quick")
        .map(|r| (r.x + r.w / 2, r.y + r.h / 2))
        .or_else(win_system::get_cursor_pos)
        .unwrap_or((600, 380));
    hide_quick(&app);
    show_popup(&app, text, Origin::Cursor(x, y), None);
}

#[tauri::command]
fn get_system_reduce_motion() -> bool {
    win_system::get_system_reduce_motion()
}

#[tauri::command]
fn get_hotkey_errors(state: State<'_, AppState>) -> Vec<String> {
    state.hotkey_errors.lock().unwrap_or_else(|e| e.into_inner()).clone()
}

/// Captures `prev_foreground_hwnd` and opens Quick Panel near cursor or screen center,
/// always emitting `rital://open-quick`.
fn open_quick_from_trigger(app: &AppHandle) {
    if let Some(state) = app.try_state::<AppState>() {
        let fg = win_system::get_foreground_hwnd();
        if fg != 0 {
            state.hooks.prev_foreground_hwnd.store(fg, Ordering::Relaxed);
        }
    }
    let (x, y) = win_system::get_cursor_pos().unwrap_or_else(|| {
        let (mx, my, mw, mh) = primary_monitor_bounds(app);
        (mx + mw / 2, my + mh / 2)
    });
    let payload = serde_json::to_value(OpenQuickPayload {
        from_rect: None,
        reduce_motion: win_system::get_system_reduce_motion(),
        ..Default::default()
    })
    .unwrap_or_else(|_| serde_json::json!({}));
    open_quick_near(app, x, y, None, payload);
}

/// Puts the full panel beside the point, inside that screen (mixed-DPI safe).
fn open_quick_near(
    app: &AppHandle,
    x: i32,
    y: i32,
    from_radial_rect: Option<popup::Rect>,
    mut payload: serde_json::Value,
) {
    if let Some(state) = app.try_state::<AppState>() {
        let fg = win_system::get_foreground_hwnd();
        if fg != 0 {
            state.hooks.prev_foreground_hwnd.store(fg, Ordering::Relaxed);
        }
    }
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

    let from_rect = from_radial_rect.map(|r| MorphRect {
        x: (r.x - px) as f64 / target_scale,
        y: (r.y - py) as f64 / target_scale,
        w: r.w as f64 / target_scale,
        h: r.h as f64 / target_scale,
    });
    let reduce_motion = win_system::get_system_reduce_motion();
    if let Some(obj) = payload.as_object_mut() {
        obj.insert(
            "fromRect".to_string(),
            serde_json::to_value(from_rect).unwrap_or(serde_json::Value::Null),
        );
        obj.insert("reduceMotion".to_string(), serde_json::Value::Bool(reduce_motion));
    } else {
        payload = serde_json::to_value(OpenQuickPayload {
            from_rect,
            reduce_motion,
            ..Default::default()
        })
        .unwrap_or_else(|_| serde_json::json!({}));
    }

    let _ = quick.show();
    let _ = quick.set_focus();
    let _ = quick.emit("rital://open-quick", payload);
}

/// "Expand": the full panel takes over the popup's text and result.
/// Keeps `radial` visible until `quick_painted()` fires (or 260ms fallback).
#[tauri::command]
fn expand_popup(app: AppHandle, payload: serde_json::Value) {
    let radial_rect = window_rect(&app, "radial");
    let (x, y) = radial_rect
        .map(|r| (r.x + r.w / 2, r.y))
        .or_else(win_system::get_cursor_pos)
        .unwrap_or((600, 380));

    let handoff_id = if let Some(state) = app.try_state::<AppState>() {
        {
            let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
            session.generation += 1;
            session.shown = false;
            session.closing = false;
            session.from_bubble = false;
            session.bar = false;
            session.anchor = None;
            session.morph_from_bubble = None;
            session.morph_from = None;
            session.bubble_hidden = false;
        }
        let hwnd_raw = state.hooks.radial_hwnd.load(Ordering::Relaxed);
        win_system::set_window_no_activate(hwnd_raw, true);
        state.hooks.radial_visible.store(false, Ordering::Relaxed);
        state.hooks.radial_typing.store(false, Ordering::Relaxed);
        let id = state.quick_handoff_seq.fetch_add(1, Ordering::Relaxed) + 1;
        *state.quick_handoff_pending.lock().unwrap_or_else(|e| e.into_inner()) = Some(id);
        // `rital://radial-hidden` is emitted inside `finish_quick_handoff` alongside `radial.hide()`.
        Some(id)
    } else {
        None
    };

    open_quick_near(&app, x, y, radial_rect, payload);

    if let Some(id) = handoff_id {
        let app_clone = app.clone();
        std::thread::spawn(move || {
            std::thread::sleep(std::time::Duration::from_millis(260));
            finish_quick_handoff(&app_clone, Some(id));
        });
    }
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

const OVERLAY: &str = "overlay";

/// What the overlay draws while the icon is dragged, in its own logical pixels.
#[derive(Clone, PartialEq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
struct OverlayState {
    dismiss_hit: bool,
    target: Option<OverlayTarget>,
}

#[derive(Clone, PartialEq, serde::Serialize)]
struct OverlayTarget {
    x: f64,
    y: f64,
    w: f64,
    h: f64,
    preview: String,
}

fn overlay_state(dismiss_hit: bool, hit: Option<&win_system::ProbeHit>, work: bubble::Area, scale: f64) -> OverlayState {
    OverlayState {
        dismiss_hit,
        target: hit.and_then(|h| {
            let (x, y, w, height) = h.rect?;
            let clean = h.text.replace('\n', " ");
            let clean = clean.trim();
            let mut preview: String = clean.chars().take(38).collect();
            if clean.chars().count() > 38 {
                preview.push('…');
            }
            Some(OverlayTarget {
                x: f64::from(x - work.0) / scale,
                y: f64::from(y - work.1) / scale,
                w: f64::from(w) / scale,
                h: f64::from(height) / scale,
                preview,
            })
        }),
    }
}

/// Covers the work area under the icon with the click-through overlay.
fn show_overlay(app: &AppHandle, work: bubble::Area) {
    let Some(overlay) = app.get_webview_window(OVERLAY) else {
        return;
    };
    let _ = overlay.set_position(PhysicalPosition::new(work.0, work.1));
    let _ = overlay.set_size(PhysicalSize::new(work.2.max(1) as u32, work.3.max(1) as u32));
    let _ = overlay.show();
    // The icon stays above the overlay.
    if let Some(state) = app.try_state::<AppState>() {
        #[cfg(target_os = "windows")]
        win_system::apply_overlay_styles(state.hooks.bubble_hwnd.load(Ordering::Relaxed));
        #[cfg(not(target_os = "windows"))]
        let _ = state;
    }
}

fn hide_overlay(app: &AppHandle) {
    if let Some(overlay) = app.get_webview_window(OVERLAY) {
        let _ = overlay.hide();
    }
}

/// Glides the icon back to where the settings dock it, then pins it there exactly.
fn snap_bubble(app: &AppHandle, pointer: (i32, i32)) {
    let Some(state) = app.try_state::<AppState>() else {
        return;
    };
    let settings = state.settings_mgr.get_settings();
    let work = work_area_for_point(pointer.0, pointer.1);
    if let (Some(window), false) = (app.get_webview_window("bubble"), win_system::get_system_reduce_motion()) {
        if let Some(from) = window_rect(app, "bubble") {
            let to_x = if settings.bubble_edge == "left" { work.0 } else { work.0 + work.2 - from.w };
            let to_y = work.1 + (f64::from((work.3 - from.h).max(0)) * settings.bubble_vertical_ratio).round() as i32;
            let started = win_system::now_epoch_ms();
            loop {
                let t = win_system::now_epoch_ms().saturating_sub(started) as f64 / bubble::SNAP_MS as f64;
                let k = bubble::decelerate(t);
                let _ = window.set_position(PhysicalPosition::new(
                    from.x + (f64::from(to_x - from.x) * k).round() as i32,
                    from.y + (f64::from(to_y - from.y) * k).round() as i32,
                ));
                if t >= 1.0 {
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(8));
            }
        }
    }
    position_bubble_at_edge(
        app,
        &settings.bubble_edge,
        settings.bubble_vertical_ratio,
        settings.show_floating_bubble,
        Some(pointer),
    );
}

enum SecondPress {
    None,
    Click,
    Restart,
}

/// Waits out the system's double-click time for a second press where the first one was. With the
/// icon still on screen (`icon`), a press that moves, or lands elsewhere on it, starts over as a new
/// gesture; under an open menu it can only be a click.
fn second_press(at: (i32, i32), reach: f64, icon: Option<popup::Rect>) -> SecondPress {
    let until = win_system::now_epoch_ms() + win_system::double_click_ms();
    while win_system::now_epoch_ms() < until {
        std::thread::sleep(std::time::Duration::from_millis(8));
        if !win_system::is_left_mouse_down() {
            continue;
        }
        let Some(down) = win_system::get_cursor_pos() else {
            break;
        };
        let apart = |a: (i32, i32), b: (i32, i32)| f64::from(a.0 - b.0).hypot(f64::from(a.1 - b.1));
        if apart(down, at) > reach {
            let on_icon = icon.is_some_and(|r| down.0 >= r.x && down.0 < r.x + r.w && down.1 >= r.y && down.1 < r.y + r.h);
            return if on_icon { SecondPress::Restart } else { SecondPress::None };
        }
        while icon.is_some() && win_system::is_left_mouse_down() {
            std::thread::sleep(std::time::Duration::from_millis(8));
            // Measured from this press, so an unsteady double click stays a click.
            if win_system::get_cursor_pos().is_some_and(|p| apart(p, down) > reach / 2.0) {
                return SecondPress::Restart;
            }
        }
        return SecondPress::Click;
    }
    SecondPress::None
}

/// The window that had the focus when the icon was right-clicked, 0 if it was ours.
static MENU_TARGET: std::sync::atomic::AtomicIsize = std::sync::atomic::AtomicIsize::new(0);

/// The icon's right-click menu: the app's window, or the menu a tap opens.
#[tauri::command]
fn show_bubble_menu(app: AppHandle, state: State<'_, AppState>) -> Result<(), String> {
    // The menu takes the focus, so remember whose text "Main Menu" should read.
    MENU_TARGET.store(win_system::get_foreground_hwnd(), Ordering::Relaxed);
    let ar = state.settings_mgr.get_settings().ui_language.trim().eq_ignore_ascii_case("ar");
    let item = |id: &str, arabic: &str, english: &str| {
        MenuItem::with_id(&app, id, if ar { arabic } else { english }, true, None::<&str>)
    };
    let build = || -> tauri::Result<()> {
        let menu = Menu::with_items(
            &app,
            &[
                &item("bubble_open_app", "فتح البرنامج", "Open RitalAI")?,
                &item("bubble_open_menu", "القائمة الرئيسية", "Main Menu")?,
                &item("screenshot", "لقطة شاشة", "Screenshot")?,
                &item("translate_screen", "ترجمة الشاشة", "Translate Screen")?,
                &item("toggle_bubble", "إخفاء الأيقونة العائمة", "Hide Floating Icon")?,
                &item("quit", "خروج", "Quit")?,
            ],
        )?;
        match app.get_webview_window("bubble") {
            Some(icon) => icon.popup_menu(&menu),
            None => Ok(()),
        }
    };
    build().map_err(|e| e.to_string())
}

/// A press on the icon: a tap opens (or first wakes a half hidden icon), a double click opens the
/// app, a drag moves it, picks the paragraph under it, or drops it on the X.
#[tauri::command]
fn begin_bubble_drag(app: AppHandle, state: State<'_, AppState>, was_hidden: bool) -> Result<(), String> {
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
        let Some(icon) = app_clone.get_webview_window("bubble") else {
            return;
        };
        let Some(origin) = window_rect(&app_clone, "bubble") else {
            return;
        };
        let Some(state) = app_clone.try_state::<AppState>() else {
            return;
        };
        let drag_to_select = state.settings_mgr.get_settings().drag_bubble_to_select_text;
        let drag_gen = state.bubble_drag_gen.fetch_add(1, Ordering::Relaxed) + 1;
        // The newest hit test under the pointer, with where it was asked.
        let hover: Arc<Mutex<Option<(Option<win_system::ProbeHit>, (i32, i32))>>> = Arc::default();
        let mut dragged = false;
        let mut last = start;
        let mut probed_at: Option<(i32, i32)> = None;
        let mut probe_ms: u64 = 0;
        let mut overlay_work: Option<bubble::Area> = None;
        let mut drawn: Option<OverlayState> = None;

        while win_system::is_left_mouse_down() {
            std::thread::sleep(std::time::Duration::from_millis(8));
            let Some((cx, cy)) = win_system::get_cursor_pos() else {
                continue;
            };
            last = (cx, cy);
            let scale = scale_at(&app_clone, cx, cy);
            let now = win_system::now_epoch_ms();
            if !dragged {
                if f64::from(cx - start.0).hypot(f64::from(cy - start.1)) > bubble::DRAG_SLOP * scale {
                    dragged = true;
                    guard.hooks.bubble_dragging.store(true, Ordering::Relaxed);
                    hide_radial(&app_clone);
                    let _ = icon.set_ignore_cursor_events(true);
                    guard.ignored_cursor = true;
                } else {
                    continue;
                }
            }

            let work = work_area_for_point(cx, cy);
            if overlay_work != Some(work) {
                overlay_work = Some(work);
                drawn = None;
                show_overlay(&app_clone, work);
            }
            let size = icon.outer_size().map_or((origin.w, origin.h), |s| (s.width as i32, s.height as i32));
            let (x, y) = bubble::drag_position((origin.x, origin.y), (cx - start.0, cy - start.1), size, work, scale);
            let _ = icon.set_position(PhysicalPosition::new(x, y));

            let over_x = bubble::over_dismiss((cx, cy), work, scale);
            let targeting = drag_to_select && !over_x && !bubble::in_dock_zone(cx, work, scale);
            if targeting {
                let moved = probed_at.map_or(true, |p| {
                    f64::from(cx - p.0).hypot(f64::from(cy - p.1)) >= bubble::HOVER_STEP * scale
                });
                if moved && now.saturating_sub(probe_ms) >= bubble::HOVER_INTERVAL_MS {
                    probed_at = Some((cx, cy));
                    probe_ms = now;
                    let hover = hover.clone();
                    let app_probe = app_clone.clone();
                    win_system::request_hover_probe(cx, cy, move |hit| {
                        let current = app_probe
                            .try_state::<AppState>()
                            .is_some_and(|s| s.bubble_drag_gen.load(Ordering::Relaxed) == drag_gen);
                        if current {
                            *hover.lock().unwrap_or_else(|e| e.into_inner()) = Some((hit, (cx, cy)));
                        }
                    });
                }
            } else {
                probed_at = None;
                *hover.lock().unwrap_or_else(|e| e.into_inner()) = None;
            }
            let next = {
                let hover = hover.lock().unwrap_or_else(|e| e.into_inner());
                overlay_state(over_x, hover.as_ref().and_then(|(hit, _)| hit.as_ref()), work, scale)
            };
            if drawn.as_ref() != Some(&next) {
                let _ = app_clone.emit_to(OVERLAY, "rital://bubble-overlay", &next);
                drawn = Some(next);
            }
        }

        state.bubble_drag_gen.fetch_add(1, Ordering::Relaxed);
        if guard.ignored_cursor {
            let _ = icon.set_ignore_cursor_events(false);
            guard.ignored_cursor = false;
        }
        guard.hooks.bubble_dragging.store(false, Ordering::Relaxed);
        hide_overlay(&app_clone);
        let _ = app_clone.emit_to(OVERLAY, "rital://bubble-overlay", OverlayState { dismiss_hit: false, target: None });
        let _ = icon.emit("rital://bubble-released", ());

        let (rx, ry) = last;
        if !dragged {
            let reach = bubble::DRAG_SLOP * 2.0 * scale_at(&app_clone, rx, ry);
            let mut opening = None;
            if guard.hooks.radial_visible.load(Ordering::Relaxed) {
                hide_radial(&app_clone);
            } else if was_hidden {
                // The first tap on a half hidden icon only wakes it, ready to drag.
                let _ = icon.emit("rital://bubble-land", ());
            } else {
                // On its own thread, so a quick second click is not missed while the text is read.
                let app_tap = app_clone.clone();
                opening = Some(std::thread::spawn(move || {
                    let selected = capture_selected_text_safely(true);
                    let editable = win_system::focused_is_editable();
                    show_popup(&app_tap, selected, Origin::Bubble, editable);
                }));
            }
            let still_there = if opening.is_none() { window_rect(&app_clone, "bubble") } else { None };
            match second_press((rx, ry), reach, still_there) {
                SecondPress::Click => {
                    if let Some(opening) = opening {
                        let _ = opening.join();
                    }
                    hide_radial(&app_clone);
                    open_app(&app_clone);
                    // The second press also reached the page, and its drag request was refused.
                    while win_system::is_left_mouse_down() {
                        std::thread::sleep(std::time::Duration::from_millis(8));
                    }
                    let _ = icon.emit("rital://bubble-released", ());
                }
                SecondPress::Restart => {
                    // Free the icon first, then handle the press like any other.
                    drop(guard);
                    let _ = begin_bubble_drag(app_clone.clone(), app_clone.state::<AppState>(), false);
                }
                SecondPress::None => {}
            }
            return;
        }

        let work = work_area_for_point(rx, ry);
        let scale = scale_at(&app_clone, rx, ry);
        if bubble::over_dismiss((rx, ry), work, scale) {
            let _ = icon.hide();
            apply_settings(&app_clone, |s| s.show_floating_bubble = false);
            snap_bubble(&app_clone, start);
            return;
        }

        // Where the pointer left it; also used when there is no text under the drop.
        let dock_here = || {
            let rect = window_rect(&app_clone, "bubble").unwrap_or(origin);
            let (edge, ratio) = bubble::dock(rx, rect.y, rect.h, work);
            apply_settings(&app_clone, |s| {
                s.bubble_edge = edge.to_string();
                s.bubble_vertical_ratio = ratio;
            });
            snap_bubble(&app_clone, (rx, ry));
            let _ = icon.emit("rital://bubble-land", ());
        };
        if !drag_to_select || bubble::in_dock_zone(rx, work, scale) {
            dock_here();
            return;
        }

        let cached = hover
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .take()
            .filter(|(_, at)| f64::from(rx - at.0).hypot(f64::from(ry - at.1)) <= bubble::DROP_REUSE * scale)
            .and_then(|(hit, _)| hit);

        // Hide the icon briefly so ElementFromPoint hits the app underneath.
        let _ = icon.hide();
        std::thread::sleep(std::time::Duration::from_millis(24));
        let hit = cached.or_else(|| win_system::capture_paragraph_at_point(rx, ry));
        let rect = hit.as_ref().and_then(|h| h.rect);
        let mut captured = hit.map(|h| h.text).unwrap_or_default();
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
        let _ = icon.show();

        if captured.trim().is_empty() {
            dock_here();
            return;
        }
        // Back to its edge, so it never covers the menu.
        snap_bubble(&app_clone, start);
        show_popup(&app_clone, captured, Origin::Drop(rx, ry, rect), editable);
    });
    Ok(())
}

#[tauri::command]
async fn replace_selected_text(app: AppHandle, state: State<'_, AppState>, text: String) -> Result<(), String> {
    let prev_hwnd = state.hooks.prev_foreground_hwnd.load(Ordering::Relaxed);
    if win_system::window_is_creative_app(prev_hwnd) {
        return Err("Replace is not available in this program.".into());
    }
    tokio::task::spawn_blocking(move || {
        // Our windows are hidden only once the target passed its checks, so a refusal stays visible.
        win_system::paste_text_preserving_clipboard(
            &text,
            prev_hwnd,
            || win_system::restore_foreground_hwnd(prev_hwnd),
            || {
                hide_radial_internal(&app, false, false);
                hide_quick(&app);
            },
        )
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
                } else if label == SCREEN {
                    close_screen(window.app_handle());
                } else {
                    let _ = window.hide();
                }
            }
        })
        .setup(|app| {
            app_ids::init(&app.config().identifier);
            #[cfg(target_os = "windows")]
            {
                let running = app.handle().clone();
                if !single_instance::claim(app_ids::identifier(), move || open_app(&running)) {
                    std::process::exit(0);
                }
            }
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
                screen_hwnd: Arc::new(AtomicIsize::new(0)),
                shot_hwnd: Arc::new(AtomicIsize::new(0)),
                radial_shown_ms: Arc::new(AtomicU64::new(0)),
                prev_foreground_hwnd: Arc::new(AtomicIsize::new(0)),
            };

            app.manage(AppState {
                settings_mgr,
                cache: TranslationCache::new(300),
                streams: Arc::new(StreamRegistry::new()),
                tests: StreamRegistry::new(),
                catalog,
                sign_in_cancel: Mutex::new(Arc::new(AtomicBool::new(false))),
                manual_verifier: Mutex::new(None),
                hooks: hooks.clone(),
                popup: Mutex::new(PopupSession::default()),
                quick_handoff_pending: Mutex::new(None),
                quick_handoff_seq: AtomicU64::new(0),
                ocr_capture_gen: AtomicU64::new(0),
                last_snip: Mutex::new(None),
                screen: Mutex::new(ScreenSession::default()),
                bubble_drag_gen: AtomicU64::new(0),
                hotkey_errors: Mutex::new(Vec::new()),
                tray: Mutex::new(None),
            });

            // The paragraph highlight and the X never take the mouse.
            if let Some(overlay) = app.get_webview_window("overlay") {
                let _ = overlay.set_ignore_cursor_events(true);
                #[cfg(target_os = "windows")]
                if let Ok(hwnd) = overlay.hwnd() {
                    win_system::apply_overlay_styles(hwnd.0 as isize);
                }
            }

            // Apply Win32 overlay styles & DWM backdrops, and record all window HWNDs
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
                                win_system::apply_window_backdrop(
                                    raw,
                                    label,
                                    &initial_settings.appearance_mode,
                                    &initial_settings.glass_style,
                                );
                                hooks.radial_hwnd.store(raw, Ordering::Relaxed);
                            }
                            "quick" => {
                                win_system::apply_window_backdrop(
                                    raw,
                                    label,
                                    &initial_settings.appearance_mode,
                                    &initial_settings.glass_style,
                                );
                                hooks.quick_hwnd.store(raw, Ordering::Relaxed);
                            }
                            "settings" => {
                                win_system::apply_window_backdrop(
                                    raw,
                                    label,
                                    &initial_settings.appearance_mode,
                                    &initial_settings.glass_style,
                                );
                                hooks.settings_hwnd.store(raw, Ordering::Relaxed);
                            }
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
                    let smart_converter_enabled = app_work
                        .try_state::<AppState>()
                        .map(|st| {
                            st.settings_mgr
                                .get_settings()
                                .enabled_built_in_extensions
                                .iter()
                                .any(|e| e == "smartConverter")
                        })
                        .unwrap_or(false);
                    let text = capture_selected_text_safely(false);
                    if selection_text::should_trigger_auto_popup(&text, smart_converter_enabled) {
                        let editable = win_system::focused_is_editable();
                        show_popup(&app_work, text, Origin::Selection(x, y), editable);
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
            let screenshot = MenuItem::with_id(app, "screenshot", labels.screenshot, true, None::<&str>)?;
            let translate_screen_item = MenuItem::with_id(app, "translate_screen", labels.translate_screen, true, None::<&str>)?;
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
                    &screenshot,
                    &translate_screen_item,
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
                screenshot,
                translate_screen: translate_screen_item,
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
                        open_quick_from_trigger(app);
                    }
                })
                .on_menu_event(|app, event| match event.id().as_ref() {
                    "open_quick" => {
                        open_quick_from_trigger(app);
                    }
                    "screenshot" => start_screenshot(app.clone()),
                    "translate_screen" => start_screen_translation(app.clone()),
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
                        let _ = open_window(app.clone(), "settings".into());
                        let _ = app.emit_to("settings", "rital://open-updates-tab", ());
                    }
                    "bubble_open_app" => {
                        hide_radial(app);
                        open_app(app);
                    }
                    "bubble_open_menu" => {
                        let app = app.clone();
                        std::thread::spawn(move || {
                            win_system::restore_foreground_hwnd(MENU_TARGET.load(Ordering::Relaxed));
                            std::thread::sleep(std::time::Duration::from_millis(60));
                            let selected = capture_selected_text_safely(true);
                            let editable = win_system::focused_is_editable();
                            show_popup(&app, selected, Origin::Bubble, editable);
                        });
                    }
                    "open_settings" => {
                        let _ = open_window(app.clone(), "settings".into());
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
            build_prompt,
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
            delete_history_item,
            clear_history,
            open_window,
            hide_window,
            get_app_version,
            start_dictation,
            set_radial_pinned,
            set_radial_typing,
            popup_layout,
            popup_painted,
            popup_closed,
            quick_painted,
            read_image_text,
            last_snip,
            start_screenshot,
            read_snip,
            copy_snip,
            ask_about_snip,
            start_screen_translation,
            close_screen_translation,
            screen_session,
            read_screen_text,
            collapse_quick_to_popup,
            get_system_reduce_motion,
            expand_popup,
            get_hotkey_errors,
            begin_bubble_drag,
            show_bubble_menu,
            check_for_updates,
            install_update,
            get_launch_at_login,
            set_launch_at_login,
            replace_selected_text,
        ])
        .run(tauri::generate_context!())
        .expect("error while running RitalAI");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn settings_from_before_ocr_get_its_shortcut_and_keep_the_rest() {
        let mut old = serde_json::to_value(AppSettings {
            quick_panel_hotkey: "Alt+Q".into(),
            ..AppSettings::default()
        })
        .unwrap();
        old.as_object_mut().unwrap().remove("ocrHotkey").expect("saved as ocrHotkey");
        let loaded: AppSettings = serde_json::from_value(old).unwrap();
        assert_eq!(loaded.ocr_hotkey, "Alt+Shift+O");
        assert_eq!(loaded.quick_panel_hotkey, "Alt+Q");
        assert_ne!(loaded.ocr_hotkey, loaded.radial_hotkey);
    }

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

    #[tokio::test]
    async fn stream_registry_cleans_up_on_immediate_error() {
        let reg = Arc::new(StreamRegistry::new());
        let (done_tx, done_rx) = tokio::sync::oneshot::channel::<()>();
        let tok = spawn_tracked_stream(reg.clone(), "instant-err".into(), |_tok| async move {
            let _ = done_tx.send(());
        });
        done_rx.await.expect("stream task ran");
        tokio::task::yield_now().await;
        // Let StreamCleanupGuard::drop execute right after the task completes.
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        assert!(
            !reg.remove_if_token("instant-err", tok),
            "handle must already be removed after immediate completion/error"
        );
    }
}
