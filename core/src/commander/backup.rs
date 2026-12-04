//! War backups in the player's sync gist on GitHub: one file per war hosted here
//! (`commander-war-<id>.json`), in the format Commander exports and imports (the war, the feed and
//! the history). The invite code stays out: a secret gist is only unlisted.
//!
//! A backup goes up when the war changed since the last one (`backup.json` in `<data>/commander`
//! keeps a hash of each war as uploaded). Restoring hands the file to Commander's import, which
//! makes a new war from it.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use serde::Serialize;
use serde_json::{Value, json};

use super::{dir, server::server_data};
use crate::github::{self, Client};
use crate::{ObsidianError, Result};

const PREFIX: &str = "commander-war-";
const HASHES: &str = "backup.json";

/// A war backed up in the gist.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Backup {
    pub id: String,
    pub name: String,
    /// When it went up (RFC 3339).
    pub backed_up: String,
    /// Hours of war time played.
    pub war_time: f64,
    pub season: i64,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupRun {
    /// Wars uploaded this time (the others had not changed).
    pub uploaded: Vec<String>,
    pub url: Option<String>,
    pub at: Option<String>,
}

fn file_name(id: &str) -> String {
    format!("{PREFIX}{id}.json")
}

/// The lines of a `.jsonl` file that read as JSON. A line still being written is left out.
fn lines(path: &Path) -> Vec<Value> {
    std::fs::read_to_string(path).unwrap_or_default().lines().filter_map(|l| serde_json::from_str(l).ok()).collect()
}

/// Stable across runs and builds, unlike the standard hasher.
fn fnv(bytes: &[u8]) -> String {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    for b in bytes {
        h ^= u64::from(*b);
        h = h.wrapping_mul(0x0100_0000_01b3);
    }
    format!("{h:016x}")
}

/// One war hosted here as Commander exports it, with its id and the hash of what it holds.
struct Local {
    id: String,
    doc: Value,
    hash: String,
}

fn wars_dir(data: &Path) -> PathBuf {
    server_data(data).join("wars")
}

fn local_wars(data: &Path) -> Vec<Local> {
    let Ok(rd) = std::fs::read_dir(wars_dir(data)) else { return Vec::new() };
    let mut out = Vec::new();
    for e in rd.flatten() {
        let p = e.path();
        let Some(id) = p.file_name().and_then(|n| n.to_str()).map(str::to_string) else { continue };
        let Ok(text) = std::fs::read(p.join("war.json")) else { continue };
        let Ok(war) = serde_json::from_slice::<Value>(&text) else { continue };
        let doc = json!({ "commander_export": 1, "war": war, "feed": lines(&p.join("feed.jsonl")), "history": lines(&p.join("history.jsonl")) });
        let hash = fnv(doc.to_string().as_bytes());
        out.push(Local { id, doc, hash });
    }
    out.sort_by(|a, b| a.id.cmp(&b.id));
    out
}

fn hashes_path(data: &Path) -> PathBuf {
    dir(data).join(HASHES)
}

fn load_hashes(data: &Path) -> BTreeMap<String, String> {
    crate::paths::json_file::load(&hashes_path(data)).unwrap_or_default()
}

fn now() -> String {
    chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true)
}

fn gist_url(id: &str) -> String {
    format!("https://gist.github.com/{id}")
}

/// Whether a war hosted here changed since its last backup (or was never backed up).
pub fn pending(data: &Path) -> bool {
    let done = load_hashes(data);
    local_wars(data).iter().any(|w| done.get(&w.id) != Some(&w.hash))
}

/// Uploads the wars hosted here that changed since the last backup, or all of them with `force`.
/// Makes the sync gist the first time.
pub fn back_up(data: &Path, c: &Client, force: bool) -> Result<BackupRun> {
    let mut done = load_hashes(data);
    let at = now();
    let mut files = BTreeMap::new();
    let mut uploaded = Vec::new();
    let mut hashes = Vec::new();
    for mut w in local_wars(data) {
        if !force && done.get(&w.id) == Some(&w.hash) {
            continue;
        }
        w.doc["backed_up"] = json!(at);
        files.insert(file_name(&w.id), serde_json::to_string(&w.doc)? + "\n");
        uploaded.push(w.id.clone());
        hashes.push((w.id, w.hash));
    }
    if files.is_empty() {
        let url = github::saved(data).and_then(|s| s.sync_gist).map(|id| gist_url(&id));
        return Ok(BackupRun { uploaded, url, at: None });
    }
    let id = match github::find_sync_gist(data, c)? {
        Some(id) => {
            github::update_gist(c, &id, &files)?;
            id
        }
        None => {
            let (id, _) = github::create_gist(c, github::SYNC_GIST, false, &files)?;
            github::remember_sync_gist(data, &id)?;
            id
        }
    };
    for (war, hash) in hashes {
        done.insert(war, hash);
    }
    std::fs::create_dir_all(dir(data))?;
    crate::paths::write_atomic(&hashes_path(data), &serde_json::to_vec_pretty(&done)?)?;
    Ok(BackupRun { uploaded, url: Some(gist_url(&id)), at: Some(at) })
}

fn summary(id: &str, text: &str) -> Option<Backup> {
    let v: Value = serde_json::from_str(text).ok()?;
    let war = v.get("war")?;
    Some(Backup {
        id: id.to_string(),
        name: war["name"].as_str().unwrap_or(id).to_string(),
        backed_up: v["backed_up"].as_str().unwrap_or_default().to_string(),
        war_time: war["war_time"].as_f64().unwrap_or(0.0),
        season: war["season"].as_i64().unwrap_or(0),
    })
}

fn gist_files(data: &Path, c: &Client) -> Result<Option<(String, BTreeMap<String, String>)>> {
    let Some(id) = github::find_sync_gist(data, c)? else { return Ok(None) };
    Ok(github::read_gist(c, &id)?.map(|(files, _)| (id, files)))
}

/// The wars backed up in the gist, newest backup first.
pub fn list(data: &Path, c: &Client) -> Result<Vec<Backup>> {
    let Some((_, files)) = gist_files(data, c)? else { return Ok(Vec::new()) };
    let mut out: Vec<Backup> = files
        .iter()
        .filter_map(|(name, text)| name.strip_prefix(PREFIX)?.strip_suffix(".json").and_then(|id| summary(id, text)))
        .collect();
    out.sort_by(|a, b| b.backed_up.cmp(&a.backed_up).then_with(|| a.name.cmp(&b.name)));
    Ok(out)
}

/// The backup of war `id`, as Commander's import takes it.
pub fn read(data: &Path, c: &Client, id: &str) -> Result<String> {
    let (_, files) = gist_files(data, c)?.ok_or_else(|| ObsidianError::GitHub("no backups yet".into()))?;
    files.get(&file_name(id)).cloned().ok_or_else(|| ObsidianError::GitHub(format!("no backup of war {id}")))
}

/// Takes the backup of war `id` out of the gist. The war, if hosted here, goes up again when it
/// next changes.
pub fn remove(data: &Path, c: &Client, id: &str) -> Result<Vec<Backup>> {
    if let Some(gist) = github::find_sync_gist(data, c)? {
        github::delete_gist_files(c, &gist, &[file_name(id)])?;
    }
    let mut done = load_hashes(data);
    if done.remove(id).is_some() {
        crate::paths::write_atomic(&hashes_path(data), &serde_json::to_vec_pretty(&done)?)?;
    }
    list(data, c)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::put;
    use std::io::{BufRead, BufReader, Read, Write};
    use std::net::TcpListener;
    use std::sync::{Arc, Mutex};

    /// A GitHub that knows `/user`, `/gists` (list, create) and `/gists/<id>` (read, change).
    fn fake_github() -> (String, Arc<Mutex<BTreeMap<String, Value>>>) {
        let gists: Arc<Mutex<BTreeMap<String, Value>>> = Arc::default();
        let l = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://{}", l.local_addr().unwrap());
        let g = gists.clone();
        std::thread::spawn(move || {
            for s in l.incoming().flatten() {
                let mut r = BufReader::new(s.try_clone().unwrap());
                let mut first = String::new();
                if r.read_line(&mut first).is_err() {
                    continue;
                }
                let mut len = 0;
                loop {
                    let mut h = String::new();
                    r.read_line(&mut h).unwrap();
                    if h.trim().is_empty() {
                        break;
                    }
                    if let Some(v) = h.to_ascii_lowercase().strip_prefix("content-length:") {
                        len = v.trim().parse().unwrap();
                    }
                }
                let mut body = vec![0; len];
                r.read_exact(&mut body).unwrap();
                let body: Value = serde_json::from_slice(&body).unwrap_or(Value::Null);
                let mut parts = first.split_whitespace();
                let (method, path) = (parts.next().unwrap().to_string(), parts.next().unwrap().to_string());
                let path = path.split('?').next().unwrap().to_string();
                let mut gists = g.lock().unwrap();
                let (status, out) = match (method.as_str(), path.as_str()) {
                    ("GET", "/gists") => (200, Value::Array(gists.iter().map(|(id, v)| json!({ "id": id, "description": v["description"] })).collect())),
                    ("POST", "/gists") => {
                        let id = format!("g{}", gists.len() + 1);
                        let files: serde_json::Map<String, Value> = body["files"].as_object().unwrap().iter().map(|(k, v)| (k.clone(), json!({ "content": v["content"] }))).collect();
                        gists.insert(id.clone(), json!({ "id": id, "description": body["description"], "files": files, "updated_at": "now" }));
                        (201, json!({ "id": id, "html_url": format!("https://gist.github.com/{id}") }))
                    }
                    (m, p) if p.starts_with("/gists/") => {
                        let id = &p["/gists/".len()..];
                        match (m, gists.get_mut(id)) {
                            ("GET", Some(v)) => (200, v.clone()),
                            ("PATCH", Some(v)) => {
                                for (k, f) in body["files"].as_object().unwrap() {
                                    if f.is_null() {
                                        v["files"].as_object_mut().unwrap().remove(k);
                                    } else {
                                        v["files"][k] = json!({ "content": f["content"] });
                                    }
                                }
                                (200, v.clone())
                            }
                            _ => (404, json!({ "message": "Not Found" })),
                        }
                    }
                    _ => (404, json!({ "message": "Not Found" })),
                };
                let text = out.to_string();
                let mut s = s;
                let _ = write!(s, "HTTP/1.1 {status} X\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{text}", text.len());
            }
        });
        (base, gists)
    }

    fn signed_in(data: &Path) {
        put(data, "github.json", br#"{"token":"t","login":"me","avatar":null,"scopes":["gist"],"sync_gist":null}"#);
    }

    fn war(data: &Path, id: &str, name: &str, feed: &str) {
        let d = format!("commander/server/wars/{id}");
        put(data, &format!("{d}/war.json"), format!(r#"{{"id":"{id}","name":"{name}","war_time":12.5,"season":3}}"#).as_bytes());
        put(data, &format!("{d}/feed.jsonl"), feed.as_bytes());
        put(data, &format!("{d}/invite.txt"), b"SECRETCODE");
    }

    #[test]
    fn wars_go_up_when_changed_list_read_and_remove() {
        let t = tempfile::tempdir().unwrap();
        let data = t.path();
        signed_in(data);
        let (base, gists) = fake_github();
        let c = Client::at(&base, &base, Some("t".into()));
        // A feed line still being written is left out.
        war(data, "aaa", "First", "{\"id\":1}\n{\"id\":2");
        war(data, "bbb", "Second", "");
        assert!(pending(data));

        let run = back_up(data, &c, false).unwrap();
        assert_eq!(run.uploaded, vec!["aaa".to_string(), "bbb".to_string()]);
        assert!(!pending(data));
        let gist = gists.lock().unwrap().values().next().unwrap().clone();
        assert_eq!(gist["description"], github::SYNC_GIST);
        let text = gist["files"]["commander-war-aaa.json"]["content"].as_str().unwrap().to_string();
        assert!(!text.contains("SECRETCODE"), "the invite code stays here");
        let doc: Value = serde_json::from_str(&text).unwrap();
        assert_eq!(doc["feed"], json!([{ "id": 1 }]));
        assert_eq!(doc["commander_export"], 1);

        // Nothing changed: nothing goes up. One war changes: only that one.
        assert!(back_up(data, &c, false).unwrap().uploaded.is_empty());
        war(data, "bbb", "Second", "{\"id\":1}\n");
        assert_eq!(back_up(data, &c, false).unwrap().uploaded, vec!["bbb".to_string()]);
        assert_eq!(back_up(data, &c, true).unwrap().uploaded.len(), 2);

        let l = list(data, &c).unwrap();
        assert_eq!(l.len(), 2);
        let first = l.iter().find(|b| b.id == "aaa").unwrap();
        assert_eq!((first.name.as_str(), first.war_time, first.season), ("First", 12.5, 3));
        assert!(read(data, &c, "aaa").unwrap().contains("\"First\""));

        let l = remove(data, &c, "aaa").unwrap();
        assert_eq!(l.iter().map(|b| b.id.as_str()).collect::<Vec<_>>(), vec!["bbb"]);
        assert!(pending(data), "a war removed from the gist goes up again");
    }

    #[test]
    fn no_wars_no_gist() {
        let t = tempfile::tempdir().unwrap();
        signed_in(t.path());
        let c = Client::at("http://127.0.0.1:9", "http://127.0.0.1:9", Some("t".into()));
        assert_eq!(back_up(t.path(), &c, false).unwrap(), BackupRun::default());
        assert!(!pending(t.path()));
    }
}
