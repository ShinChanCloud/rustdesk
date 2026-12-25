//! PorkDesk: never swallow a key while a remote window is not in front.
//!
//! On Windows the keyboard grab is released only by the window's blur event
//! (blur -> unfocus -> `GrabState::Wait`). A pointer-down or restore event that is
//! delivered after the blur makes the page grab again although another application
//! is in front, and no further blur ever comes, so every key press on the PC is
//! swallowed. This guard asks the OS instead of trusting the event order.
//!
//! Self-contained on purpose: `rustc --test src/keyboard/foreground_guard.rs`.

/// Window class of the session windows (desktop_multi_window).
const REMOTE_WINDOW_CLASS: &str = "RustdeskMultiWindow";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Change {
    None,
    /// A remote window just stopped being in front while the grab is held.
    Suspended,
    /// A remote window is in front again.
    Resumed,
}

#[derive(Default, Debug)]
pub struct Guard {
    suspended: bool,
}

impl Guard {
    pub const fn new() -> Self {
        Self { suspended: false }
    }

    pub fn reset(&mut self) {
        self.suspended = false;
    }

    pub fn update(&mut self, remote_in_front: bool) -> Change {
        match (self.suspended, remote_in_front) {
            (false, false) => {
                self.suspended = true;
                Change::Suspended
            }
            (true, true) => {
                self.suspended = false;
                Change::Resumed
            }
            _ => Change::None,
        }
    }
}

/// `pid` and `class` describe the foreground window; `None` means there is none.
pub fn is_remote_window(front: Option<(u32, &str)>, own_pid: u32) -> bool {
    matches!(front, Some((pid, class)) if pid == own_pid && class == REMOTE_WINDOW_CLASS)
}

#[cfg(windows)]
mod sys {
    #[link(name = "user32")]
    extern "system" {
        pub fn GetForegroundWindow() -> isize;
        pub fn GetWindowThreadProcessId(hwnd: isize, pid: *mut u32) -> u32;
        pub fn GetClassNameW(hwnd: isize, buf: *mut u16, len: i32) -> i32;
    }
}

/// Cheap enough for the low level hook: three user32 calls, no messages sent.
#[cfg(windows)]
pub fn remote_window_in_front() -> bool {
    unsafe {
        let hwnd = sys::GetForegroundWindow();
        if hwnd == 0 {
            return false;
        }
        let own = std::process::id();
        let mut pid = 0u32;
        sys::GetWindowThreadProcessId(hwnd, &mut pid);
        if pid != own {
            return false;
        }
        let mut buf = [0u16; 64];
        let n = sys::GetClassNameW(hwnd, buf.as_mut_ptr(), buf.len() as i32).max(0) as usize;
        is_remote_window(Some((pid, &String::from_utf16_lossy(&buf[..n]))), own)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const OWN: u32 = 10;

    /// What the hook does with a key press: `true` = swallowed (sent to the remote).
    /// `guarded = false` is the behaviour of the official 1.5.5.
    fn swallowed(guarded: bool, hooked: bool, front: Option<(u32, &str)>) -> bool {
        hooked && (!guarded || is_remote_window(front, OWN))
    }

    #[test]
    fn stale_grab_behind_another_app() {
        // Focus -> blur (Wait) -> late pointer-down (Run) while Chrome is in front.
        let mut hooked = false;
        for ev in ["run", "wait", "run"] {
            hooked = ev == "run";
        }
        let chrome = Some((99, "Chrome_WidgetWin_1"));
        assert!(swallowed(false, hooked, chrome), "1.5.5 swallows the key");
        assert!(!swallowed(true, hooked, chrome), "PorkDesk must not");
    }

    #[test]
    fn remote_window_still_gets_keys() {
        assert!(swallowed(true, true, Some((OWN, REMOTE_WINDOW_CLASS))));
        assert!(!swallowed(true, false, Some((OWN, REMOTE_WINDOW_CLASS))));
    }

    #[test]
    fn everything_else_is_local() {
        for front in [
            None,
            Some((OWN, "FLUTTER_RUNNER_WIN32_WINDOW")),
            Some((99, REMOTE_WINDOW_CLASS)),
            Some((OWN, "")),
        ] {
            assert!(!swallowed(true, true, front), "{:?}", front);
        }
    }

    #[test]
    fn suspend_and_resume_once() {
        let mut g = Guard::new();
        let seen: Vec<_> = [true, false, false, true, true, false]
            .iter()
            .map(|f| g.update(*f))
            .collect();
        assert_eq!(
            seen,
            [
                Change::None,
                Change::Suspended,
                Change::None,
                Change::Resumed,
                Change::None,
                Change::Suspended
            ]
        );
        g.reset();
        assert_eq!(g.update(true), Change::None);
    }

    #[cfg(windows)]
    #[test]
    fn asks_windows_and_is_fast() {
        // The test runner has no remote window, so it can never be in front.
        assert!(!remote_window_in_front());
        let t = std::time::Instant::now();
        for _ in 0..10_000 {
            std::hint::black_box(remote_window_in_front());
        }
        let us = t.elapsed().as_micros() as f64 / 10_000.0;
        println!("remote_window_in_front: {us:.2} us per call");
        assert!(us < 200.0);
    }
}
