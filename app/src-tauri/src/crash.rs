//! What is left behind when Obsidian fails: every panic goes to `crash.log` in the data folder, and a
//! failure that ends the app shows a message box with the error and the log's path. Before this a
//! failed start closed the window with nothing to report (a broken WebView2, a blocked exe).

use std::io::Write;
use std::path::{Path, PathBuf};

/// The log is cut back to empty past this size, so it never grows without end.
const MAX_LOG: u64 = 256 * 1024;

pub fn log_path(data: &Path) -> PathBuf {
    data.join("crash.log")
}

/// Adds one entry to the log, with the time and the version. Errors are ignored: there is nowhere
/// else to report them.
pub fn write(data: &Path, what: &str) {
    let path = log_path(data);
    let _ = std::fs::create_dir_all(data);
    let fresh = std::fs::metadata(&path).map(|m| m.len() > MAX_LOG).unwrap_or(false);
    let file = std::fs::OpenOptions::new().create(true).write(true).append(!fresh).truncate(fresh).open(&path);
    if let Ok(mut f) = file {
        let when = chrono::Local::now().format("%Y-%m-%d %H:%M:%S");
        let _ = writeln!(f, "[{when}] Obsidian {} ({} {})\n{what}\n", env!("CARGO_PKG_VERSION"), std::env::consts::OS, std::env::consts::ARCH);
    }
}

/// The text of the message box.
pub fn message(error: &str, data: &Path) -> String {
    format!("Obsidian stopped because of an error:\n\n{error}\n\nDetails were saved to:\n{}", log_path(data).display())
}

/// Shows the error in a message box that waits for OK.
pub fn show(error: &str, data: &Path) {
    let text = message(error, data);
    // On Linux rfd's box runs GTK on a thread of its own, and after a failed start tao holds GTK on the
    // main thread: the box never came up and the app waited for it with nothing on screen. zenity or
    // kdialog show it there instead; when neither starts, the log alone has the error.
    #[cfg(target_os = "linux")]
    for (program, args) in linux_boxes(&text) {
        if obsidian_core::host::command(program).args(&args).status().is_ok() {
            break;
        }
    }
    #[cfg(not(target_os = "linux"))]
    rfd::MessageDialog::new()
        .set_level(rfd::MessageLevel::Error)
        .set_title("Obsidian Launcher")
        .set_description(text)
        .set_buttons(rfd::MessageButtons::Ok)
        .show();
}

/// The programs that can show the box on Linux, in the order tried, with the text as one argument.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn linux_boxes(text: &str) -> [(&'static str, Vec<String>); 2] {
    [
        ("zenity", vec!["--error".into(), "--title=Obsidian Launcher".into(), "--no-markup".into(), format!("--text={text}")]),
        ("kdialog", vec!["--title".into(), "Obsidian Launcher".into(), "--error".into(), text.into()]),
    ]
}

/// Logs every panic. A panic on the main thread ends the app (Tauri's window loop runs there), so
/// that one shows the message box too; panics on other threads end only that task.
pub fn install(data: PathBuf) {
    let default = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        let text = match (info.payload().downcast_ref::<&str>(), info.payload().downcast_ref::<String>()) {
            (Some(s), _) => (*s).to_string(),
            (_, Some(s)) => s.clone(),
            _ => "unknown panic".to_string(),
        };
        let thread = std::thread::current();
        let name = thread.name().unwrap_or("unnamed");
        let place = info.location().map(|l| format!(" at {}:{}", l.file(), l.line())).unwrap_or_default();
        let backtrace = std::backtrace::Backtrace::force_capture();
        write(&data, &format!("panic on thread '{name}'{place}: {text}\n{backtrace}"));
        if name == "main" {
            show(&text, &data);
        }
        default(info);
    }));
}

/// Logs and shows an error that ended the app without a panic (Tauri failing to start).
pub fn fatal(error: &str, data: &Path) {
    write(data, &format!("failed to start: {error}"));
    show(error, data);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn appends_entries_and_starts_over_past_the_cap() {
        let dir = tempfile::tempdir().unwrap();
        write(dir.path(), "first");
        write(dir.path(), "second");
        let log = std::fs::read_to_string(log_path(dir.path())).unwrap();
        assert!(log.contains("first") && log.contains("second"));
        assert!(log.contains(env!("CARGO_PKG_VERSION")));
        std::fs::write(log_path(dir.path()), vec![b'x'; MAX_LOG as usize + 1]).unwrap();
        write(dir.path(), "third");
        let log = std::fs::read_to_string(log_path(dir.path())).unwrap();
        assert!(log.len() < 1000);
        assert!(log.contains("third"));
    }

    #[test]
    fn makes_the_data_folder_when_missing() {
        let dir = tempfile::tempdir().unwrap();
        let data = dir.path().join("new");
        write(&data, "boom");
        assert!(log_path(&data).is_file());
    }

    #[test]
    fn the_linux_box_takes_the_text_as_it_is() {
        let text = "a <b>tag</b> & --text=x";
        let boxes = linux_boxes(text);
        assert_eq!(boxes.iter().map(|(p, _)| *p).collect::<Vec<_>>(), ["zenity", "kdialog"]);
        assert!(boxes[0].1.contains(&"--no-markup".to_string()) && boxes[0].1.last().unwrap() == &format!("--text={text}"));
        assert_eq!(boxes[1].1.last().unwrap(), text);
    }

    #[test]
    fn message_names_the_error_and_the_log() {
        let m = message("WebView2 not found", Path::new("C:/data"));
        assert!(m.contains("WebView2 not found") && m.contains("crash.log"));
    }
}
