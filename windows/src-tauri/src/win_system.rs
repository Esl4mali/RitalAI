use std::sync::{atomic::AtomicBool, Arc};
use tauri::AppHandle;

#[cfg(target_os = "windows")]
mod platform {
    use super::*;
    use std::sync::atomic::Ordering;
    use std::thread;
    use std::time::Duration;
    use tauri::Emitter;
    use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, WPARAM};
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED,
    };
    use windows::Win32::UI::Accessibility::{
        CUIAutomation, IUIAutomation, IUIAutomationTextPattern, IUIAutomationValuePattern,
        UIA_TextPatternId, UIA_ValuePatternId,
    };
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, VIRTUAL_KEY,
        VK_C, VK_CONTROL, VK_V,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        CallNextHookEx, DispatchMessageW, GetMessageW, GetWindowLongPtrW, SetWindowLongPtrW,
        SetWindowsHookExW, TranslateMessage, GWL_EXSTYLE, MSG, MSLLHOOKSTRUCT, WH_MOUSE_LL,
        WM_LBUTTONDOWN, WM_LBUTTONUP, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST,
    };

    pub fn apply_overlay_styles(hwnd_raw: isize) {
        unsafe {
            let hwnd = HWND(hwnd_raw as *mut core::ffi::c_void);
            let style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
            let next = style
                | (WS_EX_NOACTIVATE.0 as isize)
                | (WS_EX_TOOLWINDOW.0 as isize)
                | (WS_EX_TOPMOST.0 as isize);
            let _ = SetWindowLongPtrW(hwnd, GWL_EXSTYLE, next);
        }
    }

    pub fn send_ctrl_combo(vk: VIRTUAL_KEY) {
        let inputs = [
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 {
                    ki: KEYBDINPUT {
                        wVk: VK_CONTROL,
                        wScan: 0,
                        dwFlags: Default::default(),
                        time: 0,
                        dwExtraInfo: 0,
                    },
                },
            },
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 {
                    ki: KEYBDINPUT {
                        wVk: vk,
                        wScan: 0,
                        dwFlags: Default::default(),
                        time: 0,
                        dwExtraInfo: 0,
                    },
                },
            },
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 {
                    ki: KEYBDINPUT {
                        wVk: vk,
                        wScan: 0,
                        dwFlags: KEYEVENTF_KEYUP,
                        time: 0,
                        dwExtraInfo: 0,
                    },
                },
            },
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 {
                    ki: KEYBDINPUT {
                        wVk: VK_CONTROL,
                        wScan: 0,
                        dwFlags: KEYEVENTF_KEYUP,
                        time: 0,
                        dwExtraInfo: 0,
                    },
                },
            },
        ];
        unsafe {
            let _ = SendInput(&inputs, std::mem::size_of::<INPUT>() as i32);
        }
    }

    pub fn capture_paragraph_at_point(x: i32, y: i32) -> Option<String> {
        unsafe {
            let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let automation: IUIAutomation =
                CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER).ok()?;
            let elem = automation.ElementFromPoint(POINT { x, y }).ok()?;

            if let Ok(pattern) = elem.GetCurrentPatternAs::<IUIAutomationTextPattern>(UIA_TextPatternId) {
                if let Ok(range) = pattern.DocumentRange() {
                    if let Ok(bstr) = range.GetText(1500) {
                        let txt = bstr.to_string().trim().to_string();
                        if !txt.is_empty() {
                            return Some(txt);
                        }
                    }
                }
            }

            if let Ok(val_pattern) =
                elem.GetCurrentPatternAs::<IUIAutomationValuePattern>(UIA_ValuePatternId)
            {
                if let Ok(bstr) = val_pattern.CurrentValue() {
                    let txt = bstr.to_string().trim().to_string();
                    if !txt.is_empty() {
                        return Some(txt);
                    }
                }
            }

            if let Ok(bstr) = elem.CurrentName() {
                let txt = bstr.to_string().trim().to_string();
                if !txt.is_empty() {
                    return Some(txt);
                }
            }
            None
        }
    }

    static HOOK_STATE: std::sync::OnceLock<(AppHandle, Arc<AtomicBool>)> = std::sync::OnceLock::new();
    static DOWN_X: std::sync::atomic::AtomicI32 = std::sync::atomic::AtomicI32::new(0);
    static DOWN_Y: std::sync::atomic::AtomicI32 = std::sync::atomic::AtomicI32::new(0);

    unsafe extern "system" fn mouse_hook_proc(
        n_code: i32,
        w_param: WPARAM,
        l_param: LPARAM,
    ) -> LRESULT {
        if n_code >= 0 {
            let info = *(l_param.0 as *const MSLLHOOKSTRUCT);
            if let Some((app, enabled)) = HOOK_STATE.get() {
                if enabled.load(Ordering::Relaxed) {
                    let msg = w_param.0 as u32;
                    if msg == WM_LBUTTONDOWN {
                        DOWN_X.store(info.pt.x, Ordering::Relaxed);
                        DOWN_Y.store(info.pt.y, Ordering::Relaxed);
                    } else if msg == WM_LBUTTONUP {
                        let dx = (info.pt.x - DOWN_X.load(Ordering::Relaxed)).abs();
                        let dy = (info.pt.y - DOWN_Y.load(Ordering::Relaxed)).abs();
                        if dx > 14 || dy > 14 {
                            let app_clone = app.clone();
                            let px = info.pt.x;
                            let py = info.pt.y;
                            thread::spawn(move || {
                                thread::sleep(Duration::from_millis(60));
                                let _ = app_clone.emit(
                                    "rital://mouse-selection",
                                    serde_json::json!({ "x": px, "y": py }),
                                );
                            });
                        }
                    }
                }
            }
        }
        CallNextHookEx(None, n_code, w_param, l_param)
    }

    pub fn start_global_selection_monitor(app: AppHandle, enabled: Arc<AtomicBool>) {
        thread::spawn(move || unsafe {
            let _ = HOOK_STATE.set((app, enabled));
            if let Ok(_hook) = SetWindowsHookExW(WH_MOUSE_LL, Some(mouse_hook_proc), None, 0) {
                let mut msg = MSG::default();
                while GetMessageW(&mut msg, None, 0, 0).into() {
                    let _ = TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
            }
        });
    }

    pub fn copy_key() -> VIRTUAL_KEY {
        VK_C
    }

    pub fn paste_key() -> VIRTUAL_KEY {
        VK_V
    }
}

#[cfg(target_os = "windows")]
pub use platform::{
    apply_overlay_styles, capture_paragraph_at_point, copy_key, paste_key, send_ctrl_combo,
    start_global_selection_monitor,
};

#[cfg(not(target_os = "windows"))]
pub fn apply_overlay_styles(_hwnd_raw: isize) {}

#[cfg(not(target_os = "windows"))]
pub fn capture_paragraph_at_point(_x: i32, _y: i32) -> Option<String> {
    None
}

#[cfg(not(target_os = "windows"))]
pub fn start_global_selection_monitor(_app: AppHandle, _enabled: Arc<AtomicBool>) {}

#[cfg(not(target_os = "windows"))]
pub fn trigger_copy_shortcut() {}

#[cfg(not(target_os = "windows"))]
pub fn trigger_paste_shortcut() {}

#[cfg(target_os = "windows")]
pub fn trigger_copy_shortcut() {
    send_ctrl_combo(copy_key());
}

#[cfg(target_os = "windows")]
pub fn trigger_paste_shortcut() {
    send_ctrl_combo(paste_key());
}

#[cfg(target_os = "windows")]
pub fn get_launch_at_login() -> bool {
    std::process::Command::new("reg")
        .args([
            "query",
            r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run",
            "/v",
            "RitalAI",
        ])
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false)
}

#[cfg(target_os = "windows")]
pub fn set_launch_at_login(enabled: bool) -> Result<bool, String> {
    if enabled {
        let exe = std::env::current_exe().map_err(|e| e.to_string())?;
        let val = format!("\"{}\"", exe.display());
        let status = std::process::Command::new("reg")
            .args([
                "add",
                r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run",
                "/v",
                "RitalAI",
                "/t",
                "REG_SZ",
                "/d",
                &val,
                "/f",
            ])
            .status()
            .map_err(|e| e.to_string())?;
        if !status.success() {
            return Err("Failed to write startup registry entry.".into());
        }
        Ok(true)
    } else {
        let _ = std::process::Command::new("reg")
            .args([
                "delete",
                r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run",
                "/v",
                "RitalAI",
                "/f",
            ])
            .status();
        Ok(false)
    }
}

#[cfg(not(target_os = "windows"))]
pub fn get_launch_at_login() -> bool {
    false
}

#[cfg(not(target_os = "windows"))]
pub fn set_launch_at_login(enabled: bool) -> Result<bool, String> {
    Ok(enabled)
}
