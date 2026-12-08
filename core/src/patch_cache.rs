//! Patches a deploy built, kept beside the game by what they hold, so a later deploy that needs the same
//! patch links it into the game instead of writing it again. A patch and its copy here are one file with
//! two names (a hard link), so a patch in the game costs no space here. Patches not in the game stay
//! while they fit in the limit Settings chooses (`DEFAULT_KEEP` until then), the ones used last first.

use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use serde::{Deserialize, Serialize};

use crate::deploy::{FileStamp, stamp_of};
use crate::gate::sha256_file;
use crate::paths::write_atomic;
use crate::Result;

/// The folder in `<game>/ObsidianLauncher`.
pub const DIR: &str = "patch-cache";
const INDEX: &str = "index.json";
const LOCK: &str = "cache.lock";
const TMP: &str = "obsidian-tmp";
/// The limit chosen in Settings, beside the patches: it belongs to this game's cache, and deploys from
/// the app and the command line read it alike. Clearing the cache keeps it.
const SETTINGS: &str = "settings.json";
/// Bytes of patches not in the game that stay for a later deploy, until Settings chooses otherwise.
pub const DEFAULT_KEEP: u64 = 2 << 30;
/// The limits Settings offers: none kept, then 1, 2, 5 and 10 GB.
pub const KEEP_CHOICES: [u64; 5] = [0, 1 << 30, 2 << 30, 5 << 30, 10 << 30];

#[derive(Serialize, Deserialize)]
struct Limits {
    keep_bytes: u64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Entry {
    pub sha256: String,
    pub stamp: FileStamp,
    /// The patch's `.stream`, when it has one.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub stream: Option<(String, FileStamp)>,
    /// Bytes each owner has in the patch, `.stream` included.
    #[serde(default)]
    pub sizes: BTreeMap<String, u64>,
    /// Seconds since 1970 when a deploy last used it.
    pub used: u64,
}

impl Entry {
    fn bytes(&self) -> u64 {
        self.stamp.len + self.stream.as_ref().map_or(0, |(_, s)| s.len)
    }
}

#[derive(Default, Serialize, Deserialize)]
struct Index {
    entries: BTreeMap<String, Entry>,
}

pub struct PatchCache {
    dir: PathBuf,
    index: Mutex<Index>,
    /// Bytes of patches not in the game that stay.
    keep: u64,
    _lock: std::fs::File,
}

fn now() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

/// Where the cache of a game lives.
pub fn dir_of(game_root: &Path) -> PathBuf {
    game_root.join(crate::settings::DIR).join(DIR)
}

/// Bytes the cache holds, the patches in the game too.
pub fn size(game_root: &Path) -> u64 {
    let Ok(read) = std::fs::read_dir(dir_of(game_root)) else { return 0 };
    read.flatten().filter_map(|e| e.metadata().ok()).filter(|m| m.is_file()).map(|m| m.len()).sum()
}

fn keep_in(dir: &Path) -> u64 {
    std::fs::read_to_string(dir.join(SETTINGS)).ok().and_then(|t| serde_json::from_str::<Limits>(&t).ok()).map_or(DEFAULT_KEEP, |l| l.keep_bytes)
}

/// The bytes of patches not in the game the cache of this game keeps.
pub fn keep(game_root: &Path) -> u64 {
    keep_in(&dir_of(game_root))
}

/// Sets the limit, one of `KEEP_CHOICES`, and lets go of what no longer fits at once. `in_game`: the
/// contents of the patches the last deploy put in the game. While a deploy holds the cache, the limit
/// applies when that deploy ends.
pub fn set_keep(game_root: &Path, bytes: u64, in_game: &BTreeSet<String>) -> Result<()> {
    if !KEEP_CHOICES.contains(&bytes) {
        return Err(crate::ObsidianError::DeployFailed(format!("{bytes} bytes is not a limit Settings offers")));
    }
    let dir = dir_of(game_root);
    std::fs::create_dir_all(&dir)?;
    write_atomic(&dir.join(SETTINGS), &serde_json::to_vec(&Limits { keep_bytes: bytes })?)?;
    if let Some(cache) = PatchCache::open_at(&dir, None) {
        cache.settle(in_game);
    }
    Ok(())
}

/// What the cache of a game holds, for Settings.
#[derive(Debug, Clone, Copy, PartialEq, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Usage {
    /// Bytes of the patches in the game that the cache also names, which cost nothing here.
    pub in_game: u64,
    /// Bytes of the patches kept for later deploys.
    pub kept: u64,
    /// The limit for `kept`.
    pub keep: u64,
    /// Bytes the last deploy put in the game, from the deploy record (`deploy::deployed_bytes`): they
    /// stay after a clear, when the cache no longer names them. Filled in by the caller.
    pub deployed: u64,
}

/// The bytes in the game and kept, from the index. `in_game` as for `set_keep`.
pub fn usage(game_root: &Path, in_game: &BTreeSet<String>) -> Usage {
    let dir = dir_of(game_root);
    let index: Index = std::fs::read_to_string(dir.join(INDEX)).ok().and_then(|t| serde_json::from_str(&t).ok()).unwrap_or_default();
    let mut u = Usage { keep: keep_in(&dir), ..Default::default() };
    for (name, e) in &index.entries {
        if in_game.contains(name) {
            u.in_game += e.bytes();
        } else {
            u.kept += e.bytes();
        }
    }
    u
}

/// Empties the cache. The patches in the game stay: each is the other name of a file here. The limit
/// stays too.
pub fn clear(game_root: &Path) -> Result<()> {
    let dir = dir_of(game_root);
    let Some(cache) = PatchCache::open_at(&dir, None) else {
        return if dir.exists() { Err(crate::ObsidianError::Busy) } else { Ok(()) };
    };
    cache.index.lock().unwrap().entries.clear();
    for e in std::fs::read_dir(&dir)?.flatten() {
        if e.file_name() != LOCK && e.file_name() != SETTINGS {
            let _ = std::fs::remove_file(e.path());
        }
    }
    Ok(())
}

impl PatchCache {
    /// The cache of the game, when a file there can be linked into `contents`; none when another deploy
    /// holds it or the two folders are on different drives, and the deploy then writes as before.
    pub fn open(game_root: &Path, contents: &Path) -> Option<PatchCache> {
        PatchCache::open_at(&dir_of(game_root), Some(contents))
    }

    fn open_at(dir: &Path, contents: Option<&Path>) -> Option<PatchCache> {
        std::fs::create_dir_all(dir).ok()?;
        let lock = std::fs::OpenOptions::new().create(true).write(true).truncate(false).open(dir.join(LOCK)).ok()?;
        lock.try_lock().ok()?;
        // Half-written files of a deploy cut short.
        for e in std::fs::read_dir(dir).ok()?.flatten() {
            if e.path().extension().is_some_and(|x| x == TMP) {
                let _ = std::fs::remove_file(e.path());
            }
        }
        if let Some(contents) = contents {
            let probe = dir.join(format!("link-test.{TMP}"));
            let there = contents.join(format!("obsidian-link-test.{TMP}"));
            let _ = std::fs::remove_file(&there);
            let linked = std::fs::write(&probe, b"link").is_ok() && std::fs::hard_link(&probe, &there).is_ok();
            let _ = std::fs::remove_file(&there);
            let _ = std::fs::remove_file(&probe);
            if !linked {
                return None;
            }
        }
        let index: Index = std::fs::read_to_string(dir.join(INDEX)).ok().and_then(|t| serde_json::from_str(&t).ok()).unwrap_or_default();
        // Patches of a deploy that stopped before it wrote the index: not known, so never used or let go.
        for e in std::fs::read_dir(dir).ok()?.flatten() {
            let name = e.file_name().to_string_lossy().into_owned();
            let content = name.strip_suffix(".patch").or_else(|| name.strip_suffix(".stream"));
            if content.is_some_and(|c| !index.entries.contains_key(c)) {
                let _ = std::fs::remove_file(e.path());
            }
        }
        Some(PatchCache { dir: dir.to_path_buf(), index: Mutex::new(index), keep: keep_in(dir), _lock: lock })
    }

    fn patch_file(&self, content: &str) -> PathBuf {
        self.dir.join(format!("{content}.patch"))
    }

    fn stream_file(&self, content: &str) -> PathBuf {
        self.dir.join(format!("{content}.stream"))
    }

    /// A temporary name here for the patch (or with `stream`, the `.stream`) of `content` being written.
    pub fn tmp_for(&self, content: &str, stream: bool) -> PathBuf {
        static NEXT: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let n = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        self.dir.join(format!("{content}.{}.{}-{n}.{TMP}", if stream { "stream" } else { "patch" }, std::process::id()))
    }

    fn drop_entry(&self, content: &str) {
        let _ = std::fs::remove_file(self.patch_file(content));
        let _ = std::fs::remove_file(self.stream_file(content));
        self.index.lock().unwrap().entries.remove(content);
    }

    /// The entry for `content`, with its files as they were written; an entry whose files changed since
    /// (a tool that wrote into a patch in the game writes into this file too) goes.
    pub fn get(&self, content: &str) -> Option<Entry> {
        let entry = self.index.lock().unwrap().entries.get(content).cloned()?;
        let same = |path: &Path, sha: &str, stamp: &FileStamp| stamp_of(path).as_ref() == Some(stamp) || sha256_file(path).is_ok_and(|s| s == sha);
        let whole = same(&self.patch_file(content), &entry.sha256, &entry.stamp)
            && entry.stream.as_ref().is_none_or(|(sha, stamp)| same(&self.stream_file(content), sha, stamp));
        if !whole {
            self.drop_entry(content);
            return None;
        }
        Some(entry)
    }

    /// Puts the files of `content` at `patch` and `stream`, as links.
    pub fn link(&self, content: &str, entry: &Entry, patch: &Path, stream: &Path) -> std::io::Result<()> {
        std::fs::hard_link(self.patch_file(content), patch)?;
        if entry.stream.is_some() {
            std::fs::hard_link(self.stream_file(content), stream)?;
        }
        Ok(())
    }

    /// Takes in the patch of `content` written at `patch_tmp` (and its `.stream`), from `tmp_for`.
    pub fn add(&self, content: &str, patch_tmp: &Path, sha256: String, stream: Option<(&Path, String)>, sizes: BTreeMap<String, u64>) -> Result<Entry> {
        let stream = match stream {
            Some((tmp, sha)) => {
                std::fs::rename(tmp, self.stream_file(content))?;
                Some((sha, stamp_of(&self.stream_file(content)).ok_or_else(|| std::io::Error::other("the stream went"))?))
            }
            None => {
                let _ = std::fs::remove_file(self.stream_file(content));
                None
            }
        };
        std::fs::rename(patch_tmp, self.patch_file(content))?;
        let stamp = stamp_of(&self.patch_file(content)).ok_or_else(|| std::io::Error::other("the patch went"))?;
        let entry = Entry { sha256, stamp, stream, sizes, used: now() };
        self.index.lock().unwrap().entries.insert(content.to_string(), entry.clone());
        Ok(entry)
    }

    /// Marks `in_game` as used now, takes out what no longer fits, and writes the index.
    pub fn settle(&self, in_game: &BTreeSet<String>) {
        let mut out = Vec::new();
        {
            let mut index = self.index.lock().unwrap();
            let t = now();
            for (name, e) in index.entries.iter_mut() {
                if in_game.contains(name) {
                    e.used = t;
                }
            }
            let mut rest: Vec<(&String, &Entry)> = index.entries.iter().filter(|(n, _)| !in_game.contains(*n)).collect();
            rest.sort_by(|a, b| b.1.used.cmp(&a.1.used));
            let mut kept = 0u64;
            for (name, e) in rest {
                kept += e.bytes();
                if kept > self.keep {
                    out.push(name.clone());
                }
            }
        }
        for name in out {
            self.drop_entry(&name);
        }
        self.save();
    }

    fn save(&self) {
        let index = self.index.lock().unwrap();
        if let Ok(text) = serde_json::to_vec(&*index) {
            let _ = write_atomic(&self.dir.join(INDEX), &text);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn setup() -> (tempfile::TempDir, PathBuf, PathBuf) {
        let t = tempfile::tempdir().unwrap();
        let root = t.path().join("game");
        let contents = root.join("contents");
        std::fs::create_dir_all(&contents).unwrap();
        (t, root, contents)
    }

    fn put(c: &PatchCache, content: &str, bytes: &[u8], stream: Option<&[u8]>) -> Entry {
        let tmp = c.tmp_for(content, false);
        std::fs::write(&tmp, bytes).unwrap();
        let s = stream.map(|b| {
            let t = c.tmp_for(content, true);
            std::fs::write(&t, b).unwrap();
            (t, "s".to_string())
        });
        c.add(content, &tmp, sha256_file(&tmp).unwrap(), s.as_ref().map(|(t, sha)| (t.as_path(), sha.clone())), BTreeMap::new()).unwrap()
    }

    #[test]
    fn a_patch_put_in_comes_back_as_a_link_into_the_game() {
        let (_t, root, contents) = setup();
        let c = PatchCache::open(&root, &contents).unwrap();
        let e = put(&c, "aa", b"patch", Some(b"stream"));
        let (p, s) = (contents.join("x.patch_0"), contents.join("x.patch_0.stream"));
        c.link("aa", &c.get("aa").unwrap(), &p, &s).unwrap();
        assert_eq!(std::fs::read(&p).unwrap(), b"patch");
        assert_eq!(std::fs::read(&s).unwrap(), b"stream");
        assert_eq!(stamp_of(&p), Some(e.stamp));
        // Removing the game's name leaves the cache's.
        std::fs::remove_file(&p).unwrap();
        assert!(c.get("aa").is_some());
    }

    #[test]
    fn a_patch_written_into_in_the_game_drops_out() {
        let (_t, root, contents) = setup();
        let c = PatchCache::open(&root, &contents).unwrap();
        put(&c, "aa", b"patch", None);
        let p = contents.join("x.patch_0");
        c.link("aa", &c.get("aa").unwrap(), &p, &contents.join("x.patch_0.stream")).unwrap();
        std::fs::write(&p, b"another tool wrote this").unwrap();
        assert!(c.get("aa").is_none());
        assert_eq!(std::fs::read(&p).unwrap(), b"another tool wrote this", "the game's file stays");
    }

    #[test]
    fn the_index_survives_and_the_oldest_unused_go_first() {
        let (_t, root, contents) = setup();
        {
            let c = PatchCache::open(&root, &contents).unwrap();
            put(&c, "old", b"1", None);
            put(&c, "new", b"2", None);
            c.index.lock().unwrap().entries.get_mut("old").unwrap().used = 1;
            c.settle(&BTreeSet::new());
        }
        let c = PatchCache::open(&root, &contents).unwrap();
        assert!(c.get("old").is_some() && c.get("new").is_some(), "both fit");
        c.index.lock().unwrap().entries.get_mut("old").unwrap().stamp.len = DEFAULT_KEEP;
        c.index.lock().unwrap().entries.get_mut("old").unwrap().used = 1;
        c.settle(&BTreeSet::new());
        assert!(c.index.lock().unwrap().entries.contains_key("new"));
        assert!(!c.index.lock().unwrap().entries.contains_key("old"), "over the limit, the one used longest ago goes");
    }

    #[test]
    fn the_limit_is_two_gigabytes_until_settings_sets_another_and_a_lower_one_trims_at_once() {
        let (_t, root, contents) = setup();
        assert_eq!(keep(&root), 2 << 30);
        {
            let c = PatchCache::open(&root, &contents).unwrap();
            put(&c, "old", b"1", None);
            put(&c, "new", b"22", None);
            put(&c, "game", b"333", None);
            c.index.lock().unwrap().entries.get_mut("old").unwrap().used = 1;
            c.settle(&BTreeSet::new());
        }
        let in_game: BTreeSet<String> = ["game".to_string()].into();
        assert_eq!(usage(&root, &in_game), Usage { in_game: 3, kept: 3, keep: 2 << 30, deployed: 0 });
        assert!(set_keep(&root, 3 << 30, &in_game).is_err(), "only the limits Settings offers");
        set_keep(&root, 0, &in_game).unwrap();
        assert_eq!(keep(&root), 0);
        assert_eq!(usage(&root, &in_game), Usage { in_game: 3, kept: 0, keep: 0, deployed: 0 }, "none kept, the one in the game stays");
        let c = PatchCache::open(&root, &contents).unwrap();
        assert!(c.get("game").is_some() && c.get("old").is_none() && c.get("new").is_none());
        drop(c);
        clear(&root).unwrap();
        assert_eq!(keep(&root), 0, "clearing keeps the limit");
    }

    #[test]
    fn one_deploy_at_a_time_holds_the_cache_and_clear_empties_it() {
        let (_t, root, contents) = setup();
        let c = PatchCache::open(&root, &contents).unwrap();
        assert!(PatchCache::open(&root, &contents).is_none(), "held by the first");
        assert!(clear(&root).is_err());
        put(&c, "aa", b"patch", None);
        drop(c);
        assert!(size(&root) > 0);
        clear(&root).unwrap();
        let c = PatchCache::open(&root, &contents).unwrap();
        assert!(c.get("aa").is_none());
        assert!(!c.patch_file("aa").exists());
    }
}
