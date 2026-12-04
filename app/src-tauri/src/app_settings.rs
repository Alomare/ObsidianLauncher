//! The app's own settings (appearance, language, updates, game folder, controller) in `<data>/app.json`.
//! They belong to the app, not to a profile. Window size and position are kept by the
//! window-state plugin.

use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

const FILE: &str = "app.json";
pub const SCALES: [u32; 7] = [90, 100, 110, 125, 150, 175, 200];
/// Controller cursor speed in percent of the normal speed.
pub const PAD_SPEED: std::ops::RangeInclusive<u32> = 25..=300;
/// Mod folder tint in percent of the full strength.
pub const FOLDER_TINT: std::ops::RangeInclusive<u32> = 5..=100;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Theme {
    Light,
    /// Also what a theme this version doesn't have becomes, so one setting can't lose the others.
    #[default]
    #[serde(other)]
    Default,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum TextSize {
    Small,
    #[default]
    Normal,
    Large,
    Larger,
}

/// What a new version of Obsidian found at startup does.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum UpdateMode {
    Manual,
    #[default]
    Prompt,
    Auto,
}

/// The button pictures shown for a controller: picked from the controller found, or set by hand (a pad
/// that reaches the app as another kind, through Steam Input for one, shows the wrong ones otherwise).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum PadGlyphs {
    Xbox,
    PlayStation,
    Nintendo,
    #[default]
    #[serde(other)]
    Auto,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct AppSettings {
    pub theme: Theme,
    /// UI scale in percent, one of `SCALES`.
    pub scale: u32,
    pub text: TextSize,
    /// How strongly a mod folder's color tints its rows, in percent, within `FOLDER_TINT`.
    pub folder_tint: u32,
    /// Animations; `None` follows the Windows reduced-motion setting.
    pub motion: Option<bool>,
    /// UI language; `None` follows the system language.
    pub language: Option<String>,
    pub updates: UpdateMode,
    /// The game folder chosen in Settings; `None` searches the Steam libraries.
    pub game_dir: Option<PathBuf>,
    /// Play asks first when no mods are deployed, as the game would start vanilla.
    pub ask_vanilla_play: bool,
    /// Controller: the button pictures, and the speed of the cursor the left stick moves.
    pub pad_glyphs: PadGlyphs,
    pub pad_speed: u32,
    /// Wars hosted here go up to the sync gist on GitHub when they change (signed in with gist access).
    pub war_backup: bool,
}

impl Default for AppSettings {
    fn default() -> Self {
        AppSettings {
            theme: Theme::Default,
            scale: 100,
            text: TextSize::Normal,
            folder_tint: 70,
            motion: None,
            language: None,
            updates: UpdateMode::Prompt,
            game_dir: None,
            ask_vanilla_play: true,
            pad_glyphs: PadGlyphs::Auto,
            pad_speed: 100,
            war_backup: true,
        }
    }
}

impl AppSettings {
    /// The saved settings; a missing or damaged file gives the defaults.
    pub fn load(data: &Path) -> AppSettings {
        let mut s: AppSettings = obsidian_core::paths::json_file::load(&data.join(FILE)).unwrap_or_default();
        if !SCALES.contains(&s.scale) {
            s.scale = 100;
        }
        s.pad_speed = s.pad_speed.clamp(*PAD_SPEED.start(), *PAD_SPEED.end());
        s.folder_tint = s.folder_tint.clamp(*FOLDER_TINT.start(), *FOLDER_TINT.end());
        s
    }

    /// Under gamescope the window fills the screen. Before that, gamescope stretched a 1280x800 window to
    /// the screen's height, so on a small sharp screen everything at 100 % looks much smaller than it
    /// did. With no scale chosen yet, this saves the step nearest to that old look: the screen's height
    /// over 800, from 100 to 200 %. A scale already saved stays.
    pub fn fit_screen(data: &Path, height: u32) -> std::io::Result<()> {
        let saved: Option<serde_json::Value> = obsidian_core::paths::json_file::load(&data.join(FILE));
        if saved.as_ref().is_some_and(|v| v.get("scale").is_some()) {
            return Ok(());
        }
        let mut s = AppSettings::load(data);
        s.scale = screen_scale(height);
        s.save(data)
    }

    pub fn save(&self, data: &Path) -> std::io::Result<()> {
        std::fs::create_dir_all(data)?;
        obsidian_core::paths::write_atomic(&data.join(FILE), (serde_json::to_string_pretty(self)? + "\n").as_bytes())
    }
}

/// The step of `SCALES` nearest to the screen's height over 800, from 100 to 200 %.
pub fn screen_scale(height: u32) -> u32 {
    let want = (height as f64 / 800.0 * 100.0).clamp(100.0, 200.0);
    *SCALES.iter().filter(|&&s| s >= 100).min_by(|a, b| (**a as f64 - want).abs().total_cmp(&(**b as f64 - want).abs())).unwrap()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_screen_takes_the_scale_of_the_old_window_once() {
        assert_eq!([800, 1080, 1200, 1440, 2160].map(screen_scale), [100, 125, 150, 175, 200]);
        let t = tempfile::tempdir().unwrap();
        AppSettings::fit_screen(t.path(), 1200).unwrap();
        assert_eq!(AppSettings::load(t.path()).scale, 150, "no file: the screen decides");
        AppSettings::fit_screen(t.path(), 800).unwrap();
        assert_eq!(AppSettings::load(t.path()).scale, 150, "a saved scale stays");
        let u = tempfile::tempdir().unwrap();
        std::fs::write(u.path().join(FILE), r#"{"theme":"light"}"#).unwrap();
        AppSettings::fit_screen(u.path(), 1440).unwrap();
        let s = AppSettings::load(u.path());
        assert_eq!((s.scale, s.theme), (175, Theme::Light), "other settings stay");
    }

    #[test]
    fn defaults_when_missing_or_damaged() {
        let t = tempfile::tempdir().unwrap();
        let d = AppSettings::load(t.path());
        assert_eq!(d, AppSettings::default());
        assert_eq!((d.updates, d.scale), (UpdateMode::Prompt, 100));
        std::fs::write(t.path().join(FILE), "{ not json").unwrap();
        assert_eq!(AppSettings::load(t.path()), AppSettings::default());
    }

    #[test]
    fn round_trip_and_partial_files() {
        let t = tempfile::tempdir().unwrap();
        let s = AppSettings { theme: Theme::Light, scale: 125, motion: Some(false), language: Some("pt-BR".into()), ..Default::default() };
        s.save(t.path()).unwrap();
        assert_eq!(AppSettings::load(t.path()), s);
        std::fs::write(t.path().join(FILE), r#"{"text":"large"}"#).unwrap();
        assert_eq!(AppSettings::load(t.path()).theme, Theme::Default, "missing keys take defaults");
        std::fs::write(t.path().join(FILE), r#"{"theme":"light","nav":"left"}"#).unwrap();
        assert_eq!(AppSettings::load(t.path()).theme, Theme::Light, "keys from older versions are ignored");
    }

    #[test]
    fn the_old_dark_theme_becomes_default_and_keeps_the_rest() {
        let t = tempfile::tempdir().unwrap();
        std::fs::write(t.path().join(FILE), r#"{"theme":"dark","scale":125,"language":"pt-BR"}"#).unwrap();
        let s = AppSettings::load(t.path());
        assert_eq!((s.theme, s.scale, s.language.as_deref()), (Theme::Default, 125, Some("pt-BR")));
    }

    #[test]
    fn controller_settings_default_and_stay_in_range() {
        let t = tempfile::tempdir().unwrap();
        let d = AppSettings::load(t.path());
        assert_eq!((d.pad_glyphs, d.pad_speed), (PadGlyphs::Auto, 100));
        std::fs::write(t.path().join(FILE), r#"{"padGlyphs":"playstation","padSpeed":9000}"#).unwrap();
        let s = AppSettings::load(t.path());
        assert_eq!((s.pad_glyphs, s.pad_speed), (PadGlyphs::PlayStation, 300));
        std::fs::write(t.path().join(FILE), r#"{"padGlyphs":"sega","padSpeed":0}"#).unwrap();
        let s = AppSettings::load(t.path());
        assert_eq!((s.pad_glyphs, s.pad_speed), (PadGlyphs::Auto, 25), "an unknown kind is Auto, a slow speed the slowest");
    }

    #[test]
    fn the_question_before_a_vanilla_play_is_on_until_turned_off() {
        let t = tempfile::tempdir().unwrap();
        assert!(AppSettings::load(t.path()).ask_vanilla_play, "on in a new install");
        std::fs::write(t.path().join(FILE), r#"{"theme":"light","scale":110}"#).unwrap();
        assert!(AppSettings::load(t.path()).ask_vanilla_play, "on for settings saved before it existed");
        AppSettings { ask_vanilla_play: false, ..Default::default() }.save(t.path()).unwrap();
        assert!(std::fs::read_to_string(t.path().join(FILE)).unwrap().contains(r#""askVanillaPlay": false"#), "saved under the name the app sends");
        assert!(!AppSettings::load(t.path()).ask_vanilla_play, "off stays off");
    }

    #[test]
    fn scale_outside_the_steps_becomes_100() {
        let t = tempfile::tempdir().unwrap();
        std::fs::write(t.path().join(FILE), r#"{"scale":300}"#).unwrap();
        assert_eq!(AppSettings::load(t.path()).scale, 100);
    }

    #[test]
    fn folder_tint_defaults_to_70_and_stays_in_range() {
        let t = tempfile::tempdir().unwrap();
        assert_eq!(AppSettings::load(t.path()).folder_tint, 70);
        std::fs::write(t.path().join(FILE), r#"{"folderTint":0}"#).unwrap();
        assert_eq!(AppSettings::load(t.path()).folder_tint, 5);
        std::fs::write(t.path().join(FILE), r#"{"folderTint":250}"#).unwrap();
        assert_eq!(AppSettings::load(t.path()).folder_tint, 100);
    }
}
