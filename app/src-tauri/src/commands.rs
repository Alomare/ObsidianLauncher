//! Tauri commands: thin calls into obsidian-core. Each one that changes something returns a fresh
//! snapshot.

use std::path::{Path, PathBuf};
use std::sync::Mutex;

use obsidian_core::images;
use obsidian_core::deploy::{DeployOptions, deploy as core_deploy, purge as core_purge};
use obsidian_core::game::{GameInstall, ensure_closed};
use obsidian_core::import::import_path;
use obsidian_core::library::{InstallOutcome, Library, Profile};
use obsidian_core::manifest::{Localized, load_manifest};
use obsidian_core::updates::{self, GitHub};
use obsidian_core::{ObsidianError, profiles};
use serde::Serialize;
use tauri::State;

use crate::app_settings::AppSettings;
use crate::snapshot::{GateCache, Snapshot, find, snapshot as read_snapshot};

pub struct Ctx {
    pub data: PathBuf,
    pub gate: Mutex<GateCache>,
    /// Held by each command that reads or changes the library or profile. The commands are async,
    /// so they run off the window's thread and the window stays responsive; this keeps them in turn.
    pub work: Mutex<()>,
    /// Commander's relay and server (commander.rs).
    pub commander: Mutex<crate::commander::Runtime>,
    /// The mods an install or update is under way for. The download runs outside the turn, so without
    /// this two of them for one mod could both get past it and install one over the other.
    pub installing: Mutex<std::collections::HashSet<String>>,
}

impl Ctx {
    /// This command's turn: after the app's other commands (the mutex), and while no `obsidian-cli`
    /// command writes the same folder (the work lock). A lock file that can't be opened leaves the
    /// mutex alone in charge, as before the work lock was there.
    pub(crate) fn turn(&self) -> Turn<'_> {
        blocking(|| {
            let guard = self.work.lock().unwrap_or_else(|p| p.into_inner());
            let lock = obsidian_core::paths::WorkLock::hold(&self.data).ok();
            Turn { _lock: lock, _guard: guard }
        })
    }

    /// Marks mod `id` as being installed until the returned guard drops; refused while it already is.
    pub(crate) fn installing(&self, id: &str) -> CmdResult<Installing<'_>> {
        let mut set = self.installing.lock().unwrap_or_else(|p| p.into_inner());
        if !set.insert(id.to_string()) {
            return Err(obsidian_core::ObsidianError::InstallUnderWay(id.to_string()).into());
        }
        Ok(Installing { ctx: self, id: id.to_string() })
    }
}

/// A command's turn (`Ctx::turn`). The file lock drops first, then the mutex.
pub(crate) struct Turn<'a> {
    _lock: Option<obsidian_core::paths::WorkLock>,
    _guard: std::sync::MutexGuard<'a, ()>,
}

/// An install under way (`Ctx::installing`); ends when dropped, on success, error or panic.
pub(crate) struct Installing<'a> {
    ctx: &'a Ctx,
    id: String,
}

impl Drop for Installing<'_> {
    fn drop(&mut self) {
        self.ctx.installing.lock().unwrap_or_else(|p| p.into_inner()).remove(&self.id);
    }
}

/// Runs `f`, which blocks (a lock to wait for, a download), telling the async runtime first, so the
/// worker's other tasks move to another thread: every command is async, and a deploy plus a few
/// waiting clicks would otherwise hold every worker. Outside a multi-thread runtime (tests), it just runs.
pub(crate) fn blocking<T>(f: impl FnOnce() -> T) -> T {
    match tokio::runtime::Handle::try_current() {
        Ok(h) if h.runtime_flavor() == tokio::runtime::RuntimeFlavor::MultiThread => tokio::task::block_in_place(f),
        _ => f(),
    }
}

/// An error for the UI: `code` is the core error's name, which the UI turns into a catalog key
/// (`app.error.<code>`); `message` is the English text, shown when the catalog has no entry.
#[derive(Debug, Clone, Serialize)]
pub struct CmdError {
    pub code: String,
    pub message: String,
}

impl From<ObsidianError> for CmdError {
    fn from(e: ObsidianError) -> Self {
        let debug = format!("{e:?}");
        let code = debug.split(|c: char| !c.is_alphanumeric()).next().unwrap_or("Other").to_string();
        CmdError { code, message: e.to_string() }
    }
}

impl From<std::io::Error> for CmdError {
    fn from(e: std::io::Error) -> Self {
        CmdError { code: "Io".into(), message: e.to_string() }
    }
}

pub type CmdResult<T> = Result<T, CmdError>;

pub fn fresh(ctx: &Ctx) -> CmdResult<Snapshot> {
    let settings = AppSettings::load(&ctx.data);
    let mut gate = ctx.gate.lock().unwrap_or_else(|p| p.into_inner());
    Ok(read_snapshot(&ctx.data, &settings, &mut gate)?)
}

/// Loads the active profile in step with the library, lets `f` change it, and saves it.
pub(crate) fn with_profile(data: &Path, f: impl FnOnce(&mut Profile) -> obsidian_core::Result<()>) -> CmdResult<()> {
    let lib = Library::open(data)?;
    let mut p = Profile::load(data)?;
    p.sync(&lib)?;
    f(&mut p)?;
    p.save(data)?;
    Ok(())
}

/// The outcome of one dropped or picked path. The UI writes the notice from it.
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportResult {
    /// The file or folder name.
    pub file: String,
    pub ok: bool,
    /// installed, updated or reinstalled.
    pub kind: &'static str,
    pub name: Localized,
    /// `None` for an imported legacy mod, which has no version number.
    pub version: Option<String>,
    pub old_version: Option<String>,
    pub error: Option<CmdError>,
}

#[derive(Debug, Serialize)]
pub struct ImportBatch {
    pub snapshot: Snapshot,
    pub results: Vec<ImportResult>,
}

fn import_one(data: &Path, game: Option<&GameInstall>, path: &Path) -> obsidian_core::Result<ImportResult> {
    let game = game.ok_or_else(|| ObsidianError::GameNotFound(String::new()))?;
    let lib = Library::open(data)?;
    let r = import_path(path, game, &lib)?;
    let m = load_manifest(&lib.mod_dir(&r.id))?;
    let versioned = !r.legacy || r.version != semver::Version::new(0, 0, 0);
    let version = versioned.then(|| r.version.to_string());
    let (kind, old_version) = match r.outcome {
        InstallOutcome::Added => ("installed", None),
        InstallOutcome::Replaced { old_version } if old_version == r.version => ("reinstalled", None),
        InstallOutcome::Replaced { old_version } => ("updated", versioned.then(|| old_version.to_string())),
    };
    Ok(ImportResult { file: String::new(), ok: true, kind, name: m.name, version, old_version, error: None })
}

/// Imports each path in turn; one failure doesn't stop the rest. New mods join the active profile
/// switched off.
pub fn import_all(data: &Path, game: Option<&GameInstall>, paths: &[PathBuf]) -> Vec<ImportResult> {
    let results: Vec<ImportResult> = paths
        .iter()
        .map(|p| {
            let file = p.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_else(|| p.display().to_string());
            match import_one(data, game, p) {
                Ok(r) => ImportResult { file, ..r },
                Err(e) => ImportResult { file, ok: false, kind: "", name: Localized::new(), version: None, old_version: None, error: Some(e.into()) },
            }
        })
        .collect();
    if results.iter().any(|r| r.ok) {
        let _ = with_profile(data, |_| Ok(()));
    }
    results
}

/// Takes the option values the player changed in the game's pause menu into the active profile,
/// unless the game runs. The caller holds the turn. A failure leaves them for the next try and
/// stops nothing.
fn take_game_options(data: &Path, game: Option<&GameInstall>) {
    if let Some(g) = game {
        let _ = obsidian_core::game_options::take(data, g, obsidian_core::game::is_running);
    }
}

/// The window asks at startup and whenever the game starts or stops, so values changed in the game
/// show in the mod details once it closes.
#[tauri::command]
pub async fn snapshot(ctx: State<'_, Ctx>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    take_game_options(&ctx.data, find(&AppSettings::load(&ctx.data)).as_ref());
    fresh(&ctx)
}

#[tauri::command]
pub fn get_app_settings(ctx: State<'_, Ctx>) -> AppSettings {
    AppSettings::load(&ctx.data)
}

#[tauri::command]
pub fn set_app_settings(ctx: State<'_, Ctx>, settings: AppSettings) -> CmdResult<AppSettings> {
    // The game folder has its own command, so a window with older settings can't undo it.
    AppSettings { game_dir: AppSettings::load(&ctx.data).game_dir, ..settings }.save(&ctx.data)?;
    Ok(AppSettings::load(&ctx.data))
}

#[tauri::command]
pub async fn set_enabled(ctx: State<'_, Ctx>, ids: Vec<String>, on: bool) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    // Each mod alone, never the mods it needs or that need it: a mod whose requirement is off or
    // missing still deploys and starts, and the Mods list shows what it lacks.
    with_profile(&ctx.data, |p| ids.iter().try_for_each(|id| p.set_enabled(id, on)))?;
    fresh(&ctx)
}

/// Sets the load order; `moves` puts mods into a folder (or out of any, with null) on the way.
#[tauri::command]
pub async fn set_order(ctx: State<'_, Ctx>, ids: Vec<String>, moves: Option<Vec<(String, Option<String>)>>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    with_profile(&ctx.data, |p| {
        p.arrange(&ids, &moves.unwrap_or_default());
        Ok(())
    })?;
    fresh(&ctx)
}

/// What Sort Mods would do to the active profile's order, without changing it.
#[tauri::command]
pub async fn sort_preview(ctx: State<'_, Ctx>) -> CmdResult<obsidian_core::sort::SortPlan> {
    let _turn = ctx.turn();
    let lib = Library::open(&ctx.data)?;
    let mut p = Profile::load(&ctx.data)?;
    p.sync(&lib)?;
    Ok(obsidian_core::sort::plan(&lib, &p)?)
}

/// Puts the load order in the order Sort Mods showed; `moved` names the mods it moved.
#[tauri::command]
pub async fn apply_sort(ctx: State<'_, Ctx>, ids: Vec<String>, moved: Vec<String>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    with_profile(&ctx.data, |p| {
        p.apply_sort(&ids, &moved);
        Ok(())
    })?;
    fresh(&ctx)
}

#[tauri::command]
pub async fn use_profile(ctx: State<'_, Ctx>, name: String) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    profiles::use_profile(&ctx.data, &name)?;
    // The deploy fingerprint leaves out consent, options and keys, so the game's settings have to
    // follow here, or it keeps the last profile's until the next deploy.
    live_edit(&ctx, |_, _| Ok(()))
}

/// A new profile, empty or a copy of `copy_of`.
#[tauri::command]
pub async fn create_profile(ctx: State<'_, Ctx>, name: String, copy_of: Option<String>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    profiles::create(&ctx.data, &name, copy_of.as_deref())?;
    fresh(&ctx)
}

#[tauri::command]
pub async fn rename_profile(ctx: State<'_, Ctx>, from: String, to: String) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    profiles::rename(&ctx.data, &from, &to)?;
    fresh(&ctx)
}

#[tauri::command]
pub async fn delete_profile(ctx: State<'_, Ctx>, name: String) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    profiles::delete(&ctx.data, &name)?;
    live_edit(&ctx, |_, _| Ok(()))
}

/// Sets the image of the profile `key`, or removes it.
#[tauri::command]
pub async fn set_image(ctx: State<'_, Ctx>, key: String, path: Option<PathBuf>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    images::set(&ctx.data, &key, path.as_deref())?;
    fresh(&ctx)
}

/// A folder holding `ids` (maybe none) at the place of the first of them.
#[tauri::command]
pub async fn create_folder(ctx: State<'_, Ctx>, name: String, color: String, ids: Vec<String>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    with_profile(&ctx.data, |p| {
        p.create_folder(&name, &color, &ids);
        Ok(())
    })?;
    fresh(&ctx)
}

#[tauri::command]
pub async fn edit_folder(ctx: State<'_, Ctx>, id: String, name: Option<String>, color: Option<String>, collapsed: Option<bool>, locked: Option<bool>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    with_profile(&ctx.data, |p| p.edit_folder(&id, name.as_deref(), color.as_deref(), collapsed, locked))?;
    fresh(&ctx)
}

/// Deletes a folder. The mods in it stay in the list, or with `remove_mods` leave the library.
#[tauri::command]
pub async fn delete_folder(ctx: State<'_, Ctx>, id: String, remove_mods: bool) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    let mut members = Vec::new();
    with_profile(&ctx.data, |p| {
        members = p.delete_folder(&id);
        Ok(())
    })?;
    if remove_mods {
        remove_from_library(&ctx.data, &members)?;
    }
    live_edit(&ctx, |_, _| Ok(()))
}

fn remove_from_library(data: &Path, ids: &[String]) -> CmdResult<()> {
    let lib = Library::open(data)?;
    for id in ids {
        lib.remove(id)?;
    }
    Ok(())
}

/// Writes profile `name` with the files of the enabled mods to a ZIP. Returns how many mods went in.
#[tauri::command]
pub async fn export_profile(ctx: State<'_, Ctx>, name: String, dest: PathBuf) -> CmdResult<usize> {
    let _turn = ctx.turn();
    Ok(obsidian_core::profile_zip::export(&ctx.data, &name, &dest)?)
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProfileImported {
    pub snapshot: Snapshot,
    pub imported: obsidian_core::profile_zip::Imported,
}

/// Adds the profile in a ZIP from `export_profile`, with the mods it carries.
#[tauri::command]
pub async fn import_profile(ctx: State<'_, Ctx>, path: PathBuf) -> CmdResult<ProfileImported> {
    let _turn = ctx.turn();
    let imported = obsidian_core::profile_zip::import(&ctx.data, &path)?;
    Ok(ProfileImported { snapshot: fresh(&ctx)?, imported })
}

/// Consent belongs to the active profile; it reaches the game through the settings file.
/// Sets the color of a profile, or clears it with `None`.
#[tauri::command]
pub async fn set_profile_color(ctx: State<'_, Ctx>, name: String, color: Option<String>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    profiles::set_color(&ctx.data, &name, color.as_deref())?;
    fresh(&ctx)
}

#[tauri::command]
pub async fn set_block_public(ctx: State<'_, Ctx>, on: bool) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    live_edit(&ctx, |_, p| {
        p.block_public = on;
        Ok(())
    })
}

/// The guardrails belong to the active profile too, and reach the game at its next launch.
#[tauri::command]
pub async fn set_block_achievements(ctx: State<'_, Ctx>, on: bool) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    live_edit(&ctx, |_, p| {
        p.block_achievements = on;
        Ok(())
    })
}

#[tauri::command]
pub async fn set_freeze_progress(ctx: State<'_, Ctx>, on: bool) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    live_edit(&ctx, |_, p| {
        p.freeze_progress = on;
        Ok(())
    })
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Backup {
    /// `YYYYMMDD-HHMMSS`, maybe with `-2`.
    pub name: String,
    pub path: PathBuf,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SystemInfo {
    pub data_dir: PathBuf,
    pub backups: Vec<Backup>,
    /// The folder chosen in Settings; `None` when the game is found through Steam.
    pub chosen_game_dir: Option<PathBuf>,
    /// Where the loader and the mods log; `None` with no game.
    pub logs_dir: Option<PathBuf>,
    /// Patches in the game folder that aren't Obsidian's.
    pub foreign: Vec<obsidian_core::deploy::ForeignPatch>,
    /// Where earlier removals of those patches left their copies.
    pub removed_patches: Option<PathBuf>,
    /// The patches built beside the game and the limit; `None` with no game.
    pub patch_cache: Option<obsidian_core::patch_cache::Usage>,
}

/// The folder that holds the logs of the game in `settings`.
fn logs_dir(settings: &AppSettings) -> Option<PathBuf> {
    find(settings).map(|g| obsidian_core::settings::game_side_dir(&g).join("logs"))
}

#[tauri::command]
pub fn system_info(ctx: State<'_, Ctx>) -> SystemInfo {
    let backups = obsidian_core::backup::list_backups(&ctx.data.join("backups"))
        .into_iter()
        .map(|p| Backup { name: p.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default(), path: p })
        .collect();
    let settings = AppSettings::load(&ctx.data);
    let game = find(&settings);
    let foreign = game.as_ref().and_then(|g| obsidian_core::deploy::foreign_files(g, &ctx.data).ok()).unwrap_or_default();
    // The bytes in the game from the deploy record: a cleared cache no longer names those patches.
    let patch_cache = game.as_ref().map(|g| obsidian_core::patch_cache::Usage {
        deployed: obsidian_core::deploy::deployed_bytes(&ctx.data),
        ..obsidian_core::patch_cache::usage(&g.root, &obsidian_core::deploy::deployed_contents(&ctx.data))
    });
    let kept = ctx.data.join(REMOVED_PATCHES);
    SystemInfo { data_dir: ctx.data.clone(), backups, logs_dir: logs_dir(&settings), foreign, removed_patches: kept.is_dir().then_some(kept), chosen_game_dir: settings.game_dir, patch_cache }
}

/// Sets how many bytes of built patches not in the game stay for later deploys, and lets go of what no
/// longer fits.
#[tauri::command]
pub async fn set_patch_cache_keep(ctx: State<'_, Ctx>, bytes: u64) -> CmdResult<()> {
    let _turn = ctx.turn();
    obsidian_core::patch_cache::set_keep(&game_of(&ctx)?.root, bytes, &obsidian_core::deploy::deployed_contents(&ctx.data))?;
    Ok(())
}

/// Empties the cache of built patches beside the game. The patches in the game stay.
#[tauri::command]
pub async fn clear_patch_cache(ctx: State<'_, Ctx>) -> CmdResult<()> {
    let _turn = ctx.turn();
    obsidian_core::patch_cache::clear(&game_of(&ctx)?.root)?;
    Ok(())
}

/// The folder in the data folder that keeps the patches taken out with `remove_other_patches`.
const REMOVED_PATCHES: &str = "removed-patches";

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OtherPatchesRemoved {
    pub snapshot: Snapshot,
    pub removed: usize,
    pub kept_in: Option<PathBuf>,
}

/// Takes the patches that aren't Obsidian's out of the game folder, into a dated folder under
/// `removed-patches`, so they can be put back by hand.
#[tauri::command]
pub async fn remove_other_patches(ctx: State<'_, Ctx>) -> CmdResult<OtherPatchesRemoved> {
    let _turn = ctx.turn();
    let game = game_of(&ctx)?;
    ensure_closed()?;
    let keep = ctx.data.join(REMOVED_PATCHES).join(obsidian_core::backup::stamp());
    let r = obsidian_core::deploy::remove_foreign(&game, &ctx.data, &keep)?;
    Ok(OtherPatchesRemoved { snapshot: fresh(&ctx)?, removed: r.removed.len(), kept_in: r.kept_in })
}

/// The text for a bug report, for the clipboard.
#[tauri::command]
pub fn support_report(ctx: State<'_, Ctx>) -> CmdResult<String> {
    let portable = std::env::current_exe().ok().and_then(|e| e.parent().map(|d| d.join("portable.txt").is_file())).unwrap_or(false);
    let game = find(&AppSettings::load(&ctx.data));
    Ok(obsidian_core::report::build(&ctx.data, game.as_ref(), &obsidian_core::report::AppInfo { version: env!("CARGO_PKG_VERSION"), portable })?)
}

/// Uses the game in `path`, or finds it through Steam again when `path` is null. A folder without
/// the game's `contents` folder is refused.
#[tauri::command]
pub async fn set_game_dir(ctx: State<'_, Ctx>, path: Option<PathBuf>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    if let Some(p) = &path
        && !p.join("contents").is_dir()
    {
        return Err(ObsidianError::GameNotFound(p.display().to_string()).into());
    }
    let mut s = AppSettings::load(&ctx.data);
    s.game_dir = path;
    s.save(&ctx.data)?;
    ctx.gate.lock().unwrap_or_else(|p| p.into_inner()).forget();
    fresh(&ctx)
}

/// Checks the game build again (the answer is kept per folder otherwise).
#[tauri::command]
pub async fn check_game(ctx: State<'_, Ctx>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    ctx.gate.lock().unwrap_or_else(|p| p.into_inner()).forget();
    fresh(&ctx)
}

/// Opens a folder the app knows in Explorer: the game, the data folder, the logs or one save backup.
#[tauri::command]
pub async fn open_folder(ctx: State<'_, Ctx>, app: tauri::AppHandle, path: PathBuf) -> CmdResult<()> {
    let settings = AppSettings::load(&ctx.data);
    let known = path.starts_with(&ctx.data) || find(&settings).is_some_and(|g| path == g.root) || logs_dir(&settings).is_some_and(|d| path == d);
    if !known {
        return Err(CmdError { code: "Io".into(), message: format!("not a folder Obsidian opens: {}", path.display()) });
    }
    open_external(&app, &path.to_string_lossy(), true).map_err(|message| CmdError { code: "Io".into(), message })
}

/// Opens a web page in the default browser. Only http and https: the window never opens files.
#[tauri::command]
pub async fn open_link(app: tauri::AppHandle, url: String) -> CmdResult<()> {
    let lower = url.to_ascii_lowercase();
    if !(lower.starts_with("https://") || lower.starts_with("http://")) {
        return Err(CmdError { code: "Io".into(), message: format!("not a web link: {url}") });
    }
    open_external(&app, &url, false).map_err(|message| CmdError { code: "Io".into(), message })
}

/// Hands a URL (or, with `path`, a folder) to the system. On Linux xdg-open runs without the
/// AppImage's environment (obsidian_core::host): with it, KDE's opener fails on the bundled OpenSSL.
fn open_external(app: &tauri::AppHandle, target: &str, path: bool) -> Result<(), String> {
    #[cfg(target_os = "linux")]
    {
        let _ = (app, path);
        let mut cmd = obsidian_core::host::command("xdg-open");
        cmd.arg(target);
        obsidian_core::host::run_briefly(cmd, std::time::Duration::from_secs(3))
    }
    #[cfg(not(target_os = "linux"))]
    {
        use tauri_plugin_opener::OpenerExt;
        let r = if path { app.opener().open_path(target, None::<&str>) } else { app.opener().open_url(target, None::<&str>) };
        r.map_err(|e| e.to_string())
    }
}

#[tauri::command]
pub async fn import_paths(ctx: State<'_, Ctx>, paths: Vec<PathBuf>) -> CmdResult<ImportBatch> {
    let _turn = ctx.turn();
    let game = find(&AppSettings::load(&ctx.data));
    let results = import_all(&ctx.data, game.as_ref(), &paths);
    Ok(ImportBatch { snapshot: fresh(&ctx)?, results })
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ModUpdate {
    pub id: String,
    /// The newer version; `None` when the mod is up to date or the check failed.
    pub version: Option<String>,
    pub error: Option<CmdError>,
}

/// Starts the app again on the version just installed. The Windows installer closes and reopens the
/// app itself; on Linux the new AppImage or package is in place and the old version still runs. An
/// AppImage starts again from the AppImage file, not from the copy it ran from, and the new copy
/// starts once this one has closed, with the system environment (obsidian_core::host).
#[tauri::command]
pub fn restart_app(app: tauri::AppHandle) {
    #[cfg(target_os = "linux")]
    {
        use tauri::Manager;
        let env = app.env();
        if let Ok(exe) = tauri::process::current_binary(&env) {
            let args: Vec<_> = env.args_os.iter().skip(1).cloned().collect();
            if obsidian_core::host::relaunch_after_exit(&exe, &args, &[]).is_ok() {
                app.exit(0);
                return;
            }
        }
    }
    app.restart()
}

/// What a version of Obsidian changes, as the GitHub release reads now.
#[tauri::command]
pub async fn release_notes(version: String) -> CmdResult<Option<String>> {
    let Some(repo) = updates::github_repo(APP_SOURCE) else { return Ok(None) };
    Ok(GitHub::default().notes(&repo, &format!("v{version}"))?)
}

/// Every published version of Obsidian, for the changelog.
#[tauri::command]
pub async fn release_list() -> CmdResult<Vec<updates::ListedRelease>> {
    let Some(repo) = updates::github_repo(APP_SOURCE) else { return Ok(Vec::new()) };
    Ok(GitHub::default().releases(&repo)?)
}

/// One page of releases from the repository a mod names, for the changelog in the mod's details.
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ReleasePage {
    pub releases: Vec<updates::ListedRelease>,
    /// GitHub may have older releases on the next page.
    pub more: bool,
}

/// The releases of a mod's `source`, newest first, `page` counted from 1. Only reading the
/// manifest takes a turn; the network doesn't.
#[tauri::command]
pub async fn mod_releases(ctx: State<'_, Ctx>, id: String, page: u32) -> CmdResult<ReleasePage> {
    let m = {
        let _turn = ctx.turn();
        load_manifest(&Library::open(&ctx.data)?.mod_dir(&id))?
    };
    let Some(repo) = updates::source_of(&m) else { return Ok(ReleasePage { releases: Vec::new(), more: false }) };
    let (releases, more) = blocking(|| GitHub::default().releases_page_with(&repo, page, 30, true))?;
    Ok(ReleasePage { releases, more })
}

/// Installs the release `tag` of a mod in place of the version it has, older or newer, from the
/// Versions tab. As with `update_mod`, the download runs outside the turn.
#[tauri::command]
pub async fn install_mod_version(ctx: State<'_, Ctx>, id: String, tag: String) -> CmdResult<ImportBatch> {
    let _installing = ctx.installing(&id)?;
    let current = {
        let _turn = ctx.turn();
        installed_manifest(&ctx, &id)?
    };
    let staged = blocking(|| updates::stage_tag(&GitHub::default(), &current, &tag))?;
    let _turn = ctx.turn();
    // Removed while it downloaded: the update must not bring it back.
    installed_manifest(&ctx, &id)?;
    staged.install(&Library::open(&ctx.data)?)?;
    with_profile(&ctx.data, |_| Ok(()))?;
    let result = ImportResult {
        file: id,
        ok: true,
        kind: "updated",
        name: staged.manifest.name.clone(),
        version: Some(staged.manifest.version.to_string()),
        old_version: Some(current.version.to_string()),
        error: None,
    };
    Ok(ImportBatch { snapshot: fresh(&ctx)?, results: vec![result] })
}

/// Asks GitHub about the mods in `ids` that name a repository. Only reading the library takes a
/// turn, so the other commands don't wait for the network. Every answer is kept in the data folder;
/// the check at startup (`fresh: false`) takes one from the last few hours instead of asking again,
/// and a check the player starts always asks.
#[tauri::command]
pub async fn check_mod_updates(ctx: State<'_, Ctx>, ids: Vec<String>, fresh: Option<bool>) -> CmdResult<Vec<ModUpdate>> {
    let mut mods = {
        let _turn = ctx.turn();
        Library::open(&ctx.data)?.list()?
    };
    mods.retain(|m| ids.contains(&m.id));
    let trust = (!fresh.unwrap_or(true)).then_some(updates::TRUST_SECS);
    let checked = blocking(|| updates::check_remembering(&GitHub::default(), &mods, &ctx.data.join(updates::MEMORY_FILE), trust, updates::now_secs()));
    Ok(checked
        .into_iter()
        .map(|c| match c.result {
            Ok(v) => ModUpdate { id: c.id, version: v.map(|v| v.to_string()), error: None },
            Err(e) => ModUpdate { id: c.id, version: None, error: Some(e.into()) },
        })
        .collect())
}

/// The manifest of mod `id` in the library, under a turn the caller holds. An id from the window that
/// isn't a mod id names no folder.
fn installed_manifest(ctx: &Ctx, id: &str) -> CmdResult<obsidian_core::manifest::Manifest> {
    if !obsidian_core::manifest::is_valid_id(id) {
        return Err(obsidian_core::ObsidianError::ModMissing(id.to_string()).into());
    }
    let dir = Library::open(&ctx.data)?.mod_dir(id);
    if !dir.is_dir() {
        return Err(obsidian_core::ObsidianError::ModMissing(id.to_string()).into());
    }
    Ok(load_manifest(&dir)?)
}

/// Installs the latest release of a mod. The download runs outside the turn, as in
/// `check_mod_updates`, and the mod is replaced at the end.
#[tauri::command]
pub async fn update_mod(ctx: State<'_, Ctx>, id: String) -> CmdResult<ImportBatch> {
    let _installing = ctx.installing(&id)?;
    let current = {
        let _turn = ctx.turn();
        installed_manifest(&ctx, &id)?
    };
    let staged = blocking(|| updates::stage(&GitHub::default(), &current))?;
    let _turn = ctx.turn();
    // Removed while it downloaded: the update must not bring it back.
    installed_manifest(&ctx, &id)?;
    staged.install(&Library::open(&ctx.data)?)?;
    with_profile(&ctx.data, |_| Ok(()))?;
    let result = ImportResult {
        file: id,
        ok: true,
        kind: "updated",
        name: staged.manifest.name.clone(),
        version: Some(staged.manifest.version.to_string()),
        old_version: Some(current.version.to_string()),
        error: None,
    };
    Ok(ImportBatch { snapshot: fresh(&ctx)?, results: vec![result] })
}

/// The Store list from GitHub, with the pictures kept in the data folder; the last list read when
/// GitHub is out of reach. Touches nothing in the library, so it takes no turn.
#[tauri::command]
pub async fn store_index(ctx: State<'_, Ctx>) -> CmdResult<obsidian_core::store::StoreIndex> {
    let mut index = blocking(|| obsidian_core::store::fetch(&ctx.data))?;
    // Early access mods: only those GitHub lets the signed-in player read, and only with that access granted.
    let private = obsidian_core::github::has_scope(&ctx.data, obsidian_core::github::PRIVATE);
    let client = obsidian_core::github::Client::new();
    obsidian_core::store::keep_readable(&mut index, &GitHub::default(), |repo| {
        private && matches!(obsidian_core::github::repo(&client, repo), Ok(Some(_)))
    });
    Ok(index)
}

/// Installs the newest release of a mod in the Store, or replaces the copy in the library with it.
/// The repository comes from the last list read, never from the window. As with `update_mod`, the
/// download runs outside the turn. A new mod comes in switched off, as an imported one does.
#[tauri::command]
pub async fn store_install(ctx: State<'_, Ctx>, id: String) -> CmdResult<ImportBatch> {
    let _installing = ctx.installing(&id)?;
    let entry = obsidian_core::store::find(&ctx.data, &id)?;
    let staged = blocking(|| obsidian_core::store::stage(&GitHub::default(), &entry))?;
    let _turn = ctx.turn();
    let outcome = staged.install(&Library::open(&ctx.data)?)?;
    with_profile(&ctx.data, |_| Ok(()))?;
    let (kind, old_version) = match outcome {
        obsidian_core::library::InstallOutcome::Added => ("installed", None),
        obsidian_core::library::InstallOutcome::Replaced { old_version } => ("updated", Some(old_version.to_string())),
    };
    let result = ImportResult {
        file: id,
        ok: true,
        kind,
        name: staged.manifest.name.clone(),
        version: Some(staged.manifest.version.to_string()),
        old_version,
        error: None,
    };
    Ok(ImportBatch { snapshot: fresh(&ctx)?, results: vec![result] })
}

/// Saves a change to options or keys and writes the settings file the loader reads, so the change
/// reaches the game at the next launch (also while the game runs).
fn live_edit(ctx: &Ctx, f: impl FnOnce(&Library, &mut Profile) -> obsidian_core::Result<()>) -> CmdResult<Snapshot> {
    let lib = Library::open(&ctx.data)?;
    let mut p = Profile::load(&ctx.data)?;
    p.sync(&lib)?;
    f(&lib, &mut p)?;
    p.save(&ctx.data)?;
    if let Some(g) = find(&AppSettings::load(&ctx.data)) {
        obsidian_core::edit::write_settings(&lib, &p, &g)?;
    }
    fresh(ctx)
}

/// `value` null resets the option to the default.
#[tauri::command]
pub async fn set_option(ctx: State<'_, Ctx>, id: String, option: String, value: Option<serde_json::Value>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    live_edit(&ctx, |lib, p| obsidian_core::edit::set_option(lib, p, &id, &option, value.as_ref()).map(|_| ()))
}

/// `key` null resets the keybind to the mod's default.
#[tauri::command]
pub async fn set_key(ctx: State<'_, Ctx>, id: String, keybind: String, key: Option<String>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    live_edit(&ctx, |lib, p| obsidian_core::edit::set_key(lib, p, &id, &keybind, key.as_deref()))
}

/// Sets how a keybind fires (tap, double tap, press, long press, release), or press again with `None`.
#[tauri::command]
pub async fn set_mode(ctx: State<'_, Ctx>, id: String, keybind: String, mode: Option<String>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    live_edit(&ctx, |lib, p| obsidian_core::edit::set_mode(lib, p, &id, &keybind, mode.as_deref()))
}

/// Sets the controller input of a keybind (pad buttons joined by +), or none again with `None`.
#[tauri::command]
pub async fn set_pad(ctx: State<'_, Ctx>, id: String, keybind: String, combo: Option<String>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    live_edit(&ctx, |lib, p| obsidian_core::edit::set_pad(lib, p, &id, &keybind, combo.as_deref()))
}

/// Deletes mods from the library; they leave every profile.
#[tauri::command]
pub async fn remove_mods(ctx: State<'_, Ctx>, ids: Vec<String>) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    remove_from_library(&ctx.data, &ids)?;
    live_edit(&ctx, |_, _| Ok(()))
}

const STEAM_LAUNCH: &str = "steam://rungameid/394510";
const APP_SOURCE: &str = "https://github.com/Alomare/ObsidianLauncher";

fn game_of(ctx: &Ctx) -> CmdResult<GameInstall> {
    Ok(find(&AppSettings::load(&ctx.data)).ok_or_else(|| ObsidianError::GameNotFound(String::new()))?)
}

/// Readies the active save with `prepare`, then calls `launch`. The game runs what was last
/// deployed, even with changes waiting.
pub fn play_with(game: Option<&GameInstall>, prepare: impl FnOnce(&GameInstall) -> CmdResult<()>, launch: impl FnOnce() -> CmdResult<()>) -> CmdResult<()> {
    let game = game.ok_or_else(|| ObsidianError::GameNotFound(String::new()))?;
    ensure_closed()?;
    prepare(game)?;
    launch()
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DeployDone {
    pub snapshot: Snapshot,
    /// Mods written into the game.
    pub mods: usize,
    pub backup: bool,
    /// The game already had this deploy; nothing was written.
    pub unchanged: bool,
    /// Option values or keys changed since the last deploy.
    pub settings: bool,
    /// The loader is in the game after this deploy, as a Sandbox save needs.
    pub loader: bool,
}

/// Set by the deploy window's Cancel; each deploy clears it as it starts.
static DEPLOY_CANCEL: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// Asks the running deploy to stop. It stops only before it starts changing the game, and then leaves
/// the game as the last deploy left it; past that point it finishes.
#[tauri::command]
pub fn cancel_deploy() {
    DEPLOY_CANCEL.store(true, std::sync::atomic::Ordering::Relaxed);
}

#[tauri::command]
pub async fn deploy(app: tauri::AppHandle, ctx: State<'_, Ctx>) -> CmdResult<DeployDone> {
    use tauri::Emitter;
    let _turn = ctx.turn();
    DEPLOY_CANCEL.store(false, std::sync::atomic::Ordering::Relaxed);
    let game = game_of(&ctx)?;
    ensure_closed()?;
    // An option changed in the game can pick resources, so it goes into this deploy.
    take_game_options(&ctx.data, Some(&game));
    let tell = move |p: &obsidian_core::deploy::DeployProgress| {
        let _ = app.emit("deploy-progress", p);
    };
    let r = core_deploy(&game, &ctx.data, &DeployOptions { progress: Some(&tell), cancel: Some(&DEPLOY_CANCEL), ..DeployOptions::default() })?;
    let snapshot = fresh(&ctx)?;
    Ok(DeployDone { mods: if r.patches.is_empty() { 0 } else { snapshot.mods.iter().filter(|m| m.on).count() }, backup: r.backup.is_some(), unchanged: r.unchanged, settings: r.settings_changed, loader: snapshot.loader, snapshot })
}

/// The Saves tab's deploy: the loader goes in if it is not there, and the mods the game has stay as
/// they are, so a Sandbox save works in a game with or without mods. The Mods tab's deploy changes the mods.
#[tauri::command]
pub async fn deploy_loader(app: tauri::AppHandle, ctx: State<'_, Ctx>) -> CmdResult<DeployDone> {
    use tauri::Emitter;
    let _turn = ctx.turn();
    DEPLOY_CANCEL.store(false, std::sync::atomic::Ordering::Relaxed);
    let game = game_of(&ctx)?;
    ensure_closed()?;
    let tell = move |p: &obsidian_core::deploy::DeployProgress| {
        let _ = app.emit("deploy-progress", p);
    };
    let r = core_deploy(&game, &ctx.data, &DeployOptions { progress: Some(&tell), loader_only: true, cancel: Some(&DEPLOY_CANCEL), ..DeployOptions::default() })?;
    let snapshot = fresh(&ctx)?;
    Ok(DeployDone { mods: 0, backup: r.backup.is_some(), unchanged: r.unchanged, settings: r.settings_changed, loader: snapshot.loader, snapshot })
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PurgeDone {
    pub snapshot: Snapshot,
    pub removed: usize,
    /// Files another tool changed after Obsidian wrote them; left in place.
    pub kept: usize,
}

#[tauri::command]
pub async fn purge(ctx: State<'_, Ctx>) -> CmdResult<PurgeDone> {
    let _turn = ctx.turn();
    let game = game_of(&ctx)?;
    ensure_closed()?;
    let r = core_purge(&game, &ctx.data)?;
    Ok(PurgeDone { snapshot: fresh(&ctx)?, removed: r.removed.len(), kept: r.kept_changed.len() })
}

#[tauri::command]
pub async fn play(ctx: State<'_, Ctx>, app: tauri::AppHandle) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    let game = find(&AppSettings::load(&ctx.data));
    let prepare = |g: &GameInstall| -> CmdResult<()> {
        obsidian_core::saves::prepare_play(&ctx.data, g, obsidian_core::game::is_running)?;
        Ok(())
    };
    play_with(game.as_ref(), prepare, || launch_steam(&app))?;
    fresh(&ctx)
}

/// Starts the game through Steam. On Linux steam:// links go to Steam itself where xdg-open would hand
/// them to a browser (issue #3).
fn launch_steam(app: &tauri::AppHandle) -> CmdResult<()> {
    let failed = |message: String| CmdError { code: "Launch".into(), message };
    #[cfg(target_os = "linux")]
    {
        use obsidian_core::host::{SteamLaunch, steam_launch_here};
        match steam_launch_here() {
            SteamLaunch::Steam(steam) => {
                let mut cmd = obsidian_core::host::command(steam);
                cmd.arg(STEAM_LAUNCH);
                return obsidian_core::host::run_briefly(cmd, std::time::Duration::from_secs(5)).map_err(failed);
            }
            SteamLaunch::NoHandler => return Err(CmdError { code: "SteamLink".into(), message: String::new() }),
            SteamLaunch::XdgOpen => {}
        }
    }
    open_external(app, STEAM_LAUNCH, false).map_err(failed)
}

pub(crate) fn saves_of(ctx: &Ctx) -> CmdResult<obsidian_core::saves::Saves> {
    let g = game_of(ctx)?;
    Ok(obsidian_core::saves::Saves::open(&ctx.data, &g, obsidian_core::game::is_running)?)
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SavesDone {
    pub saves: obsidian_core::saves::SaveList,
    /// What changed for the whole app: the Deploy state and the settings shown.
    pub snapshot: Snapshot,
}

fn saves_done(ctx: &Ctx, s: &obsidian_core::saves::Saves) -> CmdResult<SavesDone> {
    Ok(SavesDone { saves: s.list()?, snapshot: fresh(ctx)? })
}

/// The active Steam account's saves. The first call adopts the game's files as an Official save.
#[tauri::command]
pub async fn saves_list(ctx: State<'_, Ctx>) -> CmdResult<obsidian_core::saves::SaveList> {
    let _turn = ctx.turn();
    Ok(saves_of(&ctx)?.list()?)
}

/// Selects a save. Refused while the game runs.
#[tauri::command]
pub async fn saves_activate(ctx: State<'_, Ctx>, id: String) -> CmdResult<SavesDone> {
    let _turn = ctx.turn();
    let s = saves_of(&ctx)?;
    s.activate(&id)?;
    saves_done(&ctx, &s)
}

#[tauri::command]
pub async fn saves_create_official(ctx: State<'_, Ctx>, name: String) -> CmdResult<SavesDone> {
    let _turn = ctx.turn();
    let s = saves_of(&ctx)?;
    s.create_official(&name)?;
    saves_done(&ctx, &s)
}

#[tauri::command]
pub async fn saves_snapshot(ctx: State<'_, Ctx>, id: String, name: String) -> CmdResult<SavesDone> {
    let _turn = ctx.turn();
    let s = saves_of(&ctx)?;
    s.snapshot(&id, &name)?;
    saves_done(&ctx, &s)
}

#[tauri::command]
pub async fn saves_create_sandbox(ctx: State<'_, Ctx>, name: String) -> CmdResult<SavesDone> {
    let _turn = ctx.turn();
    let s = saves_of(&ctx)?;
    s.create_sandbox(&name)?;
    saves_done(&ctx, &s)
}

#[tauri::command]
pub async fn saves_duplicate(ctx: State<'_, Ctx>, id: String, name: String) -> CmdResult<SavesDone> {
    let _turn = ctx.turn();
    let s = saves_of(&ctx)?;
    s.duplicate(&id, &name)?;
    saves_done(&ctx, &s)
}

#[tauri::command]
pub async fn saves_rename(ctx: State<'_, Ctx>, id: String, name: String) -> CmdResult<SavesDone> {
    let _turn = ctx.turn();
    let s = saves_of(&ctx)?;
    s.rename(&id, &name)?;
    saves_done(&ctx, &s)
}

#[tauri::command]
pub async fn saves_delete(ctx: State<'_, Ctx>, id: String) -> CmdResult<SavesDone> {
    let _turn = ctx.turn();
    let s = saves_of(&ctx)?;
    s.delete(&id)?;
    saves_done(&ctx, &s)
}

/// Deletes an Official save. `name` is what the player typed; the core compares it with the save
/// name again and refuses on any difference, and refuses while the game runs.
#[tauri::command]
pub async fn saves_delete_official(ctx: State<'_, Ctx>, id: String, name: String) -> CmdResult<SavesDone> {
    let _turn = ctx.turn();
    let s = saves_of(&ctx)?;
    s.delete_official(&id, &name)?;
    saves_done(&ctx, &s)
}

#[tauri::command]
pub async fn saves_export(ctx: State<'_, Ctx>, id: String, dest: PathBuf) -> CmdResult<()> {
    let _turn = ctx.turn();
    saves_of(&ctx)?.export(&id, &dest)?;
    Ok(())
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaveImported {
    pub id: String,
    pub saves: obsidian_core::saves::SaveList,
    pub snapshot: Snapshot,
}

#[tauri::command]
pub async fn saves_import(ctx: State<'_, Ctx>, path: PathBuf, name: Option<String>) -> CmdResult<SaveImported> {
    let _turn = ctx.turn();
    let s = saves_of(&ctx)?;
    let id = s.import(&path, name.as_deref())?;
    Ok(SaveImported { id, saves: s.list()?, snapshot: fresh(&ctx)? })
}

#[tauri::command]
pub async fn saves_editor_state(ctx: State<'_, Ctx>, id: String) -> CmdResult<obsidian_core::saves::editor::EditorState> {
    let _turn = ctx.turn();
    Ok(saves_of(&ctx)?.editor_state(&id)?)
}

#[tauri::command]
pub async fn saves_apply_edits(ctx: State<'_, Ctx>, id: String, edits: Vec<obsidian_core::saves::editor::Edit>) -> CmdResult<obsidian_core::saves::editor::EditorState> {
    let _turn = ctx.turn();
    Ok(saves_of(&ctx)?.apply_edits(&id, &edits)?)
}

/// The lobby info guardrail: leave client mods out of the lobby info this player hosts.
#[tauri::command]
pub async fn set_hide_client_mods(ctx: State<'_, Ctx>, on: bool) -> CmdResult<Snapshot> {
    let _turn = ctx.turn();
    live_edit(&ctx, |_, p| {
        p.hide_client_mods = on;
        Ok(())
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn errors_carry_the_variant_name() {
        let e: CmdError = ObsidianError::ProfileExists("A".into()).into();
        assert_eq!((e.code.as_str(), e.message.as_str()), ("ProfileExists", "a profile named A already exists"));
        let e: CmdError = ObsidianError::LastProfile.into();
        assert_eq!(e.code, "LastProfile");
    }

    #[test]
    fn one_install_at_a_time_per_mod() {
        let ctx = Ctx { data: PathBuf::new(), gate: Default::default(), work: Mutex::new(()), commander: Default::default(), installing: Default::default() };
        let first = ctx.installing("a.mod").unwrap();
        assert_eq!(ctx.installing("a.mod").err().map(|e| e.code), Some("InstallUnderWay".to_string()), "a second one is refused");
        let other = ctx.installing("b.mod");
        assert!(other.is_ok(), "another mod is not held up");
        drop(first);
        assert!(ctx.installing("a.mod").is_ok(), "the mark goes with the guard");
    }

    /// A game folder `find_game` takes on every system: Linux wants a Proton prefix beside it.
    fn fake_game(library: &std::path::Path) -> GameInstall {
        std::fs::create_dir_all(library.join("steamapps/compatdata/394510/pfx")).unwrap();
        let root = library.join(obsidian_core::game::STEAM_DIR);
        std::fs::create_dir_all(root.join("contents")).unwrap();
        obsidian_core::game::find_game(Some(&root)).unwrap()
    }

    fn mod_folder(dir: &std::path::Path, version: &str) {
        std::fs::create_dir_all(dir).unwrap();
        std::fs::write(dir.join("obsidian.json"), format!(r#"{{"obsidian":1,"id":"a.drop","version":"{version}","name":{{"en":"Drop"}},"scope":"client","entry":"main.lua"}}"#)).unwrap();
        std::fs::write(dir.join("main.lua"), "return true
").unwrap();
    }

    #[test]
    fn import_paths_reports_a_bad_drop() {
        let t = tempfile::tempdir().unwrap();
        let data = t.path().join("data");
        let game = fake_game(t.path());
        let txt = t.path().join("notes.txt");
        std::fs::write(&txt, "hello").unwrap();
        let empty = t.path().join("empty");
        std::fs::create_dir_all(&empty).unwrap();
        let before = Library::open(&data).unwrap().list().unwrap().len();

        let r = import_all(&data, Some(&game), &[txt.clone(), empty]);
        let codes: Vec<&str> = r.iter().map(|r| r.error.as_ref().map_or("", |e| e.code.as_str())).collect();
        assert_eq!(codes, ["UnsupportedArchive", "NothingToImport"]);
        assert!(r.iter().all(|r| !r.ok));
        assert_eq!((r[0].file.as_str(), r[1].file.as_str()), ("notes.txt", "empty"));
        assert_eq!(Library::open(&data).unwrap().list().unwrap().len(), before, "the library is unchanged");
        assert_eq!(import_all(&data, None, &[txt])[0].error.as_ref().unwrap().code, "GameNotFound");
    }

    #[test]
    fn import_paths_says_installed_updated_or_reinstalled() {
        let t = tempfile::tempdir().unwrap();
        let data = t.path().join("data");
        let game = fake_game(t.path());
        let (v1, v2) = (t.path().join("v1"), t.path().join("v2"));
        mod_folder(&v1, "1.0.0");
        mod_folder(&v2, "1.1.0");
        let kinds = |p: &std::path::Path| {
            let r = import_all(&data, Some(&game), &[p.to_path_buf()]).remove(0);
            (r.ok, r.kind, r.name["en"].clone(), r.version, r.old_version)
        };
        assert_eq!(kinds(&v1), (true, "installed", "Drop".into(), Some("1.0.0".into()), None));
        assert_eq!(kinds(&v2), (true, "updated", "Drop".into(), Some("1.1.0".into()), Some("1.0.0".into())));
        assert_eq!(kinds(&v2).1, "reinstalled");
        let profile = Profile::load(&data).unwrap();
        assert!(profile.mods.iter().any(|m| m.id == "a.drop" && !m.enabled), "new mods join the profile switched off");
    }

    #[test]
    fn play_launches_without_deploying() {
        let t = tempfile::tempdir().unwrap();
        let data = t.path().join("data");
        let game = fake_game(t.path());
        let launched = std::cell::Cell::new(false);
        let launch = || {
            launched.set(true);
            Ok(())
        };

        // A mod switched on leaves changes waiting. A deploy would fail on this fake game (no known build).
        mod_folder(&t.path().join("m"), "1.0.0");
        import_all(&data, Some(&game), &[t.path().join("m")]);
        with_profile(&data, |p| p.set_enabled("a.drop", true)).unwrap();
        play_with(Some(&game), |_| Ok(()), launch).unwrap();
        assert!(launched.replace(false));
        assert!(!obsidian_core::deploy::has_deployed(&data), "the changes stay waiting");

        assert_eq!(play_with(None, |_| Ok(()), launch).unwrap_err().code, "GameNotFound");
        assert!(!launched.get());
    }
}
