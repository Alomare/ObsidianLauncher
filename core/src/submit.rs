//! Store submissions. A player submits a repository by giving it the `TOPIC` topic (`send`), after
//! the checks here pass. The Store index finds repositories with the topic, checks them again
//! (`tools/validate.py` there, since the topic can be added from anywhere; keep the two in step) and
//! lists them in `pending.json`. Admins (`admins` in the index's mods.json, with write access to the
//! index repository) approve or block each one, which adds it to `approved.json` or `blocked.json`.
//!
//! A submission must be a public repository the player may push to, with a newest stable release
//! holding one mod ZIP whose manifest Obsidian accepts, a declared scope, and readable text: a name, a
//! summary and a README written in words, not keyboard mashing or placeholders.

use std::path::Path;

use serde::Serialize;
use serde_json::{Value, json};

use crate::github::{self, Client, INDEX_REPO};
use crate::manifest::Scope;
use crate::updates::{GitHub, github_repo, stage_latest};
use crate::{ObsidianError, Result};

/// One thing that keeps the repository out, by code for the window's catalog
/// (`app.submit.problem.<code>`), with the detail when there is one.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Problem {
    pub code: &'static str,
    pub detail: String,
}

fn problem(code: &'static str, detail: impl Into<String>) -> Problem {
    Problem { code, detail: detail.into() }
}

/// What the Store would show, for the player to look over before sending.
#[derive(Debug, Clone, Default, PartialEq, Serialize)]
pub struct Preview {
    pub id: String,
    pub name: String,
    pub summary: String,
    pub version: String,
    pub scope: String,
    pub authors: Vec<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize)]
pub struct Checked {
    pub repo: String,
    pub problems: Vec<Problem>,
    pub preview: Option<Preview>,
}

/// Placeholders and keyboard rows that are never a real name, summary or README.
const JUNK: &[&str] = &["lorem ipsum", "asdf", "qwerty", "zxcv", "hjkl", "test test", "todo", "tbd", "placeholder", "description here", "your description", "mod name", "my mod", "example mod", "untitled"];

/// Why `text` isn't readable as a `kind` ("name", "summary", "readme"), or None when it is.
/// The same rules as `text_problem` in the Store index's tools/validate.py.
pub fn text_problem(text: &str, kind: &str) -> Option<&'static str> {
    let text = text.trim();
    let n = text.chars().count();
    let (min, max) = match kind {
        "name" => (3, 40),
        "summary" => (20, 500),
        _ => (150, usize::MAX),
    };
    if n < min {
        return Some("short");
    }
    if n > max {
        return Some("long");
    }
    let lower = text.to_lowercase();
    let squashed: String = lower.chars().filter(|c| c.is_alphanumeric() || *c == ' ').collect();
    if JUNK.iter().any(|j| squashed.trim() == *j || (kind != "name" && squashed.contains(j))) || squashed.trim() == "test" || squashed.trim() == "mod" {
        return Some("placeholder");
    }
    let visible: Vec<char> = text.chars().filter(|c| !c.is_whitespace()).collect();
    let letters = visible.iter().filter(|c| c.is_alphabetic()).count();
    if letters * 2 < visible.len() {
        return Some("symbols");
    }
    let mut run = 1;
    let mut last = None;
    for c in lower.chars() {
        run = if Some(c) == last { run + 1 } else { 1 };
        last = Some(c);
        if run >= 5 {
            return Some("repeated");
        }
    }
    let words: Vec<&str> = text.split_whitespace().collect();
    let ascii: Vec<char> = lower.chars().filter(|c| c.is_ascii_alphabetic()).collect();
    // Scripts written without spaces (Chinese, Japanese) have no words to count.
    let latin = ascii.len() * 2 >= letters;
    if kind != "name" && latin {
        let need = if kind == "summary" { 4 } else { 30 };
        if words.len() < need {
            return Some("words");
        }
    }
    if words.iter().any(|w| w.chars().count() > 30 && !w.contains("://") && !w.contains('/') && !w.contains('`')) {
        return Some("gibberish");
    }
    // Latin script only: a fair share of vowels, as in any language written with it.
    if ascii.len() >= 10 && latin {
        let vowels = ascii.iter().filter(|c| "aeiouy".contains(**c)).count() as f64 / ascii.len() as f64;
        if !(0.2..=0.7).contains(&vowels) {
            return Some("gibberish");
        }
    }
    let upper = text.chars().filter(|c| c.is_uppercase()).count();
    if kind != "name" && letters >= 12 && upper * 10 >= letters * 8 {
        return Some("shouting");
    }
    None
}

/// README text without the Markdown that isn't words: code blocks, pictures, links' addresses, tags.
fn readme_words(md: &str) -> String {
    let mut out = String::new();
    let mut fence = false;
    for line in md.lines() {
        if line.trim_start().starts_with("```") {
            fence = !fence;
            continue;
        }
        if fence {
            continue;
        }
        let mut l = String::new();
        let mut chars = line.chars().peekable();
        let mut depth = 0;
        while let Some(c) = chars.next() {
            match c {
                '<' => depth += 1,
                '>' if depth > 0 => depth -= 1,
                ']' if chars.peek() == Some(&'(') => {
                    // Skip the address of a link or picture.
                    for d in chars.by_ref() {
                        if d == ')' {
                            break;
                        }
                    }
                }
                _ if depth == 0 && !"#*_`|![".contains(c) => l.push(c),
                _ => {}
            }
        }
        out.push_str(l.trim());
        out.push('\n');
    }
    out
}

fn en(map: &std::collections::BTreeMap<String, String>) -> String {
    map.get("en").or_else(|| map.values().next()).cloned().unwrap_or_default()
}

/// Runs every check on `repo` as the signed-in player. `review`: an admin checks someone else's
/// submission, so whether the player may push to it doesn't count.
pub fn check(data: &Path, c: &Client, releases: &GitHub, repo: &str, review: bool) -> Result<Checked> {
    if !c.signed_in() {
        return Err(ObsidianError::GitHubSignIn);
    }
    let mut out = Checked::default();
    let Some(name) = github::repo_name(repo) else {
        out.problems.push(problem("repoName", repo.trim()));
        return Ok(out);
    };
    out.repo = name.clone();
    let Some(info) = github::repo(c, &name)? else {
        out.problems.push(problem("repoMissing", &name));
        return Ok(out);
    };
    out.repo = info.full_name.clone();
    if info.private {
        out.problems.push(problem("repoPrivate", ""));
    }
    if info.fork {
        out.problems.push(problem("repoFork", ""));
    }
    if info.archived {
        out.problems.push(problem("repoArchived", ""));
    }
    if !info.push && !review {
        out.problems.push(problem("notAuthor", &info.owner));
    }
    let store = crate::store::fetch(data)?;
    let lower = out.repo.to_lowercase();
    if store.mods.iter().any(|m| m.repo.to_lowercase() == lower) {
        out.problems.push(problem("listed", ""));
        return Ok(out);
    }
    let Some(r) = github_repo(&format!("https://github.com/{}", out.repo)) else {
        out.problems.push(problem("repoName", &out.repo));
        return Ok(out);
    };
    let (staged, version) = match stage_latest(releases, &r) {
        Ok(s) => s,
        Err(ObsidianError::NoRelease(_)) => {
            out.problems.push(problem("noRelease", ""));
            return Ok(out);
        }
        Err(ObsidianError::NoUpdateAsset(_)) => {
            out.problems.push(problem("noZip", ""));
            return Ok(out);
        }
        Err(ObsidianError::BadManifest { field, reason }) => {
            out.problems.push(problem("badManifest", format!("{field}: {reason}")));
            return Ok(out);
        }
        Err(e) => return Err(e),
    };
    let m = &staged.manifest;
    if m.version != version {
        out.problems.push(problem("versionMismatch", format!("{} / {}", m.version, version)));
    }
    if !m.version.pre.is_empty() {
        out.problems.push(problem("prerelease", m.version.to_string()));
    }
    if m.scope == Scope::Unspecified {
        out.problems.push(problem("noScope", ""));
    }
    if store.mods.iter().any(|x| x.id == m.id) {
        out.problems.push(problem("idTaken", &m.id));
    }
    if m.id.starts_with("obsidian.") && !info.owner.eq_ignore_ascii_case("Alomare") {
        out.problems.push(problem("idReserved", &m.id));
    }
    for need in &m.requires {
        if !store.mods.iter().any(|x| &x.id == need) {
            out.problems.push(problem("requiresMissing", need));
        }
    }
    let display = en(&m.name);
    let summary = m.description.as_ref().map(en).unwrap_or_default();
    if let Some(why) = text_problem(&display, "name") {
        out.problems.push(problem("nameText", why));
    }
    if let Some(why) = text_problem(&summary, "summary") {
        out.problems.push(problem("summaryText", why));
    }
    let readme = c.call_raw(&format!("/repos/{}/readme", out.repo))?;
    match readme {
        None => out.problems.push(problem("readmeMissing", "")),
        Some(text) => {
            if let Some(why) = text_problem(&readme_words(&text), "readme") {
                out.problems.push(problem("readmeText", why));
            }
        }
    }
    let scope = serde_json::to_value(m.scope).ok().and_then(|v| v.as_str().map(str::to_string)).unwrap_or_default();
    out.preview = Some(Preview { id: m.id.clone(), name: display, summary, version: m.version.to_string(), scope, authors: m.authors.clone() });
    Ok(out)
}

/// The GitHub topic that submits a repository (`TOPIC` in the index's tools/build.py).
pub const TOPIC: &str = "obsidian-hd1-mod";
/// GitHub allows this many topics on a repository.
const MAX_TOPICS: usize = 20;

/// Submits `repo`: adds `TOPIC` to the topics it has. Returns the address of the repository.
pub fn send(c: &Client, repo: &str) -> Result<String> {
    let r = github::repo_name(repo).ok_or_else(|| ObsidianError::GitHub(repo.to_string()))?;
    let mut names: Vec<String> =
        c.get(&format!("/repos/{r}/topics"))?["names"].as_array().into_iter().flatten().filter_map(|v| v.as_str().map(str::to_string)).collect();
    if !names.iter().any(|n| n == TOPIC) {
        if names.len() >= MAX_TOPICS {
            return Err(ObsidianError::GitHub(format!("{r} has {MAX_TOPICS} topics, the most GitHub allows: remove one first")));
        }
        names.push(TOPIC.to_string());
        c.call("PUT", &format!("/repos/{r}/topics"), Some(&json!({ "names": names })))?.ok()?;
    }
    Ok(format!("https://github.com/{r}"))
}

// ---- Review ----

/// A file of the index repository as it is on main: the parsed JSON and the blob sha to write it back.
fn index_file(c: &Client, file: &str) -> Result<(Value, String)> {
    let v = c.get(&format!("/repos/{INDEX_REPO}/contents/{file}?ref=main"))?;
    let text = github::decode_b64(v["content"].as_str().unwrap_or_default())?;
    Ok((serde_json::from_str(&text)?, v["sha"].as_str().unwrap_or_default().to_string()))
}

/// Whether `login` reviews submissions: listed in `admins` of the index's mods.json, and allowed to
/// write to the index repository (GitHub refuses the approval otherwise).
pub fn is_admin(c: &Client, login: &str) -> Result<bool> {
    if !c.signed_in() || login.is_empty() {
        return Ok(false);
    }
    let (mods, _) = index_file(c, "mods.json")?;
    let listed = mods["admins"].as_array().into_iter().flatten().any(|a| a.as_str().is_some_and(|a| a.eq_ignore_ascii_case(login)));
    Ok(listed && github::repo(c, INDEX_REPO)?.is_some_and(|r| r.push))
}

/// A submission waiting for review.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Pending {
    pub id: u64,
    pub repo: String,
    pub owner: String,
    pub description: String,
    /// The last push, as GitHub dates it.
    pub updated: String,
}

fn ids(list: &Value) -> Vec<u64> {
    list.as_array().into_iter().flatten().filter_map(|e| e["id"].as_u64()).collect()
}

/// The repositories with `TOPIC` that are neither approved, blocked nor in the Kit, newest push first.
pub fn pending(c: &Client) -> Result<Vec<Pending>> {
    let (approved, _) = index_file(c, "approved.json")?;
    let (blocked, _) = index_file(c, "blocked.json")?;
    let (mods, _) = index_file(c, "mods.json")?;
    let kit: Vec<String> = mods["kit"].as_array().into_iter().flatten().filter_map(|r| r.as_str().map(str::to_lowercase)).collect();
    let done: Vec<u64> = ids(&approved).into_iter().chain(ids(&blocked)).collect();
    let found = c.get(&format!("/search/repositories?q=topic:{TOPIC}+archived:false&sort=updated&per_page=100"))?;
    Ok(found["items"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|r| !r["private"].as_bool().unwrap_or(false))
        .filter_map(|r| {
            let id = r["id"].as_u64()?;
            let repo = r["full_name"].as_str()?.to_string();
            (!done.contains(&id) && !kit.contains(&repo.to_lowercase())).then(|| Pending {
                id,
                owner: r["owner"]["login"].as_str().unwrap_or_default().to_string(),
                description: r["description"].as_str().unwrap_or_default().to_string(),
                updated: r["pushed_at"].as_str().unwrap_or_default().to_string(),
                repo,
            })
        })
        .collect())
}

/// `list` (approved.json or blocked.json) with the repository added, one entry a line as the index
/// keeps them. None when the id is there already.
pub fn add_entry(list: &Value, id: u64, repo: &str) -> Option<String> {
    let mut items: Vec<Value> = list.as_array().cloned().unwrap_or_default();
    if items.iter().any(|e| e["id"].as_u64() == Some(id)) {
        return None;
    }
    items.push(json!({ "id": id, "repo": repo }));
    let lines: Vec<String> = items.iter().map(|e| format!(" {}", serde_json::to_string(e).unwrap_or_default())).collect();
    Some(if lines.is_empty() { "[]\n".to_string() } else { format!("[\n{}\n]\n", lines.join(",\n")) })
}

/// Approves (`approve`) or blocks a submission: adds it to approved.json or blocked.json on main,
/// which starts a build of the index. Tries again once when another change landed in between.
pub fn decide(c: &Client, id: u64, repo: &str, approve: bool) -> Result<()> {
    let file = if approve { "approved.json" } else { "blocked.json" };
    let verb = if approve { "Approve" } else { "Block" };
    for attempt in 0..2 {
        let (list, sha) = index_file(c, file)?;
        let Some(text) = add_entry(&list, id, repo) else { return Ok(()) };
        let body = json!({ "message": format!("{verb} {repo}"), "content": github::encode_b64(text.as_bytes()), "sha": sha, "branch": "main" });
        let a = c.call("PUT", &format!("/repos/{INDEX_REPO}/contents/{file}"), Some(&body))?;
        if a.status == 409 && attempt == 0 {
            continue;
        }
        a.ok()?;
        return Ok(());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_decision_adds_one_line_and_never_twice() {
        let list = json!([{ "id": 1, "repo": "a/b" }]);
        assert_eq!(add_entry(&list, 2, "c/d").unwrap(), "[\n {\"id\":1,\"repo\":\"a/b\"},\n {\"id\":2,\"repo\":\"c/d\"}\n]\n");
        assert_eq!(add_entry(&list, 1, "a/renamed"), None);
        assert_eq!(add_entry(&json!([]), 5, "e/f").unwrap(), "[\n {\"id\":5,\"repo\":\"e/f\"}\n]\n");
        let parsed: Value = serde_json::from_str(&add_entry(&list, 2, "c/d").unwrap()).unwrap();
        assert_eq!(ids(&parsed), vec![1, 2]);
    }

    #[test]
    fn real_text_passes() {
        assert_eq!(text_problem("Better HUD", "name"), None);
        assert_eq!(text_problem("Photo Mode", "name"), None);
        assert_eq!(text_problem("Shows ammo, grenades and stratagem cooldowns in a cleaner layout.", "summary"), None);
        assert_eq!(text_problem("Mostra munição e granadas num layout mais limpo para o jogador.", "summary"), None);
        assert_eq!(text_problem("在游戏中显示弹药和手雷，界面更清晰，适合所有玩家使用的模组", "summary"), None, "no vowel rule outside Latin script");
        let readme = "This mod replaces the heads-up display of the game with a cleaner one. ".repeat(4);
        assert_eq!(text_problem(&readme, "readme"), None);
    }

    #[test]
    fn gibberish_and_placeholders_fail() {
        assert_eq!(text_problem("ab", "name"), Some("short"));
        assert_eq!(text_problem("asdf", "name"), Some("placeholder"));
        assert_eq!(text_problem("Test", "name"), Some("placeholder"));
        assert_eq!(text_problem("My Mod", "name"), Some("placeholder"));
        assert_eq!(text_problem("Lorem ipsum dolor sit amet consectetur", "summary"), Some("placeholder"));
        assert_eq!(text_problem("sdfkjh qwrtpl zxcvbn mnbvcx lkjhg", "summary"), Some("placeholder"));
        assert_eq!(text_problem("sdfkjh wrtpl bvcxzm nbvcx lkjhgf", "summary"), Some("gibberish"));
        assert_eq!(text_problem("this mod is goooooood for you all", "summary"), Some("repeated"));
        assert_eq!(text_problem("!!! ### $$$ %%% ^^^ &&& ***", "summary"), Some("symbols"));
        assert_eq!(text_problem("THIS MOD IS THE BEST MOD EVER MADE", "summary"), Some("shouting"));
        assert_eq!(text_problem("Wonderful, essential modification", "summary"), Some("words"));
        assert_eq!(text_problem("A mod abcdefghijklmnopqrstuvwxyzabcdefghij that does things", "summary"), Some("gibberish"));
        assert_eq!(text_problem("Short readme.", "readme"), Some("short"));
    }

    #[test]
    fn readme_words_drop_markdown_that_is_not_text() {
        let md = "# Title\n\n![shot](img/a.png)\n\nSee [the wiki](https://x.y/z) for <b>more</b>.\n\n```lua\nlocal x = 1\n```\n";
        let w = readme_words(md);
        assert!(w.contains("Title") && w.contains("See the wiki for more."));
        assert!(!w.contains("https") && !w.contains("local x") && !w.contains("img/a.png"));
    }
}
