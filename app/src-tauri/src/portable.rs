//! A portable copy keeps everything in its `data` folder beside the exe: the library (core paths.rs),
//! the WebView2 cache, and the window's size and place, which the installed app leaves to WebView2 and
//! to the window-state plugin under AppData. The plugin makes its AppData folder even when told another
//! file, so a portable copy goes without it and keeps `window.json` here instead.

use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use tauri::{PhysicalPosition, PhysicalSize, Runtime, WebviewWindow, Window, WindowEvent};

/// Whether this copy is portable: `portable.txt` beside the exe.
pub fn is_portable() -> bool {
    std::env::current_exe().ok().and_then(|e| e.parent().map(|d| d.join("portable.txt").is_file())).unwrap_or(false)
}

/// Where WebView2 keeps its cache for a portable copy.
pub fn webview_dir(data: &Path) -> PathBuf {
    data.join("EBWebView")
}

/// The window's last size and place, the size and place of the restored window while it was maximized.
#[derive(Serialize, Deserialize, Debug, Clone, Copy, PartialEq)]
pub struct Place {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
    pub maximized: bool,
}

fn file(data: &Path) -> PathBuf {
    data.join("window.json")
}

/// Whether the middle of a window at `p` is on one of `screens` ((x, y, width, height)). The middle, since
/// a window snapped to an edge sits a few pixels past it.
fn on_screen(p: &Place, screens: &[(i32, i32, u32, u32)]) -> bool {
    let (cx, cy) = (p.x as i64 + p.width as i64 / 2, p.y as i64 + p.height as i64 / 2);
    screens.iter().any(|&(x, y, w, h)| cx >= x as i64 && cy >= y as i64 && cx < x as i64 + w as i64 && cy < y as i64 + h as i64)
}

/// Puts the window where it was last time. A place off every screen (a monitor gone since) keeps only
/// the size.
pub fn restore<R: Runtime>(window: &WebviewWindow<R>, data: &Path) {
    let Some(p) = obsidian_core::paths::json_file::load::<Place>(&file(data)) else { return };
    if p.width >= 200 && p.height >= 200 {
        let _ = window.set_size(PhysicalSize::new(p.width, p.height));
    }
    let screens: Vec<_> = window.available_monitors().unwrap_or_default().iter().map(|m| (m.position().x, m.position().y, m.size().width, m.size().height)).collect();
    if on_screen(&p, &screens) {
        let _ = window.set_position(PhysicalPosition::new(p.x, p.y));
    }
    if p.maximized {
        let _ = window.maximize();
    }
}

/// Keeps the window's size and place as it closes.
pub fn on_event<R: Runtime>(window: &Window<R>, event: &WindowEvent, data: &Path) {
    if !matches!(event, WindowEvent::CloseRequested { .. }) {
        return;
    }
    let maximized = window.is_maximized().unwrap_or(false);
    let place = if maximized {
        // A maximized window's size is the screen's: keep the restored one from before.
        obsidian_core::paths::json_file::load::<Place>(&file(data)).map(|p| Place { maximized: true, ..p })
    } else {
        match (window.outer_position(), window.inner_size()) {
            (Ok(pos), Ok(size)) if !window.is_minimized().unwrap_or(false) => Some(Place { x: pos.x, y: pos.y, width: size.width, height: size.height, maximized: false }),
            _ => None,
        }
    };
    if let Some(place) = place {
        let _ = obsidian_core::paths::json_file::save(&file(data), &place);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_place_counts_as_on_screen_only_inside_a_monitor() {
        let screens = [(0, 0, 1920, 1080), (1920, 0, 2560, 1440)];
        let at = |x, y| Place { x, y, width: 800, height: 600, maximized: false };
        assert!(on_screen(&at(100, 100), &screens));
        assert!(on_screen(&at(3000, 600), &screens), "the second monitor");
        assert!(!on_screen(&at(5000, 100), &screens), "a monitor gone since");
        assert!(on_screen(&at(-8, 0), &screens), "snapped to the left edge");
        assert!(!on_screen(&at(-700, 10), &screens), "mostly off the left");
        assert!(!on_screen(&at(100, 100), &[]));
    }

    #[test]
    fn a_place_round_trips_through_the_file() {
        let t = tempfile::tempdir().unwrap();
        let p = Place { x: -10, y: 20, width: 1280, height: 800, maximized: true };
        obsidian_core::paths::json_file::save(&file(t.path()), &p).unwrap();
        assert_eq!(obsidian_core::paths::json_file::load::<Place>(&file(t.path())), Some(p));
        assert_eq!(webview_dir(t.path()), t.path().join("EBWebView"));
    }
}
