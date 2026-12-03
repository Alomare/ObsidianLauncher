//! The game-side settings file the loader reads at boot: consent, the guardrails, option values
//! and keys. A change applies at the next game launch, with no redeploy.

use std::path::{Path, PathBuf};

use crate::Result;

pub const FILE: &str = "settings.txt";
/// The name of every folder Obsidian makes on the PC.
pub const DIR: &str = "ObsidianLauncher";
/// What the folders were named before the product became Obsidian Launcher.
pub const LEGACY_DIR: &str = "ObsidianModManager";
/// In the game-side folder while a loader deployed before the rename may still read the old folder:
/// the next deploy settles it.
pub(crate) const CARRY_OVER: &str = "legacy-sync.pending";

#[derive(Debug, Clone, PartialEq, Default)]
pub struct Settings {
    pub consent: bool,
    /// The player's own guardrail. A Sandbox blocks achievements in the loader whatever this says,
    /// unless the custom war played allows them, so the file keeps the player's choice.
    pub block_achievements: bool,
    pub freeze_progress: bool,
    /// The selected Sandbox save, when one is.
    pub sandbox: Option<String>,
    /// The custom war this launch plays, with the Sandbox above as its save. Never without one.
    pub war: Option<crate::commander::WarLine>,
    /// Leave client mods out of the lobby info this player hosts.
    pub hide_client_mods: bool,
    /// (mod id, option id, option type, value text)
    pub options: Vec<(String, String, String, String)>,
    /// (mod id, keybind id, key name)
    pub keys: Vec<(String, String, String)>,
    /// (mod id, keybind id, input mode), for binds that don't fire on press
    pub modes: Vec<(String, String, String)>,
    /// (mod id, keybind id, pad buttons joined by +), for binds the player gave a controller input
    pub pads: Vec<(String, String, String)>,
}

/// The folder the loader reads at boot and writes its logs and mod stores to: `ObsidianLauncher` in
/// the game folder, so the game carries them when it is copied to another PC. Folders are named
/// ObsidianLauncher, not Obsidian, which is the name of other software.
///
/// The first call copies the folder the files were in before (`appdata_side_dir`) to it. It is a copy
/// and not a move, because the loader deployed before still reads and writes that folder until the
/// next deploy (`settle_carry_over`). When the game folder can't be written, the AppData folder: the
/// loader then finds no settings file in the game folder and takes the AppData one as well.
pub fn game_side_dir(game: &crate::game::GameInstall) -> PathBuf {
    let appdata = appdata_side_dir(&game.saves_dir);
    let dir = game.root.join(DIR);
    if dir.is_dir() {
        return dir;
    }
    carry_over(&appdata, &dir);
    if dir.is_dir() || std::fs::create_dir_all(&dir).is_ok() { dir } else { appdata }
}

/// `%APPDATA%\Arrowhead\Helldivers\ObsidianLauncher`, beside the game's own save folder: where the
/// game-side files were until they moved to the game folder (`game_side_dir`).
///
/// The first call after the rename copies the folder an older copy made (`ObsidianModManager`:
/// logs, `.store` files, settings) to the new name, a copy for the same reason as above.
pub fn appdata_side_dir(saves_dir: &Path) -> PathBuf {
    let parent = saves_dir.parent().unwrap_or(saves_dir);
    let dir = parent.join(DIR);
    carry_over(&parent.join(LEGACY_DIR), &dir);
    dir
}

/// Copies `old` to `new` when only `old` exists, through a folder beside `new` that takes the name
/// when the copy is whole, so a copy cut short is made again instead of kept. Failing is fine: the
/// loader makes the folder again.
fn carry_over(old: &Path, new: &Path) {
    if new.exists() || !old.is_dir() {
        return;
    }
    let tmp = crate::paths::with_suffix(new, ".copying");
    let _ = std::fs::remove_dir_all(&tmp);
    let done = crate::paths::copy_tree(old, &tmp, false)
        .and_then(|_| std::fs::write(tmp.join(CARRY_OVER), old.to_string_lossy().as_bytes()))
        .and_then(|_| crate::paths::rename_retrying(&tmp, new));
    if done.is_err() {
        let _ = std::fs::remove_dir_all(&tmp);
    }
}

/// The folder `dir` was copied from, while `dir` is waiting for the deploy that settles the copy. The
/// marker names it; an empty one is from the rename, and names the older copy's folder beside `dir`.
fn pending_legacy(dir: &Path) -> Option<PathBuf> {
    let marker = std::fs::read_to_string(dir.join(CARRY_OVER)).ok()?;
    let old = match marker.trim() {
        "" if dir.file_name()? == std::ffi::OsStr::new(DIR) => dir.with_file_name(LEGACY_DIR),
        "" => return None,
        named => PathBuf::from(named),
    };
    Some(old).filter(|old| old.is_dir())
}

/// Called by a deploy, which puts a loader that reads `dir` in the game: takes what the older loader
/// wrote to the old folder since the copy (a file is taken only when it is newer), then stops
/// keeping the old folder up to date. The old folder is left where it is.
pub fn settle_carry_over(dir: &Path) {
    if let Some(old) = pending_legacy(dir) {
        let _ = crate::paths::copy_tree(&old, dir, true);
    }
    let _ = std::fs::remove_file(dir.join(CARRY_OVER));
}

/// A value on one line: a tab or a line break in it would start a field or a line of its own, and a
/// shared profile could write a `consent` line that way.
fn field(s: &str) -> String {
    s.replace(['\t', '\n', '\r'], " ")
}

/// The format of the settings file. Raised whenever a line is added that the loader must understand to
/// do what the window shows: a loader from before (deployed by an older Obsidian, the app updated
/// since) then says in its log that a deploy is due, instead of skipping the line unseen. The loader's
/// `M.FORMAT` in `loader/src/settings.lua` is the same number (checked by a test here).
pub const FORMAT: u32 = 1;

pub fn render(s: &Settings) -> String {
    let mut out = String::from("# Written by Obsidian. Changes made here are replaced at the next deploy.\n");
    out.push_str(&format!("format\t{FORMAT}\n"));
    out.push_str(&format!("consent\t{}\n", if s.consent { 1 } else { 0 }));
    out.push_str(&format!("block_achievements\t{}\n", if s.block_achievements { 1 } else { 0 }));
    out.push_str(&format!("freeze_progress\t{}\n", if s.freeze_progress { 1 } else { 0 }));
    // Absent means the Official save.
    if let Some(id) = &s.sandbox {
        out.push_str(&format!("sandbox\t{}\n", field(id)));
        // A war only ever with a Sandbox as its save: the loader refuses war mode without one.
        if let Some(w) = &s.war {
            out.push_str(&format!("war\t{}\t{}\t{}\n", field(&w.id), field(&w.url), field(&w.pool)));
            // A line of its own, so a loader that reads four war fields still takes the war line.
            if w.achievements {
                out.push_str("war_achievements\t1\n");
            }
            if let Some(m) = &w.model {
                out.push_str(&format!("war_model\t{}\n", field(m)));
            }
        }
    }
    if s.hide_client_mods {
        out.push_str("hide_client_mods\t1\n");
    }
    for (m, o, t, v) in &s.options {
        out.push_str(&format!("option\t{}\t{}\t{}\t{}\n", field(m), field(o), field(t), field(v)));
    }
    for (m, k, key) in &s.keys {
        out.push_str(&format!("key\t{}\t{}\t{}\n", field(m), field(k), field(key)));
    }
    // A loader older than input modes counts these as bad lines and keeps every bind on press.
    for (m, k, mode) in &s.modes {
        out.push_str(&format!("mode\t{}\t{}\t{}\n", field(m), field(k), field(mode)));
    }
    // Likewise for controller inputs: an older loader skips them.
    for (m, k, combo) in &s.pads {
        out.push_str(&format!("pad\t{}\t{}\t{}\n", field(m), field(k), field(combo)));
    }
    out
}

/// Lines that don't parse are skipped, as the loader does.
pub fn parse(text: &str) -> Settings {
    let mut s = Settings::default();
    let mut war_achievements = false;
    let mut war_model = None;
    for line in text.lines() {
        let f: Vec<&str> = line.split('\t').collect();
        match f.as_slice() {
            ["consent", v] => s.consent = *v == "1",
            ["block_achievements", v] => s.block_achievements = *v == "1",
            ["freeze_progress", v] => s.freeze_progress = *v == "1",
            ["sandbox", id] => s.sandbox = Some(id.to_string()),
            ["war", id, url, pool] => s.war = Some(crate::commander::WarLine { id: id.to_string(), url: url.to_string(), pool: pool.to_string(), ..Default::default() }),
            ["war_achievements", v] => war_achievements = *v == "1",
            ["war_model", m] => war_model = Some(m.to_string()),
            ["hide_client_mods", v] => s.hide_client_mods = *v == "1",
            ["option", m, o, t, v] => s.options.push((m.to_string(), o.to_string(), t.to_string(), v.to_string())),
            ["key", m, k, key] => s.keys.push((m.to_string(), k.to_string(), key.to_string())),
            ["mode", m, k, mode] => s.modes.push((m.to_string(), k.to_string(), mode.to_string())),
            ["pad", m, k, combo] => s.pads.push((m.to_string(), k.to_string(), combo.to_string())),
            _ => {}
        }
    }
    if let Some(w) = s.war.as_mut() {
        w.achievements = war_achievements;
        w.model = war_model;
    }
    s
}

/// Writes the file atomically and makes sure the logs folder exists for the loader.
pub fn write(dir: &Path, s: &Settings) -> Result<()> {
    std::fs::create_dir_all(dir.join("logs"))?;
    let text = render(s);
    crate::paths::write_atomic(&dir.join(FILE), text.as_bytes())?;
    // A loader deployed before the copy reads the old folder, and a guardrail must reach it.
    if let Some(old) = pending_legacy(dir) {
        let _ = crate::paths::write_atomic(&old.join(FILE), text.as_bytes());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `saves`, with an older copy's game-side folder beside it holding a log and a mod's store.
    fn older_copy() -> (tempfile::TempDir, PathBuf, PathBuf) {
        let t = crate::testutil::spaced_tempdir();
        let saves = t.path().join("Arrowhead/Helldivers/saves");
        let old = t.path().join("Arrowhead/Helldivers").join(LEGACY_DIR);
        crate::testutil::put(&old, "logs/loader.log", b"old log");
        crate::testutil::put(&old, "logs/a.b.store", b"store");
        crate::testutil::put(&old, FILE, b"consent\t1\n");
        (t, saves, old)
    }

    fn game_at(t: &Path, saves: &Path) -> crate::game::GameInstall {
        crate::game::GameInstall { root: t.join("Steam/common/Helldivers"), saves_dir: saves.to_path_buf(), cloud_saves: Vec::new() }
    }

    #[test]
    fn the_game_side_folder_of_an_older_copy_is_copied_not_moved() {
        let (_t, saves, old) = older_copy();
        let dir = appdata_side_dir(&saves);
        assert_eq!(dir.file_name().unwrap(), DIR);
        assert_eq!(std::fs::read(dir.join("logs/a.b.store")).unwrap(), b"store");
        assert_eq!(std::fs::read(dir.join("logs/loader.log")).unwrap(), b"old log");
        assert_eq!(std::fs::read(dir.join(FILE)).unwrap(), b"consent\t1\n");
        assert!(old.join("logs/a.b.store").is_file() && old.join(FILE).is_file(), "an older loader still reads it");
        assert!(!crate::paths::with_suffix(&dir, ".copying").exists());
        // A second call, and a folder that has changed since, are left as they are.
        std::fs::write(dir.join("logs/a.b.store"), b"new store").unwrap();
        appdata_side_dir(&saves);
        assert_eq!(std::fs::read(dir.join("logs/a.b.store")).unwrap(), b"new store");
    }

    #[test]
    fn no_older_game_side_folder_makes_only_the_one_in_the_game() {
        let t = crate::testutil::spaced_tempdir();
        let saves = t.path().join("Arrowhead/Helldivers/saves");
        let game = game_at(t.path(), &saves);
        let dir = game_side_dir(&game);
        assert_eq!(dir, game.root.join(DIR));
        assert!(dir.is_dir() && !dir.join(CARRY_OVER).exists());
        let appdata = saves.parent().unwrap();
        assert!(!appdata.join(DIR).exists() && !appdata.join(LEGACY_DIR).exists());
    }

    #[test]
    fn the_appdata_folder_moves_into_the_game_and_is_kept_in_step_until_a_deploy() {
        let t = crate::testutil::spaced_tempdir();
        let saves = t.path().join("Arrowhead/Helldivers/saves");
        let old = saves.parent().unwrap().join(DIR);
        crate::testutil::put(&old, "logs/a.b.store", b"store");
        crate::testutil::put(&old, FILE, b"consent\t1\n");
        let game = game_at(t.path(), &saves);
        let dir = game_side_dir(&game);
        assert_eq!(dir, game.root.join(DIR));
        assert_eq!(std::fs::read(dir.join("logs/a.b.store")).unwrap(), b"store");
        assert!(old.join(FILE).is_file(), "the loader deployed before still reads it");
        let s = Settings { block_achievements: true, ..Default::default() };
        write(&dir, &s).unwrap();
        assert_eq!(parse(&std::fs::read_to_string(old.join(FILE)).unwrap()), s, "the loader deployed before gets the guardrail");
        let later = std::time::SystemTime::now() + std::time::Duration::from_secs(60);
        std::fs::write(old.join("logs/a.b.store"), b"written meanwhile").unwrap();
        std::fs::File::options().write(true).open(old.join("logs/a.b.store")).unwrap().set_modified(later).unwrap();
        settle_carry_over(&dir);
        assert_eq!(std::fs::read(dir.join("logs/a.b.store")).unwrap(), b"written meanwhile");
        write(&dir, &Settings::default()).unwrap();
        assert!(parse(&std::fs::read_to_string(old.join(FILE)).unwrap()).block_achievements, "settled: the AppData folder is left");
        assert_eq!(game_side_dir(&game), dir);
    }

    #[test]
    fn a_game_folder_that_cant_be_written_keeps_the_appdata_folder() {
        let t = crate::testutil::spaced_tempdir();
        let saves = t.path().join("Arrowhead/Helldivers/saves");
        // A file where the game folder should be: nothing can be made in it.
        crate::testutil::put(t.path(), "Steam/common/Helldivers", b"");
        let game = game_at(t.path(), &saves);
        assert_eq!(game_side_dir(&game), saves.parent().unwrap().join(DIR));
    }

    #[test]
    fn until_a_deploy_settles_it_settings_reach_the_older_folder_too() {
        let (_t, saves, old) = older_copy();
        let dir = appdata_side_dir(&saves);
        let s = Settings { block_achievements: true, ..Default::default() };
        write(&dir, &s).unwrap();
        assert_eq!(parse(&std::fs::read_to_string(old.join(FILE)).unwrap()), s, "an older loader gets the guardrail");
        // The older loader keeps writing to the old folder until the deploy.
        let later = std::time::SystemTime::now() + std::time::Duration::from_secs(60);
        std::fs::write(old.join("logs/a.b.store"), b"written meanwhile").unwrap();
        std::fs::File::options().write(true).open(old.join("logs/a.b.store")).unwrap().set_modified(later).unwrap();
        settle_carry_over(&dir);
        assert_eq!(std::fs::read(dir.join("logs/a.b.store")).unwrap(), b"written meanwhile");
        assert!(!dir.join(CARRY_OVER).exists());
        // Settled: the old folder is no longer written, and a store deleted since stays deleted.
        write(&dir, &Settings::default()).unwrap();
        assert!(parse(&std::fs::read_to_string(old.join(FILE)).unwrap()).block_achievements);
        std::fs::remove_file(dir.join("logs/a.b.store")).unwrap();
        settle_carry_over(&dir);
        assert!(!dir.join("logs/a.b.store").exists());
    }

    #[test]
    fn a_value_cant_write_a_line_of_its_own() {
        let s = Settings { keys: vec![("a.b".into(), "k".into(), "f8\nconsent\t1".into())], ..Default::default() };
        let back = parse(&render(&s));
        assert!(render(&s).starts_with("# Written by Obsidian. Changes made here are replaced at the next deploy.\nformat\t1\n"));
        assert!(!back.consent);
        assert_eq!(back.keys[0].2, "f8 consent 1");
    }

    #[test]
    fn settings_file_round_trips() {
        let s = Settings {
            consent: true,
            block_achievements: true,
            freeze_progress: true,
            sandbox: Some("0a1b2c3d".into()),
            war: Some(crate::commander::WarLine { id: "w1".into(), url: "http://127.0.0.1:1/t/1.0/".into(), pool: "abcdef012345".into(), achievements: true, model: Some("enhanced".into()) }),
            hide_client_mods: true,
            options: vec![("a.b".into(), "d".into(), "number".into(), "2.5".into())],
            keys: vec![("a.b".into(), "toggle".into(), "f8".into())],
            modes: vec![("a.b".into(), "toggle".into(), "double_tap".into())],
            pads: vec![("a.b".into(), "toggle".into(), "back+right_thumb".into())],
        };
        let t = crate::testutil::spaced_tempdir();
        write(t.path(), &s).unwrap();
        assert!(t.path().join("logs").is_dir());
        assert_eq!(parse(&std::fs::read_to_string(t.path().join(FILE)).unwrap()), s);
    }

    #[test]
    fn a_sandbox_keeps_the_player_guardrail_and_absent_lines_stay_out() {
        let plain = Settings::default();
        assert!(!render(&plain).contains("sandbox") && !render(&plain).contains("hide_client"));
        // The loader blocks achievements on a Sandbox by itself: the file says what the player chose.
        let s = Settings { sandbox: Some("0a1b2c3d".into()), ..Default::default() };
        let text = render(&s);
        assert!(text.contains("block_achievements\t0\n") && text.contains("sandbox\t0a1b2c3d\n"));
        let s = Settings { block_achievements: true, ..s };
        assert!(render(&s).contains("block_achievements\t1\n"));
    }

    #[test]
    fn a_war_line_rides_only_with_its_sandbox_and_round_trips() {
        let war = crate::commander::WarLine { id: "k3x9q2".into(), url: "http://127.0.0.1:40000/abc/1.0/".into(), pool: "0123456789ab".into(), achievements: false, model: None };
        let alone = Settings { war: Some(war.clone()), ..Default::default() };
        assert!(!render(&alone).contains("war\t"), "no Sandbox, no war line");
        let s = Settings { sandbox: Some("sb1".into()), war: Some(war.clone()), ..Default::default() };
        let text = render(&s);
        assert!(text.contains("war\tk3x9q2\thttp://127.0.0.1:40000/abc/1.0/\t0123456789ab\n"), "{text}");
        assert!(!text.contains("war_achievements"));
        assert_eq!(parse(&text).war, s.war);
        // A war that allows achievements says so on a line of its own, after the war line.
        let s = Settings { sandbox: Some("sb1".into()), war: Some(crate::commander::WarLine { achievements: true, ..war }), ..Default::default() };
        let text = render(&s);
        assert!(text.contains("\t0123456789ab\nwar_achievements\t1\n"), "{text}");
        assert_eq!(parse(&text).war, s.war);
        assert!(parse("war_achievements\t1\nwar_model\tenhanced\n").war.is_none(), "nothing without a war line");
        // The model of an Enhanced war, last.
        let s = Settings { sandbox: Some("sb1".into()), war: Some(crate::commander::WarLine { model: Some("enhanced".into()), ..s.war.unwrap() }), ..Default::default() };
        let text = render(&s);
        assert!(text.ends_with("war_achievements\t1\nwar_model\tenhanced\n"), "{text}");
        assert_eq!(parse(&text).war, s.war);
    }

    #[test]
    fn appdata_side_dir_is_beside_the_saves() {
        assert_eq!(appdata_side_dir(Path::new("C:/x/Arrowhead/Helldivers/saves")), Path::new("C:/x/Arrowhead/Helldivers/ObsidianLauncher"));
    }

    #[test]
    fn the_loader_reads_the_format_the_app_writes() {
        let lua = std::fs::read_to_string(std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../loader/src/settings.lua")).unwrap();
        assert!(lua.contains(&format!("M.FORMAT = {FORMAT}\n")), "settings.lua M.FORMAT and settings::FORMAT differ");
    }
}
