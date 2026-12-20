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
    atomic::{AtomicBool, Ordering},
    Arc,
};
use tauri::{
    menu::{Menu, MenuItem},
    tray::TrayIconBuilder,
    AppHandle, Emitter, Manager, PhysicalPosition, State,
};
use tauri_plugin_clipboard_manager::ClipboardExt;
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};
use translate::TranslationCache;

pub struct AppState {
    pub settings_mgr: SettingsManager,
    pub cache: TranslationCache,
    pub streams: StreamRegistry,
    pub auto_popup_enabled: Arc<AtomicBool>,
}

#[tauri::command]
fn get_settings(state: State<'_, AppState>) -> AppSettings {
    state.settings_mgr.get_settings()
}

#[tauri::command]
fn save_settings(state: State<'_, AppState>, settings: AppSettings) -> Result<(), String> {
    state
        .auto_popup_enabled
        .store(settings.auto_popup_on_text_selection, Ordering::Relaxed);
    state.settings_mgr.save_settings(settings)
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
    if let Some(win) = app.get_webview_window(&label) {
        let _ = win.hide();
    }
    Ok(())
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
async fn capture_paragraph_at_cursor(app: AppHandle, x: i32, y: i32) -> Result<(), String> {
    let text = win_system::capture_paragraph_at_point(x, y)
        .or_else(|| {
            let prev = app.clipboard().read_text().ok();
            win_system::trigger_copy_shortcut();
            std::thread::sleep(std::time::Duration::from_millis(90));
            let next = app.clipboard().read_text().ok();
            if let Some(orig) = prev {
                let _ = app.clipboard().write_text(orig);
            }
            next
        })
        .unwrap_or_default();

    let smart_context = extensions::detect_smart_context(&text);
    if let Some(radial) = app.get_webview_window("radial") {
        let _ = radial.set_position(PhysicalPosition::new((x - 220).max(0), (y - 220).max(0)));
        let _ = radial.show();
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
    Ok(())
}

#[tauri::command]
async fn replace_selected_text(app: AppHandle, text: String) -> Result<(), String> {
    let prev = app.clipboard().read_text().ok();
    app.clipboard()
        .write_text(text)
        .map_err(|e| e.to_string())?;
    if let Some(radial) = app.get_webview_window("radial") {
        let _ = radial.hide();
    }
    std::thread::sleep(std::time::Duration::from_millis(80));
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
        .setup(|app| {
            let config_dir = app
                .path()
                .app_config_dir()
                .unwrap_or_else(|_| std::path::PathBuf::from("."));
            let settings_mgr = SettingsManager::new(config_dir);
            let initial_auto = settings_mgr.get_settings().auto_popup_on_text_selection;
            let auto_flag = Arc::new(AtomicBool::new(initial_auto));

            app.manage(AppState {
                settings_mgr,
                cache: TranslationCache::new(300),
                streams: StreamRegistry::new(),
                auto_popup_enabled: auto_flag.clone(),
            });

            // Apply non-activating overlay Win32 styles to Bubble & Radial windows
            #[cfg(target_os = "windows")]
            for label in ["bubble", "radial"] {
                if let Some(win) = app.get_webview_window(label) {
                    if let Ok(hwnd) = win.hwnd() {
                        win_system::apply_overlay_styles(hwnd.0 as isize);
                    }
                }
            }

            // System Tray
            let open_quick = MenuItem::with_id(app, "open_quick", "فتح اللوحة السريعة", true, None::<&str>)?;
            let toggle_bubble = MenuItem::with_id(app, "toggle_bubble", "إظهار/إخفاء الأيقونة العائمة", true, None::<&str>)?;
            let open_settings = MenuItem::with_id(app, "open_settings", "الإعدادات", true, None::<&str>)?;
            let quit_item = MenuItem::with_id(app, "quit", "خروج", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&open_quick, &toggle_bubble, &open_settings, &quit_item])?;

            let mut tray_builder = TrayIconBuilder::new()
                .tooltip("RitalAI — للترجمة")
                .menu(&menu)
                .on_menu_event(|app, event| match event.id().as_ref() {
                    "open_quick" => {
                        if let Some(w) = app.get_webview_window("quick") {
                            let _ = w.show();
                            let _ = w.set_focus();
                        }
                    }
                    "toggle_bubble" => {
                        if let Some(w) = app.get_webview_window("bubble") {
                            if w.is_visible().unwrap_or(false) {
                                let _ = w.hide();
                            } else {
                                let _ = w.show();
                            }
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

            // Global Hotkeys (Alt+Space -> Quick Panel, Alt+Shift+T -> Radial Menu)
            let app_for_hotkey = app.handle().clone();
            let _ = app.global_shortcut().on_shortcut("Alt+Space", move |_app, _sc, event| {
                if event.state == ShortcutState::Pressed {
                    let clip = app_for_hotkey.clipboard().read_text().unwrap_or_default();
                    if let Some(w) = app_for_hotkey.get_webview_window("quick") {
                        let _ = w.show();
                        let _ = w.set_focus();
                        let _ = w.emit("rital://open-quick", serde_json::json!({ "text": clip }));
                    }
                }
            });

            let app_for_radial = app.handle().clone();
            let _ = app.global_shortcut().on_shortcut("Alt+Shift+T", move |_app, _sc, event| {
                if event.state == ShortcutState::Pressed {
                    let text = app_for_radial.clipboard().read_text().unwrap_or_default();
                    let smart_context = extensions::detect_smart_context(&text);
                    if let Some(w) = app_for_radial.get_webview_window("radial") {
                        let _ = w.show();
                        let _ = w.emit(
                            "rital://open-radial",
                            OpenRadialPayload {
                                text,
                                source_app: None,
                                x: 500,
                                y: 320,
                                smart_context,
                            },
                        );
                    }
                }
            });

            win_system::start_global_selection_monitor(app.handle().clone(), auto_flag);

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
