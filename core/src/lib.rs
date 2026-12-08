//! obsidian-core: everything Obsidian does to game files.

// The command line in `cli` names the crate as other programs do.
extern crate self as obsidian_core;

pub mod backup;
pub mod bank;
pub mod bundle;
pub mod cli;
pub mod commander;
pub mod compose;
pub mod deploy;
pub mod edit;
pub mod folders;
pub mod error;
pub mod game;
pub mod game_options;
pub mod gate;
pub mod github;
pub mod share;
pub mod submit;
pub mod hash;
pub mod host;
pub mod images;
pub mod import;
pub mod library;
pub mod loader;
pub mod lua;
pub mod luajit;
pub mod manifest;
pub mod modset;
pub mod option_layout;
pub mod options;
pub mod overlay;
pub mod parts;
pub mod patch_cache;
pub mod paths;
pub mod profile_zip;
pub mod profiles;
pub mod report;
pub mod saves;
pub mod settings;
pub mod sort;
pub mod starter;
pub mod steam_shortcut;
pub mod store;
pub mod timing;
pub mod unit_check;
#[cfg(test)]
pub(crate) mod testutil;
pub mod updates;
pub mod vdf;

pub use error::{ObsidianError, Result};
