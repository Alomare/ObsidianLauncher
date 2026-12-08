//! The Obsidian desktop app: a Tauri shell over obsidian-core.

mod app_settings;
mod commander;
mod commands;
mod crash;
mod github_cmds;
#[cfg(target_os = "linux")]
mod pad_linux;
mod portable;
pub mod perf_library;
mod snapshot;
mod steam_cmds;

use std::sync::Mutex;

use tauri::Manager;

/// Checks every 2 seconds whether the game runs and tells the window when that changes, so the
/// UI locks Deploy, Play and Purge while it runs. Tells it too when `obsidian-cli` changed the data
/// folder (`paths::changed_elsewhere`), so the window shows the change without a click.
/// A window larger than the screen's free area (the default 1280x800 on DroidDeck's 1564x720 desktop
/// hid the bottom behind the taskbar) shrinks to fit it, at its top left corner. On DroidDeck the
/// window is native Wayland, where GDK knows neither the panel nor the place of the window, so it
/// is maximized instead: KWin fits that to the real free area (issue #3).
fn fit_work_area(window: &tauri::WebviewWindow) {
    use tauri::PhysicalSize;
    if obsidian_core::host::droiddeck() {
        // The minimum size goes too: it may not fit the free area, and KWin then refuses to maximize.
        // The smaller size is what stays if the maximize is refused anyway.
        let _ = window.set_min_size(None::<PhysicalSize<u32>>);
        let _ = window.set_size(tauri::LogicalSize::new(1024.0, 600.0));
        let _ = window.maximize();
        return;
    }
    // Before the window is mapped there may be no current monitor yet.
    let monitor = window.current_monitor().ok().flatten().or_else(|| window.primary_monitor().ok().flatten());
    let Some(monitor) = monitor else { return };
    let area = *monitor.work_area();
    let (Ok(outer), Ok(inner)) = (window.outer_size(), window.inner_size()) else { return };
    if outer.width <= area.size.width && outer.height <= area.size.height {
        return;
    }
    let frame = (outer.width.saturating_sub(inner.width), outer.height.saturating_sub(inner.height));
    let fit = PhysicalSize::new(outer.width.min(area.size.width) - frame.0, outer.height.min(area.size.height) - frame.1);
    let _ = window.set_min_size(None::<PhysicalSize<u32>>);
    let _ = window.set_size(fit);
    let _ = window.set_position(area.position);
}

fn watch_game(app: tauri::AppHandle, data: std::path::PathBuf) {
    use tauri::Emitter;
    std::thread::spawn(move || {
        let mut was = obsidian_core::game::is_running();
        let mut seen = obsidian_core::paths::changed_elsewhere(&data);
        loop {
            std::thread::sleep(std::time::Duration::from_secs(2));
            let now = obsidian_core::game::is_running();
            if now != was {
                was = now;
                let _ = app.emit("game-state", now);
            }
            let changed = obsidian_core::paths::changed_elsewhere(&data);
            if changed.is_some() && changed != seen {
                seen = changed;
                let _ = app.emit("data-changed", ());
            }
        }
    });
}

pub fn run() {
    // WebKitGTK's DMA-BUF renderer leaves a blank window with NVIDIA's driver. Elsewhere it stays on:
    // the older path draws slowly and leaves trails while the window moves (AMD on KDE Wayland). A
    // value already set wins.
    #[cfg(target_os = "linux")]
    if std::env::var_os("WEBKIT_DISABLE_DMABUF_RENDERER").is_none() && std::path::Path::new("/sys/module/nvidia").exists() {
        // SAFETY: nothing else runs yet; no other thread reads the environment.
        unsafe { std::env::set_var("WEBKIT_DISABLE_DMABUF_RENDERER", "1") };
    }
    // OBSIDIAN_DATA_DIR points the app at another data folder, for the performance suite.
    let data = obsidian_core::paths::data_dir(std::env::var_os("OBSIDIAN_DATA_DIR").map(std::path::PathBuf::from).as_deref());
    crash::install(data.clone());
    let crash_dir = data.clone();
    let portable = portable::is_portable();
    let ctx = commands::Ctx { data,gate: Mutex::new(Default::default()), work: Mutex::new(()), commander: Mutex::new(Default::default()), installing: Mutex::new(Default::default()) };
    let builder = tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            // A second launch brings the open window forward instead.
            if let Some(w) = app.get_webview_window("main") {
                let _ = w.unminimize();
                let _ = w.set_focus();
            }
        }));
    // The window-state plugin keeps its file under AppData: a portable copy keeps the window's place in
    // its data folder instead (portable.rs). Under gamescope the window fills the screen, so no size is
    // restored there, and the screen's size is never saved over the desktop's.
    let gamescope = steam_cmds::gamescope();
    let builder = if portable || gamescope { builder } else { builder.plugin(tauri_plugin_window_state::Builder::default().build()) };
    let result = builder
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .manage(ctx)
        .setup(move |app| {
            // The window is made here rather than from the config alone: WebView2 157 lets the arguments
            // Tauri passes win over WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS, which the exe walk and the
            // devtools helper set for the debugging port. Tauri's own defaults stay in front.
            let config = app.config().app.windows.first().ok_or("no window in tauri.conf.json")?.clone();
            let data = app.state::<commands::Ctx>().data.clone();
            let mut window = tauri::WebviewWindowBuilder::from_config(app.handle(), &config)?;
            if portable {
                window = window.data_directory(portable::webview_dir(&data));
            }
            #[cfg(windows)]
            if let Some(extra) = std::env::var("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS").ok().filter(|s| !s.trim().is_empty()) {
                window = window.additional_browser_args(&format!("--disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection {extra}"));
            }
            let window = window.build()?;
            if portable && !gamescope {
                portable::restore(&window, &data);
            }
            // gamescope shows a window at the size it asks for, scaled to the screen's height: at the
            // default 1280x800 on a 2608x1200 screen that left bars at the sides. So the window takes the
            // screen's size and goes full screen.
            if gamescope {
                if let Ok(Some(monitor)) = window.current_monitor().or_else(|_| window.primary_monitor()) {
                    let _ = window.set_size(*monitor.size());
                    let _ = app_settings::AppSettings::fit_screen(&data, monitor.size().height);
                }
                let _ = window.set_fullscreen(true);
            } else {
                fit_work_area(&window);
            }
            // Linux packages keep the loader, the bundled mods and LuaJIT away from the exe. Windows
            // keeps them beside it, and Tauri's path there has a `\\?\` prefix that LuaJIT can't use.
            #[cfg(not(windows))]
            if let Ok(dir) = app.path().resource_dir() {
                obsidian_core::paths::set_resource_dir(dir);
            }
            // Mod and profile images load straight from the data folder, and only from there.
            app.asset_protocol_scope().allow_directory(&data, true)?;
            // The GitHub token, for every API call from here on.
            obsidian_core::github::load(&data);
            watch_game(app.handle().clone(), data.clone());
            // Controllers the WebView can't see (DroidDeck's evdev shim), read here instead.
            #[cfg(target_os = "linux")]
            pad_linux::start(app.handle().clone());
            // A war selected last time gets its relay and server back, off the window's thread.
            let handle = app.handle().clone();
            std::thread::spawn(move || commander::resume(&handle.state::<commands::Ctx>()));
            let handle = app.handle().clone();
            std::thread::spawn(move || commander::backup_loop(&handle.state::<commands::Ctx>()));
            Ok(())
        })
        .on_window_event(move |window, event| {
            if portable && !gamescope {
                portable::on_event(window, event, &window.state::<commands::Ctx>().data);
            }
        })
        .invoke_handler(tauri::generate_handler![
            commands::snapshot,
            commands::get_app_settings,
            commands::set_app_settings,
            commands::set_enabled,
            commands::set_order,
            commands::sort_preview,
            commands::apply_sort,
            commands::use_profile,
            commands::import_paths,
            commands::check_mod_updates,
            commands::release_notes,
            commands::restart_app,
            commands::release_list,
            commands::mod_releases,
            commands::install_mod_version,
            commands::remove_other_patches,
            commands::clear_patch_cache,
            commands::set_patch_cache_keep,
            commands::update_mod,
            commands::store_index,
            commands::store_install,
            github_cmds::github_account,
            steam_cmds::steam_shortcut,
            steam_cmds::set_steam_shortcut,
            steam_cmds::frameless,
            steam_cmds::handheld,
            steam_cmds::quit_app,
            github_cmds::github_verify,
            github_cmds::github_sign_in_start,
            github_cmds::github_sign_in_poll,
            github_cmds::github_sign_out,
            github_cmds::github_revoke_url,
            github_cmds::github_repo,
            github_cmds::github_starred,
            github_cmds::github_star,
            github_cmds::github_starred_repos,
            github_cmds::github_templates,
            github_cmds::github_diagnostics,
            github_cmds::github_report,
            github_cmds::github_reports,
            github_cmds::github_reports_refresh,
            github_cmds::github_report_forget,
            github_cmds::github_thread,
            github_cmds::github_reply,
            github_cmds::github_open_issues,
            github_cmds::sync_state,
            github_cmds::sync_upload,
            github_cmds::sync_download,
            github_cmds::submit_check,
            github_cmds::submit_send,
            github_cmds::review_admin,
            github_cmds::review_pending,
            github_cmds::review_check,
            github_cmds::review_decide,
            commands::deploy,
            commands::deploy_loader,
            commands::cancel_deploy,
            commands::purge,
            commands::play,
            commands::set_option,
            commands::set_key,
            commands::set_mode,
            commands::set_pad,
            commands::remove_mods,
            commands::support_report,
            commands::create_folder,
            commands::edit_folder,
            commands::delete_folder,
            commands::export_profile,
            commands::import_profile,
            commands::create_profile,
            commands::rename_profile,
            commands::delete_profile,
            commands::set_block_public,
            commands::set_block_achievements,
            commands::set_freeze_progress,
            commands::set_profile_color,
            commands::set_image,
            commands::system_info,
            commands::set_game_dir,
            commands::check_game,
            commands::open_folder,
            commands::open_link,
            commands::saves_list,
            commands::saves_activate,
            commands::saves_create_official,
            commands::saves_snapshot,
            commands::saves_create_sandbox,
            commands::saves_duplicate,
            commands::saves_rename,
            commands::saves_delete,
            commands::saves_delete_official,
            commands::saves_export,
            commands::saves_import,
            commands::saves_editor_state,
            commands::saves_apply_edits,
            commands::set_hide_client_mods,
            commander::commander_state,
            commander::commander_install,
            commander::commander_fetch,
            commander::commander_uninstall,
            commander::commander_server_start,
            commander::commander_server_stop,
            commander::commander_select,
            commander::commander_enhanced_client,
            commander::commander_read_war_file,
            commander::commander_official,
            commander::commander_vanilla,
            commander::commander_choices,
            commander::commander_package_check,
            commander::commander_forget,
            commander::commander_backups,
            commander::commander_back_up,
            commander::commander_backup_read,
            commander::commander_backup_remove,
            commander::commander_scan,
            commander::commander_ask,
            commander::commander_footprint,
            commander::commander_wipe,
            commander::commander_firewall,
            commander::commander_firewall_open,
        ])
        .run(tauri::generate_context!());
    if let Err(e) = result {
        let text = e.to_string();
        #[cfg(target_os = "linux")]
        if single_instance_gone(&text) && std::env::var_os(SINGLE_INSTANCE_RETRY).is_none() {
            // On Linux a second launch hands over to the running copy through D-Bus. A copy that ended
            // while it was asked (closing, or ended by a tool) answers nothing, and this launch used to
            // stop there. Started again once this process has ended, the new copy is the one that runs.
            crash::write(&crash_dir, &format!("the running copy ended during the start, starting again: {text}"));
            let env = tauri::Env::default();
            if let Ok(exe) = tauri::process::current_binary(&env) {
                let args: Vec<_> = env.args_os.iter().skip(1).cloned().collect();
                if obsidian_core::host::relaunch_after_exit(&exe, &args, &[(SINGLE_INSTANCE_RETRY, "1")]).is_ok() {
                    std::process::exit(0);
                }
            }
        }
        crash::fatal(&text, &crash_dir);
        std::process::exit(1);
    }
}

/// Set in a copy started again by `run` after the single-instance handover failed, so it tries once.
#[cfg(target_os = "linux")]
const SINGLE_INSTANCE_RETRY: &str = "OBSIDIAN_SINGLE_INSTANCE_RETRY";

/// Whether Tauri failed to start because the running copy it handed the launch to went away.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn single_instance_gone(error: &str) -> bool {
    error.contains("single-instance") && (error.contains("NoReply") || error.contains("ServiceUnknown") || error.contains("Remote peer disconnected"))
}

#[cfg(test)]
mod start_tests {
    #[test]
    fn only_a_handover_to_a_copy_that_ended_starts_again() {
        let gone = "failed to initialize plugin `single-instance`: failed to forward arguments to the running instance: org.freedesktop.DBus.Error.NoReply: Remote peer disconnected";
        assert!(super::single_instance_gone(gone));
        assert!(!super::single_instance_gone("failed to initialize plugin `window-state`: NoReply"));
        assert!(!super::single_instance_gone("WebKit failed to start"));
    }
}
