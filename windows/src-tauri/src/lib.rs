pub mod ai;
pub mod extensions;
pub mod models;
pub mod settings;
pub mod translate;
pub mod update;
pub mod win_system;

use ai::StreamRegistry;
use models::{
    AIProvider, AppSettings, DictionaryResult, HistoryItem, ModelInfo, OpenRadialPayload,
    SmartContextDetection, TestConnectionResult, TranslationEngine, TranslationLanguage,
};
use settings::SettingsManager;
use std::sync::{
    atomic::{AtomicBool, AtomicIsize, AtomicU64, Ordering},
    Arc,
};
use tauri::{
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    AppHandle, Emitter, Listener, LogicalSize, Manager, PhysicalPosition, State, WindowEvent,
};
use tauri_plugin_clipboard_manager::ClipboardExt;
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};
use translate::TranslationCache;
use win_system::HookSharedState;

const CLIPBOARD_SENTINEL: &str = "__RITALAI_CLIP_PROBE__";

pub struct AppState {
    pub settings_mgr: SettingsManager,
    pub cache: TranslationCache,
    pub streams: StreamRegistry,
    pub hooks: HookSharedState,
}

fn primary_monitor_bounds(app: &AppHandle) -> (i32, i32, i32, i32) {
    if let Some(win) = app.get_webview_window("bubble") {
        if let Ok(Some(mon)) = win.primary_monitor() {
            let p = mon.position();
            let s = mon.size();
            return (p.x, p.y, s.width as i32, s.height as i32);
        }
    }
    (0, 0, 1920, 1080)
}

fn position_bubble_at_edge(app: &AppHandle, edge: &str, vertical_ratio: f64, visible: bool) {
    let Some(bubble) = app.get_webview_window("bubble") else {
        return;
    };
    let (mx, my, mw, mh) = primary_monitor_bounds(app);
    let win_size = bubble.outer_size().unwrap_or(tauri::PhysicalSize { width: 84, height: 84 });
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

fn capture_selected_text_safely(app: &AppHandle) -> String {
    let prev = app.clipboard().read_text().ok();
    let _ = app.clipboard().write_text(CLIPBOARD_SENTINEL.to_string());
    win_system::trigger_copy_shortcut();
    std::thread::sleep(std::time::Duration::from_millis(95));
    let copied = app.clipboard().read_text().unwrap_or_default();
    if let Some(orig) = prev {
        let _ = app.clipboard().write_text(orig);
    } else {
        let _ = app.clipboard().write_text(String::new());
    }
    let clean = copied.trim().to_string();
    if clean == CLIPBOARD_SENTINEL || clean.is_empty() {
        String::new()
    } else {
        clean
    }
}

fn show_radial_at(app: &AppHandle, text: String, x: i32, y: i32) {
    let (mx, my, mw, mh) = primary_monitor_bounds(app);
    let smart_context = extensions::detect_smart_context(&text);
    if let Some(radial) = app.get_webview_window("radial") {
        let sz = radial.outer_size().unwrap_or(tauri::PhysicalSize { width: 260, height: 270 });
        let rw = sz.width as i32;
        let rh = sz.height as i32;
        let clamped_x = (x - rw / 2).clamp(mx + 12, (mx + mw - rw - 12).max(mx + 12));
        let clamped_y = (y - rh / 2).clamp(my + 12, (my + mh - rh - 12).max(my + 12));
        let _ = radial.set_position(PhysicalPosition::new(clamped_x, clamped_y));
        let _ = radial.show();
        if let Some(state) = app.try_state::<AppState>() {
            state.hooks.radial_visible.store(true, Ordering::Relaxed);
            state.hooks.radial_pinned.store(false, Ordering::Relaxed);
            state.hooks.radial_typing.store(false, Ordering::Relaxed);
            state
                .hooks
                .radial_shown_ms
                .store(win_system::now_epoch_ms(), Ordering::Relaxed);
        }
        let _ = radial.emit(
            "rital://open-radial",
            OpenRadialPayload {
                text,
                source_app: None,
                x,
                y,
                smart_context,
            },
        );
    }
}

fn hide_radial(app: &AppHandle) {
    if let Some(radial) = app.get_webview_window("radial") {
        let _ = radial.hide();
    }
    if let Some(state) = app.try_state::<AppState>() {
        state.hooks.radial_visible.store(false, Ordering::Relaxed);
        state.hooks.radial_typing.store(false, Ordering::Relaxed);
    }
}

fn register_global_hotkeys(app: &AppHandle, settings: &AppSettings) {
    let _ = app.global_shortcut().unregister_all();

    let quick_key = settings.quick_panel_hotkey.trim().to_string();
    if !quick_key.is_empty() {
        let app_for_hotkey = app.clone();
        let _ = app.global_shortcut().on_shortcut(quick_key.as_str(), move |_app, _sc, event| {
            if event.state == ShortcutState::Pressed {
                let selected = capture_selected_text_safely(&app_for_hotkey);
                if let Some(w) = app_for_hotkey.get_webview_window("quick") {
                    if let Some((cx, cy)) = win_system::get_cursor_pos() {
                        let (mx, my, mw, mh) = primary_monitor_bounds(&app_for_hotkey);
                        let sz = w.outer_size().unwrap_or(tauri::PhysicalSize { width: 520, height: 600 });
                        let px = (cx + 14).clamp(mx + 12, (mx + mw - sz.width as i32 - 12).max(mx + 12));
                        let py = (cy - 40).clamp(my + 12, (my + mh - sz.height as i32 - 12).max(my + 12));
                        let _ = w.set_position(PhysicalPosition::new(px, py));
                    }
                    let _ = w.show();
                    let _ = w.set_focus();
                    let _ = w.emit("rital://open-quick", serde_json::json!({ "text": selected }));
                }
            }
        });
    }

    let radial_key = settings.radial_hotkey.trim().to_string();
    if !radial_key.is_empty() && radial_key != quick_key {
        let app_for_radial = app.clone();
        let _ = app.global_shortcut().on_shortcut(radial_key.as_str(), move |_app, _sc, event| {
            if event.state == ShortcutState::Pressed {
                let text = capture_selected_text_safely(&app_for_radial);
                let (cx, cy) = win_system::get_cursor_pos().unwrap_or((600, 380));
                show_radial_at(&app_for_radial, text, cx, cy);
            }
        });
    }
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
        );
    }

    if prev.quick_panel_hotkey != settings.quick_panel_hotkey
        || prev.radial_hotkey != settings.radial_hotkey
    {
        register_global_hotkeys(&app, &settings);
    }

    Ok(())
}

#[tauri::command]
fn get_api_key(state: State<'_, AppState>, account: String) -> String {
    state.settings_mgr.get_api_key(&account)
}

#[tauri::command]
fn save_api_key(state: State<'_, AppState>, account: String, key: String) -> Result<(), String> {
    state.settings_mgr.save_api_key(&account, &key)
}

#[tauri::command]
async fn fetch_models(
    provider: AIProvider,
    api_key: String,
    base_url: Option<String>,
) -> Result<Vec<ModelInfo>, String> {
    ai::fetch_models(provider, &api_key, base_url.as_deref()).await
}

#[tauri::command]
async fn test_provider_connection(
    provider: AIProvider,
    api_key: String,
    model_id: String,
    base_url: Option<String>,
) -> TestConnectionResult {
    ai::test_provider_connection(provider, &api_key, &model_id, base_url.as_deref()).await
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

#[tauri::command]
async fn run_ai_stream(
    app: AppHandle,
    state: State<'_, AppState>,
    request_id: String,
    provider: AIProvider,
    api_key: String,
    model_id: String,
    base_url: Option<String>,
    system_prompt: String,
    user_prompt: String,
) -> Result<(), String> {
    let app_clone = app.clone();
    let req_id_clone = request_id.clone();
    let task = tokio::spawn(async move {
        if let Err(err) = ai::stream_ai_request(
            app_clone.clone(),
            req_id_clone.clone(),
            provider,
            api_key,
            model_id,
            base_url,
            system_prompt,
            user_prompt,
        )
        .await
        {
            let _ = app_clone.emit(
                "rital://ai-error",
                serde_json::json!({ "requestId": req_id_clone, "error": err }),
            );
        }
        app_clone.state::<AppState>().streams.remove(&req_id_clone);
    });
    state.streams.insert(request_id, task.abort_handle());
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
fn set_radial_typing(state: State<'_, AppState>, typing: bool) {
    state.hooks.radial_typing.store(typing, Ordering::Relaxed);
}

#[tauri::command]
fn resize_radial_window(app: AppHandle, width: f64, height: f64) -> Result<(), String> {
    if let Some(radial) = app.get_webview_window("radial") {
        let w = width.clamp(160.0, 560.0);
        let h = height.clamp(140.0, 560.0);
        let _ = radial.set_size(LogicalSize::new(w, h));
    }
    Ok(())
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
        let win_size = bubble.outer_size().unwrap_or(tauri::PhysicalSize { width: 84, height: 84 });
        let half_w = win_size.width as i32 / 2;
        let half_h = win_size.height as i32 / 2;
        let mut dragged = false;
        let mut last = start;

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
                    let _ = bubble.emit(
                        "rital://bubble-drag-state",
                        serde_json::json!({ "dragging": true, "targeting": drag_to_select }),
                    );
                }
                if dragged {
                    let _ = bubble.set_position(PhysicalPosition::new(cx - half_w, cy - half_h));
                }
            }
            std::thread::sleep(std::time::Duration::from_millis(8));
        }

        if let Some(state) = app_clone.try_state::<AppState>() {
            state.hooks.bubble_dragging.store(false, Ordering::Relaxed);
        }
        let _ = bubble.emit(
            "rital://bubble-drag-state",
            serde_json::json!({ "dragging": false, "targeting": false }),
        );

        let (rx, ry) = last;
        let (mx, my, mw, mh) = primary_monitor_bounds(&app_clone);

        if !dragged {
            // Single click -> open Quick Panel beside the bubble
            let selected = capture_selected_text_safely(&app_clone);
            if let Some(quick) = app_clone.get_webview_window("quick") {
                let s = app_clone
                    .try_state::<AppState>()
                    .map(|st| st.settings_mgr.get_settings())
                    .unwrap_or_default();
                let qsz = quick.outer_size().unwrap_or(tauri::PhysicalSize { width: 520, height: 600 });
                let qx = if s.bubble_edge == "left" {
                    mx + 88
                } else {
                    (mx + mw - qsz.width as i32 - 88).max(mx + 12)
                };
                let qy = (ry - (qsz.height as i32 / 2)).clamp(my + 12, (my + mh - qsz.height as i32 - 12).max(my + 12));
                let _ = quick.set_position(PhysicalPosition::new(qx, qy));
                let _ = quick.show();
                let _ = quick.set_focus();
                let _ = quick.emit("rital://open-quick", serde_json::json!({ "text": selected }));
            }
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
            position_bubble_at_edge(&app_clone, new_edge, new_ratio, true);
            return;
        }

        // Dropped over text -> hide bubble briefly so ElementFromPoint hits underlying app
        let _ = bubble.hide();
        std::thread::sleep(std::time::Duration::from_millis(24));

        let mut captured = win_system::capture_paragraph_at_point(rx, ry).unwrap_or_default();
        if captured.trim().is_empty() {
            // Fallback: triple-click + clipboard-preserving Ctrl+C to grab paragraph in browsers/PDFs
            let prev = app_clone.clipboard().read_text().ok();
            let _ = app_clone.clipboard().write_text(CLIPBOARD_SENTINEL.to_string());
            win_system::send_triple_click_at(rx, ry);
            std::thread::sleep(std::time::Duration::from_millis(60));
            win_system::trigger_copy_shortcut();
            std::thread::sleep(std::time::Duration::from_millis(110));
            let next = app_clone.clipboard().read_text().unwrap_or_default();
            if let Some(orig) = prev {
                let _ = app_clone.clipboard().write_text(orig);
            } else {
                let _ = app_clone.clipboard().write_text(String::new());
            }
            let clean = next.trim().to_string();
            if !clean.is_empty() && clean != CLIPBOARD_SENTINEL {
                captured = clean;
            }
        }

        // Restore bubble to docked edge
        if let Some(state) = app_clone.try_state::<AppState>() {
            let s = state.settings_mgr.get_settings();
            position_bubble_at_edge(&app_clone, &s.bubble_edge, s.bubble_vertical_ratio, s.show_floating_bubble);
        }

        if !captured.trim().is_empty() {
            show_radial_at(&app_clone, captured, rx, ry);
        }
    });
    Ok(())
}

#[tauri::command]
async fn capture_paragraph_at_cursor(app: AppHandle, x: i32, y: i32) -> Result<(), String> {
    let mut text = win_system::capture_paragraph_at_point(x, y).unwrap_or_default();
    if text.trim().is_empty() {
        text = capture_selected_text_safely(&app);
    }
    if !text.trim().is_empty() {
        show_radial_at(&app, text, x, y);
    }
    Ok(())
}

#[tauri::command]
async fn replace_selected_text(app: AppHandle, text: String) -> Result<(), String> {
    let prev = app.clipboard().read_text().ok();
    app.clipboard()
        .write_text(text)
        .map_err(|e| e.to_string())?;
    hide_radial(&app);
    std::thread::sleep(std::time::Duration::from_millis(85));
    win_system::trigger_paste_shortcut();
    std::thread::sleep(std::time::Duration::from_millis(160));
    if let Some(orig) = prev {
        let _ = app.clipboard().write_text(orig);
    }
    Ok(())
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
            let settings_mgr = SettingsManager::new(config_dir);
            let initial_settings = settings_mgr.get_settings();

            let hooks = HookSharedState {
                auto_popup_enabled: Arc::new(AtomicBool::new(initial_settings.auto_popup_on_text_selection)),
                bubble_dragging: Arc::new(AtomicBool::new(false)),
                radial_visible: Arc::new(AtomicBool::new(false)),
                radial_pinned: Arc::new(AtomicBool::new(false)),
                radial_typing: Arc::new(AtomicBool::new(false)),
                radial_hwnd: Arc::new(AtomicIsize::new(0)),
                radial_shown_ms: Arc::new(AtomicU64::new(0)),
            };

            app.manage(AppState {
                settings_mgr,
                cache: TranslationCache::new(300),
                streams: StreamRegistry::new(),
                hooks: hooks.clone(),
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
                    let text = capture_selected_text_safely(&app_work);
                    let len = text.chars().count();
                    if (2..=4000).contains(&len) {
                        show_radial_at(&app_work, text, x, y);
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
                            position_bubble_at_edge(app, &s.bubble_edge, s.bubble_vertical_ratio, s.show_floating_bubble);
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
            get_api_key,
            save_api_key,
            fetch_models,
            test_provider_connection,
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
            resize_radial_window,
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
