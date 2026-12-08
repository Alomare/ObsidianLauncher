//! Obsidian as a non-Steam game in the Steam library: an entry in the binary `shortcuts.vdf` of the
//! account that signed in last, the app icon, and library art in `config/grid` when Obsidian has it.
//! Steam reads the file at startup and writes it back on exit, so it changes only while Steam is closed
//! (the app closes Steam first and starts it again).

use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

/// A value in Valve's binary KeyValues.
#[derive(Debug, Clone, PartialEq)]
pub enum Value {
    Map(Vec<(String, Value)>),
    Str(String),
    Int(u32),
    /// Types this module leaves alone (64-bit ints, floats, colors), kept byte for byte.
    Raw(u8, Vec<u8>),
}

fn bad(msg: &str) -> std::io::Error {
    std::io::Error::new(std::io::ErrorKind::InvalidData, format!("shortcuts.vdf: {msg}"))
}

fn cstr(data: &[u8], at: &mut usize) -> std::io::Result<String> {
    let end = data[*at..].iter().position(|&b| b == 0).ok_or_else(|| bad("string without end"))?;
    let s = String::from_utf8_lossy(&data[*at..*at + end]).into_owned();
    *at += end + 1;
    Ok(s)
}

fn take(data: &[u8], at: &mut usize, n: usize) -> std::io::Result<Vec<u8>> {
    let v = data.get(*at..*at + n).ok_or_else(|| bad("truncated"))?.to_vec();
    *at += n;
    Ok(v)
}

fn map(data: &[u8], at: &mut usize) -> std::io::Result<Vec<(String, Value)>> {
    let mut out = Vec::new();
    loop {
        let kind = *data.get(*at).ok_or_else(|| bad("map without end"))?;
        *at += 1;
        if kind == 0x08 {
            return Ok(out);
        }
        let key = cstr(data, at)?;
        let value = match kind {
            0x00 => Value::Map(map(data, at)?),
            0x01 => Value::Str(cstr(data, at)?),
            0x02 => Value::Int(u32::from_le_bytes(take(data, at, 4)?.try_into().unwrap())),
            0x03 | 0x04 | 0x06 => Value::Raw(kind, take(data, at, 4)?),
            0x07 | 0x0a => Value::Raw(kind, take(data, at, 8)?),
            k => return Err(bad(&format!("unknown type {k:#x}"))),
        };
        out.push((key, value));
    }
}

/// The top level of a binary KeyValues file.
pub fn parse(data: &[u8]) -> std::io::Result<Vec<(String, Value)>> {
    if data.is_empty() {
        return Ok(Vec::new());
    }
    map(data, &mut 0)
}

fn write_map(out: &mut Vec<u8>, items: &[(String, Value)]) {
    for (k, v) in items {
        let kind = match v {
            Value::Map(_) => 0x00,
            Value::Str(_) => 0x01,
            Value::Int(_) => 0x02,
            Value::Raw(k, _) => *k,
        };
        out.push(kind);
        out.extend_from_slice(k.as_bytes());
        out.push(0);
        match v {
            Value::Map(m) => write_map(out, m),
            Value::Str(s) => {
                out.extend_from_slice(s.as_bytes());
                out.push(0);
            }
            Value::Int(i) => out.extend_from_slice(&i.to_le_bytes()),
            Value::Raw(_, b) => out.extend_from_slice(b),
        }
    }
    out.push(0x08);
}

pub fn write(items: &[(String, Value)]) -> Vec<u8> {
    let mut out = Vec::new();
    write_map(&mut out, items);
    out
}

/// What the shortcut runs and shows.
#[derive(Debug, Clone)]
pub struct Target {
    pub name: String,
    pub exe: PathBuf,
    pub icon: PathBuf,
    /// A program Steam runs with the quoted exe as the argument, where Steam cannot run the exe
    /// itself (DroidDeck: the arm64 client and an x86_64 AppImage).
    pub wrapper: Option<PathBuf>,
}

fn quoted(p: &Path) -> String {
    format!("\"{}\"", p.display())
}

impl Target {
    fn exe_quoted(&self) -> String {
        quoted(&self.exe)
    }
    /// What goes in the entry's Exe field.
    fn steam_exe(&self) -> String {
        quoted(self.wrapper.as_deref().unwrap_or(&self.exe))
    }
    fn launch_options(&self) -> String {
        if self.wrapper.is_some() { self.exe_quoted() } else { String::new() }
    }
    /// The id Steam gives a non-Steam game: CRC-32 of the quoted exe and the name, top bit set. The art
    /// files in `config/grid` carry it.
    pub fn app_id(&self) -> u32 {
        let mut h = crc32fast::Hasher::new();
        h.update(self.steam_exe().as_bytes());
        h.update(self.name.as_bytes());
        h.finalize() | 0x8000_0000
    }
}

/// The Steam folder and the account that signed in last there, whose `userdata` folder exists.
pub fn account(roots: &[PathBuf]) -> Option<(PathBuf, String)> {
    roots.iter().find_map(|root| {
        let text = std::fs::read_to_string(root.join("config").join("loginusers.vdf")).ok()?;
        let id = crate::saves::account::from_loginusers(&text)?;
        root.join("userdata").join(&id).is_dir().then(|| (root.clone(), id))
    })
}

pub fn shortcuts_file(root: &Path, account: &str) -> PathBuf {
    root.join("userdata").join(account).join("config").join("shortcuts.vdf")
}

fn same_exe(a: &str, b: &str) -> bool {
    let norm = |s: &str| s.trim().trim_matches('"').replace('\\', "/");
    if cfg!(windows) { norm(a).eq_ignore_ascii_case(&norm(b)) } else { norm(a) == norm(b) }
}

fn get<'a>(entry: &'a [(String, Value)], key: &str) -> Option<&'a Value> {
    entry.iter().find(|(k, _)| k.eq_ignore_ascii_case(key)).map(|(_, v)| v)
}

/// Whether `inner` is a file inside the folder `dir` (DroidDeck: a binary inside the unpacked app).
fn inside(inner: &str, dir: &str) -> bool {
    let norm = |s: &str| s.trim().trim_matches('"').replace('\\', "/");
    norm(inner).starts_with(&format!("{}/", norm(dir).trim_end_matches('/')))
}

/// Whether an entry is this target's: the same app id, the exe as Exe or as the wrapper's argument, or
/// an Exe inside the exe's folder (older shortcuts to the binary of an unpacked DroidDeck app).
fn is_ours(entry: &[(String, Value)], target: &Target) -> bool {
    let exe = target.exe_quoted();
    matches!(get(entry, "appid"), Some(Value::Int(id)) if *id == target.app_id())
        || matches!(get(entry, "Exe"), Some(Value::Str(e)) if same_exe(e, &exe) || inside(e, &exe))
        || matches!(get(entry, "LaunchOptions"), Some(Value::Str(o)) if same_exe(o, &exe))
}

fn entries(file: &mut Vec<(String, Value)>) -> &mut Vec<(String, Value)> {
    if !file.iter().any(|(k, _)| k.eq_ignore_ascii_case("shortcuts")) {
        file.push(("shortcuts".into(), Value::Map(Vec::new())));
    }
    match file.iter_mut().find(|(k, _)| k.eq_ignore_ascii_case("shortcuts")) {
        Some((_, Value::Map(m))) => m,
        Some((_, v)) => {
            *v = Value::Map(Vec::new());
            let Value::Map(m) = v else { unreachable!() };
            m
        }
        None => unreachable!(),
    }
}

fn entry(target: &Target) -> Value {
    let s = |v: &str| Value::Str(v.into());
    let start = target.exe.parent().map(|p| format!("\"{}\"", p.display())).unwrap_or_default();
    Value::Map(vec![
        ("appid".into(), Value::Int(target.app_id())),
        ("AppName".into(), s(&target.name)),
        ("Exe".into(), s(&target.steam_exe())),
        ("StartDir".into(), s(&start)),
        ("icon".into(), s(&target.icon.display().to_string())),
        ("ShortcutPath".into(), s("")),
        ("LaunchOptions".into(), s(&target.launch_options())),
        ("IsHidden".into(), Value::Int(0)),
        ("AllowDesktopConfig".into(), Value::Int(1)),
        ("AllowOverlay".into(), Value::Int(1)),
        ("OpenVR".into(), Value::Int(0)),
        ("Devkit".into(), Value::Int(0)),
        ("DevkitGameID".into(), s("")),
        ("DevkitOverrideAppID".into(), Value::Int(0)),
        ("LastPlayTime".into(), Value::Int(0)),
        ("FlatpakAppID".into(), s("")),
        ("tags".into(), Value::Map(Vec::new())),
    ])
}

/// Whether `file` (a parsed shortcuts.vdf) holds the target.
pub fn has(file: &[(String, Value)], target: &Target) -> bool {
    file.iter()
        .find(|(k, _)| k.eq_ignore_ascii_case("shortcuts"))
        .and_then(|(_, v)| if let Value::Map(m) = v { Some(m) } else { None })
        .is_some_and(|m| m.iter().any(|(_, e)| matches!(e, Value::Map(e) if is_ours(e, target))))
}

/// The app id of an entry: the one it holds, else the one Steam would give it.
fn entry_id(entry: &[(String, Value)]) -> Option<u32> {
    if let Some(Value::Int(id)) = get(entry, "appid") {
        return Some(*id);
    }
    let (Some(Value::Str(exe)), Some(Value::Str(name))) = (get(entry, "Exe"), get(entry, "AppName")) else { return None };
    let mut h = crc32fast::Hasher::new();
    h.update(exe.as_bytes());
    h.update(name.as_bytes());
    Some(h.finalize() | 0x8000_0000)
}

/// Adds the target, replacing an older entry of it, or with `add` false removes it. Entries are
/// numbered 0, 1, 2... again afterwards, as Steam writes them. Returns the app ids of the entries
/// replaced or removed other than the target's, whose art is left over (issue #4).
pub fn set(file: &mut Vec<(String, Value)>, target: &Target, add: bool) -> Vec<u32> {
    let list = entries(file);
    let mut gone: Vec<u32> = list
        .iter()
        .filter_map(|(_, e)| match e {
            Value::Map(e) if is_ours(e, target) => entry_id(e),
            _ => None,
        })
        .filter(|id| *id != target.app_id())
        .collect();
    gone.sort_unstable();
    gone.dedup();
    // The first entry of ours stays (to be replaced) when adding; every other one goes.
    let mut kept = false;
    list.retain(|(_, e)| {
        if !matches!(e, Value::Map(e) if is_ours(e, target)) {
            return true;
        }
        let keep = add && !kept;
        kept |= keep;
        keep
    });
    if add {
        match list.iter_mut().find(|(_, e)| matches!(e, Value::Map(e) if is_ours(e, target))) {
            Some((_, e)) => *e = entry(target),
            None => list.push((String::new(), entry(target))),
        }
    }
    for (i, (k, _)) in list.iter_mut().enumerate() {
        *k = i.to_string();
    }
    gone
}

fn remove_art(grid: &Path, id: u32) {
    for name in ["p", "", "_hero", "_logo"] {
        for ext in ["png", "jpg"] {
            let _ = std::fs::remove_file(grid.join(format!("{id}{name}.{ext}")));
        }
    }
}

/// Reads, changes and writes the shortcuts file of `account`, and the art in `config/grid` (file name
/// after the app id as Steam names them: `p.jpg`, `.jpg`, `_hero.jpg`, `_logo.png`). Removing takes the
/// art away too.
pub fn apply(root: &Path, account: &str, target: &Target, add: bool, art: &[(&str, &[u8])]) -> std::io::Result<()> {
    let path = shortcuts_file(root, account);
    let mut file = match std::fs::read(&path) {
        Ok(data) => parse(&data)?,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Vec::new(),
        Err(e) => return Err(e),
    };
    let gone = set(&mut file, target, add);
    std::fs::create_dir_all(path.parent().unwrap())?;
    let tmp = path.with_extension("vdf.obsidian");
    std::fs::write(&tmp, write(&file))?;
    std::fs::rename(&tmp, &path)?;
    let grid = path.with_file_name("grid");
    let id = target.app_id();
    for old in gone {
        remove_art(&grid, old);
    }
    if add {
        if !art.is_empty() {
            std::fs::create_dir_all(&grid)?;
        }
        for (suffix, bytes) in art {
            std::fs::write(grid.join(format!("{id}{suffix}")), bytes)?;
        }
    } else {
        remove_art(&grid, id);
    }
    Ok(())
}

// ---- Steam itself ----

#[cfg(windows)]
const STEAM_PROCESS: &str = "steam.exe";
#[cfg(not(windows))]
const STEAM_PROCESS: &str = "steam";

pub fn steam_running() -> bool {
    crate::game::is_running_named(STEAM_PROCESS)
}

fn steam_command(root: &Path) -> std::process::Command {
    #[cfg(windows)]
    {
        std::process::Command::new(root.join("steam.exe"))
    }
    #[cfg(not(windows))]
    {
        // The launcher script on the PATH sets up the runtime; Steam's own folder has steam.sh.
        let sh = root.join("steam.sh");
        let on_path = std::env::var_os("PATH").is_some_and(|p| std::env::split_paths(&p).any(|d| d.join("steam").is_file()));
        if on_path || !sh.is_file() { std::process::Command::new("steam") } else { std::process::Command::new(sh) }
    }
}

/// Asks Steam to quit and waits up to `wait` for it to go. True once it is gone.
pub fn close_steam(root: &Path, wait: Duration) -> bool {
    if !steam_running() {
        return true;
    }
    let _ = steam_command(root).arg("-shutdown").spawn();
    let until = Instant::now() + wait;
    while Instant::now() < until {
        std::thread::sleep(Duration::from_millis(500));
        if !steam_running() {
            // Steam writes its files on the way out; a moment more so they are done.
            std::thread::sleep(Duration::from_secs(1));
            return true;
        }
    }
    false
}

pub fn start_steam(root: &Path) -> std::io::Result<()> {
    steam_command(root).spawn().map(|_| ())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn target() -> Target {
        Target { name: "Obsidian Launcher".into(), exe: PathBuf::from("/home/u/Obsidian.AppImage"), icon: PathBuf::from("/home/u/icon.png"), wrapper: None }
    }

    /// A file as Steam writes it, with one other game and a 64-bit field this module doesn't know.
    fn steam_file() -> Vec<u8> {
        let mut b = Vec::new();
        b.extend_from_slice(b"\x00shortcuts\x00\x000\x00");
        b.extend_from_slice(b"\x02appid\x00\x01\x02\x03\x84");
        b.extend_from_slice(b"\x01AppName\x00Other\x00\x01Exe\x00\"/usr/bin/other\"\x00");
        b.extend_from_slice(b"\x07Big\x00\x01\x02\x03\x04\x05\x06\x07\x08");
        b.extend_from_slice(b"\x00tags\x00\x010\x00fav\x00\x08");
        b.extend_from_slice(b"\x08\x08\x08");
        b
    }

    #[test]
    fn a_file_reads_and_writes_back_byte_for_byte() {
        let data = steam_file();
        assert_eq!(write(&parse(&data).unwrap()), data);
    }

    #[test]
    fn app_id_matches_steam() {
        // Steam's own id for "Obsidian Launcher" at that path: crc32 of the quoted exe and the name.
        let t = target();
        let mut h = crc32fast::Hasher::new();
        h.update(b"\"/home/u/Obsidian.AppImage\"Obsidian Launcher");
        assert_eq!(t.app_id(), h.finalize() | 0x8000_0000);
        assert!(t.app_id() & 0x8000_0000 != 0);
    }

    #[test]
    fn adding_twice_keeps_one_entry_and_removing_renumbers() {
        let mut file = parse(&steam_file()).unwrap();
        let t = target();
        set(&mut file, &t, true);
        set(&mut file, &t, true);
        assert!(has(&file, &t));
        let Value::Map(list) = &file[0].1 else { panic!() };
        assert_eq!(list.iter().map(|(k, _)| k.as_str()).collect::<Vec<_>>(), ["0", "1"]);
        set(&mut file, &t, false);
        assert!(!has(&file, &t));
        assert_eq!(write(&file), steam_file(), "the other game is untouched");
    }

    #[test]
    fn a_wrapper_runs_the_exe_and_replaces_a_direct_entry() {
        let mut file = Vec::new();
        set(&mut file, &target(), true);
        let wrapped = Target { wrapper: Some(PathBuf::from("/usr/local/bin/droiddeck-appimage-exec")), ..target() };
        set(&mut file, &wrapped, true);
        let Value::Map(list) = &file[0].1 else { panic!() };
        assert_eq!(list.len(), 1);
        let Value::Map(e) = &list[0].1 else { panic!() };
        assert_eq!(get(e, "Exe"), Some(&Value::Str("\"/usr/local/bin/droiddeck-appimage-exec\"".into())));
        assert_eq!(get(e, "LaunchOptions"), Some(&Value::Str("\"/home/u/Obsidian.AppImage\"".into())));
        assert_eq!(get(e, "StartDir"), Some(&Value::Str("\"/home/u\"".into())));
        let mut h = crc32fast::Hasher::new();
        h.update(b"\"/usr/local/bin/droiddeck-appimage-exec\"Obsidian Launcher");
        assert_eq!(wrapped.app_id(), h.finalize() | 0x8000_0000);
        assert!(has(&file, &target()), "the direct target still finds it, so a later switch replaces it");
        set(&mut file, &wrapped, false);
        assert!(!has(&file, &wrapped));
    }

    #[test]
    fn an_unpacked_droiddeck_app_replaces_the_shortcut_to_the_binary_inside() {
        let dir = PathBuf::from("/opt/appimages/user/obsidianlauncher");
        let mut file = Vec::new();
        let binary = Target { exe: dir.join("app/usr/bin/Obsidian"), ..target() };
        set(&mut file, &binary, true);
        let run = Target { exe: dir.clone(), wrapper: Some(PathBuf::from("/usr/local/bin/droiddeck-appimage-run")), ..target() };
        set(&mut file, &run, true);
        let Value::Map(list) = &file[0].1 else { panic!() };
        assert_eq!(list.len(), 1);
        let Value::Map(e) = &list[0].1 else { panic!() };
        assert_eq!(get(e, "Exe"), Some(&Value::Str("\"/usr/local/bin/droiddeck-appimage-run\"".into())));
        assert_eq!(get(e, "LaunchOptions"), Some(&Value::Str("\"/opt/appimages/user/obsidianlauncher\"".into())));
        assert!(!inside("\"/opt/appimages/user/obsidianlauncher2/x\"", "\"/opt/appimages/user/obsidianlauncher\""));
    }

    #[test]
    fn an_entry_with_the_same_exe_but_another_name_is_replaced() {
        let mut file = Vec::new();
        let old = Target { name: "Obsidian".into(), ..target() };
        set(&mut file, &old, true);
        set(&mut file, &target(), true);
        let Value::Map(list) = &file[0].1 else { panic!() };
        assert_eq!(list.len(), 1);
    }

    #[test]
    fn apply_writes_the_file_and_the_art_and_removal_cleans_up() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::create_dir_all(dir.path().join("userdata/42/config")).unwrap();
        let t = target();
        apply(dir.path(), "42", &t, true, &[("p.jpg", b"jpg")]).unwrap();
        let grid = dir.path().join(format!("userdata/42/config/grid/{}p.jpg", t.app_id()));
        assert!(grid.is_file());
        assert!(has(&parse(&std::fs::read(shortcuts_file(dir.path(), "42")).unwrap()).unwrap(), &t));
        apply(dir.path(), "42", &t, false, &[]).unwrap();
        assert!(!grid.exists());
    }

    #[test]
    fn replacing_an_entry_removes_the_art_of_the_old_one() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::create_dir_all(dir.path().join("userdata/42/config")).unwrap();
        let old = Target { name: "Obsidian".into(), ..target() };
        apply(dir.path(), "42", &old, true, &[("p.jpg", b"jpg"), ("_hero.jpg", b"jpg")]).unwrap();
        let grid = dir.path().join("userdata/42/config/grid");
        assert!(grid.join(format!("{}p.jpg", old.app_id())).is_file());
        let t = target();
        apply(dir.path(), "42", &t, true, &[("p.jpg", b"jpg")]).unwrap();
        assert!(!grid.join(format!("{}p.jpg", old.app_id())).exists());
        assert!(!grid.join(format!("{}_hero.jpg", old.app_id())).exists());
        assert!(grid.join(format!("{}p.jpg", t.app_id())).is_file());
    }

    #[test]
    fn the_account_is_the_most_recent_one_with_a_userdata_folder() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::create_dir_all(dir.path().join("config")).unwrap();
        std::fs::create_dir_all(dir.path().join("userdata/40")).unwrap();
        std::fs::write(
            dir.path().join("config/loginusers.vdf"),
            "\"users\" { \"76561197960265768\" { \"MostRecent\" \"1\" \"Timestamp\" \"5\" } }",
        )
        .unwrap();
        assert_eq!(account(&[dir.path().to_path_buf()]), Some((dir.path().to_path_buf(), "40".into())));
    }
}
