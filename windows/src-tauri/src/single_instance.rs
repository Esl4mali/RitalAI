//! One running copy. Opening the app again shows the window of the copy already running, instead of
//! starting a second one with its own icon and mouse hook.

use windows::core::PCWSTR;
use windows::Win32::Foundation::{GetLastError, ERROR_ALREADY_EXISTS, HANDLE, WAIT_OBJECT_0};
use windows::Win32::System::Threading::{CreateEventW, SetEvent, WaitForSingleObject, INFINITE};
use windows::Win32::UI::WindowsAndMessaging::{AllowSetForegroundWindow, ASFW_ANY};

/// False when another copy already runs; that copy is asked to open and this one should exit.
/// In the first copy, `on_open` runs each time the app is opened again.
pub fn claim(identifier: &str, on_open: impl Fn() + Send + 'static) -> bool {
    let name: Vec<u16> = format!("Local\\{identifier}.open")
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();
    // SAFETY: `name` is null terminated and outlives the call; the handle stays open for the whole run.
    unsafe {
        let Ok(event) = CreateEventW(None, false, false, PCWSTR(name.as_ptr())) else {
            // Without the event there is nothing to compare with, so start as usual.
            return true;
        };
        if GetLastError() == ERROR_ALREADY_EXISTS {
            // The user opened this copy, so it holds the right to the front and passes it on.
            let _ = AllowSetForegroundWindow(ASFW_ANY);
            let _ = SetEvent(event);
            return false;
        }
        let raw = event.0 as isize;
        std::thread::spawn(move || {
            while WaitForSingleObject(HANDLE(raw as *mut _), INFINITE) == WAIT_OBJECT_0 {
                on_open();
            }
        });
    }
    true
}
