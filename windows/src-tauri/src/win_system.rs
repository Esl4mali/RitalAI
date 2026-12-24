use std::sync::{
    atomic::{AtomicBool, AtomicIsize, AtomicU64},
    Arc,
};
use tauri::AppHandle;

#[derive(Clone)]
pub struct HookSharedState {
    pub auto_popup_enabled: Arc<AtomicBool>,
    pub bubble_dragging: Arc<AtomicBool>,
    pub radial_visible: Arc<AtomicBool>,
    pub radial_pinned: Arc<AtomicBool>,
    pub radial_typing: Arc<AtomicBool>,
    pub radial_hwnd: Arc<AtomicIsize>,
    pub bubble_hwnd: Arc<AtomicIsize>,
    pub radial_shown_ms: Arc<AtomicU64>,
    pub prev_foreground_hwnd: Arc<AtomicIsize>,
}

pub fn now_epoch_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

#[cfg(target_os = "windows")]
mod platform {
    use super::*;
    use crate::clipboard_watch::{judge, Observation, Verdict};
    use std::os::windows::process::CommandExt;
    use std::sync::atomic::{AtomicI32, Ordering};
    use std::sync::{mpsc, Mutex, MutexGuard, OnceLock};
    use std::thread;
    use std::time::Duration;
    use tauri::Emitter;
    use windows::core::{w, PCWSTR, PWSTR};
    use windows::Win32::Foundation::{CloseHandle, GlobalFree, HANDLE, HGLOBAL, HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
    use windows::Win32::Graphics::Gdi::{
        GetMonitorInfoW, MonitorFromPoint, MONITORINFO, MONITOR_DEFAULTTONEAREST,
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
    use windows::Win32::System::Threading::{
        OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32,
        PROCESS_QUERY_LIMITED_INFORMATION,
    };
    use windows::Win32::UI::Accessibility::{
        CUIAutomation, IUIAutomation, IUIAutomationTextPattern, IUIAutomationValuePattern,
        TextUnit_Paragraph, UIA_ButtonControlTypeId, UIA_EditControlTypeId, UIA_HyperlinkControlTypeId,
        UIA_MenuItemControlTypeId, UIA_TabItemControlTypeId, UIA_TextPatternId, UIA_ValuePatternId,
    };
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        GetAsyncKeyState, SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, INPUT_MOUSE, KEYBDINPUT,
        KEYEVENTF_KEYUP, MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP, MOUSEINPUT, VIRTUAL_KEY, VK_C,
        VK_CONTROL, VK_ESCAPE, VK_INSERT, VK_LBUTTON, VK_LCONTROL, VK_LMENU, VK_LSHIFT, VK_LWIN, VK_MENU, VK_RCONTROL,
        VK_RMENU, VK_RSHIFT, VK_RWIN, VK_SHIFT, VK_V, VK_X,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        CallNextHookEx, DispatchMessageW, GetCursorPos, GetForegroundWindow, GetMessageW,
        GetWindowLongPtrW, GetWindowRect, GetWindowThreadProcessId, SetCursorPos,
        SetForegroundWindow, SetWindowLongPtrW, SetWindowPos, SetWindowsHookExW, TranslateMessage,
        UnhookWindowsHookEx, WindowFromPoint, GWL_EXSTYLE, HWND_TOPMOST, KBDLLHOOKSTRUCT,
        LLKHF_INJECTED, LLMHF_INJECTED, MSG, MSLLHOOKSTRUCT, SWP_FRAMECHANGED, SWP_NOACTIVATE,
        SWP_NOMOVE, SWP_NOSIZE, WH_KEYBOARD_LL, WH_MOUSE_LL, WM_KEYDOWN, WM_LBUTTONDOWN,
        WM_LBUTTONUP, WM_RBUTTONDOWN, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST,
    };

    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    const CF_UNICODETEXT: u32 = 13;
    /// Larger clipboards are left alone instead of being copied around.
    const MAX_SNAPSHOT_BYTES: usize = 64 * 1024 * 1024;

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

    pub fn is_foreground_terminal_app() -> bool {
        unsafe {
            let hwnd = GetForegroundWindow();
            if hwnd.0.is_null() {
                return false;
            }
            let mut pid: u32 = 0;
            let _ = GetWindowThreadProcessId(hwnd, Some(&mut pid));
            if pid == 0 {
                return false;
            }
            let Ok(proc_handle) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) else {
                return false;
            };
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
                return false;
            }
            let path = String::from_utf16_lossy(&buf[..len as usize]).to_lowercase();
            let exe = path.rsplit(['\\', '/']).next().unwrap_or("");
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
            let class = focused.CurrentClassName().map(|b| b.to_string()).unwrap_or_default();
            let name = focused.CurrentName().map(|b| b.to_string()).unwrap_or_default();
            let class = class.to_lowercase();
            class.contains("xterm")
                || class.contains("terminal")
                || name.to_lowercase().starts_with("terminal")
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

    /// Bytes of an HGLOBAL clipboard entry. The clipboard must be open.
    unsafe fn read_global(format: u32) -> Option<Vec<u8>> {
        let mem = HGLOBAL(GetClipboardData(format).ok()?.0);
        let size = GlobalSize(mem);
        let ptr = GlobalLock(mem) as *const u8;
        if ptr.is_null() {
            return None;
        }
        let bytes = std::slice::from_raw_parts(ptr, size).to_vec();
        let _ = GlobalUnlock(mem);
        Some(bytes)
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
        // On success Windows owns the memory.
        if SetClipboardData(format, HANDLE(mem.0)).is_err() {
            let _ = GlobalFree(mem);
            return false;
        }
        true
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
            // GDI handles and private ranges are not memory blocks. Windows recreates bitmaps from DIB.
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
            if let Some(bytes) = unsafe { read_global(format) } {
                total += bytes.len();
                if total > MAX_SNAPSHOT_BYTES {
                    return None;
                }
                items.push((format, bytes));
            }
        }
        (found == 0 || !items.is_empty()).then_some(ClipboardSnapshot(items))
    }

    /// Replaces the clipboard and asks clipboard managers, history and cloud sync to skip it.
    /// With `only_if`, does nothing unless the content still has that sequence number.
    fn write_clipboard(items: &[(u32, Vec<u8>)], only_if: Option<u32>) -> bool {
        let Some(_open) = ClipboardGuard::open() else {
            return false;
        };
        // Checked while open: nobody else can change the content between check and write.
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

    /// Text and the sequence number of that content. Reading can itself raise the number, because
    /// some apps only produce the text on request, so it is taken after the read while still open.
    fn read_clipboard_text() -> Option<(String, u32)> {
        let _open = ClipboardGuard::open()?;
        let bytes = unsafe { read_global(CF_UNICODETEXT) }.unwrap_or_default();
        let units: Vec<u16> = bytes
            .chunks_exact(2)
            .map(|p| u16::from_le_bytes([p[0], p[1]]))
            .take_while(|u| *u != 0)
            .collect();
        Some((String::from_utf16_lossy(&units), clipboard_sequence()))
    }

    /// Returns once the app stopped adding formats.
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

    /// Copies the selection of the focused app and puts the previous clipboard back, whatever it held.
    /// `select` runs just before Ctrl+C.
    pub fn copy_selection_preserving_clipboard(select: impl FnOnce()) -> Option<String> {
        let op = begin_clipboard_op();
        let before = snapshot_clipboard()?;
        select();
        let start = clipboard_sequence();
        let start_ms = now_epoch_ms();
        let target_pid = window_pid(unsafe { GetForegroundWindow() });
        trigger_copy_shortcut();

        // Wait for the app to answer, then until it stops adding formats.
        let mut current = start;
        for _ in 0..50 {
            thread::sleep(Duration::from_millis(10));
            current = clipboard_sequence();
            if current != start {
                break;
            }
        }
        if current == start {
            // No answer yet. Do not keep the user waiting, but clean up if it still comes.
            let my_op = *op;
            thread::spawn(move || undo_late_copy(before, start, start_ms, target_pid, my_op));
            return None;
        }
        wait_until_settled(current);
        let (text, copied) = read_clipboard_text()?;
        write_clipboard(&before.0, Some(copied));
        Some(text.trim().to_string()).filter(|t| !t.is_empty())
    }

    /// Pastes `text` through the clipboard and puts the previous clipboard back afterwards.
    /// `focus_target` brings the target window forward.
    pub fn paste_text_preserving_clipboard(text: &str, focus_target: impl FnOnce()) -> Result<(), String> {
        let _op = begin_clipboard_op();
        let before = snapshot_clipboard();
        let bytes: Vec<u8> = text.encode_utf16().chain([0]).flat_map(u16::to_le_bytes).collect();
        if !write_clipboard(&[(CF_UNICODETEXT, bytes)], None) {
            return Err("The clipboard is in use by another program.".into());
        }
        let ours = clipboard_sequence();
        focus_target();
        thread::sleep(Duration::from_millis(95));
        trigger_paste_shortcut();
        // Slow apps read the clipboard well after the key press.
        thread::sleep(Duration::from_millis(450));
        if let Some(before) = before {
            write_clipboard(&before.0, Some(ours));
        }
        Ok(())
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
        unsafe { GetAsyncKeyState(VK_LBUTTON.0 as i32) < 0 }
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

    pub fn is_point_in_own_process(x: i32, y: i32) -> bool {
        unsafe {
            let hwnd = WindowFromPoint(POINT { x, y });
            if hwnd.0.is_null() {
                return false;
            }
            let mut pid: u32 = 0;
            let _ = GetWindowThreadProcessId(hwnd, Some(&mut pid));
            pid == std::process::id()
        }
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
        // Release any held Shift/Alt/Win modifiers first (prevents Ctrl+Shift+Space -> Ctrl+Shift+C DevTools collision!)
        let mut inputs = Vec::with_capacity(12);
        unsafe {
            for mod_vk in [
                VK_SHIFT, VK_LSHIFT, VK_RSHIFT, VK_MENU, VK_LMENU, VK_RMENU, VK_LWIN, VK_RWIN,
            ] {
                if GetAsyncKeyState(mod_vk.0 as i32) < 0 {
                    inputs.push(key_input(mod_vk, true));
                }
            }
        }
        inputs.push(key_input(VK_CONTROL, false));
        inputs.push(key_input(vk, false));
        inputs.push(key_input(vk, true));
        inputs.push(key_input(VK_CONTROL, true));
        unsafe {
            let _ = SendInput(&inputs, std::mem::size_of::<INPUT>() as i32);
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
    pub fn read_selected_text_via_uia() -> Option<String> {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let automation: IUIAutomation =
                CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER).ok()?;
            let focused = automation.GetFocusedElement().ok()?;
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

    /// Whether the focused element takes typed text. None when UI Automation does not tell.
    pub fn focused_is_editable() -> Option<bool> {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let automation: IUIAutomation =
                CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER).ok()?;
            let elem = automation.GetFocusedElement().ok()?;
            if let Ok(value) =
                elem.GetCurrentPatternAs::<IUIAutomationValuePattern>(UIA_ValuePatternId)
            {
                if let Ok(read_only) = value.CurrentIsReadOnly() {
                    return Some(!read_only.as_bool());
                }
            }
            (elem.CurrentControlType().ok()? == UIA_EditControlTypeId).then_some(true)
        }
    }

    pub fn capture_paragraph_at_point(x: i32, y: i32) -> Option<String> {
        unsafe {
            let hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let _com = ComGuard(hr.is_ok());
            let automation: IUIAutomation =
                CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER).ok()?;
            let elem = automation.ElementFromPoint(POINT { x, y }).ok()?;

            if let Ok(pattern) =
                elem.GetCurrentPatternAs::<IUIAutomationTextPattern>(UIA_TextPatternId)
            {
                // Use RangeFromPoint + ExpandToEnclosingUnit(Paragraph) so we grab the exact paragraph under cursor!
                if let Ok(range) = pattern.RangeFromPoint(POINT { x, y }) {
                    let _ = range.ExpandToEnclosingUnit(TextUnit_Paragraph);
                    if let Ok(bstr) = range.GetText(2500) {
                        let txt = bstr.to_string().trim().to_string();
                        if txt.chars().count() >= 2 {
                            return Some(txt);
                        }
                    }
                }
                if let Ok(range) = pattern.DocumentRange() {
                    if let Ok(bstr) = range.GetText(1200) {
                        let txt = bstr.to_string().trim().to_string();
                        if txt.chars().count() >= 2 && txt.chars().count() <= 1150 {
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
                    if txt.chars().count() >= 2 {
                        return Some(txt);
                    }
                }
            }

            if let Ok(bstr) = elem.CurrentName() {
                let txt = bstr.to_string().trim().to_string();
                if txt.chars().count() >= 3 {
                    return Some(txt);
                }
            }
            None
        }
    }

    pub fn probe_hover_target_at_point(x: i32, y: i32) -> Option<String> {
        let txt = capture_paragraph_at_point(x, y)?;
        let clean = txt.replace('\n', " ").trim().to_string();
        if clean.chars().count() < 2 {
            return None;
        }
        Some(clean.chars().take(48).collect())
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

    unsafe extern "system" fn mouse_hook_proc(
        n_code: i32,
        w_param: WPARAM,
        l_param: LPARAM,
    ) -> LRESULT {
        if n_code >= 0 {
            let info = *(l_param.0 as *const MSLLHOOKSTRUCT);
            // Ignore synthetic/injected mouse events (e.g. our own triple-click fallback)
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
                        // The bubble handles its own click: a second one closes the popup.
                        let inside = [&state.radial_hwnd, &state.bubble_hwnd].iter().any(|hwnd| {
                            get_window_rect(hwnd.load(Ordering::Relaxed))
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
                    if auto_on && !dragging_bubble && !is_point_in_own_process(px, py) {
                        let dx = (px - DOWN_X.load(Ordering::Relaxed)).abs();
                        let dy = (py - DOWN_Y.load(Ordering::Relaxed)).abs();
                        let is_drag = dx > 14 || dy > 14;
                        let is_dbl_click = now.saturating_sub(prev_up) < 460
                            && (px - prev_x).abs() < 8
                            && (py - prev_y).abs() < 8;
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
            // Ctrl+C, Ctrl+X and Ctrl+Insert, in any combination: these can be the user's own copy.
            if [VK_C, VK_X, VK_INSERT].iter().any(|k| k.0 as u32 == kb.vkCode) {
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
                        let ctrl_held = GetAsyncKeyState(VK_CONTROL.0 as i32) < 0;
                        let is_recent_copy = vk == VK_C.0 && ctrl_held && elapsed < 650;
                        if vk == VK_ESCAPE.0 {
                            // Esc steps back one stage; the popup decides when to close.
                            let _ = tx.try_send(HookEvent::EscapeRadial);
                        } else if !is_modifier && !is_recent_copy {
                            let _ = tx.try_send(HookEvent::DismissRadial);
                        }
                    }
                }
            }
        }
        CallNextHookEx(None, n_code, w_param, l_param)
    }

    pub fn start_global_hooks(app: AppHandle, state: HookSharedState) {
        let (tx, rx) = mpsc::sync_channel::<HookEvent>(32);
        // Single dedicated worker thread handles hook events (zero thread-spawn inside low-level hook callbacks!)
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
            // Check > 0 so GetMessageW returning -1 never spins at 100% CPU.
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

    pub fn get_launch_at_login() -> bool {
        std::process::Command::new("reg")
            .creation_flags(CREATE_NO_WINDOW)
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

    pub fn set_launch_at_login(enabled: bool) -> Result<bool, String> {
        if enabled {
            let exe = std::env::current_exe().map_err(|e| e.to_string())?;
            let val = format!("\"{}\"", exe.display());
            let status = std::process::Command::new("reg")
                .creation_flags(CREATE_NO_WINDOW)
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
                .creation_flags(CREATE_NO_WINDOW)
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
}

#[cfg(target_os = "windows")]
pub use platform::{
    apply_overlay_styles, capture_paragraph_at_point, copy_selection_preserving_clipboard, focused_is_editable, get_cursor_pos, get_foreground_hwnd, get_launch_at_login,
    get_monitor_work_area_for_point, get_window_rect, is_focus_in_embedded_terminal,
    is_foreground_terminal_app, is_left_mouse_down, is_point_in_own_process, is_point_interactive_control,
    paste_text_preserving_clipboard, probe_hover_target_at_point, read_selected_text_via_uia, restore_foreground_hwnd,
    send_triple_click_at, set_launch_at_login, set_window_no_activate, start_global_hooks,
};

#[cfg(not(target_os = "windows"))]
pub fn apply_overlay_styles(_hwnd_raw: isize) {}
#[cfg(not(target_os = "windows"))]
pub fn set_window_no_activate(_hwnd_raw: isize, _no_activate: bool) {}
#[cfg(not(target_os = "windows"))]
pub fn get_monitor_work_area_for_point(_x: i32, _y: i32) -> (i32, i32, i32, i32) {
    (0, 0, 1920, 1080)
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
pub fn is_focus_in_embedded_terminal() -> bool {
    false
}
#[cfg(not(target_os = "windows"))]
pub fn copy_selection_preserving_clipboard(_select: impl FnOnce()) -> Option<String> {
    None
}
#[cfg(not(target_os = "windows"))]
pub fn paste_text_preserving_clipboard(_text: &str, _focus_target: impl FnOnce()) -> Result<(), String> {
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
pub fn probe_hover_target_at_point(_x: i32, _y: i32) -> Option<String> {
    None
}
#[cfg(not(target_os = "windows"))]
pub fn capture_paragraph_at_point(_x: i32, _y: i32) -> Option<String> {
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
pub fn get_window_rect(_hwnd_raw: isize) -> Option<(i32, i32, i32, i32)> {
    None
}
#[cfg(not(target_os = "windows"))]
pub fn is_point_in_own_process(_x: i32, _y: i32) -> bool {
    false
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
