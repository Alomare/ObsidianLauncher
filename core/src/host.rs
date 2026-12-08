//! Programs of the system that the app starts: xdg-open, pkexec, firewall-cmd, the Commander server.
//!
//! An AppImage runs with its own folder first in `LD_LIBRARY_PATH`, `PATH`, `PYTHONHOME` and more.
//! A system program that inherits them loads the bundled libraries in place of its own and fails
//! (KDE's `kde-open` stops on the bundled OpenSSL; `firewall-cmd` on `PYTHONHOME`). The commands made
//! here get the environment without the AppImage's entries.

use std::ffi::{OsStr, OsString};
use std::path::Path;
use std::process::Command;

/// A command for a program of the system, without the AppImage's environment.
pub fn command(program: impl AsRef<OsStr>) -> Command {
    let mut cmd = Command::new(program);
    clean(&mut cmd);
    cmd
}

/// A command for one of the x86 programs Obsidian ships or installs: the LuaJIT 2.0 compiler (the game
/// reads only LuaJIT 2.0 bytecode, and LuaJIT 2.0 has no arm64 build; the arm64 packages carry a 32-bit
/// one) and the Commander server (x86_64). On arm64 Linux they start through an emulator: DroidDeck's
/// `droiddeck-fex`, the system's binfmt entry, FEX or qemu, the first one found. On other systems the
/// program starts directly. Either way without the AppImage's environment: `droiddeck-fex` is a Python
/// script that fails on the AppImage's `PYTHONHOME` (issue #5).
pub fn x86(program: impl AsRef<OsStr>) -> Command {
    let mut cmd = match emulator(program.as_ref()) {
        Some(prefix) => {
            let mut cmd = Command::new(&prefix[0]);
            cmd.args(&prefix[1..]).arg(program);
            cmd
        }
        None => Command::new(program),
    };
    clean(&mut cmd);
    cmd
}

#[cfg(not(all(target_os = "linux", target_arch = "aarch64")))]
fn emulator(_program: &OsStr) -> Option<Vec<OsString>> {
    None
}

/// The emulator command for `program`, by the ELF class: 32-bit x86 or x86_64.
#[cfg(all(target_os = "linux", target_arch = "aarch64"))]
fn emulator(program: &OsStr) -> Option<Vec<OsString>> {
    use std::io::Read;
    const DROIDDECK_FEX: &str = "/usr/local/bin/droiddeck-fex";
    if Path::new(DROIDDECK_FEX).is_file() {
        return Some([DROIDDECK_FEX, "run", "--mode", "auto", "--"].iter().map(OsString::from).collect());
    }
    let mut head = [0u8; 5];
    let _ = std::fs::File::open(program).and_then(|mut f| f.read_exact(&mut head));
    let bits32 = head[4] == 1;
    // A binfmt entry for the class (FEX's or qemu's) starts the program directly.
    let binfmt = std::fs::read_dir("/proc/sys/fs/binfmt_misc").into_iter().flatten().flatten().any(|e| {
        let name = e.file_name().to_string_lossy().to_lowercase();
        if bits32 { name.ends_with("i386") || name.ends_with("x86") } else { name.contains("x86_64") || name.contains("x86-64") }
    });
    if binfmt {
        return None;
    }
    let qemu: [&str; 2] = if bits32 { ["qemu-i386-static", "qemu-i386"] } else { ["qemu-x86_64-static", "qemu-x86_64"] };
    let path = std::env::var_os("PATH").unwrap_or_default();
    ["FEXInterpreter", "FEX", qemu[0], qemu[1]]
        .iter()
        .find_map(|name| std::env::split_paths(&path).map(|d| d.join(name)).find(|p| p.is_file()))
        .map(|p| vec![p.into_os_string()])
}

/// Takes the AppImage's entries out of `cmd`'s environment. Nothing changes outside an AppImage.
pub fn clean(cmd: &mut Command) {
    let Some(appdir) = std::env::var_os("APPDIR").filter(|d| !d.is_empty()) else { return };
    for (key, value) in cleaned(Path::new(&appdir), std::env::vars_os()) {
        match value {
            Some(v) => cmd.env(key, v),
            None => cmd.env_remove(key),
        };
    }
}

/// The variables to change: a new value, or `None` to remove. Path lists lose the entries inside
/// `appdir`; a variable left empty, or a single value inside `appdir`, goes.
fn cleaned(appdir: &Path, vars: impl Iterator<Item = (OsString, OsString)>) -> Vec<(OsString, Option<OsString>)> {
    // Set by the AppImage runtime itself.
    const OWN: [&str; 4] = ["APPDIR", "APPIMAGE", "ARGV0", "OWD"];
    let inside = |p: &Path| p.starts_with(appdir);
    let mut out = Vec::new();
    for (key, value) in vars {
        if key.to_str().is_some_and(|k| OWN.contains(&k)) {
            out.push((key, None));
            continue;
        }
        if !value.to_string_lossy().contains(&*appdir.to_string_lossy()) {
            continue;
        }
        let parts: Vec<_> = std::env::split_paths(&value).collect();
        let kept: Vec<_> = parts.iter().filter(|p| !p.as_os_str().is_empty() && !inside(p)).collect();
        if kept.is_empty() {
            out.push((key, None));
        } else if kept.len() < parts.len() {
            out.push((key, std::env::join_paths(kept).ok()));
        }
    }
    out
}

/// Error output without the lines the dynamic loader and FEX write before the real message
/// (`ERROR: ld.so: object '…gameoverlayrenderer.so' … cannot be preloaded`, `E Failed to remap …`).
pub fn quiet(stderr: &str) -> String {
    let noise = |l: &str| {
        let t = l.trim_start();
        t.contains("ld.so:") || t.starts_with("[FEX") || matches!(t.as_bytes(), [b'E' | b'D' | b'W' | b'I', b' ', ..])
    };
    stderr.lines().filter(|l| !l.trim().is_empty() && !noise(l)).collect::<Vec<_>>().join("\n")
}

/// Runs `cmd` and gives it `wait` to fail. A program still running then is left to run (xdg-open
/// stays as the parent of a browser or a file manager until they close, issue #5); a thread reaps it.
pub fn run_briefly(mut cmd: Command, wait: std::time::Duration) -> std::result::Result<(), String> {
    use std::process::Stdio;
    let name = cmd.get_program().to_string_lossy().into_owned();
    let mut child = cmd.stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::piped()).spawn().map_err(|e| format!("{name}: {e}"))?;
    let until = std::time::Instant::now() + wait;
    loop {
        match child.try_wait() {
            Ok(Some(status)) if status.success() => return Ok(()),
            Ok(Some(status)) => {
                let mut err = String::new();
                if let Some(mut e) = child.stderr.take() {
                    let _ = std::io::Read::read_to_string(&mut e, &mut err);
                }
                let detail: String = quiet(&err).chars().take(300).collect();
                return Err(format!("{name} failed ({status}){}{detail}", if detail.is_empty() { "" } else { ": " }));
            }
            Ok(None) if std::time::Instant::now() < until => std::thread::sleep(std::time::Duration::from_millis(100)),
            _ => {
                drop(child.stderr.take());
                std::thread::spawn(move || child.wait());
                return Ok(());
            }
        }
    }
}

/// How Play starts the game through Steam on Linux.
#[derive(Debug, PartialEq)]
pub enum SteamLaunch {
    /// Steam's own command with the URL (DroidDeck's wrapper, or `steam` on the PATH).
    Steam(std::path::PathBuf),
    /// xdg-open, which has a real handler for steam:// links.
    XdgOpen,
    /// No handler for steam:// links, or a browser as the handler.
    NoHandler,
}

const DROIDDECK_RUN: &str = "/usr/local/bin/droiddeck-appimage-run";
const DROIDDECK_STEAM: &str = "/usr/local/bin/steam";

/// Running on DroidDeck: its app runner and Steam wrapper are there.
pub fn droiddeck() -> bool {
    cfg!(target_os = "linux") && Path::new(DROIDDECK_RUN).is_file() && Path::new(DROIDDECK_STEAM).is_file()
}

/// Whether the desktop file named as the steam:// handler is a web browser.
pub fn is_browser(desktop: &str) -> bool {
    let d = desktop.to_ascii_lowercase();
    ["firefox", "chrom", "browser", "brave", "vivaldi", "opera", "epiphany", "falkon", "konqueror", "librewolf", "zen", "midori", "qutebrowser", "webbrowser"]
        .iter()
        .any(|b| d.contains(b))
}

/// Whether Steam runs: `~/.steam/steam.pid` names a live process, or a process named steam runs.
pub fn steam_running() -> bool {
    #[cfg(target_os = "linux")]
    {
        let pid = std::env::var_os("HOME").map(|h| Path::new(&h).join(".steam/steam.pid")).and_then(|p| std::fs::read_to_string(p).ok());
        if pid.and_then(|p| p.trim().parse::<u32>().ok()).is_some_and(|p| Path::new(&format!("/proc/{p}")).exists()) {
            return true;
        }
    }
    crate::game::is_running_named("steam")
}

/// Picks how Play starts the game. `handler` is what `xdg-mime query default x-scheme-handler/steam` printed.
/// On DroidDeck the wrapper always takes the link: with Steam down (the desktop session) it hands the
/// launch to DroidDeck, which starts a Steam session with the game (issue #3).
pub fn steam_launch(droiddeck: bool, steam_up: bool, handler: &str, steam_on_path: Option<std::path::PathBuf>) -> SteamLaunch {
    if droiddeck {
        return SteamLaunch::Steam(DROIDDECK_STEAM.into());
    }
    let handler = handler.trim();
    if !handler.is_empty() && !is_browser(handler) {
        return SteamLaunch::XdgOpen;
    }
    match steam_on_path {
        Some(p) if steam_up => SteamLaunch::Steam(p),
        _ => SteamLaunch::NoHandler,
    }
}

/// `steam_launch` for this system.
pub fn steam_launch_here() -> SteamLaunch {
    let droiddeck = droiddeck();
    let handler = if droiddeck {
        String::new()
    } else {
        command("xdg-mime").args(["query", "default", "x-scheme-handler/steam"]).output().map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default()
    };
    let path = std::env::var_os("PATH").unwrap_or_default();
    let appdir = std::env::var_os("APPDIR").filter(|d| !d.is_empty());
    let on_path = std::env::split_paths(&path).map(|d| d.join("steam")).find(|p| p.is_file() && !appdir.as_ref().is_some_and(|a| p.starts_with(a)));
    steam_launch(droiddeck, steam_running(), &handler, on_path)
}

/// Starts `program` with `args` once this process has ended, for the restart after an update.
/// The new copy gets the system environment, not the paths into this AppImage's mount (gone with
/// this process), and starts after this one has let go of the single-instance lock. `env` is added to
/// the new copy's environment only.
#[cfg(unix)]
pub fn relaunch_after_exit(program: &Path, args: &[OsString], env: &[(&str, &str)]) -> std::io::Result<()> {
    // The folder the AppImage was started from: an AppImage runs inside its mount.
    let dir = std::env::var_os("OWD").filter(|d| Path::new(d).is_dir());
    relaunch_after(std::process::id(), program, args, dir.as_deref().map(Path::new), env)
}

/// Starts `program` once process `pid` has ended, or after 10 s whatever happens.
#[cfg(unix)]
fn relaunch_after(pid: u32, program: &Path, args: &[OsString], dir: Option<&Path>, env: &[(&str, &str)]) -> std::io::Result<()> {
    use std::os::unix::process::CommandExt;
    use std::process::Stdio;
    // The shell changes folder itself: a spawn that changes folder fails under DroidDeck's proot (issue #5).
    const WAIT: &str = r#"i=0; while kill -0 "$1" 2>/dev/null && [ $i -lt 50 ]; do sleep 0.2; i=$((i+1)); done; [ -n "$2" ] && cd "$2"; shift 2; exec "$@""#;
    let mut cmd = command("/bin/sh");
    cmd.arg("-c").arg(WAIT).arg("obsidian-restart").arg(pid.to_string()).arg(dir.map(Path::as_os_str).unwrap_or_default()).arg(program).args(args);
    cmd.envs(env.iter().copied());
    cmd.stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).process_group(0);
    cmd.spawn().map(|_| ())
}

// AppImage paths are split on ':', as on Linux; Windows splits path lists on ';'.
#[cfg(all(test, unix))]
mod tests {
    use super::*;

    #[test]
    fn the_relaunch_waits_for_the_old_process() {
        let dir = std::env::temp_dir().join(format!("obsidian-relaunch-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let mut old = Command::new("sleep").arg("1").spawn().unwrap();
        let args = [OsString::from("-c"), OsString::from("echo \"$(pwd) $OBSIDIAN_TEST_MARK\" > started")];
        relaunch_after(old.id(), Path::new("/bin/sh"), &args, Some(&dir), &[("OBSIDIAN_TEST_MARK", "on")]).unwrap();
        std::thread::sleep(std::time::Duration::from_millis(400));
        assert!(!dir.join("started").exists(), "started while the old process ran");
        old.wait().unwrap();
        let started = (0..50).any(|_| {
            std::thread::sleep(std::time::Duration::from_millis(100));
            dir.join("started").exists()
        });
        assert!(started, "never started");
        std::thread::sleep(std::time::Duration::from_millis(100));
        let line = std::fs::read_to_string(dir.join("started")).unwrap();
        assert!(line.trim_end().ends_with(" on"), "the added variable reaches the new copy: {line}");
        let _ = std::fs::remove_dir_all(&dir);
    }

    fn run(vars: &[(&str, &str)]) -> Vec<(String, Option<String>)> {
        let vars = vars.iter().map(|(k, v)| (OsString::from(k), OsString::from(v)));
        let mut out: Vec<_> = cleaned(Path::new("/tmp/.mount_Obs123"), vars)
            .into_iter()
            .map(|(k, v)| (k.into_string().unwrap(), v.map(|v| v.into_string().unwrap())))
            .collect();
        out.sort();
        out
    }

    #[test]
    fn appimage_entries_go() {
        let out = run(&[
            ("LD_LIBRARY_PATH", "/tmp/.mount_Obs123/usr/lib/:/tmp/.mount_Obs123/lib/:"),
            ("PATH", "/tmp/.mount_Obs123/usr/bin/:/home/u/.local/bin:/usr/bin"),
            ("PYTHONHOME", "/tmp/.mount_Obs123/usr/"),
            ("GDK_PIXBUF_MODULE_FILE", "/tmp/.mount_Obs123//usr/lib/gdk-pixbuf-2.0/2.10.0/loaders.cache"),
            ("XDG_DATA_DIRS", "/tmp/.mount_Obs123/usr/share/:/usr/share:/var/lib/flatpak/exports/share"),
            ("APPIMAGE", "/home/u/Applications/Obsidian.AppImage"),
            ("HOME", "/home/u"),
            ("KDE_SESSION_VERSION", "6"),
        ]);
        assert_eq!(
            out,
            vec![
                ("APPIMAGE".into(), None),
                ("GDK_PIXBUF_MODULE_FILE".into(), None),
                ("LD_LIBRARY_PATH".into(), None),
                ("PATH".into(), Some("/home/u/.local/bin:/usr/bin".into())),
                ("PYTHONHOME".into(), None),
                ("XDG_DATA_DIRS".into(), Some("/usr/share:/var/lib/flatpak/exports/share".into())),
            ]
        );
    }

    #[test]
    fn loader_and_emulator_lines_leave_the_error() {
        let raw = "ERROR: ld.so: object '/home/u/.steam/bin32/gameoverlayrenderer.so' from LD_PRELOAD cannot be preloaded\nE Failed to remap /proc/pid/cmdline\n\ngio: steam://rungameid/394510: Operation not supported\n";
        assert_eq!(quiet(raw), "gio: steam://rungameid/394510: Operation not supported");
        assert_eq!(quiet("Error: no handler"), "Error: no handler");
    }

    #[test]
    fn play_never_hands_steam_links_to_a_browser() {
        use SteamLaunch::*;
        let steam = || Some(std::path::PathBuf::from("/usr/bin/steam"));
        assert_eq!(steam_launch(true, true, "", None), Steam("/usr/local/bin/steam".into()));
        assert_eq!(steam_launch(true, false, "steam.desktop", steam()), Steam("/usr/local/bin/steam".into()));
        assert_eq!(steam_launch(false, false, "steam.desktop\n", None), XdgOpen);
        assert_eq!(steam_launch(false, true, "firefox.desktop", steam()), Steam("/usr/bin/steam".into()));
        assert_eq!(steam_launch(false, false, "firefox.desktop", steam()), NoHandler);
        assert_eq!(steam_launch(false, true, "", None), NoHandler);
        assert!(is_browser("org.mozilla.firefox.desktop") && is_browser("google-chrome.desktop") && !is_browser("steam.desktop"));
    }

    #[test]
    fn a_brief_run_reports_a_failure_and_leaves_a_long_one_running() {
        let mut fail = Command::new("/bin/sh");
        fail.args(["-c", "echo 'ERROR: ld.so: noise' >&2; echo real >&2; exit 3"]);
        let e = run_briefly(fail, std::time::Duration::from_secs(3)).unwrap_err();
        assert!(e.ends_with(": real"), "{e}");
        let mut long = Command::new("sleep");
        long.arg("5");
        let t = std::time::Instant::now();
        run_briefly(long, std::time::Duration::from_millis(300)).unwrap();
        assert!(t.elapsed() < std::time::Duration::from_secs(2));
    }

    #[test]
    fn a_similar_folder_stays() {
        assert!(run(&[("PATH", "/tmp/.mount_Obs1234/bin:/usr/bin")]).is_empty());
    }
}
