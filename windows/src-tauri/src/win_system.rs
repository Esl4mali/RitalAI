use std::sync::{
    atomic::{AtomicBool, AtomicIsize, AtomicU64},
    Arc,
};
use tauri::AppHandle;

/// The text under the pointer and where it is on screen: (x, y, width, height).
#[derive(Debug, Clone)]
pub struct ProbeHit {
    pub text: String,
    pub rect: Option<(i32, i32, i32, i32)>,
}

#[derive(Clone)]
pub struct HookSharedState {
    pub auto_popup_enabled: Arc<AtomicBool>,
    pub bubble_dragging: Arc<AtomicBool>,
    pub bubble_drag_active: Arc<AtomicBool>,
    pub radial_visible: Arc<AtomicBool>,
    pub radial_pinned: Arc<AtomicBool>,
    pub radial_typing: Arc<AtomicBool>,
    pub radial_hwnd: Arc<AtomicIsize>,
    pub bubble_hwnd: Arc<AtomicIsize>,
    pub quick_hwnd: Arc<AtomicIsize>,
    pub settings_hwnd: Arc<AtomicIsize>,
    pub screen_hwnd: Arc<AtomicIsize>,
    pub shot_hwnd: Arc<AtomicIsize>,
    pub radial_shown_ms: Arc<AtomicU64>,
    pub prev_foreground_hwnd: Arc<AtomicIsize>,
}

pub fn now_epoch_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

/// Render, 3D, VFX and image-editing programs. In these apps Ctrl+C copies scene objects
/// (for example a camera) and Ctrl+V inserts them, so RitalAI must never send synthetic
/// copy/paste keys or triple-clicks while one of them is involved.
pub fn is_creative_app_exe(exe_name: &str) -> bool {
    let lower = exe_name.to_ascii_lowercase();
    let exe = lower.rsplit(['\\', '/']).next().unwrap_or("").trim();
    // Windows process image names always carry `.exe`; anything else is not a running program.
    if exe.is_empty() || !exe.ends_with(".exe") {
        return false;
    }
    const PREFIXES: &[&str] = &[
        "blender",
        "gimp",
        "houdini",
        "substance",
        "unreal",
        "ue4editor",
        "ue5editor",
        "natron",
        "adobe premiere",
        "adobe after",
        "adobe media encoder",
        "davinci",
        "cinema 4d",
        "3dsmax",
        "nuke",
        "nukex",
        "nukestudio",
        "topaz video",
        "affinity",
    ];
    const EXACT: &[&str] = &[
        "afterfx.exe",
        "photoshop.exe",
        "illustrator.exe",
        "lightroom.exe",
        "indesign.exe",
        "resolve.exe",
        "fusion.exe",
        "fusionstudio.exe",
        "maya.exe",
        "zbrush.exe",
        "krita.exe",
        "inkscape.exe",
        "obs64.exe",
        "obs32.exe",
        "unity.exe",
        "c4d.exe",
        "figma.exe",
        "windowsterminal.exe",
        "wt.exe",
        "cmd.exe",
        "powershell.exe",
        "pwsh.exe",
        "wezterm-gui.exe",
        "alacritty.exe",
        "acad.exe",
        "solidworks.exe",
        "sldworks.exe",
    ];
    PREFIXES.iter().any(|prefix| exe.starts_with(prefix)) || EXACT.contains(&exe)
}

#[cfg(target_os = "windows")]
mod platform {
    use super::*;
    use crate::clipboard_watch::{judge, Observation, Verdict};
    use std::sync::atomic::{AtomicI32, Ordering};
    use std::sync::{mpsc, Condvar, Mutex, MutexGuard, OnceLock};
    use std::thread;
    use std::time::Duration;
    use tauri::Emitter;
    use windows::core::{w, PCWSTR, PWSTR};
    use windows::Win32::Foundation::{
        CloseHandle, GlobalFree, BOOL, ERROR_FILE_NOT_FOUND, ERROR_SUCCESS, HANDLE, HGLOBAL, HWND,
        LPARAM, LRESULT, POINT, RECT, WPARAM,
    };
    use windows::Win32::Graphics::Gdi::{
        BitBlt, CreateCompatibleDC, CreateDIBSection, DeleteDC, DeleteObject, GdiFlush, GetDC, GetMonitorInfoW,
        MonitorFromPoint, ReleaseDC, SelectObject, BITMAPINFO, BITMAPINFOHEADER, CAPTUREBLT, DIB_RGB_COLORS,
        MONITORINFO, MONITOR_DEFAULTTONEAREST, SRCCOPY,
    };
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_INPROC_SERVER,
        COINIT_APARTMENTTHREADED,
    };
    use windows::Win32::System::DataExchange::{
        CloseClipboard, EmptyClipboard, EnumClipboardFormats, GetClipboardData,
        GetClipboardFormatNameW, GetClipboardOwner, GetClipboardSequenceNumber, OpenClipboard,
        RegisterClipboardFormatW, SetClipboardData,
    };
    use windows::Win32::System::Memory::{
        GlobalAlloc, GlobalLock, GlobalSize, GlobalUnlock, GMEM_MOVEABLE,
    };
    use windows::Win32::System::Registry::{
        RegCloseKey, RegDeleteValueW, RegOpenKeyExW, RegQueryValueExW, RegSetValueExW, HKEY,
        HKEY_CURRENT_USER, KEY_READ, KEY_SET_VALUE, REG_SZ,
    };
    use windows::Win32::System::Threading::{
        OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32,
        PROCESS_QUERY_LIMITED_INFORMATION,
    };
    use windows::Win32::UI::Accessibility::{
        CUIAutomation, IUIAutomation, IUIAutomationElement, IUIAutomationTextPattern,
        IUIAutomationTextRange,
        IUIAutomationValuePattern, TextUnit_Paragraph, UIA_ButtonControlTypeId,
        UIA_DocumentControlTypeId, UIA_EditControlTypeId, UIA_HyperlinkControlTypeId,
        UIA_MenuItemControlTypeId, UIA_TabItemControlTypeId, UIA_TextPatternId, UIA_ValuePatternId,
    };
    use windows::Win32::System::Ole::SafeArrayDestroy;
    use windows::Win32::UI::HiDpi::{GetDpiForMonitor, MDT_EFFECTIVE_DPI};
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        GetAsyncKeyState, SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, INPUT_MOUSE, KEYBDINPUT,
        KEYEVENTF_KEYUP, MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP, MOUSEINPUT, VIRTUAL_KEY, VK_C,
        VK_CONTROL, VK_DOWN, VK_E, VK_END, VK_ESCAPE, VK_H, VK_HOME, VK_INSERT, VK_LBUTTON, VK_LCONTROL,
        VK_LEFT, VK_LMENU, VK_LSHIFT, VK_LWIN, VK_MENU, VK_RCONTROL, VK_RETURN, VK_RIGHT, VK_RMENU,
        VK_RSHIFT, VK_RWIN, VK_SHIFT, VK_SPACE, VK_TAB, VK_UP, VK_V, VK_X,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        CallNextHookEx, DispatchMessageW, GetAncestor, GetCursorPos, GetForegroundWindow,
        GetGUIThreadInfo, GetMessageW, GetWindowLongPtrW, GetWindowRect, GetWindowThreadProcessId, IsWindowVisible,
        SetCursorPos, SetForegroundWindow, SetWindowLongPtrW, SetWindowPos, SetWindowsHookExW,
        SystemParametersInfoW, TranslateMessage, UnhookWindowsHookEx, WindowFromPoint, GA_ROOT,
        GUITHREADINFO, GWL_EXSTYLE, HWND_TOPMOST, KBDLLHOOKSTRUCT, LLKHF_INJECTED, LLMHF_INJECTED, MSG,
        MSLLHOOKSTRUCT, SPI_GETCLIENTAREAANIMATION, SWP_FRAMECHANGED, SWP_NOACTIVATE, SWP_NOMOVE,
        SWP_NOSIZE, SYSTEM_PARAMETERS_INFO_UPDATE_FLAGS, WH_KEYBOARD_LL, WH_MOUSE_LL, WM_KEYDOWN,
        WM_LBUTTONDOWN, WM_LBUTTONUP, WM_RBUTTONDOWN, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW,
        WS_EX_TOPMOST,
    };

    #[link(name = "dwmapi")]
    extern "system" {
        fn DwmSetWindowAttribute(
            hwnd: *mut core::ffi::c_void,
            dwattribute: u32,
            pvattribute: *const core::ffi::c_void,
            cbattribute: u32,
        ) -> i32;
    }

    const DWMWA_USE_IMMERSIVE_DARK_MODE: u32 = 20;
    const DWMWA_SYSTEMBACKDROP_TYPE: u32 = 38;
    const DWMSBT_NONE: i32 = 1;

    const PERSONALIZE_SUBKEY: PCWSTR =
        w!("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize");
    const APPS_USE_LIGHT_THEME: PCWSTR = w!("AppsUseLightTheme");

    const CF_UNICODETEXT: u32 = 13;
    /// Larger clipboards are left alone instead of being copied around.
    const MAX_SNAPSHOT_BYTES: usize = 64 * 1024 * 1024;
    const RUN_SUBKEY: PCWSTR = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Run");

    fn system_prefers_dark_mode() -> bool {
        unsafe {
            let mut hkey = HKEY::default();
            if RegOpenKeyExW(HKEY_CURRENT_USER, PERSONALIZE_SUBKEY, 0, KEY_READ, &mut hkey)
                != ERROR_SUCCESS
            {
                return true;
            }
            let _guard = RegKeyGuard(hkey);
            let mut light_val: u32 = 0;
            let mut size = std::mem::size_of::<u32>() as u32;
            if RegQueryValueExW(
                hkey,
                APPS_USE_LIGHT_THEME,
                None,
                None,
                Some((&mut light_val as *mut u32).cast()),
                Some(&mut size),
            ) == ERROR_SUCCESS
            {
                light_val == 0
            } else {
                true
            }
        }
    }

    pub fn apply_window_backdrop(
        hwnd_raw: isize,
        window_label: &str,
        appearance_mode: &str,
        _glass_style: &str,
    ) {
        if hwnd_raw == 0 || window_label == "bubble" {
            return;
        }
        let is_dark = if appearance_mode.eq_ignore_ascii_case("light") {
            false
        } else if appearance_mode.eq_ignore_ascii_case("system") {
            system_prefers_dark_mode()
        } else {
            true
        };
        let dark_attr: i32 = if is_dark { 1 } else { 0 };
        // A DWM backdrop or rounded corners paint the whole window rect, including the
        // transparent padding around the card. Every surface is flat, so no window gets one.
        let backdrop_attr: i32 = DWMSBT_NONE;
        unsafe {
            let hwnd = hwnd_raw as *mut core::ffi::c_void;
            // Ignore unsupported HRESULTs gracefully on Windows 10.
            let _ = DwmSetWindowAttribute(
                hwnd,
                DWMWA_USE_IMMERSIVE_DARK_MODE,
                (&dark_attr as *const i32).cast(),
                std::mem::size_of::<i32>() as u32,
            );
            let _ = DwmSetWindowAttribute(
                hwnd,
                DWMWA_SYSTEMBACKDROP_TYPE,
                (&backdrop_attr as *const i32).cast(),
                std::mem::size_of::<i32>() as u32,
            );
        }
    }

    pub fn get_system_reduce_motion() -> bool {
        unsafe {
            let mut animations_enabled = BOOL(1);
            let ok = SystemParametersInfoW(
                SPI_GETCLIENTAREAANIMATION,
                0,
                Some((&mut animations_enabled as *mut BOOL).cast()),
                SYSTEM_PARAMETERS_INFO_UPDATE_FLAGS(0),
            )
            .is_ok();
            if ok {
                !animations_enabled.as_bool()
            } else {
                false
            }
        }
    }

    pub fn apply_overlay_styles(hwnd_raw: isize) {
        unsafe {
            let hwnd = HWND(hwnd_raw as *mut core::ffi::c_void);
            let style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
            let next = style
                | (WS_EX_NOACTIVATE.0 as isize)
                | (WS_EX_TOOLWINDOW.0 as isize)
                | (WS_EX_TOPMOST.0 as isize);
            let _ = SetWindowLongPtrW(hwnd, GWL_EXSTYLE, next);
            let _ = SetWindowPos(
                hwnd,
                HWND_TOPMOST,
                0,
                0,
                0,
                0,
                SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED,
            );
        }
    }

    pub fn set_window_no_activate(hwnd_raw: isize, no_activate: bool) {
        if hwnd_raw == 0 {
            return;
        }
        unsafe {
            let hwnd = HWND(hwnd_raw as *mut core::ffi::c_void);
            let style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
            let next = if no_activate {
                style | (WS_EX_NOACTIVATE.0 as isize)
            } else {
                style & !(WS_EX_NOACTIVATE.0 as isize)
            };
            let _ = SetWindowLongPtrW(hwnd, GWL_EXSTYLE, next);
            let _ = SetWindowPos(
                hwnd,
                HWND_TOPMOST,
                0,
                0,
                0,
                0,
                SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED,
            );
            if !no_activate {
                let _ = SetForegroundWindow(hwnd);
            }
        }
    }

    pub fn get_monitor_work_area_for_point(x: i32, y: i32) -> (i32, i32, i32, i32) {
        unsafe {
            let mon = MonitorFromPoint(POINT { x, y }, MONITOR_DEFAULTTONEAREST);
            let mut info = MONITORINFO {
                cbSize: std::mem::size_of::<MONITORINFO>() as u32,
                ..Default::default()
            };
            if GetMonitorInfoW(mon, &mut info).as_bool() {
                let r = info.rcWork;
                return (r.left, r.top, (r.right - r.left).max(1), (r.bottom - r.top).max(1));
            }
        }
        (0, 0, 1920, 1080)
    }

    pub fn get_dpi_scale_for_point(x: i32, y: i32) -> Option<f64> {
        unsafe {
            let mon = MonitorFromPoint(POINT { x, y }, MONITOR_DEFAULTTONEAREST);
            let mut dpi_x = 0u32;
            let mut dpi_y = 0u32;
            if GetDpiForMonitor(mon, MDT_EFFECTIVE_DPI, &mut dpi_x, &mut dpi_y).is_ok() && dpi_x > 0 {
                return Some((dpi_x as f64) / 96.0);
            }
        }
        None
    }

    pub fn get_foreground_hwnd() -> isize {
        unsafe {
            let hwnd = GetForegroundWindow();
            if hwnd.0.is_null() {
                return 0;
            }
            let mut pid: u32 = 0;
            let _ = GetWindowThreadProcessId(hwnd, Some(&mut pid));
            if pid == std::process::id() {
                return 0;
            }
            hwnd.0 as isize
        }
    }

    pub fn restore_foreground_hwnd(hwnd_raw: isize) {
        if hwnd_raw == 0 {
            return;
        }
        unsafe {
            let hwnd = HWND(hwnd_raw as *mut core::ffi::c_void);
            let _ = SetForegroundWindow(hwnd);
        }
    }

    fn is_terminal_exe_name(exe: &str) -> bool {
        matches!(
            exe,
            "windowsterminal.exe"
                | "wt.exe"
                | "cmd.exe"
                | "powershell.exe"
                | "pwsh.exe"
                | "conhost.exe"
                | "mintty.exe"
                | "wezterm-gui.exe"
                | "alacritty.exe"
                | "kitty.exe"
                | "putty.exe"
                | "kitty_portable.exe"
                | "securecrt.exe"
                | "mobaxterm.exe"
                | "hyper.exe"
                | "tabby.exe"
                | "warp.exe"
                | "terminus.exe"
                | "termius.exe"
                | "rio.exe"
                | "ghostty.exe"
                | "conemu.exe"
                | "conemu64.exe"
                | "cmder.exe"
                | "xshell.exe"
        )
    }

    unsafe fn pid_exe_name(pid: u32) -> Option<String> {
        if pid == 0 {
            return None;
        }
        let proc_handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid).ok()?;
        let mut buf = [0u16; 512];
        let mut len = buf.len() as u32;
        let ok = QueryFullProcessImageNameW(
            proc_handle,
            PROCESS_NAME_WIN32,
            PWSTR(buf.as_mut_ptr()),
            &mut len,
        )
        .is_ok();
        let _ = CloseHandle(proc_handle);
        if !ok || len == 0 {
            return None;
        }
        let path = String::from_utf16_lossy(&buf[..len as usize]).to_lowercase();
        Some(path.rsplit(['\\', '/']).next().unwrap_or("").to_string())
    }

    unsafe fn hwnd_exe_name(hwnd: HWND) -> Option<String> {
        if hwnd.0.is_null() {
            return None;
        }
        let mut pid: u32 = 0;
        let _ = GetWindowThreadProcessId(hwnd, Some(&mut pid));
        pid_exe_name(pid)
    }

    unsafe fn is_hwnd_terminal_app(hwnd: HWND) -> bool {
        hwnd_exe_name(hwnd)
            .map(|exe| is_terminal_exe_name(&exe))
            .unwrap_or(false)
    }

    unsafe fn is_hwnd_creative_app(hwnd: HWND) -> bool {
        hwnd_exe_name(hwnd)
            .map(|exe| is_creative_app_exe(&exe))
            .unwrap_or(false)
    }

    pub fn is_foreground_terminal_app() -> bool {
        unsafe { is_hwnd_terminal_app(GetForegroundWindow()) }
    }

    /// True when the foreground program is a render / 3D / VFX / image editor.
    pub fn foreground_is_creative_app() -> bool {
        unsafe { is_hwnd_creative_app(GetForegroundWindow()) }
    }

    pub fn window_is_creative_app(hwnd_raw: isize) -> bool {
        if hwnd_raw == 0 {
            return false;
        }
        unsafe { is_hwnd_creative_app(HWND(hwnd_raw as *mut core::ffi::c_void)) }
    }

    /// Looks at the window under `(x, y)` so a bubble dropped over a render viewport never
    /// injects triple-clicks or Ctrl+C into that program.
    pub fn point_is_creative_app(x: i32, y: i32) -> bool {
        unsafe {
            let hwnd = WindowFromPoint(POINT { x, y });
            if hwnd.0.is_null() {
                return false;
            }
            let root = GetAncestor(hwnd, GA_ROOT);
            let target = if root.0.is_null() { hwnd } else { root };
            is_hwnd_creative_app(target)
        }
    }

    /// Inspects the top-level window at `(x, y)` (`WindowFromPoint` -> `GetAncestor(GA_ROOT)` -> PID)
    /// so dropping the bubble over a side-by-side terminal never sends `Ctrl+C` (SIGINT).
    pub fn is_point_terminal_app(x: i32, y: i32) -> bool {
        unsafe {
            let hwnd = WindowFromPoint(POINT { x, y });
            if hwnd.0.is_null() {
                return false;
            }
            let root = GetAncestor(hwnd, GA_ROOT);
            let target = if root.0.is_null() { hwnd } else { root };
            is_hwnd_terminal_app(target)
        }
    }

    unsafe fn is_embedded_terminal_element(elem: &IUIAutomationElement) -> bool {
        let class = elem.CurrentClassName().map(|b| b.to_string()).unwrap_or_default();
        let name = elem.CurrentName().map(|b| b.to_string()).unwrap_or_default();
        let class = class.to_lowercase();
        class.contains("xterm")
            || class.contains("terminal")
            || name.to_lowercase().starts_with("terminal")
    }

    /// Terminals embedded in editors (VS Code, JetBrains) share the editor's process name.
    pub fn is_focus_in_embedded_terminal() -> bool {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let Ok(automation) =
                CoCreateInstance::<_, IUIAutomation>(&CUIAutomation, None, CLSCTX_INPROC_SERVER)
            else {
                return false;
            };
            let Ok(focused) = automation.GetFocusedElement() else {
                return false;
            };
            is_embedded_terminal_element(&focused)
        }
    }

    pub fn is_point_embedded_terminal(x: i32, y: i32) -> bool {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let Ok(automation) =
                CoCreateInstance::<_, IUIAutomation>(&CUIAutomation, None, CLSCTX_INPROC_SERVER)
            else {
                return false;
            };
            let Ok(elem) = automation.ElementFromPoint(POINT { x, y }) else {
                return false;
            };
            is_embedded_terminal_element(&elem)
        }
    }

    unsafe fn is_password_element(elem: &IUIAutomationElement) -> bool {
        elem.CurrentIsPassword().is_ok_and(|b| b.as_bool())
    }

    pub fn is_focused_password_field() -> bool {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let Ok(automation) =
                CoCreateInstance::<_, IUIAutomation>(&CUIAutomation, None, CLSCTX_INPROC_SERVER)
            else {
                return false;
            };
            let Ok(focused) = automation.GetFocusedElement() else {
                return false;
            };
            is_password_element(&focused)
        }
    }

    pub fn is_point_password_field(x: i32, y: i32) -> bool {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let Ok(automation) =
                CoCreateInstance::<_, IUIAutomation>(&CUIAutomation, None, CLSCTX_INPROC_SERVER)
            else {
                return false;
            };
            let Ok(elem) = automation.ElementFromPoint(POINT { x, y }) else {
                return false;
            };
            is_password_element(&elem)
        }
    }

    /// Last real (not injected) key or click that can put something on the clipboard.
    static LAST_USER_COPY_ACTION_MS: AtomicU64 = AtomicU64::new(0);
    /// How long an app may take to answer Ctrl+C before we stop looking after the clipboard.
    const LATE_COPY_WATCH_MS: u64 = 2_500;

    /// Serializes our clipboard operations. The number counts them, so an old watcher can tell
    /// that a newer operation took over.
    static CLIPBOARD_OPS: Mutex<u64> = Mutex::new(0);

    fn begin_clipboard_op() -> MutexGuard<'static, u64> {
        let mut op = CLIPBOARD_OPS.lock().unwrap_or_else(|e| e.into_inner());
        *op += 1;
        op
    }

    fn window_pid(hwnd: HWND) -> u32 {
        let mut pid = 0u32;
        if !hwnd.0.is_null() {
            unsafe { GetWindowThreadProcessId(hwnd, Some(&mut pid)) };
        }
        pid
    }

    fn clipboard_owner_pid() -> u32 {
        unsafe { GetClipboardOwner() }.map(window_pid).unwrap_or(0)
    }

    fn clipboard_sequence() -> u32 {
        unsafe { GetClipboardSequenceNumber() }
    }

    struct ClipboardGuard;
    impl ClipboardGuard {
        /// Another program may hold the clipboard for a moment, so retry for about 100 ms.
        fn open() -> Option<Self> {
            for _ in 0..10 {
                if unsafe { OpenClipboard(HWND::default()) }.is_ok() {
                    return Some(Self);
                }
                thread::sleep(Duration::from_millis(10));
            }
            None
        }
    }
    impl Drop for ClipboardGuard {
        fn drop(&mut self) {
            let _ = unsafe { CloseClipboard() };
        }
    }

    /// Every clipboard format that lives in plain memory: text, HTML, RTF, images, file lists.
    struct ClipboardSnapshot(Vec<(u32, Vec<u8>)>);

    enum ReadGlobalError {
        EmptyOrUnavailable,
        TooLarge,
    }

    /// Bytes of an HGLOBAL clipboard entry, enforcing `max_bytes` BEFORE `GlobalLock` / `.to_vec()`.
    unsafe fn read_global_bounded(format: u32, max_bytes: usize) -> Result<Vec<u8>, ReadGlobalError> {
        let Ok(data) = GetClipboardData(format) else {
            return Err(ReadGlobalError::EmptyOrUnavailable);
        };
        let mem = HGLOBAL(data.0);
        let size = GlobalSize(mem);
        if size == 0 {
            return Err(ReadGlobalError::EmptyOrUnavailable);
        }
        if size > max_bytes {
            return Err(ReadGlobalError::TooLarge);
        }
        let ptr = GlobalLock(mem) as *const u8;
        if ptr.is_null() {
            return Err(ReadGlobalError::EmptyOrUnavailable);
        }
        let bytes = std::slice::from_raw_parts(ptr, size).to_vec();
        let _ = GlobalUnlock(mem);
        Ok(bytes)
    }

    /// The whole screen that holds the point: its place, and its pixels.
    pub fn capture_monitor(x: i32, y: i32) -> Result<((i32, i32), crate::screen::Picture), String> {
        unsafe {
            let mut info = MONITORINFO {
                cbSize: std::mem::size_of::<MONITORINFO>() as u32,
                ..Default::default()
            };
            if !GetMonitorInfoW(MonitorFromPoint(POINT { x, y }, MONITOR_DEFAULTTONEAREST), &mut info).as_bool() {
                return Err("The screen was not found".into());
            }
            let r = info.rcMonitor;
            let (w, h) = ((r.right - r.left).max(1), (r.bottom - r.top).max(1));
            let wanted = BITMAPINFO {
                bmiHeader: BITMAPINFOHEADER {
                    biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                    biWidth: w,
                    // Negative: rows from the top down.
                    biHeight: -h,
                    biPlanes: 1,
                    biBitCount: 32,
                    ..Default::default()
                },
                ..Default::default()
            };
            let screen = GetDC(HWND::default());
            let memory = CreateCompatibleDC(screen);
            let mut bits: *mut core::ffi::c_void = std::ptr::null_mut();
            let result = CreateDIBSection(screen, &wanted, DIB_RGB_COLORS, &mut bits, HANDLE::default(), 0)
                .map_err(|e| e.to_string())
                .and_then(|bitmap| {
                    let before = SelectObject(memory, bitmap);
                    let copied = BitBlt(memory, 0, 0, w, h, screen, r.left, r.top, SRCCOPY | CAPTUREBLT);
                    let _ = GdiFlush();
                    let picture = copied.map_err(|e| e.to_string()).map(|()| crate::screen::Picture {
                        width: w as usize,
                        height: h as usize,
                        bgra: std::slice::from_raw_parts(bits as *const u8, w as usize * h as usize * 4).to_vec(),
                    });
                    SelectObject(memory, before);
                    let _ = DeleteObject(bitmap);
                    picture
                });
            let _ = DeleteDC(memory);
            ReleaseDC(HWND::default(), screen);
            result.map(|picture| ((r.left, r.top), picture))
        }
    }

    /// Opens the Windows screen snip and waits for its picture, as the bytes of a `CF_DIB`.
    /// None when it was cancelled: something else got copied, `waiting` ended or a minute passed.
    pub fn snip_screen(waiting: impl Fn() -> bool) -> Result<Option<Vec<u8>>, String> {
        const CF_DIB_FORMAT: u32 = 8;
        const MAX_IMAGE_BYTES: usize = 256 * 1024 * 1024;
        let before = clipboard_sequence();
        std::process::Command::new("explorer.exe")
            .arg("ms-screenclip:")
            .spawn()
            .map_err(|e| e.to_string())?;
        for _ in 0..600 {
            thread::sleep(Duration::from_millis(100));
            if !waiting() {
                return Ok(None);
            }
            if clipboard_sequence() == before {
                continue;
            }
            // The snip may still be filling the clipboard.
            for _ in 0..10 {
                if let Some(_open) = ClipboardGuard::open() {
                    match unsafe { read_global_bounded(CF_DIB_FORMAT, MAX_IMAGE_BYTES) } {
                        Ok(dib) => return Ok(Some(dib)),
                        Err(ReadGlobalError::TooLarge) => return Err("The image is too large".into()),
                        Err(ReadGlobalError::EmptyOrUnavailable) => {}
                    }
                }
                thread::sleep(Duration::from_millis(100));
            }
            return Ok(None);
        }
        Ok(None)
    }

    /// Hands a copy of `bytes` to the clipboard, which must be open and owned by us.
    unsafe fn write_global(format: u32, bytes: &[u8]) -> bool {
        let Ok(mem) = GlobalAlloc(GMEM_MOVEABLE, bytes.len().max(1)) else {
            return false;
        };
        let ptr = GlobalLock(mem) as *mut u8;
        if ptr.is_null() {
            let _ = GlobalFree(mem);
            return false;
        }
        std::ptr::copy_nonoverlapping(bytes.as_ptr(), ptr, bytes.len());
        let _ = GlobalUnlock(mem);
        if SetClipboardData(format, HANDLE(mem.0)).is_err() {
            let _ = GlobalFree(mem);
            return false;
        }
        true
    }

    /// Copies a picture, given as the bytes of a `CF_DIB`, as any other app would.
    pub fn copy_picture(dib: &[u8]) -> bool {
        const CF_DIB_FORMAT: u32 = 8;
        let Some(_open) = ClipboardGuard::open() else {
            return false;
        };
        unsafe { EmptyClipboard().is_ok() && write_global(CF_DIB_FORMAT, dib) }
    }

    /// None = the content cannot be put back faithfully, so it must not be touched.
    fn snapshot_clipboard() -> Option<ClipboardSnapshot> {
        let _open = ClipboardGuard::open()?;
        let mut items = vec![];
        let mut total = 0usize;
        let mut found = 0;
        let mut format = 0u32;
        loop {
            format = unsafe { EnumClipboardFormats(format) };
            if format == 0 {
                break;
            }
            found += 1;
            if matches!(format, 2 | 3 | 9 | 14 | 0x80..=0x8E | 0x200..=0x3FF) {
                continue;
            }
            let mut buf = [0u16; 128];
            let len = unsafe { GetClipboardFormatNameW(format, &mut buf) }.max(0) as usize;
            let name = String::from_utf16_lossy(&buf[..len]);
            if name == "FileContents" {
                return None;
            }
            if name == "DataObject" || name == "Ole Private Data" {
                continue;
            }
            let remaining = MAX_SNAPSHOT_BYTES.saturating_sub(total);
            match unsafe { read_global_bounded(format, remaining) } {
                Ok(bytes) => {
                    total += bytes.len();
                    items.push((format, bytes));
                }
                Err(ReadGlobalError::TooLarge) => return None,
                Err(ReadGlobalError::EmptyOrUnavailable) => {}
            }
        }
        (found == 0 || !items.is_empty()).then_some(ClipboardSnapshot(items))
    }

    fn write_clipboard(items: &[(u32, Vec<u8>)], only_if: Option<u32>) -> bool {
        let Some(_open) = ClipboardGuard::open() else {
            return false;
        };
        if only_if.is_some_and(|expected| clipboard_sequence() != expected) {
            return false;
        }
        unsafe {
            if EmptyClipboard().is_err() {
                return false;
            }
            let mut ok = true;
            for (format, bytes) in items {
                ok &= write_global(*format, bytes);
            }
            if !items.is_empty() {
                let zero = 0u32.to_le_bytes();
                let markers: [PCWSTR; 3] = [
                    w!("ExcludeClipboardContentFromMonitorProcessing"),
                    w!("CanIncludeInClipboardHistory"),
                    w!("CanUploadToCloudClipboard"),
                ];
                for marker in markers {
                    let format = RegisterClipboardFormatW(marker);
                    if format != 0 && !items.iter().any(|(f, _)| *f == format) {
                        write_global(format, &zero);
                    }
                }
            }
            ok
        }
    }

    fn read_clipboard_text() -> Option<(String, u32)> {
        let _open = ClipboardGuard::open()?;
        let bytes = unsafe { read_global_bounded(CF_UNICODETEXT, MAX_SNAPSHOT_BYTES) }.unwrap_or_default();
        let units: Vec<u16> = bytes
            .chunks_exact(2)
            .map(|p| u16::from_le_bytes([p[0], p[1]]))
            .take_while(|u| *u != 0)
            .collect();
        Some((String::from_utf16_lossy(&units), clipboard_sequence()))
    }

    fn wait_until_settled(mut current: u32) {
        for _ in 0..10 {
            thread::sleep(Duration::from_millis(30));
            let now = clipboard_sequence();
            if now == current {
                break;
            }
            current = now;
        }
    }

    fn undo_late_copy(before: ClipboardSnapshot, start: u32, start_ms: u64, target_pid: u32, my_op: u64) {
        let look = || {
            judge(Observation {
                clipboard_changed: clipboard_sequence() != start,
                user_acted: LAST_USER_COPY_ACTION_MS.load(Ordering::Relaxed) > start_ms,
                owned_by_target: target_pid != 0 && clipboard_owner_pid() == target_pid,
            })
        };
        while now_epoch_ms().saturating_sub(start_ms) < LATE_COPY_WATCH_MS {
            thread::sleep(Duration::from_millis(20));
            match look() {
                Verdict::KeepWatching => continue,
                Verdict::LeaveAlone => return,
                Verdict::Restore => {}
            }
            wait_until_settled(clipboard_sequence());
            let op = CLIPBOARD_OPS.lock().unwrap_or_else(|e| e.into_inner());
            let seen = clipboard_sequence();
            if *op == my_op && look() == Verdict::Restore {
                write_clipboard(&before.0, Some(seen));
            }
            return;
        }
    }

    pub fn copy_selection_preserving_clipboard(select: impl FnOnce()) -> Option<String> {
        let op = begin_clipboard_op();
        let before = snapshot_clipboard()?;
        select();
        let start = clipboard_sequence();
        let start_ms = now_epoch_ms();
        let target_pid = window_pid(unsafe { GetForegroundWindow() });
        trigger_copy_shortcut();

        let mut current = start;
        for _ in 0..50 {
            thread::sleep(Duration::from_millis(10));
            current = clipboard_sequence();
            if current != start {
                break;
            }
        }
        if current == start {
            let my_op = *op;
            thread::spawn(move || undo_late_copy(before, start, start_ms, target_pid, my_op));
            return None;
        }
        wait_until_settled(current);
        let (text, copied) = read_clipboard_text()?;
        write_clipboard(&before.0, Some(copied));
        Some(text.trim().to_string()).filter(|t| !t.is_empty())
    }

    fn clipboard_has_formats() -> bool {
        let Some(_open) = ClipboardGuard::open() else {
            // Clipboard is busy; treat as non-empty so callers do not overwrite unknown contents.
            return true;
        };
        unsafe { EnumClipboardFormats(0) != 0 }
    }

    pub fn paste_text_preserving_clipboard(
        text: &str,
        prev_hwnd: isize,
        focus_target: impl FnOnce(),
        before_paste: impl FnOnce(),
    ) -> Result<(), String> {
        let _op = begin_clipboard_op();
        let before = snapshot_clipboard();
        if before.is_none() && clipboard_has_formats() {
            return Err("Cannot safely preserve current clipboard contents.".into());
        }
        let bytes: Vec<u8> = text.encode_utf16().chain([0]).flat_map(u16::to_le_bytes).collect();
        if !write_clipboard(&[(CF_UNICODETEXT, bytes)], None) {
            return Err("The clipboard is in use by another program.".into());
        }
        let ours = clipboard_sequence();
        focus_target();
        thread::sleep(Duration::from_millis(95));
        let fg_now = unsafe { GetForegroundWindow() }.0 as isize;
        let same_target = prev_hwnd != 0 && fg_now == prev_hwnd;
        // Some editors (Scintilla, custom canvases) expose no UIA text control but own a caret.
        // Terminals and protected programs are refused either way.
        let refused = !same_target
            || foreground_is_creative_app()
            || is_foreground_terminal_app()
            || is_focus_in_embedded_terminal()
            || !(focused_element_is_text_control()
                || (window_has_caret(prev_hwnd) && !is_focused_password_field()));
        if refused {
            if let Some(before) = before {
                write_clipboard(&before.0, Some(ours));
            }
            return Err("Replace is not available in this program.".into());
        }
        before_paste();
        trigger_paste_shortcut();
        thread::sleep(Duration::from_millis(450));
        if let Some(before) = before {
            write_clipboard(&before.0, Some(ours));
        }
        Ok(())
    }

    fn window_has_caret(hwnd_raw: isize) -> bool {
        let hwnd = HWND(hwnd_raw as *mut core::ffi::c_void);
        let thread_id = unsafe { GetWindowThreadProcessId(hwnd, None) };
        let mut info = GUITHREADINFO {
            cbSize: std::mem::size_of::<GUITHREADINFO>() as u32,
            ..Default::default()
        };
        thread_id != 0
            && unsafe { GetGUIThreadInfo(thread_id, &mut info) }.is_ok()
            && !info.hwndCaret.0.is_null()
    }

    pub fn get_cursor_pos() -> Option<(i32, i32)> {
        let mut pt = POINT::default();
        unsafe {
            if GetCursorPos(&mut pt).is_ok() {
                Some((pt.x, pt.y))
            } else {
                None
            }
        }
    }

    pub fn is_left_mouse_down() -> bool {
        // This reads the physical button; with swapped buttons the primary one is on the right.
        unsafe {
            use windows::Win32::UI::WindowsAndMessaging::{GetSystemMetrics, SM_SWAPBUTTON};
            let key = if GetSystemMetrics(SM_SWAPBUTTON) != 0 { 0x02 } else { VK_LBUTTON.0 as i32 };
            GetAsyncKeyState(key) < 0
        }
    }

    pub fn double_click_ms() -> u64 {
        u64::from(unsafe { windows::Win32::UI::Input::KeyboardAndMouse::GetDoubleClickTime() })
    }

    pub fn get_window_rect(hwnd_raw: isize) -> Option<(i32, i32, i32, i32)> {
        if hwnd_raw == 0 {
            return None;
        }
        let hwnd = HWND(hwnd_raw as *mut core::ffi::c_void);
        let mut rect = RECT::default();
        unsafe {
            if GetWindowRect(hwnd, &mut rect).is_ok() {
                Some((rect.left, rect.top, rect.right, rect.bottom))
            } else {
                None
            }
        }
    }

    fn get_visible_window_rect(hwnd_raw: isize) -> Option<(i32, i32, i32, i32)> {
        if hwnd_raw == 0 {
            return None;
        }
        let hwnd = HWND(hwnd_raw as *mut core::ffi::c_void);
        if !unsafe { IsWindowVisible(hwnd) }.as_bool() {
            return None;
        }
        get_window_rect(hwnd_raw)
    }

    fn key_input(vk: VIRTUAL_KEY, key_up: bool) -> INPUT {
        INPUT {
            r#type: INPUT_KEYBOARD,
            Anonymous: INPUT_0 {
                ki: KEYBDINPUT {
                    wVk: vk,
                    wScan: 0,
                    dwFlags: if key_up {
                        KEYEVENTF_KEYUP
                    } else {
                        Default::default()
                    },
                    time: 0,
                    dwExtraInfo: 0,
                },
            },
        }
    }

    pub fn send_ctrl_combo(vk: VIRTUAL_KEY) {
        let mut inputs = Vec::with_capacity(12);
        let ctrl_was_down = unsafe {
            for mod_vk in [
                VK_SHIFT, VK_LSHIFT, VK_RSHIFT, VK_MENU, VK_LMENU, VK_RMENU, VK_LWIN, VK_RWIN,
            ] {
                if GetAsyncKeyState(mod_vk.0 as i32) < 0 {
                    inputs.push(key_input(mod_vk, true));
                }
            }
            GetAsyncKeyState(VK_CONTROL.0 as i32) < 0
                || GetAsyncKeyState(VK_LCONTROL.0 as i32) < 0
                || GetAsyncKeyState(VK_RCONTROL.0 as i32) < 0
        };
        if !ctrl_was_down {
            inputs.push(key_input(VK_CONTROL, false));
        }
        inputs.push(key_input(vk, false));
        inputs.push(key_input(vk, true));
        if !ctrl_was_down {
            inputs.push(key_input(VK_CONTROL, true));
        }
        unsafe {
            let _ = SendInput(&inputs, std::mem::size_of::<INPUT>() as i32);
        }
    }

    pub fn send_dictation() {
        let inputs = [
            key_input(VK_LWIN, false),
            key_input(VK_H, false),
            key_input(VK_H, true),
            key_input(VK_LWIN, true),
        ];
        unsafe {
            SendInput(&inputs, std::mem::size_of::<INPUT>() as i32);
        }
    }

    pub fn send_triple_click_at(x: i32, y: i32) {
        unsafe {
            let _ = SetCursorPos(x, y);
        }
        let pair = [
            INPUT {
                r#type: INPUT_MOUSE,
                Anonymous: INPUT_0 {
                    mi: MOUSEINPUT {
                        dx: 0,
                        dy: 0,
                        mouseData: 0,
                        dwFlags: MOUSEEVENTF_LEFTDOWN,
                        time: 0,
                        dwExtraInfo: 0,
                    },
                },
            },
            INPUT {
                r#type: INPUT_MOUSE,
                Anonymous: INPUT_0 {
                    mi: MOUSEINPUT {
                        dx: 0,
                        dy: 0,
                        mouseData: 0,
                        dwFlags: MOUSEEVENTF_LEFTUP,
                        time: 0,
                        dwExtraInfo: 0,
                    },
                },
            },
        ];
        for _ in 0..3 {
            unsafe {
                let _ = SendInput(&pair, std::mem::size_of::<INPUT>() as i32);
            }
            thread::sleep(Duration::from_millis(28));
        }
    }

    struct ComGuard(bool);
    impl Drop for ComGuard {
        fn drop(&mut self) {
            if self.0 {
                unsafe { CoUninitialize() };
            }
        }
    }

    /// Reads the currently selected text directly via UI Automation without touching the clipboard.
    /// Never reads from password fields (`CurrentIsPassword()`).
    pub fn read_selected_text_via_uia() -> Option<String> {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let automation: IUIAutomation =
                CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER).ok()?;
            let focused = automation.GetFocusedElement().ok()?;
            if is_password_element(&focused) {
                return None;
            }
            let pattern = focused
                .GetCurrentPatternAs::<IUIAutomationTextPattern>(UIA_TextPatternId)
                .ok()?;
            let sel = pattern.GetSelection().ok()?;
            let len = sel.Length().ok()?;
            if len <= 0 {
                return None;
            }
            let mut parts = Vec::new();
            for i in 0..len {
                if let Ok(range) = sel.GetElement(i) {
                    if let Ok(bstr) = range.GetText(4000) {
                        let s = bstr.to_string().trim().to_string();
                        if !s.is_empty() {
                            parts.push(s);
                        }
                    }
                }
            }
            let joined = parts.join("\n").trim().to_string();
            if joined.is_empty() {
                None
            } else {
                Some(joined)
            }
        }
    }

    pub fn is_point_interactive_control(x: i32, y: i32) -> bool {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let Ok(automation) =
                CoCreateInstance::<_, IUIAutomation>(&CUIAutomation, None, CLSCTX_INPROC_SERVER)
            else {
                return false;
            };
            let Ok(elem) = automation.ElementFromPoint(POINT { x, y }) else {
                return false;
            };
            let Ok(ctrl_type) = elem.CurrentControlType() else {
                return false;
            };
            ctrl_type == UIA_ButtonControlTypeId
                || ctrl_type == UIA_HyperlinkControlTypeId
                || ctrl_type == UIA_MenuItemControlTypeId
                || ctrl_type == UIA_TabItemControlTypeId
        }
    }

    /// An element that actually holds text (edit box, document, or something exposing a text
    /// pattern). Canvases, viewports, buttons and plain windows are not text controls.
    unsafe fn element_is_text_control(elem: &IUIAutomationElement) -> bool {
        if is_password_element(elem) {
            return false;
        }
        if let Ok(ctrl_type) = elem.CurrentControlType() {
            if ctrl_type == UIA_EditControlTypeId || ctrl_type == UIA_DocumentControlTypeId {
                return true;
            }
        }
        if elem
            .GetCurrentPatternAs::<IUIAutomationTextPattern>(UIA_TextPatternId)
            .is_ok()
        {
            return true;
        }
        if let Ok(value) =
            elem.GetCurrentPatternAs::<IUIAutomationValuePattern>(UIA_ValuePatternId)
        {
            if let Ok(read_only) = value.CurrentIsReadOnly() {
                return !read_only.as_bool();
            }
        }
        false
    }

    /// Whether the focused element is a real text control. Used before sending any synthetic
    /// Ctrl+C so render programs (where Ctrl+C copies scene objects) are never touched.
    pub fn focused_element_is_text_control() -> bool {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let Ok(automation) =
                CoCreateInstance::<_, IUIAutomation>(&CUIAutomation, None, CLSCTX_INPROC_SERVER)
            else {
                return false;
            };
            let Ok(focused) = automation.GetFocusedElement() else {
                return false;
            };
            element_is_text_control(&focused)
        }
    }

    pub fn point_is_text_control(x: i32, y: i32) -> bool {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let Ok(automation) =
                CoCreateInstance::<_, IUIAutomation>(&CUIAutomation, None, CLSCTX_INPROC_SERVER)
            else {
                return false;
            };
            let Ok(elem) = automation.ElementFromPoint(POINT { x, y }) else {
                return false;
            };
            element_is_text_control(&elem)
        }
    }

    /// Whether the focused element takes typed text. None when UI Automation cannot tell
    /// (for example a browser document); `Some(false)` for viewports, canvases and buttons.
    pub fn focused_is_editable() -> Option<bool> {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let automation: IUIAutomation =
                CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER).ok()?;
            let elem = automation.GetFocusedElement().ok()?;
            if is_password_element(&elem) {
                return Some(false);
            }
            if let Ok(value) =
                elem.GetCurrentPatternAs::<IUIAutomationValuePattern>(UIA_ValuePatternId)
            {
                if let Ok(read_only) = value.CurrentIsReadOnly() {
                    return Some(!read_only.as_bool());
                }
            }
            let ctrl_type = elem.CurrentControlType().ok();
            if ctrl_type == Some(UIA_EditControlTypeId) {
                return Some(true);
            }
            let has_text_pattern = elem
                .GetCurrentPatternAs::<IUIAutomationTextPattern>(UIA_TextPatternId)
                .is_ok();
            if ctrl_type == Some(UIA_DocumentControlTypeId) || has_text_pattern {
                return None;
            }
            Some(false)
        }
    }

    unsafe fn text_range_rect(range: &IUIAutomationTextRange) -> Option<(i32, i32, i32, i32)> {
        let array = range.GetBoundingRectangles().ok()?;
        if array.is_null() {
            return None;
        }
        let data = (*array).pvData as *const f64;
        let count = (*array).rgsabound[0].cElements as usize;
        let rect = if data.is_null() {
            None
        } else {
            crate::bubble::union_rects(std::slice::from_raw_parts(data, count))
        };
        let _ = SafeArrayDestroy(array);
        rect
    }

    unsafe fn element_rect(elem: &IUIAutomationElement) -> Option<(i32, i32, i32, i32)> {
        let r = elem.CurrentBoundingRectangle().ok()?;
        (r.right > r.left && r.bottom > r.top).then(|| (r.left, r.top, r.right - r.left, r.bottom - r.top))
    }

    unsafe fn capture_paragraph_with_automation(
        automation: &IUIAutomation,
        x: i32,
        y: i32,
    ) -> Option<ProbeHit> {
        let elem = automation.ElementFromPoint(POINT { x, y }).ok()?;
        if is_password_element(&elem) {
            return None;
        }

        if let Ok(pattern) =
            elem.GetCurrentPatternAs::<IUIAutomationTextPattern>(UIA_TextPatternId)
        {
            if let Ok(range) = pattern.RangeFromPoint(POINT { x, y }) {
                let _ = range.ExpandToEnclosingUnit(TextUnit_Paragraph);
                if let Ok(bstr) = range.GetText(2500) {
                    let txt = bstr.to_string().trim().to_string();
                    if txt.chars().count() >= 2 {
                        let rect = text_range_rect(&range).or_else(|| element_rect(&elem));
                        return Some(ProbeHit { text: txt, rect });
                    }
                }
            }
            if let Ok(range) = pattern.DocumentRange() {
                if let Ok(bstr) = range.GetText(1200) {
                    let txt = bstr.to_string().trim().to_string();
                    if txt.chars().count() >= 2 && txt.chars().count() <= 1150 {
                        return Some(ProbeHit { text: txt, rect: element_rect(&elem) });
                    }
                }
            }
        }

        if let Ok(val_pattern) =
            elem.GetCurrentPatternAs::<IUIAutomationValuePattern>(UIA_ValuePatternId)
        {
            if let Ok(bstr) = val_pattern.CurrentValue() {
                let txt = bstr.to_string().trim().to_string();
                if txt.chars().count() >= 2 {
                    return Some(ProbeHit { text: txt, rect: element_rect(&elem) });
                }
            }
        }

        if let Ok(bstr) = elem.CurrentName() {
            let txt = bstr.to_string().trim().to_string();
            if txt.chars().count() >= 3 {
                return Some(ProbeHit { text: txt, rect: element_rect(&elem) });
            }
        }
        None
    }

    pub fn capture_paragraph_at_point(x: i32, y: i32) -> Option<ProbeHit> {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let automation: IUIAutomation =
                CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER).ok()?;
            capture_paragraph_with_automation(&automation, x, y)
        }
    }

    type HoverProbeJob = (i32, i32, Box<dyn FnOnce(Option<ProbeHit>) + Send>);

    struct HoverProbeWorker {
        slot: Arc<(Mutex<Option<HoverProbeJob>>, Condvar)>,
    }

    fn hover_probe_worker() -> &'static HoverProbeWorker {
        static WORKER: OnceLock<HoverProbeWorker> = OnceLock::new();
        WORKER.get_or_init(|| {
            let slot: Arc<(Mutex<Option<HoverProbeJob>>, Condvar)> =
                Arc::new((Mutex::new(None), Condvar::new()));
            let thread_slot = slot.clone();
            thread::spawn(move || unsafe {
                let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
                let _com = ComGuard(hr.is_ok());
                let mut automation: Option<IUIAutomation> =
                    CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER).ok();
                loop {
                    let job = {
                        let (lock, cvar) = &*thread_slot;
                        let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
                        while guard.is_none() {
                            guard = cvar.wait(guard).unwrap_or_else(|e| e.into_inner());
                        }
                        guard.take()
                    };
                    let Some((x, y, on_result)) = job else {
                        continue;
                    };
                    if automation.is_none() {
                        automation =
                            CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER).ok();
                    }
                    let hit = automation
                        .as_ref()
                        .and_then(|auto| capture_paragraph_with_automation(auto, x, y));
                    on_result(hit);
                }
            });
            HoverProbeWorker { slot }
        })
    }

    /// Submits a hover UIA probe to the dedicated persistent STA worker thread.
    /// Newer requests coalesce (replace) any un-started pending probe.
    pub fn request_hover_probe(x: i32, y: i32, on_result: impl FnOnce(Option<ProbeHit>) + Send + 'static) {
        let (lock, cvar) = &*hover_probe_worker().slot;
        let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
        *guard = Some((x, y, Box::new(on_result)));
        cvar.notify_one();
    }

    enum HookEvent {
        DismissRadial,
        EscapeRadial,
        Selection { x: i32, y: i32 },
    }

    static HOOK_CTX: OnceLock<(mpsc::SyncSender<HookEvent>, HookSharedState)> = OnceLock::new();
    static DOWN_X: AtomicI32 = AtomicI32::new(0);
    static DOWN_Y: AtomicI32 = AtomicI32::new(0);
    static LAST_UP_MS: AtomicU64 = AtomicU64::new(0);
    static LAST_UP_X: AtomicI32 = AtomicI32::new(0);
    static LAST_UP_Y: AtomicI32 = AtomicI32::new(0);

    fn is_point_in_own_cached_windows(state: &HookSharedState, px: i32, py: i32) -> bool {
        [
            &state.radial_hwnd,
            &state.bubble_hwnd,
            &state.quick_hwnd,
            &state.settings_hwnd,
            &state.screen_hwnd,
            &state.shot_hwnd,
        ]
        .iter()
        .any(|hwnd| {
            get_visible_window_rect(hwnd.load(Ordering::Relaxed))
                .map(|(l, t, r, b)| px >= l && px <= r && py >= t && py <= b)
                .unwrap_or(false)
        })
    }

    unsafe extern "system" fn mouse_hook_proc(
        n_code: i32,
        w_param: WPARAM,
        l_param: LPARAM,
    ) -> LRESULT {
        if n_code >= 0 {
            let info = *(l_param.0 as *const MSLLHOOKSTRUCT);
            if (info.flags & LLMHF_INJECTED) != 0 {
                return CallNextHookEx(None, n_code, w_param, l_param);
            }
            if let Some((tx, state)) = HOOK_CTX.get() {
                let msg = w_param.0 as u32;
                let px = info.pt.x;
                let py = info.pt.y;

                if msg == WM_LBUTTONDOWN || msg == WM_RBUTTONDOWN {
                    LAST_USER_COPY_ACTION_MS.store(now_epoch_ms(), Ordering::Relaxed);
                }

                // Outside-click dismiss for radial overlay
                if (msg == WM_LBUTTONDOWN || msg == WM_RBUTTONDOWN)
                    && state.radial_visible.load(Ordering::Relaxed)
                    && !state.radial_pinned.load(Ordering::Relaxed)
                {
                    let elapsed =
                        now_epoch_ms().saturating_sub(state.radial_shown_ms.load(Ordering::Relaxed));
                    if elapsed > 160 {
                        let inside = [&state.radial_hwnd, &state.bubble_hwnd].iter().any(|hwnd| {
                            get_visible_window_rect(hwnd.load(Ordering::Relaxed))
                                .map(|(l, t, r, b)| px >= l && px <= r && py >= t && py <= b)
                                .unwrap_or(false)
                        });
                        if !inside {
                            let _ = tx.try_send(HookEvent::DismissRadial);
                        }
                    }
                }

                if msg == WM_LBUTTONDOWN {
                    DOWN_X.store(px, Ordering::Relaxed);
                    DOWN_Y.store(py, Ordering::Relaxed);
                } else if msg == WM_LBUTTONUP {
                    let now = now_epoch_ms();
                    let prev_up = LAST_UP_MS.swap(now, Ordering::Relaxed);
                    let prev_x = LAST_UP_X.swap(px, Ordering::Relaxed);
                    let prev_y = LAST_UP_Y.swap(py, Ordering::Relaxed);

                    let auto_on = state.auto_popup_enabled.load(Ordering::Relaxed);
                    let dragging_bubble = state.bubble_dragging.load(Ordering::Relaxed);
                    // Only compare against RitalAI's own cached HWNDs (never cross-process WindowFromPoint in WH_MOUSE_LL!).
                    if auto_on
                        && !dragging_bubble
                        && !is_point_in_own_cached_windows(state, px, py)
                    {
                        let scale = get_dpi_scale_for_point(px, py).unwrap_or(1.0);
                        let drag_px = (14.0 * scale).round() as i32;
                        let dbl_px = (8.0 * scale).round() as i32;
                        let dx = (px - DOWN_X.load(Ordering::Relaxed)).abs();
                        let dy = (py - DOWN_Y.load(Ordering::Relaxed)).abs();
                        let is_drag = dx > drag_px || dy > drag_px;
                        let is_dbl_click = now.saturating_sub(prev_up) < 460
                            && (px - prev_x).abs() < dbl_px
                            && (py - prev_y).abs() < dbl_px;
                        if is_drag || is_dbl_click {
                            let _ = tx.try_send(HookEvent::Selection { x: px, y: py });
                        }
                    }
                }
            }
        }
        CallNextHookEx(None, n_code, w_param, l_param)
    }

    unsafe extern "system" fn keyboard_hook_proc(
        n_code: i32,
        w_param: WPARAM,
        l_param: LPARAM,
    ) -> LRESULT {
        if n_code >= 0 && (w_param.0 as u32) == WM_KEYDOWN {
            let kb = *(l_param.0 as *const KBDLLHOOKSTRUCT);
            if (kb.flags.0 & LLKHF_INJECTED.0) != 0 {
                return CallNextHookEx(None, n_code, w_param, l_param);
            }
            let ctrl_held = GetAsyncKeyState(VK_CONTROL.0 as i32) < 0;
            let shift_held = GetAsyncKeyState(VK_SHIFT.0 as i32) < 0;
            // Only Ctrl+C, Ctrl+X, Ctrl+Insert, or Shift+Insert count as user copy actions (not plain 'c'/'x' typing!).
            if (ctrl_held
                && (kb.vkCode == VK_C.0 as u32
                    || kb.vkCode == VK_X.0 as u32
                    || kb.vkCode == VK_INSERT.0 as u32))
                || (shift_held && kb.vkCode == VK_INSERT.0 as u32)
            {
                LAST_USER_COPY_ACTION_MS.store(now_epoch_ms(), Ordering::Relaxed);
            }
            if let Some((tx, state)) = HOOK_CTX.get() {
                if state.radial_visible.load(Ordering::Relaxed)
                    && !state.radial_pinned.load(Ordering::Relaxed)
                    && !state.radial_typing.load(Ordering::Relaxed)
                {
                    let elapsed =
                        now_epoch_ms().saturating_sub(state.radial_shown_ms.load(Ordering::Relaxed));
                    if elapsed > 240 {
                        let vk = kb.vkCode as u16;
                        if vk == VK_ESCAPE.0 {
                            let _ = tx.try_send(HookEvent::EscapeRadial);
                        } else {
                            let radial_is_foreground = {
                                let fg = GetForegroundWindow();
                                !fg.0.is_null()
                                    && fg.0 as isize == state.radial_hwnd.load(Ordering::Relaxed)
                            };
                            let is_modifier = vk == VK_SHIFT.0
                                || vk == VK_LSHIFT.0
                                || vk == VK_RSHIFT.0
                                || vk == VK_CONTROL.0
                                || vk == VK_LCONTROL.0
                                || vk == VK_RCONTROL.0
                                || vk == VK_MENU.0
                                || vk == VK_LMENU.0
                                || vk == VK_RMENU.0
                                || vk == VK_LWIN.0
                                || vk == VK_RWIN.0;
                            let is_nav_key = vk == VK_TAB.0
                                || vk == VK_RETURN.0
                                || vk == VK_SPACE.0
                                || vk == VK_LEFT.0
                                || vk == VK_UP.0
                                || vk == VK_RIGHT.0
                                || vk == VK_DOWN.0
                                || vk == VK_HOME.0
                                || vk == VK_END.0;
                            let is_radial_shortcut =
                                ctrl_held && (vk == VK_C.0 || vk == VK_RETURN.0 || vk == VK_E.0);
                            let is_recent_copy = vk == VK_C.0 && ctrl_held && elapsed < 650;
                            if !radial_is_foreground
                                && !is_modifier
                                && !is_nav_key
                                && !is_radial_shortcut
                                && !is_recent_copy
                            {
                                let _ = tx.try_send(HookEvent::DismissRadial);
                            }
                        }
                    }
                }
            }
        }
        CallNextHookEx(None, n_code, w_param, l_param)
    }

    pub fn start_global_hooks(app: AppHandle, state: HookSharedState) {
        let (tx, rx) = mpsc::sync_channel::<HookEvent>(32);
        thread::spawn(move || {
            while let Ok(ev) = rx.recv() {
                match ev {
                    HookEvent::DismissRadial => {
                        let _ = app.emit("rital://native-dismiss-radial", ());
                    }
                    HookEvent::EscapeRadial => {
                        let _ = app.emit("rital://popup-escape", ());
                    }
                    HookEvent::Selection { x, y } => {
                        thread::sleep(Duration::from_millis(75));
                        let _ = app.emit(
                            "rital://native-selection",
                            serde_json::json!({ "x": x, "y": y }),
                        );
                    }
                }
            }
        });

        thread::spawn(move || unsafe {
            let _ = HOOK_CTX.set((tx, state));
            let mouse_hook = SetWindowsHookExW(WH_MOUSE_LL, Some(mouse_hook_proc), None, 0).ok();
            let kb_hook = SetWindowsHookExW(WH_KEYBOARD_LL, Some(keyboard_hook_proc), None, 0).ok();
            let mut msg = MSG::default();
            while GetMessageW(&mut msg, None, 0, 0).0 > 0 {
                let _ = TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
            if let Some(h) = mouse_hook {
                let _ = UnhookWindowsHookEx(h);
            }
            if let Some(h) = kb_hook {
                let _ = UnhookWindowsHookEx(h);
            }
        });
    }

    fn trigger_copy_shortcut() {
        send_ctrl_combo(VK_C);
    }

    fn trigger_paste_shortcut() {
        send_ctrl_combo(VK_V);
    }

    struct RegKeyGuard(HKEY);
    impl Drop for RegKeyGuard {
        fn drop(&mut self) {
            unsafe {
                let _ = RegCloseKey(self.0);
            }
        }
    }

    fn run_value_name() -> Vec<u16> {
        crate::app_ids::run_value().encode_utf16().chain(std::iter::once(0)).collect()
    }

    pub fn get_launch_at_login() -> bool {
        let name = run_value_name();
        unsafe {
            let mut hkey = HKEY::default();
            if RegOpenKeyExW(HKEY_CURRENT_USER, RUN_SUBKEY, 0, KEY_READ, &mut hkey) != ERROR_SUCCESS {
                return false;
            }
            let _guard = RegKeyGuard(hkey);
            let mut size = 0u32;
            RegQueryValueExW(hkey, PCWSTR(name.as_ptr()), None, None, None, Some(&mut size)) == ERROR_SUCCESS
        }
    }

    pub fn set_launch_at_login(enabled: bool) -> Result<bool, String> {
        let name = run_value_name();
        unsafe {
            let mut hkey = HKEY::default();
            let open_err = RegOpenKeyExW(
                HKEY_CURRENT_USER,
                RUN_SUBKEY,
                0,
                KEY_READ | KEY_SET_VALUE,
                &mut hkey,
            );
            if open_err != ERROR_SUCCESS {
                return Err(format!("Failed to open startup registry key (error {})", open_err.0));
            }
            let _guard = RegKeyGuard(hkey);
            if enabled {
                let exe = std::env::current_exe().map_err(|e| e.to_string())?;
                let val = format!("\"{}\"", exe.display());
                let wide: Vec<u16> = val.encode_utf16().chain(std::iter::once(0)).collect();
                let bytes = std::slice::from_raw_parts(wide.as_ptr() as *const u8, wide.len() * 2);
                let set_err = RegSetValueExW(hkey, PCWSTR(name.as_ptr()), 0, REG_SZ, Some(bytes));
                if set_err != ERROR_SUCCESS {
                    return Err(format!("Failed to write startup registry value (error {})", set_err.0));
                }
                Ok(true)
            } else {
                let del_err = RegDeleteValueW(hkey, PCWSTR(name.as_ptr()));
                if del_err != ERROR_SUCCESS && del_err != ERROR_FILE_NOT_FOUND {
                    return Err(format!("Failed to delete startup registry value (error {})", del_err.0));
                }
                Ok(false)
            }
        }
    }
}

#[cfg(target_os = "windows")]
pub use platform::{
    apply_overlay_styles, apply_window_backdrop, capture_monitor, capture_paragraph_at_point,
    copy_picture, copy_selection_preserving_clipboard, double_click_ms, focused_element_is_text_control, focused_is_editable,
    foreground_is_creative_app, get_cursor_pos, get_dpi_scale_for_point, get_foreground_hwnd,
    get_launch_at_login, get_monitor_work_area_for_point, get_system_reduce_motion,
    get_window_rect, is_focus_in_embedded_terminal, is_focused_password_field,
    is_foreground_terminal_app, is_left_mouse_down, is_point_embedded_terminal,
    is_point_interactive_control, is_point_password_field, is_point_terminal_app,
    paste_text_preserving_clipboard, point_is_creative_app, point_is_text_control,
    read_selected_text_via_uia, request_hover_probe, restore_foreground_hwnd,
    send_dictation, send_triple_click_at, set_launch_at_login, set_window_no_activate, snip_screen,
    start_global_hooks,
    window_is_creative_app,
};

#[cfg(not(target_os = "windows"))]
pub fn capture_monitor(_x: i32, _y: i32) -> Result<((i32, i32), crate::screen::Picture), String> {
    Err("Screen capture needs Windows".into())
}
#[cfg(not(target_os = "windows"))]
pub fn snip_screen(_waiting: impl Fn() -> bool) -> Result<Option<Vec<u8>>, String> {
    Err("Screen capture needs Windows".into())
}
#[cfg(not(target_os = "windows"))]
pub fn copy_picture(_dib: &[u8]) -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn apply_overlay_styles(_hwnd_raw: isize) {}
#[cfg(not(target_os = "windows"))]
pub fn apply_window_backdrop(
    _hwnd_raw: isize,
    _window_label: &str,
    _appearance_mode: &str,
    _glass_style: &str,
) {
}
#[cfg(not(target_os = "windows"))]
pub fn get_system_reduce_motion() -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn set_window_no_activate(_hwnd_raw: isize, _no_activate: bool) {}
#[cfg(not(target_os = "windows"))]
pub fn get_monitor_work_area_for_point(_x: i32, _y: i32) -> (i32, i32, i32, i32) {
    (0, 0, 1920, 1080)
}
#[cfg(not(target_os = "windows"))]
pub fn get_dpi_scale_for_point(_x: i32, _y: i32) -> Option<f64> {
    None
}
#[cfg(not(target_os = "windows"))]
pub fn get_foreground_hwnd() -> isize {
    0
}
#[cfg(not(target_os = "windows"))]
pub fn restore_foreground_hwnd(_hwnd_raw: isize) {}
#[cfg(not(target_os = "windows"))]
pub fn is_foreground_terminal_app() -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn is_point_terminal_app(_x: i32, _y: i32) -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn is_focus_in_embedded_terminal() -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn is_point_embedded_terminal(_x: i32, _y: i32) -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn is_focused_password_field() -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn is_point_password_field(_x: i32, _y: i32) -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn copy_selection_preserving_clipboard(_select: impl FnOnce()) -> Option<String> {
    None
}
#[cfg(not(target_os = "windows"))]
pub fn paste_text_preserving_clipboard(
    _text: &str,
    _prev_hwnd: isize,
    _focus_target: impl FnOnce(),
    _before_paste: impl FnOnce(),
) -> Result<(), String> {
    Err("Only available on Windows.".into())
}
#[cfg(not(target_os = "windows"))]
pub fn read_selected_text_via_uia() -> Option<String> {
    None
}
#[cfg(not(target_os = "windows"))]
pub fn is_point_interactive_control(_x: i32, _y: i32) -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn request_hover_probe(
    _x: i32,
    _y: i32,
    _on_result: impl FnOnce(Option<ProbeHit>) + Send + 'static,
) {
}
#[cfg(not(target_os = "windows"))]
pub fn send_dictation() {}
#[cfg(not(target_os = "windows"))]
pub fn capture_paragraph_at_point(_x: i32, _y: i32) -> Option<ProbeHit> {
    None
}
#[cfg(not(target_os = "windows"))]
pub fn focused_is_editable() -> Option<bool> {
    None
}
#[cfg(not(target_os = "windows"))]
pub fn get_cursor_pos() -> Option<(i32, i32)> {
    None
}
#[cfg(not(target_os = "windows"))]
pub fn is_left_mouse_down() -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn double_click_ms() -> u64 {
    500
}
#[cfg(not(target_os = "windows"))]
pub fn get_window_rect(_hwnd_raw: isize) -> Option<(i32, i32, i32, i32)> {
    None
}
#[cfg(not(target_os = "windows"))]
pub fn send_triple_click_at(_x: i32, _y: i32) {}
#[cfg(not(target_os = "windows"))]
pub fn start_global_hooks(_app: AppHandle, _state: HookSharedState) {}
#[cfg(not(target_os = "windows"))]
pub fn get_launch_at_login() -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn set_launch_at_login(enabled: bool) -> Result<bool, String> {
    Ok(enabled)
}
#[cfg(not(target_os = "windows"))]
pub fn focused_element_is_text_control() -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn foreground_is_creative_app() -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn window_is_creative_app(_hwnd_raw: isize) -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn point_is_creative_app(_x: i32, _y: i32) -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn point_is_text_control(_x: i32, _y: i32) -> bool {
    false
}

#[cfg(test)]
mod tests {
    use super::is_creative_app_exe;

    #[test]
    fn recognises_render_and_creative_apps_case_insensitively() {
        for exe in [
            "blender.exe",
            "BLENDER.EXE",
            "C:\\Program Files\\Blender Foundation\\Blender 4.2\\blender.exe",
            "unrealeditor.exe",
            "UE4Editor.exe",
            "AfterFX.exe",
            "Adobe Premiere Pro.exe",
            "Photoshop.exe",
            "Illustrator.exe",
            "Resolve.exe",
            "Cinema 4D.exe",
            "maya.exe",
            "3dsmax.exe",
            "houdinifx.exe",
            "substance 3d painter.exe",
            "Unity.exe",
            "NukeX.exe",
            "krita.exe",
            "gimp-2.10.exe",
            "obs64.exe",
            "Natron.exe",
            "zbrush.exe",
            "Figma.exe",
            "AffinityPhoto.exe",
            "AffinityDesigner2.exe",
            "AffinityPublisher.exe",
            "WindowsTerminal.exe",
            "wt.exe",
            "cmd.exe",
            "powershell.exe",
            "pwsh.exe",
            "wezterm-gui.exe",
            "alacritty.exe",
            "acad.exe",
            "SOLIDWORKS.exe",
            "SLDWORKS.exe",
        ] {
            assert!(is_creative_app_exe(exe), "expected creative app: {exe}");
        }
    }

    #[test]
    fn leaves_regular_text_apps_alone() {
        for exe in [
            "",
            "notepad.exe",
            "Code.exe",
            "WINWORD.EXE",
            "chrome.exe",
            "firefox.exe",
            "msedge.exe",
            "Telegram.exe",
            "explorer.exe",
            "blender_notes.txt",
        ] {
            assert!(!is_creative_app_exe(exe), "expected regular app: {exe}");
        }
    }
}
