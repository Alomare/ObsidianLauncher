//! Settings > System > Steam shortcut: Obsidian in the Steam library of the account that signed in last.

use obsidian_core::steam_shortcut as sc;
use serde::Serialize;
use tauri::State;

use crate::commands::{CmdError, CmdResult, Ctx};

const NAME: &str = "Obsidian Launcher";
const ICON: &[u8] = include_bytes!("../icons/128x128@2x.png");
/// Library art by the name Steam gives it in `config/grid`, after the app id.
const ART: &[(&str, &[u8])] = &[
    ("p.jpg", include_bytes!("../icons/steam/capsule.jpg")),
    (".jpg", include_bytes!("../icons/steam/wide.jpg")),
    ("_hero.jpg", include_bytes!("../icons/steam/hero.jpg")),
    ("_logo.png", include_bytes!("../icons/steam/logo.png")),
];

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SteamShortcut {
    /// A Steam account was found to add the shortcut to.
    pub available: bool,
    pub added: bool,
    pub steam_running: bool,
    /// Steam can be closed and started again here. Not where closing Steam ends the session with
    /// Obsidian in it (DroidDeck, gamescope as in SteamOS Game Mode): there it has to be closed first.
    pub can_restart: bool,
}

/// Running inside gamescope (Steam's session on DroidDeck, SteamOS Game Mode): full screen with no
/// window frame, and Steam's exit ends the session.
pub(crate) fn gamescope() -> bool {
    cfg!(target_os = "linux")
        && (std::env::var_os("GAMESCOPE_WAYLAND_DISPLAY").is_some()
            || std::env::var("XDG_CURRENT_DESKTOP").is_ok_and(|d| d.eq_ignore_ascii_case("gamescope")))
}

fn can_restart() -> bool {
    wrapper().is_none() && !gamescope()
}

/// The window has no frame to close it by, so the app shows a Quit button of its own.
#[tauri::command]
pub fn frameless() -> bool {
    gamescope()
}

/// A handheld screen: gamescope, or DroidDeck (its desktop session too), where a touch screen reaches
/// the app as a mouse. The UI then gets larger controls and drag to scroll.
#[tauri::command]
pub fn handheld() -> bool {
    gamescope() || (cfg!(target_os = "linux") && std::path::Path::new(DROIDDECK_RUN).is_file())
}

#[tauri::command]
pub fn quit_app(app: tauri::AppHandle) {
    app.exit(0);
}

/// DroidDeck's runner for apps added from Desktop > Add app: it takes the import folder.
const DROIDDECK_RUN: &str = "/usr/local/bin/droiddeck-appimage-run";

/// The import folder of an app DroidDeck added from Desktop > Add app. DroidDeck unpacks the AppImage
/// into `/opt/appimages/user/<id>/app`, deletes the image and starts the app with `droiddeck-appimage-run
/// <import folder>`, which unsets `APPIMAGE`.
fn droiddeck_import() -> Option<std::path::PathBuf> {
    #[cfg(target_os = "linux")]
    {
        let app = std::path::PathBuf::from(std::env::var_os("APPDIR")?);
        let dir = app.parent()?;
        if app.file_name()? == "app"
            && dir.parent()? == std::path::Path::new("/opt/appimages/user")
            && std::path::Path::new(DROIDDECK_RUN).is_file()
        {
            return Some(dir.to_path_buf());
        }
    }
    None
}

/// The file Steam runs: the AppImage itself rather than the folder it unpacks to, or the import folder
/// of an app DroidDeck unpacked.
fn exe() -> std::path::PathBuf {
    if let Some(dir) = droiddeck_import() {
        return dir;
    }
    #[cfg(target_os = "linux")]
    if let Some(p) = std::env::var_os("APPIMAGE") {
        return p.into();
    }
    std::env::current_exe().unwrap_or_default()
}

/// DroidDeck's scripts that start an app with the environment it needs (and an x86_64 AppImage under
/// FEX, which DroidDeck's arm64 Steam client cannot start).
fn wrapper() -> Option<std::path::PathBuf> {
    if droiddeck_import().is_some() {
        return Some(DROIDDECK_RUN.into());
    }
    #[cfg(target_os = "linux")]
    if std::env::var_os("APPIMAGE").is_some() {
        let p = std::path::PathBuf::from("/usr/local/bin/droiddeck-appimage-exec");
        if p.is_file() {
            return Some(p);
        }
    }
    None
}

fn target(ctx: &Ctx) -> sc::Target {
    sc::Target { name: NAME.into(), exe: exe(), icon: ctx.data.join("steam").join("icon.png"), wrapper: wrapper() }
}

fn state(ctx: &Ctx) -> SteamShortcut {
    let found = sc::account(&obsidian_core::game::steam_roots());
    let added = found.as_ref().is_some_and(|(root, acc)| {
        std::fs::read(sc::shortcuts_file(root, acc)).ok().and_then(|d| sc::parse(&d).ok()).is_some_and(|f| sc::has(&f, &target(ctx)))
    });
    SteamShortcut { available: found.is_some(), added, steam_running: sc::steam_running(), can_restart: can_restart() }
}

#[tauri::command]
pub async fn steam_shortcut(ctx: State<'_, Ctx>) -> CmdResult<SteamShortcut> {
    Ok(state(&ctx))
}

/// Adds or removes the shortcut. Steam, when open, is closed first and started again after.
#[tauri::command]
pub async fn set_steam_shortcut(ctx: State<'_, Ctx>, add: bool) -> CmdResult<SteamShortcut> {
    let (root, account) = sc::account(&obsidian_core::game::steam_roots())
        .ok_or_else(|| CmdError { code: "SteamNotFound".into(), message: "No Steam account found".into() })?;
    let t = target(&ctx);
    let was_running = sc::steam_running();
    if was_running && !can_restart() {
        return Err(CmdError { code: "SteamOpen".into(), message: "Steam is open".into() });
    }
    let r2 = root.clone();
    let t2 = t.clone();
    tauri::async_runtime::spawn_blocking(move || -> CmdResult<()> {
        if add {
            std::fs::create_dir_all(t2.icon.parent().unwrap())?;
            std::fs::write(&t2.icon, ICON)?;
        }
        if was_running && !sc::close_steam(&r2, std::time::Duration::from_secs(45)) {
            return Err(CmdError { code: "SteamStillRunning".into(), message: "Steam did not close".into() });
        }
        sc::apply(&r2, &account, &t2, add, ART)?;
        if was_running {
            sc::start_steam(&r2)?;
        }
        Ok(())
    })
    .await
    .map_err(|e| CmdError { code: "Other".into(), message: e.to_string() })??;
    Ok(state(&ctx))
}
