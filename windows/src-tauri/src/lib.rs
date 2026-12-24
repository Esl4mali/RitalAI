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
pub mod settings;
pub mod translate;
pub mod update;
pub mod win_system;

use ai::{StreamEvent, StreamRegistry};
use ai_error::{AiError, ErrorClass};
use ai_request::AiRequest;
use catalog::{Catalog, CatalogStore};
use models::{
    AIProvider, AppSettings, DictionaryResult, HistoryItem, ModelInfo, OpenRadialPayload,
    SmartContextDetection, TestConnectionResult, TranslationEngine, TranslationLanguage,
};
use settings::SettingsManager;
use std::ops::ControlFlow;
use std::sync::{
    atomic::{AtomicBool, AtomicIsize, AtomicU64, Ordering},
    Arc, Mutex,
};
use tauri::{
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    AppHandle, Emitter, Listener, LogicalSize, Manager, PhysicalPosition, PhysicalSize, State, WindowEvent,
};
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};
use tauri_plugin_shell::ShellExt;
use translate::TranslationCache;
use win_system::HookSharedState;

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
}

/// The popup being shown. `generation` goes up on every open and hide, so late work is dropped.
#[derive(Default)]
struct PopupSession {
    generation: u64,
    shown: bool,
    from_bubble: bool,
    anchor: Option<popup::Anchor>,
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

/// Scale factor of the monitor that holds the point.
fn scale_at(app: &AppHandle, x: i32, y: i32) -> f64 {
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
    let win_size = bubble.outer_size().unwrap_or(tauri::PhysicalSize { width: 96, height: 96 });
    let ww = win_size.width as i32;
    let wh = win_size.height as i32;
    let ratio = vertical_ratio.clamp(0.08, 0.90);
    let x = if edge == "left" { mx } else { mx + mw - ww };
    let y = my + ((mh - wh).max(0) as f64 * ratio).round() as i32;
    let _ = bubble.set_position(PhysicalPosition::new(x, y));
    if visible {
        let _ = bubble.show();
    } else {
        let _ = bubble.hide();
    }
}

/// Reads the selection. Ctrl+C is sent only when the user explicitly asked (`allow_clipboard`):
/// a drag or double-click alone must never press keys in someone else's window.
fn capture_selected_text_safely(allow_clipboard: bool) -> String {
    // 1. UIA selection read first: instant, zero clipboard mutation, zero terminal SIGINT risk.
    if let Some(uia_text) = win_system::read_selected_text_via_uia() {
        let clean = uia_text.trim().to_string();
        if !clean.is_empty() {
            return clean;
        }
    }
    // 2. Never send Ctrl+C into terminals: it would interrupt the running command.
    if !allow_clipboard
        || win_system::is_foreground_terminal_app()
        || win_system::is_focus_in_embedded_terminal()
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
    // A shortcut with nothing selected must not wipe what the open popup holds.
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

    hide_radial_internal(app, false);
    let generation = {
        let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
        session.generation += 1;
        session.shown = false;
        session.from_bubble = origin == Origin::Bubble;
        session.anchor = Some(anchor);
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
    let smart_context = extensions::detect_smart_context(&text);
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

    // A page that never answers still gets a visible window.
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
    let (anchor, first, from_bubble) = {
        let mut session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
        let Some(anchor) = session.anchor.filter(|_| session.generation == generation) else {
            return;
        };
        let first = !session.shown;
        session.shown = true;
        (anchor, first, session.from_bubble)
    };
    let rect = popup::place(&anchor, width, height);
    let position = PhysicalPosition::new(rect.x, rect.y);
    // Moved first, so a change of monitor scale happens before the size is applied.
    let _ = radial.set_position(position);
    let _ = radial.set_size(PhysicalSize::new(rect.w as u32, rect.h as u32));
    let _ = radial.set_position(position);
    if first {
        state.hooks.radial_pinned.store(false, Ordering::Relaxed);
        state.hooks.radial_typing.store(false, Ordering::Relaxed);
        state
            .hooks
            .radial_shown_ms
            .store(win_system::now_epoch_ms(), Ordering::Relaxed);
        state.hooks.radial_visible.store(true, Ordering::Relaxed);
        if from_bubble {
            if let Some(b) = app.get_webview_window("bubble") {
                let _ = b.hide();
            }
        }
        let _ = radial.show();
    }
}

fn hide_radial(app: &AppHandle) {
    hide_radial_internal(app, true);
}

fn hide_radial_internal(app: &AppHandle, animate: bool) {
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
        (session.generation, was_from_bubble)
    };
    let hwnd_raw = state.hooks.radial_hwnd.load(Ordering::Relaxed);
    win_system::set_window_no_activate(hwnd_raw, true);
    state.hooks.radial_visible.store(false, Ordering::Relaxed);
    state.hooks.radial_typing.store(false, Ordering::Relaxed);
    if !animate && was_from_bubble && state.settings_mgr.get_settings().show_floating_bubble {
        if let Some(b) = app.get_webview_window("bubble") {
            let _ = b.show();
        }
    }
    // The page stops its request and empties itself, so old content never flashes on the next open.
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
        // Wait for CSS fold-out animation (or one to two frames when instant).
        std::thread::sleep(std::time::Duration::from_millis(wait_ms));
        let Some(state) = app.try_state::<AppState>() else {
            return;
        };
        let session = state.popup.lock().unwrap_or_else(|e| e.into_inner());
        let still_hidden = session.generation == generation || !session.shown;
        drop(session);
        if still_hidden {
            if let Some(radial) = app.get_webview_window("radial") {
                let _ = radial.hide();
            }
            if animate && was_from_bubble && state.settings_mgr.get_settings().show_floating_bubble {
                if let Some(b) = app.get_webview_window("bubble") {
                    let _ = b.show();
                }
            }
        }
    });
}

fn hide_quick(app: &AppHandle) {
    if let Some(quick) = app.get_webview_window("quick") {
        let _ = quick.hide();
    }
    // An action waiting for consent or sign-in must not run behind a closed window.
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
                // Reading the selection can take a moment, so it stays off the UI thread.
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

#[tauri::command]
fn get_settings(state: State<'_, AppState>) -> AppSettings {
    state.settings_mgr.get_settings()
}

#[tauri::command]
fn save_settings(app: AppHandle, state: State<'_, AppState>, settings: AppSettings) -> Result<(), String> {
    let prev = state.settings_mgr.get_settings();
    state
        .hooks
        .auto_popup_enabled
        .store(settings.auto_popup_on_text_selection, Ordering::Relaxed);
    state.settings_mgr.save_settings(settings.clone())?;

    if prev.bubble_edge != settings.bubble_edge
        || (prev.bubble_vertical_ratio - settings.bubble_vertical_ratio).abs() > 0.005
        || prev.show_floating_bubble != settings.show_floating_bubble
    {
        position_bubble_at_edge(
            &app,
            &settings.bubble_edge,
            settings.bubble_vertical_ratio,
            settings.show_floating_bubble,
            None,
        );
    }

    if prev.quick_panel_hotkey != settings.quick_panel_hotkey
        || prev.radial_hotkey != settings.radial_hotkey
    {
        register_global_hotkeys(&app, &settings);
    }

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
fn delete_api_key(state: State<'_, AppState>, account: String) {
    let _ = state.settings_mgr.save_api_key(&account, "");
}

/// Gives a saved model its own copy of the provider's current key.
#[tauri::command]
fn copy_key_to_profile(state: State<'_, AppState>, provider: AIProvider, profile_id: String) {
    let base_url = ai_request::base_url_for(provider, &state.settings_mgr.get_settings());
    let key = provider_key(&state, provider, &base_url);
    if !key.is_empty() {
        let _ = state.settings_mgr.save_api_key(&format!("profile:{profile_id}"), &key);
    }
}

#[tauri::command]
fn get_catalog(state: State<'_, AppState>) -> Catalog {
    state.catalog.get().as_ref().clone()
}

/// Saves settings changed on the Rust side and tells every window.
fn apply_settings(app: &AppHandle, change: impl FnOnce(&mut AppSettings)) {
    let state = app.state::<AppState>();
    let mut settings = state.settings_mgr.get_settings();
    change(&mut settings);
    let _ = state.settings_mgr.save_settings(settings.clone());
    let _ = app.emit("rital://settings-updated", settings);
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
        // Cancelled, possibly in the same moment the answer arrived.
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

/// Tests the saved key and model of `provider`.
#[tauri::command]
async fn test_connection(
    state: State<'_, AppState>,
    test_id: String,
    provider: AIProvider,
) -> Result<TestConnectionResult, String> {
    let base_url = ai_request::base_url_for(provider, &state.settings_mgr.get_settings());
    let api_key = provider_key(&state, provider, &base_url);
    let model = configured_model(&state, provider);
    Ok(run_tracked_test(&state, &test_id, provider, api_key, model, base_url).await)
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

/// Tests a pasted key without touching what is stored. Afterwards the key is saved and its provider
/// selected, unless the key is wrong or the test was cancelled. So it can still be saved offline.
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
    #[allow(deprecated)]
    app.shell()
        .open(url, None)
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
    // Cancelled while the key was on its way: keep nothing and change nothing.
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

/// Opens the browser and waits for the approval. Resolves to whether the key could be stored for good.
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

/// Fallback when the browser cannot reach this PC's loopback address: the site shows a code to paste.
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
        // Without a key nothing on OpenRouter works, except a saved model with its own key.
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

/// Runs one request with the provider, model and key from the saved settings.
async fn execute_ai(
    app: &AppHandle,
    request_id: &str,
    system_prompt: String,
    user_prompt: String,
    fast: bool,
) -> Result<(), AiError> {
    let state = app.state::<AppState>();
    let settings = state.settings_mgr.get_settings();
    let catalog = state.catalog.get();
    let target = ai_request::resolve_target(&settings, &catalog);
    let mut on_event = |event: StreamEvent| {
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
        let _ = match execute_ai(&app_clone, &req_id, system_prompt, user_prompt, fast).await {
            Ok(()) => app_clone.emit("rital://ai-done", serde_json::json!({ "requestId": req_id })),
            Err(err) => app_clone.emit(
                "rital://ai-error",
                serde_json::json!({ "requestId": req_id, "error": err }),
            ),
        };
        let tok = token_for_task.load(Ordering::Acquire);
        if tok != 0 {
            app_clone.state::<AppState>().streams.remove_if_token(&req_id, tok);
        }
    });
    let handle = task.abort_handle();
    let tok = state.streams.insert(request_id.clone(), handle.clone());
    token_cell.store(tok, Ordering::Release);
    if handle.is_finished() {
        state.streams.remove_if_token(&request_id, tok);
    }
    Ok(())
}

#[tauri::command]
fn cancel_ai_stream(state: State<'_, AppState>, request_id: String) {
    state.streams.cancel(&request_id);
}

#[tauri::command]
fn detect_smart_context_cmd(text: String) -> Option<SmartContextDetection> {
    extensions::detect_smart_context(&text)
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

#[tauri::command]
async fn run_json_extension_cmd(
    endpoint: String,
    json_path: Option<String>,
    text: String,
) -> Result<String, String> {
    extensions::run_json_api_extension(&endpoint, json_path.as_deref(), &text).await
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
fn set_launch_at_login(enabled: bool) -> Result<bool, String> {
    win_system::set_launch_at_login(enabled)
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

/// Puts the full panel beside the point, inside that screen.
fn open_quick_near(app: &AppHandle, x: i32, y: i32, payload: serde_json::Value) {
    let Some(quick) = app.get_webview_window("quick") else {
        return;
    };
    let (mx, my, mw, mh) = work_area_for_point(x, y);
    let size = quick.outer_size().unwrap_or(PhysicalSize { width: 520, height: 600 });
    let px = (x - size.width as i32 / 2).clamp(mx + 12, (mx + mw - size.width as i32 - 12).max(mx + 12));
    let py = (y - 40).clamp(my + 12, (my + mh - size.height as i32 - 12).max(my + 12));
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
    hide_radial_internal(&app, false);
    open_quick_near(&app, x, y, payload);
}

#[tauri::command]
fn begin_bubble_drag(app: AppHandle) -> Result<(), String> {
    let Some(start) = win_system::get_cursor_pos() else {
        return Ok(());
    };
    let app_clone = app.clone();
    std::thread::spawn(move || {
        let Some(bubble) = app_clone.get_webview_window("bubble") else {
            return;
        };
        let win_size = bubble.outer_size().unwrap_or(tauri::PhysicalSize { width: 96, height: 96 });
        let half_w = win_size.width as i32 / 2;
        let half_h = win_size.height as i32 / 2;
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
                    if let Some(state) = app_clone.try_state::<AppState>() {
                        state.hooks.bubble_dragging.store(true, Ordering::Relaxed);
                    }
                    hide_radial(&app_clone);
                    // Click-through while dragged, so the preview can look at the very point a drop will use.
                    let _ = bubble.set_ignore_cursor_events(true);
                    let _ = bubble.emit(
                        "rital://bubble-drag-state",
                        serde_json::json!({ "dragging": true, "targeting": drag_to_select, "hasTarget": false }),
                    );
                }
                if dragged {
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

        if dragged {
            let _ = bubble.set_ignore_cursor_events(false);
        }
        if let Some(state) = app_clone.try_state::<AppState>() {
            state.hooks.bubble_dragging.store(false, Ordering::Relaxed);
        }
        let _ = bubble.emit(
            "rital://bubble-drag-state",
            serde_json::json!({ "dragging": false, "targeting": false, "hasTarget": false }),
        );

        let (rx, ry) = last;
        let (mx, my, mw, mh) = work_area_for_point(rx, ry);

        if !dragged {
            // A click opens the popup beside the bubble; a second click closes it.
            let open = app_clone
                .try_state::<AppState>()
                .map(|s| s.hooks.radial_visible.load(Ordering::Relaxed))
                .unwrap_or(false);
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
            if let Some(state) = app_clone.try_state::<AppState>() {
                let mut s = state.settings_mgr.get_settings();
                s.bubble_edge = new_edge.to_string();
                s.bubble_vertical_ratio = new_ratio;
                let _ = state.settings_mgr.save_settings(s.clone());
                let _ = app_clone.emit("rital://settings-updated", s);
            }
            position_bubble_at_edge(&app_clone, new_edge, new_ratio, true, Some((rx, ry)));
            return;
        }

        // Dropped over text -> hide bubble briefly so ElementFromPoint hits underlying app
        let _ = bubble.hide();
        std::thread::sleep(std::time::Duration::from_millis(24));

        let mut captured = win_system::capture_paragraph_at_point(rx, ry).unwrap_or_default();
        // A paragraph read through UI Automation is not selected, so there is nothing to replace.
        let mut editable = Some(false);
        if captured.trim().is_empty()
            && !win_system::is_point_interactive_control(rx, ry)
            && !win_system::is_foreground_terminal_app()
        {
            // Fallback on non-interactive text: triple-click, copy, then restore the clipboard
            captured = win_system::copy_selection_preserving_clipboard(|| {
                win_system::send_triple_click_at(rx, ry);
                std::thread::sleep(std::time::Duration::from_millis(60));
            })
            .unwrap_or_default();
            editable = win_system::focused_is_editable();
        }

        // Restore the bubble to its edge on the monitor it was dragged from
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
    let text = tokio::task::spawn_blocking(move || {
        let mut t = win_system::capture_paragraph_at_point(x, y).unwrap_or_default();
        if t.trim().is_empty() {
            t = capture_selected_text_safely(true);
        }
        t
    })
    .await
    .map_err(|e| e.to_string())?;
    if !text.trim().is_empty() {
        let editable = win_system::focused_is_editable();
        show_popup(&app, text, Origin::Cursor(x, y), editable);
    }
    Ok(())
}

#[tauri::command]
async fn replace_selected_text(app: AppHandle, state: State<'_, AppState>, text: String) -> Result<(), String> {
    let prev_hwnd = state.hooks.prev_foreground_hwnd.load(Ordering::Relaxed);
    tokio::task::spawn_blocking(move || {
        win_system::paste_text_preserving_clipboard(&text, || {
            hide_radial_internal(&app, false);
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
        .plugin(tauri_plugin_shell::init())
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
                radial_visible: Arc::new(AtomicBool::new(false)),
                radial_pinned: Arc::new(AtomicBool::new(false)),
                radial_typing: Arc::new(AtomicBool::new(false)),
                radial_hwnd: Arc::new(AtomicIsize::new(0)),
                bubble_hwnd: Arc::new(AtomicIsize::new(0)),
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
            });

            // Apply Win32 overlay styles & record radial HWND for outside-click detection
            #[cfg(target_os = "windows")]
            for label in ["bubble", "radial"] {
                if let Some(win) = app.get_webview_window(label) {
                    if let Ok(hwnd) = win.hwnd() {
                        let raw = hwnd.0 as isize;
                        win_system::apply_overlay_styles(raw);
                        if label == "radial" {
                            hooks.radial_hwnd.store(raw, Ordering::Relaxed);
                        } else {
                            hooks.bubble_hwnd.store(raw, Ordering::Relaxed);
                        }
                    }
                }
            }

            // Dock floating bubble cleanly at saved edge immediately on startup
            position_bubble_at_edge(
                app.handle(),
                &initial_settings.bubble_edge,
                initial_settings.bubble_vertical_ratio,
                initial_settings.show_floating_bubble,
                None,
            );

            // Show Settings window automatically on first launch so user sees the app
            if is_first_run {
                if let Some(settings_win) = app.get_webview_window("settings") {
                    let _ = settings_win.show();
                    let _ = settings_win.set_focus();
                }
            }

            // Native event listeners for global selection auto-popup and dismiss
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
                    let len = text.chars().count();
                    if (2..=4000).contains(&len) {
                        let editable = win_system::focused_is_editable();
                        show_popup(&app_work, text, Origin::Cursor(x, y), editable);
                    }
                });
            });

            let app_dismiss = app.handle().clone();
            app.listen("rital://native-dismiss-radial", move |_| {
                hide_radial(&app_dismiss);
            });

            // Complete System Tray
            let open_quick = MenuItem::with_id(app, "open_quick", "فتح اللوحة السريعة", true, None::<&str>)?;
            let toggle_bubble = MenuItem::with_id(app, "toggle_bubble", "إظهار/إخفاء الأيقونة العائمة", true, None::<&str>)?;
            let toggle_auto = MenuItem::with_id(app, "toggle_auto", "إظهار البوب أب عند تحديد نص", true, None::<&str>)?;
            let toggle_startup = MenuItem::with_id(app, "toggle_startup", "التشغيل مع بدء النظام", true, None::<&str>)?;
            let check_updates = MenuItem::with_id(app, "check_updates", "التحقق من التحديثات...", true, None::<&str>)?;
            let open_settings = MenuItem::with_id(app, "open_settings", "الإعدادات", true, None::<&str>)?;
            let quit_item = MenuItem::with_id(app, "quit", "خروج", true, None::<&str>)?;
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
                            let mut s = state.settings_mgr.get_settings();
                            s.show_floating_bubble = !s.show_floating_bubble;
                            let _ = state.settings_mgr.save_settings(s.clone());
                            position_bubble_at_edge(app, &s.bubble_edge, s.bubble_vertical_ratio, s.show_floating_bubble, None);
                            let _ = app.emit("rital://settings-updated", s);
                        }
                    }
                    "toggle_auto" => {
                        if let Some(state) = app.try_state::<AppState>() {
                            let mut s = state.settings_mgr.get_settings();
                            s.auto_popup_on_text_selection = !s.auto_popup_on_text_selection;
                            state.hooks.auto_popup_enabled.store(s.auto_popup_on_text_selection, Ordering::Relaxed);
                            let _ = state.settings_mgr.save_settings(s.clone());
                            let _ = app.emit("rital://settings-updated", s);
                        }
                    }
                    "toggle_startup" => {
                        let next = !win_system::get_launch_at_login();
                        let applied = win_system::set_launch_at_login(next).unwrap_or(next);
                        if let Some(state) = app.try_state::<AppState>() {
                            let mut s = state.settings_mgr.get_settings();
                            s.launch_at_login = applied;
                            let _ = state.settings_mgr.save_settings(s.clone());
                            let _ = app.emit("rital://settings-updated", s);
                        }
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

            // Global Hotkeys (Ctrl+Shift+Space & Alt+Shift+T by default)
            register_global_hotkeys(app.handle(), &initial_settings);

            // Global Win32 mouse & keyboard hooks
            win_system::start_global_hooks(app.handle().clone(), hooks);

            // Model catalogue refresh: at most once a day, never in the way of a request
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

            // Silent auto-update check 5s after launch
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
