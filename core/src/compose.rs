//! Turning the enabled mods of a profile into one resource set per game bundle.

use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::library::{Library, Profile};
use crate::lua::{check_bytecode, wrap_resource};
use crate::luajit::compile;
use crate::hash::hash_name;
use crate::manifest::{Manifest, Payload, Scope, load_manifest};
use crate::options::{effective_values, when_matches};
use crate::{ObsidianError, Result};

#[derive(Debug, Clone, PartialEq)]
pub struct Planned {
    pub type_hash: u64,
    pub name_hash: u64,
    pub flags: u32,
    /// Empty in a composition from `plan`, which keeps only the digest.
    pub data: Vec<u8>,
    /// SHA-256 of the data the game gets.
    pub digest: [u8; 32],
    pub owner: String,
    /// A resource with language variants or streamed data, one piece per language; `data` is then
    /// empty. Without pieces the resource is `data` alone, for every language, with nothing streamed.
    pub pieces: Vec<Piece>,
    /// A bank rebuilt from the game at deploy; `data` and `pieces` are then empty until `rebuilt`.
    pub recipe: Option<Recipe>,
    /// Where the data comes from, for a resource whose data is read only when its patch is written
    /// (`loaded`); `data` and `pieces` are empty until then.
    pub load: Option<Load>,
}

/// The files of one resource of a mod, read when the patch that holds it is written.
#[derive(Debug, Clone, PartialEq)]
pub struct Load(std::sync::Arc<(PathBuf, String, Payload)>);

/// One clip a mod puts in a bank.
#[derive(Debug, Clone, PartialEq)]
pub struct ClipFile {
    pub owner: String,
    pub data: PathBuf,
    pub stream: Option<PathBuf>,
    pub digest: [u8; 32],
}

/// What goes on top of a bank: the clips of the mods that change it, by (language, clip).
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Recipe {
    pub clips: BTreeMap<(u32, u64), ClipFile>,
    /// A whole-bank mod below the clips. Without one, they go on the game's bank.
    base: Option<Base>,
    /// (loser, winner) for each clip two mods give different bytes.
    lost: Vec<(String, String)>,
    /// The first bundle that holds the bank, which reports its conflicts and has its digest.
    first: String,
    /// Set on the resources the clips of every recipe make together (overlay.rs): the master, and
    /// Obsidian's bank of new clips beside each bank they replace. `clips` and `base` are then empty.
    overlay: Option<Part>,
}

/// One of the resources of the overlay: the master, or the bank of new clips for one source.
#[derive(Debug, Clone, PartialEq)]
enum Part {
    Master(std::sync::Arc<Overlay>),
    Bank(std::sync::Arc<Overlay>, usize),
}

/// The clips of every recipe, deployed as an overlay (overlay.rs): the master in the bundle that holds
/// it, and for each bank the clips replace, a bank of the new clips in every bundle that holds that bank.
#[derive(Debug, Clone, PartialEq)]
struct Overlay {
    /// The bundle with the game's master, and the master's name.
    bundle: String,
    master: u64,
    /// A whole master of a mod, which the new ids go into in place of the game's. Empty in a plan.
    master_base: Option<Vec<u8>>,
    /// The new clip for each replaced clip, by language: the later mod's when two give one.
    clips: BTreeMap<u64, BTreeMap<u32, ClipFile>>,
    /// The banks the clips are in, which give the clips in the languages no mod changes. A whole bank
    /// of a mod below the clips comes first.
    sources: Vec<Source>,
    /// What `overlay_made` gave, kept for the other parts of the same deploy.
    made: Made,
}

/// What an overlay makes, kept between its parts: making one part makes them all, which takes about a
/// second with a soundtrack mod, and a deploy asks once for the master and once for each bundle that
/// holds a source bank. A bank goes out of the cache with the last bundle that asks for it.
#[derive(Default)]
struct Made(std::sync::Mutex<Option<MadeParts>>);

struct MadeParts {
    contents: PathBuf,
    master: Option<(Vec<u8>, u32)>,
    /// Each source's bank, and how many more bundles ask for it.
    banks: Vec<(Vec<Piece>, usize)>,
}

impl Made {
    fn parts<T>(&self, contents: &Path, o: &Overlay, mut take: impl FnMut(&mut MadeParts) -> Option<T>) -> Result<T> {
        let mut held = self.0.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(parts) = held.as_mut().filter(|p| p.contents == contents) {
            if let Some(found) = take(parts) {
                return Ok(found);
            }
            // asked again after the last use: made again below, as without the cache
            let (master, flags, banks) = overlay_made(contents, o)?;
            let mut parts = MadeParts { contents: contents.to_path_buf(), master: Some((master, flags)), banks: banks.into_iter().map(|b| (b, usize::MAX)).collect() };
            return take(&mut parts).ok_or_else(|| ObsidianError::BadBank("an overlay part is missing".into()));
        }
        let (master, flags, banks) = overlay_made(contents, o)?;
        let banks = banks.into_iter().zip(&o.sources).map(|(b, s)| (b, s.bundles.len())).collect();
        let mut parts = MadeParts { contents: contents.to_path_buf(), master: Some((master, flags)), banks };
        let found = take(&mut parts).ok_or_else(|| ObsidianError::BadBank("an overlay part is missing".into()))?;
        *held = Some(parts);
        Ok(found)
    }

    fn master(&self, contents: &Path, o: &Overlay) -> Result<(Vec<u8>, u32)> {
        self.parts(contents, o, |p| p.master.take())
    }

    fn bank(&self, contents: &Path, o: &Overlay, i: usize) -> Result<Vec<Piece>> {
        self.parts(contents, o, |p| {
            let (pieces, left) = p.banks.get_mut(i)?;
            match *left {
                0 => None,
                1 => {
                    *left = 0;
                    Some(std::mem::take(pieces))
                }
                _ => {
                    *left -= 1;
                    Some(pieces.clone())
                }
            }
        })
    }
}

impl Clone for Made {
    fn clone(&self) -> Made {
        Made::default()
    }
}

impl PartialEq for Made {
    fn eq(&self, _: &Made) -> bool {
        true
    }
}

impl std::fmt::Debug for Made {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Made")
    }
}

/// A bank the clips replace, and where Obsidian's bank of its new clips goes: the bundles that hold it.
/// The game loads those after it has set the language, so each language gets its own variant there; the
/// boot bundle loads before, and a resource there takes language 0 in every language.
#[derive(Debug, Clone, PartialEq)]
struct Source {
    bank: u64,
    bundles: Vec<String>,
    /// A whole bank of a mod below the clips, which stands for the game's; its pieces are empty in a plan.
    base: Option<([u8; 32], Vec<Piece>)>,
    /// What the recipes put in it, (language, clip, mod), which the bank must have.
    wanted: Vec<(u32, u64, String)>,
}

/// Set, a deploy rebuilds each changed sound bank whole in every bundle that holds it, as before the overlay.
pub const SOUND_REBUILD: &str = "OBSIDIAN_SOUND_REBUILD";

#[derive(Debug, Clone, PartialEq)]
struct Base {
    owner: String,
    digest: [u8; 32],
    /// Empty in a composition from `plan`.
    pieces: Vec<Piece>,
}

/// One language of a resource: the bytes in the patch and the bytes in the patch's `.stream`.
#[derive(Debug, Clone, PartialEq)]
pub struct Piece {
    pub lang: u32,
    pub data: Vec<u8>,
    pub stream: Vec<u8>,
}

impl Planned {
    pub fn new(type_hash: u64, name_hash: u64, flags: u32, data: Vec<u8>, owner: String) -> Planned {
        let digest = sha256(&data);
        Planned { type_hash, name_hash, flags, data, digest, owner, pieces: Vec::new(), recipe: None, load: None }
    }

    pub fn with_pieces(type_hash: u64, name_hash: u64, flags: u32, pieces: Vec<Piece>, owner: String) -> Planned {
        let digest = pieces_digest(&pieces);
        Planned { type_hash, name_hash, flags, data: Vec::new(), digest, owner, pieces, recipe: None, load: None }
    }
}

fn sha256(data: &[u8]) -> [u8; 32] {
    use sha2::{Digest, Sha256};
    Sha256::digest(data).into()
}

/// The digest of a resource in pieces: each piece's language and both lengths, then its bytes.
fn pieces_digest(pieces: &[Piece]) -> [u8; 32] {
    use sha2::{Digest, Sha256};
    let mut h = Sha256::new();
    for p in pieces {
        h.update(p.lang.to_le_bytes());
        h.update((p.data.len() as u64).to_le_bytes());
        h.update((p.stream.len() as u64).to_le_bytes());
        h.update(&p.data);
        h.update(&p.stream);
    }
    h.finalize().into()
}

/// When a file last changed and its size.
type Stamp = (SystemTime, u64);
/// Digests of resource files by path, kept while the file is unchanged, so `plan` reads (and
/// compiles) a file only once.
type DigestCache = std::sync::Mutex<std::collections::HashMap<PathBuf, (Stamp, [u8; 32])>>;

fn digests() -> &'static DigestCache {
    static CACHE: std::sync::OnceLock<DigestCache> = std::sync::OnceLock::new();
    CACHE.get_or_init(Default::default)
}

/// The digests on disk, so a start doesn't read every file and compile every script again.
const DIGESTS: &str = "digests.json";

#[derive(Serialize, Deserialize)]
struct SavedDigest {
    path: PathBuf,
    secs: u64,
    nanos: u32,
    len: u64,
    digest: String,
}

#[derive(Serialize, Deserialize)]
struct SavedDigests {
    /// Another version may compile or wrap a script differently, so its digests are no good here.
    version: String,
    files: Vec<SavedDigest>,
}

use crate::hash::hex;

fn unhex(text: &str) -> Option<[u8; 32]> {
    let mut out = [0u8; 32];
    if text.len() != 64 {
        return None;
    }
    for (i, b) in out.iter_mut().enumerate() {
        *b = u8::from_str_radix(text.get(i * 2..i * 2 + 2)?, 16).ok()?;
    }
    Some(out)
}

/// Reads the digests of a data folder, once. Losing the file only costs the time to work them out.
fn load_digests(data: &Path) {
    static LOADED: std::sync::Mutex<Vec<PathBuf>> = std::sync::Mutex::new(Vec::new());
    let mut loaded = LOADED.lock().unwrap();
    if loaded.iter().any(|d| d == data) {
        return;
    }
    loaded.push(data.to_path_buf());
    let Ok(text) = std::fs::read_to_string(data.join(DIGESTS)) else { return };
    let Ok(saved) = serde_json::from_str::<SavedDigests>(&text) else { return };
    if saved.version != env!("CARGO_PKG_VERSION") {
        return;
    }
    let mut cache = digests().lock().unwrap();
    for f in saved.files {
        if let Some(digest) = unhex(&f.digest) {
            cache.insert(f.path, ((SystemTime::UNIX_EPOCH + Duration::new(f.secs, f.nanos), f.len), digest));
        }
    }
}

fn save_digests(data: &Path) {
    let files = digests()
        .lock()
        .unwrap()
        .iter()
        .filter(|(path, _)| path.starts_with(data))
        .filter_map(|(path, ((time, len), digest))| {
            let since = time.duration_since(SystemTime::UNIX_EPOCH).ok()?;
            Some(SavedDigest { path: path.clone(), secs: since.as_secs(), nanos: since.subsec_nanos(), len: *len, digest: hex(digest) })
        })
        .collect();
    let saved = SavedDigests { version: env!("CARGO_PKG_VERSION").to_string(), files };
    if let Ok(text) = serde_json::to_vec(&saved) {
        let _ = crate::paths::write_atomic(&data.join(DIGESTS), &text);
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Conflict {
    pub bundle: String,
    pub type_hash: u64,
    pub name_hash: u64,
    pub winner: String,
    pub losers: Vec<String>,
}

/// An enabled mod, in load order, with the option values in force and how many resources joined.
#[derive(Debug, Clone, PartialEq)]
pub struct ComposedMod {
    pub manifest: Manifest,
    pub dir: PathBuf,
    pub values: BTreeMap<String, Value>,
    pub resources: usize,
    /// Of those, the files of client parts, which a lobby that isn't cleared can keep.
    pub client_resources: usize,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct Composition {
    pub bundles: BTreeMap<String, Vec<Planned>>,
    pub conflicts: Vec<Conflict>,
    pub mods: Vec<ComposedMod>,
    /// A plan's sound bank clips with no bank to go in, by mod. A deploy says why, and until then
    /// there's always one waiting.
    pub unplaced: Vec<String>,
    /// A Sandbox save is selected, so the loader has to be in the game.
    pub sandbox: bool,
    /// Enabled mods that go in although a mod they require is missing or off: (mod, requirement). They
    /// start in the game without it (loader core.lua), and the Mods tab shows what they lack.
    pub unmet: Vec<(String, String)>,
}

/// The enabled mods of `profile` with a requirement that is not installed and on, each with the first
/// such requirement. `requires` gives the requirements of an installed, readable mod, None otherwise.
pub fn unmet_requirements(profile: &Profile, requires: &dyn Fn(&str) -> Option<Vec<String>>) -> Vec<(String, String)> {
    let on = |id: &str| profile.mods.iter().any(|e| e.enabled && e.id == id) && requires(id).is_some();
    profile.mods.iter().filter(|e| e.enabled).filter_map(|e| {
        let needs = requires(&e.id)?;
        needs.into_iter().find(|r| !on(r)).map(|r| (e.id.clone(), r))
    }).collect()
}

/// Everything the game would get, with the data, for a deploy. `contents` is the game's folder of
/// bundles, which a mod's sound bank clips need.
pub fn compose_for(lib: &Library, profile: &Profile, contents: Option<&Path>) -> Result<Composition> {
    compose_with(lib, profile, true, contents, None, None)
}

/// Told each enabled mod as a compose reaches it: the place in the list, how many, the mod.
pub type OnMod<'a> = &'a dyn Fn(usize, usize, &Manifest);

/// `compose_for`, saying which mod it is reading.
pub fn compose_reporting(lib: &Library, profile: &Profile, contents: Option<&Path>, on_mod: OnMod<'_>) -> Result<Composition> {
    compose_with(lib, profile, true, contents, None, Some(on_mod))
}

/// `compose_reporting` that reads no resource file: each resource gets the digest, as in a plan, and
/// where its data comes from, which `loaded` reads when the patch is written. So a deploy holds the
/// data of one patch at a time, and none for the patches it keeps. Sound banks are read all the same.
pub fn compose_lazy(lib: &Library, profile: &Profile, contents: Option<&Path>, on_mod: OnMod<'_>) -> Result<Composition> {
    compose_inner(lib, profile, true, contents, None, Some(on_mod), true)
}

/// A planned resource with the data `compose_lazy` left out read, and the digest of what was read.
pub fn loaded(mut p: Planned) -> Result<Planned> {
    let Some(load) = p.load.take() else { return Ok(p) };
    let (dir, mod_id, payload) = &*load.0;
    match read_payload(dir, mod_id, payload)? {
        Read::Data(data) => {
            p.digest = sha256(&data);
            p.data = data;
        }
        Read::Pieces(pieces) => {
            p.digest = pieces_digest(&pieces);
            p.pieces = pieces;
        }
    }
    Ok(p)
}

enum Read {
    Data(Vec<u8>),
    Pieces(Vec<Piece>),
}

/// The bytes the game gets for one resource of a mod: scripts compiled and wrapped, variants in pieces.
fn read_payload(dir: &Path, mod_id: &str, payload: &Payload) -> Result<Read> {
    if let Payload::Variants(variants) = payload {
        return Ok(Read::Pieces(
            variants
                .iter()
                .map(|v| {
                    let stream = match &v.stream {
                        Some(s) => std::fs::read(dir.join(s))?,
                        None => Vec::new(),
                    };
                    Ok(Piece { lang: v.lang, data: std::fs::read(dir.join(&v.data))?, stream })
                })
                .collect::<Result<_>>()?,
        ));
    }
    let bytes = std::fs::read(dir.join(payload.path()))?;
    Ok(Read::Data(match payload {
        Payload::Data(_) | Payload::Variants(_) | Payload::Clips(_) => bytes,
        Payload::Bytecode(_) => {
            check_bytecode(&bytes)?;
            wrap_resource(&bytes)
        }
        Payload::Source(p) => {
            let chunk = format!("{mod_id}/{}", p.to_string_lossy().replace('\\', "/"));
            wrap_resource(&compile(&bytes, &chunk)?)
        }
    }))
}

/// Refuses a model whose meshes name a geometry or a skin it doesn't have: the game would crash when it
/// spawns. `planned` is what the game gets, so a broken model under another mod's is left alone.
fn check_model(planned: &Planned, mods: &[ComposedMod]) -> Result<()> {
    let read = if planned.load.is_some() { Some(loaded(planned.clone())?) } else { None };
    let p = read.as_ref().unwrap_or(planned);
    let bad = std::iter::once(&p.data).chain(p.pieces.iter().map(|x| &x.data)).find_map(|d| match crate::unit_check::check(d) {
        crate::unit_check::Checked::Bad(b) => Some(b),
        _ => None,
    });
    let Some(bad) = bad else { return Ok(()) };
    // The file of the resource, or the hash of the model if no resource of the mod that is on has it.
    let file = mods.iter().find(|m| m.manifest.id == p.owner).and_then(|m| {
        let on = |r: &&crate::manifest::ResourceSpec| when_matches(&r.when, &m.values) && m.manifest.tag_scope(r.part.as_deref(), &m.values).is_some();
        m.manifest.resources.iter().filter(on).rfind(|r| (r.type_hash, r.name_hash) == (p.type_hash, p.name_hash))
    });
    let file = file.map_or_else(|| format!("#{:016x}", p.name_hash), |r| r.data_path().to_string_lossy().replace('\\', "/"));
    Err(ObsidianError::BrokenModel { mod_id: p.owner.clone(), file, why: bad.to_string() })
}

/// `compose_for` with no game.
pub fn compose(lib: &Library, profile: &Profile) -> Result<Composition> {
    compose_for(lib, profile, None)
}

/// `compose` without the data: the conflicts and a digest per resource, enough to tell whether a
/// deploy is waiting. Unchanged files are not read again, which keeps the window quick with a
/// large library. Sound bank clips are left out when the game or the bank can't be found: the deploy
/// is what says so.
pub fn plan_for(lib: &Library, profile: &Profile, contents: Option<&Path>) -> Result<Composition> {
    compose_with(lib, profile, false, contents, None, None)
}

/// `plan_for` with the library's manifests already read, by id, so they aren't read again: the
/// window's snapshot has them, and it runs after every click.
pub fn plan_with(lib: &Library, profile: &Profile, contents: Option<&Path>, manifests: &BTreeMap<String, Manifest>) -> Result<Composition> {
    compose_with(lib, profile, false, contents, Some(manifests), None)
}

/// `plan_for` with no game.
pub fn plan(lib: &Library, profile: &Profile) -> Result<Composition> {
    plan_for(lib, profile, None)
}

/// A digest of a file, kept while the file is unchanged.
fn file_digest(path: &Path, stamps: &std::collections::HashMap<PathBuf, Stamp>, worked_out: &mut bool) -> Result<[u8; 32]> {
    let stamp = match stamps.get(path) {
        Some(s) => *s,
        None => {
            let meta = std::fs::metadata(path)?;
            (meta.modified()?, meta.len())
        }
    };
    if let Some((_, d)) = digests().lock().unwrap().get(path).filter(|(s, _)| *s == stamp) {
        return Ok(*d);
    }
    let d = sha256(&std::fs::read(path)?);
    digests().lock().unwrap().insert(path.to_path_buf(), (stamp, d));
    *worked_out = true;
    Ok(d)
}

/// `file_digest` for a file outside a mod's folder walk, such as the loader's: worked out once, then
/// kept while its time and size stay the same.
pub(crate) fn cached_digest(path: &Path) -> Result<[u8; 32]> {
    file_digest(path, &Default::default(), &mut false)
}

fn file_stamp(path: &Path) -> Option<Stamp> {
    let meta = std::fs::metadata(path).ok()?;
    Some((meta.modified().ok()?, meta.len()))
}

fn stream_of(bundle: &Path) -> PathBuf {
    let mut name = bundle.as_os_str().to_owned();
    name.push(".stream");
    PathBuf::from(name)
}

/// Which bundles hold which resources, by (type, name).
type Holders = std::collections::HashMap<(u64, u64), Vec<String>>;
/// The last answer for a game folder, and the state of its bundles then.
type HoldersCache = std::sync::Mutex<std::collections::HashMap<PathBuf, (Vec<(String, Stamp)>, std::sync::Arc<Holders>)>>;

/// The bundles of a game that hold each resource, from the start of each file. The game's own bundles
/// only: its name has no `.patch_N` or `.stream`.
fn holders(contents: &Path) -> std::sync::Arc<Holders> {
    static CACHE: std::sync::OnceLock<HoldersCache> = std::sync::OnceLock::new();
    let mut state: Vec<(String, Stamp)> = std::fs::read_dir(contents)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| {
            let name = e.file_name().to_string_lossy().into_owned();
            let hex = name.len() == 16 && name.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b));
            if !hex {
                return None;
            }
            let meta = e.metadata().ok()?;
            Some((name, (meta.modified().ok()?, meta.len())))
        })
        .collect();
    state.sort();
    let cache = CACHE.get_or_init(Default::default);
    if let Some((was, found)) = cache.lock().unwrap().get(contents) {
        if *was == state {
            return found.clone();
        }
    }
    let mut found = Holders::new();
    for (name, _) in &state {
        for resource in crate::bundle::read_index(&contents.join(name)).unwrap_or_default() {
            found.entry(resource).or_default().push(name.clone());
        }
    }
    let found = std::sync::Arc::new(found);
    cache.lock().unwrap().insert(contents.to_path_buf(), (state, found.clone()));
    found
}

/// The bytes of one resource as the game has it, one language at a time, with its flags.
fn game_resource(contents: &Path, bundle: &str, type_hash: u64, name_hash: u64, mut each: impl FnMut(Piece) -> Result<()>) -> Result<u32> {
    use std::io::{Read, Seek, SeekFrom};
    let path = contents.join(bundle);
    let mut reader = crate::bundle::Reader::open(&path)?;
    let heads = reader.heads()?;
    let entry = heads.iter().find(|e| (e.type_hash, e.name_hash) == (type_hash, name_hash)).ok_or(ObsidianError::TruncatedBundle)?;
    let mut stream_file = None;
    for v in &entry.variants {
        let data = reader.read(v.at, v.size as usize)?;
        let mut stream = vec![0u8; v.stream_size as usize];
        if v.stream_size > 0 {
            if stream_file.is_none() {
                stream_file = Some(std::fs::File::open(stream_of(&path))?);
            }
            let f = stream_file.as_mut().unwrap();
            f.seek(SeekFrom::Start(v.stream_at))?;
            f.read_exact(&mut stream)?;
        }
        each(Piece { lang: v.lang, data, stream })?;
    }
    Ok(entry.flags)
}

/// A digest for a bank as the game has it, from when its bundle and stream last changed. A bank can pass a
/// gigabyte and this runs after every click, and the game's files change only with a game update.
fn game_digest(contents: &Path, bundle: &str, name_hash: u64) -> Result<[u8; 32]> {
    use sha2::{Digest, Sha256};
    let path = contents.join(bundle);
    let (time, len) = file_stamp(&path).ok_or(ObsidianError::TruncatedBundle)?;
    let stamp = match file_stamp(&stream_of(&path)) {
        Some((t, n)) => (time.max(t), len + n),
        None => (time, len),
    };
    let since = stamp.0.duration_since(std::time::UNIX_EPOCH).unwrap_or_default();
    let mut h = Sha256::new();
    h.update(bundle.as_bytes());
    h.update(name_hash.to_le_bytes());
    h.update(since.as_nanos().to_le_bytes());
    h.update(stamp.1.to_le_bytes());
    Ok(h.finalize().into())
}

fn recipe_digest(base: &[u8; 32], recipe: &Recipe) -> [u8; 32] {
    use sha2::{Digest, Sha256};
    let mut h = Sha256::new();
    h.update(base);
    for ((lang, clip), file) in &recipe.clips {
        h.update(lang.to_le_bytes());
        h.update(clip.to_le_bytes());
        h.update(file.digest);
    }
    h.finalize().into()
}

/// The bank a recipe makes, for one bundle: the base with its clips, every other language as it was.
/// Reads it from the game here, so a deploy holds only the bundle it's writing.
pub fn rebuilt(contents: &Path, bundle: &str, planned: Planned) -> Result<Planned> {
    let Some(recipe) = &planned.recipe else { return Ok(planned) };
    if let Some(part) = &recipe.overlay {
        let mut out = match part {
            Part::Master(o) => {
                let (master, flags) = o.made.master(contents, o)?;
                Planned::new(planned.type_hash, planned.name_hash, flags, master, planned.owner)
            }
            Part::Bank(o, i) => Planned::with_pieces(planned.type_hash, planned.name_hash, 0, o.made.bank(contents, o, *i)?, planned.owner),
        };
        out.digest = planned.digest;
        return Ok(out);
    }
    let bank = format!("#{:016x}", planned.name_hash);
    let mut flags = planned.flags;
    let pieces_in = match &recipe.base {
        Some(base) => base.pieces.clone(),
        None => {
            let mut pieces = Vec::new();
            flags = game_resource(contents, bundle, planned.type_hash, planned.name_hash, |p| {
                pieces.push(p);
                Ok(())
            })?;
            pieces
        }
    };
    let mut pieces = Vec::with_capacity(pieces_in.len());
    if let Some(((lang, _), file)) = recipe.clips.iter().find(|((l, _), _)| !pieces_in.iter().any(|p| p.lang == *l)) {
        return Err(ObsidianError::RecipeLanguage { mod_id: file.owner.clone(), bank, lang: *lang });
    }
    for piece in pieces_in {
        let mine: Vec<_> = recipe.clips.iter().filter(|((l, _), _)| *l == piece.lang).collect();
        if mine.is_empty() {
            pieces.push(piece);
            continue;
        }
        let rows = crate::bank::rows_of(&piece.data)?;
        let mut files = Vec::with_capacity(mine.len());
        for ((lang, clip), file) in &mine {
            if !rows.iter().any(|r| r.clip == *clip) {
                return Err(ObsidianError::RecipeClip { mod_id: file.owner.clone(), bank, clip: format!("#{clip:016x}"), lang: *lang });
            }
            let data = std::fs::read(&file.data)?;
            let name = || file.data.file_name().unwrap_or_default().to_string_lossy().into_owned();
            crate::bank::check_clip(&data).map_err(|why| ObsidianError::RecipeFile { mod_id: file.owner.clone(), file: name(), why })?;
            let stream = match &file.stream {
                Some(s) => std::fs::read(s)?,
                None => Vec::new(),
            };
            files.push((*clip, data, stream));
        }
        let new = files.iter().map(|(clip, d, s)| (*clip, (d.as_slice(), s.as_slice()))).collect();
        let (data, stream) = crate::bank::rebuild(&piece.data, &piece.stream, &new)?;
        pieces.push(Piece { lang: piece.lang, data, stream });
    }
    let mut out = Planned::with_pieces(planned.type_hash, planned.name_hash, flags, pieces, planned.owner);
    out.digest = planned.digest;
    Ok(out)
}

/// A bank's clips by language: the ids of every row, and the bytes (in the bank, in the stream) of the
/// rows wanted.
type HeldClips = BTreeMap<u32, (BTreeSet<u64>, BTreeMap<u64, crate::overlay::ClipBytes>)>;

/// The clips of a bank as the game has it, reading only their rows: a bank in 9 languages can pass a
/// gigabyte, and the overlay needs a few clips of it.
fn game_clips(contents: &Path, bundle: &str, bank: u64, wanted: &BTreeSet<u64>) -> Result<HeldClips> {
    use std::io::{Read, Seek, SeekFrom};
    let path = contents.join(bundle);
    let mut reader = crate::bundle::Reader::open(&path)?;
    let heads = reader.heads()?;
    let entry = heads.iter().find(|e| (e.type_hash, e.name_hash) == (hash_name("timpani_bank"), bank)).ok_or(ObsidianError::TruncatedBundle)?;
    let bad = || ObsidianError::BadBank(format!("#{bank:016x} has a row past its end"));
    let word = |b: &[u8], at: usize| u32::from_le_bytes(b[at..at + 4].try_into().unwrap()) as usize;
    let mut stream_file = None;
    let mut out = HeldClips::new();
    for v in &entry.variants {
        let count = word(&reader.read(v.at, 4)?, 0);
        if 8 + 24 * count as u64 > v.size as u64 {
            return Err(bad());
        }
        let table = reader.read(v.at + 8, 24 * count)?;
        let (ids, clips) = out.entry(v.lang).or_default();
        for row in table.chunks(24) {
            let clip = u64::from_le_bytes(row[..8].try_into().unwrap());
            ids.insert(clip);
            if !wanted.contains(&clip) {
                continue;
            }
            let (off, size, soff, ssize) = (word(row, 8), word(row, 12), word(row, 16), word(row, 20));
            if off + size > v.size as usize || soff + ssize > v.stream_size as usize {
                return Err(bad());
            }
            let data = reader.read(v.at + off as u64, size)?;
            let mut streamed = vec![0u8; ssize];
            if ssize > 0 {
                if stream_file.is_none() {
                    stream_file = Some(std::fs::File::open(stream_of(&path))?);
                }
                let f = stream_file.as_mut().unwrap();
                f.seek(SeekFrom::Start(v.stream_at + soff as u64))?;
                f.read_exact(&mut streamed)?;
            }
            clips.insert(clip, (data, streamed));
        }
    }
    Ok(out)
}

/// `game_clips` of a whole bank a mod holds.
fn pieces_clips(pieces: &[Piece], wanted: &BTreeSet<u64>) -> Result<HeldClips> {
    let mut out = HeldClips::new();
    for p in pieces {
        let (ids, clips) = out.entry(p.lang).or_default();
        for r in crate::bank::rows_of(&p.data)? {
            ids.insert(r.clip);
            if wanted.contains(&r.clip) {
                let streamed = r.stream_off.checked_add(r.stream_size).and_then(|end| p.stream.get(r.stream_off..end));
                let streamed = streamed.ok_or_else(|| ObsidianError::BadBank("a clip runs past the end of its stream".into()))?;
                clips.insert(r.clip, (p.data[r.off..r.off + r.size].to_vec(), streamed.to_vec()));
            }
        }
    }
    Ok(out)
}

/// What the overlay deploys: the master with the new ids in it, its flags, and for each source the
/// pieces of Obsidian's bank beside it, by language. In each language of the bank, a replaced clip plays
/// what a rebuild of that bank gave it: the mod's clip in that language, else the bank's own clip there.
fn overlay_made(contents: &Path, o: &Overlay) -> Result<(Vec<u8>, u32, Vec<Vec<Piece>>)> {
    use crate::overlay;
    let _t = crate::timing::span("deploy: sound overlay");
    let (master, flags) = match &o.master_base {
        Some(m) => (m.clone(), 0),
        None => {
            let mut found = None;
            let flags = game_resource(contents, &o.bundle, hash_name("timpani_master"), o.master, |p| {
                if found.is_none() || p.lang == 0 {
                    found = Some(p.data);
                }
                Ok(())
            })?;
            (found.ok_or_else(|| ObsidianError::BadMaster("it is empty".into()))?, flags)
        }
    };
    let mut taken: BTreeSet<u64> = overlay::clip_places(&master)?.into_iter().map(|p| p.1).collect();
    let wanted: BTreeSet<u64> = o.clips.keys().copied().collect();
    // Each source is read from a different place of the game's files, all at once: a soundtrack mod
    // has ten banks across several bundles.
    let read: Vec<Result<HeldClips>> = std::thread::scope(|scope| {
        let jobs: Vec<_> = o
            .sources
            .iter()
            .map(|s| {
                let wanted = &wanted;
                scope.spawn(move || match &s.base {
                    Some((_, pieces)) => pieces_clips(pieces, wanted),
                    None => game_clips(contents, &s.bundles[0], s.bank, wanted),
                })
            })
            .collect();
        jobs.into_iter().map(|j| j.join().unwrap_or_else(|_| Err(ObsidianError::BadBank("reading a bank stopped".into())))).collect()
    });
    let mut held_by = Vec::with_capacity(o.sources.len());
    for (s, held) in o.sources.iter().zip(read) {
        let held = held?;
        let bank = format!("#{:016x}", s.bank);
        for (lang, clip, owner) in &s.wanted {
            let Some((ids, _)) = held.get(lang) else {
                return Err(ObsidianError::RecipeLanguage { mod_id: owner.clone(), bank, lang: *lang });
            };
            if !ids.contains(clip) {
                return Err(ObsidianError::RecipeClip { mod_id: owner.clone(), bank, clip: format!("#{clip:016x}"), lang: *lang });
            }
        }
        for (ids, _) in held.values() {
            taken.extend(ids);
        }
        held_by.push(held);
    }
    let map = overlay::new_ids(&wanted, &taken);
    let master = overlay::remap(&master, &map)?;
    let mut files: BTreeMap<PathBuf, Vec<u8>> = BTreeMap::new();
    let mut read = |p: &Path| -> Result<Vec<u8>> {
        if !files.contains_key(p) {
            files.insert(p.to_path_buf(), std::fs::read(p)?);
        }
        Ok(files[p].clone())
    };
    let mut banks = Vec::with_capacity(o.sources.len());
    for (s, held) in o.sources.iter().zip(&held_by) {
        let mine: BTreeSet<u64> = s.wanted.iter().map(|(_, c, _)| *c).collect();
        let mut heard: BTreeMap<u32, BTreeMap<u64, overlay::ClipBytes>> = BTreeMap::new();
        for (lang, (_, own)) in held {
            for clip in &mine {
                let bytes = match o.clips[clip].get(lang) {
                    Some(file) => {
                        let data = read(&file.data)?;
                        let name = || file.data.file_name().unwrap_or_default().to_string_lossy().into_owned();
                        crate::bank::check_clip(&data).map_err(|why| ObsidianError::RecipeFile { mod_id: file.owner.clone(), file: name(), why })?;
                        let stream = match &file.stream {
                            Some(st) => read(st)?,
                            None => Vec::new(),
                        };
                        (data, stream)
                    }
                    // a language without the clip in this bank: the clip as language 0 of the bank plays it
                    None => match own.get(clip).or_else(|| held.get(&0).and_then(|(_, c)| c.get(clip))) {
                        Some(b) => b.clone(),
                        None => match o.clips[clip].get(&0) {
                            Some(file) => (read(&file.data)?, file.stream.as_deref().map(&mut read).transpose()?.unwrap_or_default()),
                            None => return Err(ObsidianError::BadBank(format!("clip #{clip:016x} has no audio in bank #{:016x}", s.bank))),
                        },
                    },
                };
                heard.entry(*lang).or_default().insert(map[clip], bytes);
            }
        }
        heard.entry(0).or_default();
        let mut pieces = Vec::new();
        for lang in overlay::languages(&heard) {
            let clips: Vec<(u64, &[u8], &[u8])> = heard[&lang].iter().map(|(id, (d, st))| (*id, d.as_slice(), st.as_slice())).collect();
            let (data, stream) = overlay::make_bank(&clips)?;
            pieces.push(Piece { lang, data, stream });
        }
        banks.push(pieces);
    }
    Ok((master, flags, banks))
}

/// The bundle that holds the game's master, and the master's name: where the overlay goes. None for a
/// game without one, or with `SOUND_REBUILD` set: each bank with new clips is then rebuilt whole.
fn game_master(contents: &Path) -> Option<(String, u64)> {
    if std::env::var_os(SOUND_REBUILD).is_some() {
        return None;
    }
    let master = hash_name("timpani_master");
    let found = holders(contents);
    let mut all: Vec<(String, u64)> = found.iter().filter(|((t, _), _)| *t == master).flat_map(|((_, n), b)| b.iter().map(move |b| (b.clone(), *n))).collect();
    all.sort();
    all.into_iter().next()
}

/// When each file under a folder last changed and how big the file is, from the folder listings: on Windows
/// a listing carries both, where asking file by file costs a call each.
fn file_stamps(dir: &Path) -> std::collections::HashMap<PathBuf, Stamp> {
    let mut out = std::collections::HashMap::new();
    let mut todo = vec![dir.to_path_buf()];
    while let Some(d) = todo.pop() {
        let Ok(entries) = std::fs::read_dir(&d) else { continue };
        for e in entries.flatten() {
            let Ok(meta) = e.metadata() else { continue };
            if meta.is_dir() {
                todo.push(e.path());
            } else if let Ok(t) = meta.modified() {
                out.insert(e.path(), (t, meta.len()));
            }
        }
    }
    out
}

/// The resource that wins one (bundle, type, name), and the earlier owners it replaced with the digests of their data.
type Slot = (Planned, Vec<(String, [u8; 32])>);

/// The game's generated tables a mod has to change to add a unit. Mods that do can't take turns: each needs
/// its entries there, so these merge instead of the last one winning.
const MERGED_TABLES: [&str; 4] = ["lua/generated/settings_paths", "lua/generated/units_with_settings", "lua/generated/unit_paths", "lua/generated/unit_path_to_network_object"];
const MERGE_SCRIPT: &str = include_str!("../data/merge_tables.lua");

pub(crate) fn merged_table(type_hash: u64, name_hash: u64) -> Option<&'static str> {
    (type_hash == hash_name("lua")).then(|| MERGED_TABLES.iter().find(|n| hash_name(n) == name_hash).copied()).flatten()
}

/// One table from several mods' versions: each as a script of its own, and a script in the table's place that
/// asks for them and puts them together when the game asks for the table.
fn merge_table(table: &str, versions: &[Planned], with_data: bool) -> Result<Vec<Planned>> {
    use sha2::{Digest, Sha256};
    let last = versions.last().expect("a merge has versions");
    let mut h = Sha256::new();
    h.update(b"merged table");
    let mut out = Vec::with_capacity(versions.len() + 1);
    let mut names = Vec::with_capacity(versions.len());
    for v in versions {
        h.update(v.digest);
        let name = format!("obsidian/merged/{}/{table}", v.owner);
        out.push(Planned { name_hash: hash_name(&name), ..v.clone() });
        names.push(format!("{name:?}"));
    }
    let data = if with_data {
        let source = format!("local NAMES = {{ {} }}\n{MERGE_SCRIPT}", names.join(", "));
        wrap_resource(&compile(source.as_bytes(), &format!("obsidian/merged/{table}"))?)
    } else {
        Vec::new()
    };
    out.push(Planned { data, digest: h.finalize().into(), load: None, ..last.clone() });
    Ok(out)
}

fn compose_with(lib: &Library, profile: &Profile, with_data: bool, contents: Option<&Path>, known: Option<&BTreeMap<String, Manifest>>, on_mod: Option<OnMod<'_>>) -> Result<Composition> {
    compose_inner(lib, profile, with_data, contents, known, on_mod, false)
}

#[allow(clippy::too_many_arguments)]
fn compose_inner(lib: &Library, profile: &Profile, with_data: bool, contents: Option<&Path>, known: Option<&BTreeMap<String, Manifest>>, on_mod: Option<OnMod<'_>>, lazy: bool) -> Result<Composition> {
    let banks = [hash_name("timpani_bank"), hash_name("timpani_master")];
    // A game in English reads variant 0 of a texture and no other (seen in game, 2026-11-19), so the other
    // variants a mod gives stay out: they made up 40% of a texture mod's patches.
    let english = contents.and_then(|c| c.parent()).and_then(crate::game::steam_language).is_some_and(|l| l == "english");
    let texture = hash_name("texture");
    let mut slots: BTreeMap<(String, u64, u64), Slot> = BTreeMap::new();
    // Every mod's version of a table that merges, in load order, with one entry for the same bytes.
    let mut table_versions: BTreeMap<(String, u64), (&str, Vec<Planned>)> = BTreeMap::new();
    let mut mods = Vec::new();
    let mut unplaced = Vec::new();
    let reserved = (hash_name("lua"), hash_name(crate::loader::ENTRY));
    let mut worked_out = false;
    if !with_data || contents.is_some() {
        load_digests(lib.data_dir());
    }
    // The manifests of the enabled mods, read once. `Library::broken` reports a mod that can't be read,
    // and it stays out until it's fixed.
    let mut read: BTreeMap<String, Manifest> = BTreeMap::new();
    for entry in profile.mods.iter().filter(|m| m.enabled) {
        let dir = lib.mod_dir(&entry.id);
        if !dir.join(crate::manifest::FILE).is_file() {
            return Err(ObsidianError::ModMissing(entry.id.clone()));
        }
        let m = match known.and_then(|k| k.get(&entry.id)) {
            Some(m) => m.clone(),
            None => match load_manifest(&dir) {
                Ok(m) => m,
                Err(_) => continue,
            },
        };
        read.insert(entry.id.clone(), m);
    }
    // A mod whose requirement is missing or off still goes in (the player chose it); the Mods tab shows
    // what it lacks.
    let unmet = unmet_requirements(profile, &|id| read.get(id).map(|m| m.requires.clone()));
    let total = profile.mods.iter().filter(|m| m.enabled && read.contains_key(&m.id)).count();
    let mut index = 0;
    for entry in profile.mods.iter().filter(|m| m.enabled) {
        let Some(m) = read.remove(&entry.id) else { continue };
        let dir = lib.mod_dir(&entry.id);
        let index = { let i = index; index += 1; i };
        if let Some(tell) = on_mod {
            tell(index, total, &m);
        }
        let values = effective_values(&m.option_specs()?, profile.options.get(&m.id));
        if m.resources.iter().any(|r| (r.type_hash, r.name_hash) == reserved) {
            return Err(ObsidianError::ReservedResource { mod_id: m.id.clone(), name: crate::loader::ENTRY.into() });
        }
        // A file of a part that is off stays out, as the part's code does.
        let chosen: Vec<_> = m.resources.iter().filter(|r| when_matches(&r.when, &values) && m.tag_scope(r.part.as_deref(), &values).is_some()).collect();
        let client_resources = if m.parts.is_empty() { 0 } else { chosen.iter().filter(|r| m.tag_scope(r.part.as_deref(), &values) == Some(Scope::Client)).count() };
        let stamps = if !with_data || lazy { file_stamps(&dir) } else { Default::default() };
        for r in &chosen {
            if let Payload::Clips(list) = &r.payload {
                let Some(contents) = contents else {
                    if with_data {
                        return Err(ObsidianError::GameNotFound(String::new()));
                    }
                    unplaced.push(m.id.clone());
                    continue;
                };
                let found = holders(contents);
                let Some(bundles) = found.get(&(r.type_hash, r.name_hash)) else {
                    if with_data {
                        return Err(ObsidianError::RecipeBank { mod_id: m.id.clone(), bank: format!("#{:016x}", r.name_hash) });
                    }
                    unplaced.push(m.id.clone());
                    continue;
                };
                let mut clips = Vec::with_capacity(list.len());
                for c in list {
                    use sha2::{Digest, Sha256};
                    let data = dir.join(&c.data);
                    let stream = c.stream.as_ref().map(|s| dir.join(s));
                    let mut h = Sha256::new();
                    h.update(file_digest(&data, &stamps, &mut worked_out)?);
                    if let Some(s) = &stream {
                        h.update(file_digest(s, &stamps, &mut worked_out)?);
                    }
                    clips.push(((c.lang, c.id()), ClipFile { owner: m.id.clone(), data, stream, digest: h.finalize().into() }));
                }
                for bundle in bundles {
                    let key = (bundle.clone(), r.type_hash, r.name_hash);
                    let (mut planned, earlier) = match slots.remove(&key) {
                        Some((old, earlier)) if old.recipe.is_some() => (old, earlier),
                        Some((old, earlier)) => {
                            let pieces = if !old.pieces.is_empty() {
                                old.pieces
                            } else {
                                vec![Piece { lang: 0, data: old.data, stream: Vec::new() }]
                            };
                            let base = Base { owner: old.owner, digest: old.digest, pieces: if with_data { pieces } else { Vec::new() } };
                            let recipe = Recipe { base: Some(base), first: bundles[0].clone(), ..Default::default() };
                            (Planned { flags: old.flags, data: Vec::new(), pieces: Vec::new(), recipe: Some(recipe), ..Planned::new(r.type_hash, r.name_hash, 0, Vec::new(), m.id.clone()) }, earlier)
                        }
                        None => {
                            let recipe = Recipe { first: bundles[0].clone(), ..Default::default() };
                            (Planned { recipe: Some(recipe), ..Planned::new(r.type_hash, r.name_hash, 0, Vec::new(), m.id.clone()) }, Vec::new())
                        }
                    };
                    planned.owner = m.id.clone();
                    let recipe = planned.recipe.as_mut().unwrap();
                    for (place, file) in &clips {
                        if let Some(old) = recipe.clips.insert(*place, file.clone()) {
                            if old.digest != file.digest && old.owner != file.owner {
                                recipe.lost.push((old.owner, file.owner.clone()));
                            }
                        }
                    }
                    slots.insert(key, (planned, earlier));
                }
                continue;
            }
            let bundle = r.bundle.clone().ok_or_else(|| ObsidianError::BundleRequired { mod_id: m.id.clone() })?;
            let payload = match &r.payload {
                Payload::Variants(v) if english && r.type_hash == texture && v.len() > 1 && v.iter().any(|x| x.lang == 0) => {
                    std::borrow::Cow::Owned(Payload::Variants(v.iter().filter(|x| x.lang == 0).cloned().collect()))
                }
                other => std::borrow::Cow::Borrowed(other),
            };
            let trimmed = matches!(payload, std::borrow::Cow::Owned(_));
            let payload = payload.as_ref();
            // The digest of the trimmed resource is kept apart from the whole one: a change of language
            // would otherwise work one of them out again each time.
            let path = if trimmed { PathBuf::from(format!("{}#0", dir.join(r.data_path()).display())) } else { dir.join(r.data_path()) };
            // A lazy compose leaves the data to `loaded`, except for a bank (see `compose_lazy`).
            let read = with_data && !(lazy && !banks.contains(&r.type_hash));
            let planned = if read {
                match read_payload(&dir, &m.id, payload)? {
                    Read::Data(data) => Planned::new(r.type_hash, r.name_hash, r.flags, data, m.id.clone()),
                    Read::Pieces(pieces) => Planned::with_pieces(r.type_hash, r.name_hash, r.flags, pieces, m.id.clone()),
                }
            } else {
                // A resource in pieces is stamped by its newest file and their total size.
                let mut stamp: Option<Stamp> = None;
                for p in payload.paths() {
                    let p = dir.join(p);
                    let s = match stamps.get(&p) {
                        Some(s) => *s,
                        None => {
                            let meta = std::fs::metadata(&p)?;
                            (meta.modified()?, meta.len())
                        }
                    };
                    stamp = Some(stamp.map_or(s, |(t, n)| (t.max(s.0), n + s.1)));
                }
                let stamp = stamp.expect("a payload names at least one file");
                let cached = digests().lock().unwrap().get(&path).filter(|(s, _)| *s == stamp).map(|(_, d)| *d);
                let digest = match cached {
                    Some(d) => d,
                    None => {
                        let d = match read_payload(&dir, &m.id, payload)? {
                            Read::Data(data) => sha256(&data),
                            Read::Pieces(pieces) => pieces_digest(&pieces),
                        };
                        digests().lock().unwrap().insert(path.clone(), (stamp, d));
                        worked_out = true;
                        d
                    }
                };
                let load = with_data.then(|| Load(std::sync::Arc::new((dir.clone(), m.id.clone(), payload.clone()))));
                Planned { type_hash: r.type_hash, name_hash: r.name_hash, flags: r.flags, data: Vec::new(), digest, owner: m.id.clone(), pieces: Vec::new(), recipe: None, load }
            };
            if let Some(table) = merged_table(r.type_hash, r.name_hash) {
                let (_, versions) = table_versions.entry((bundle.clone(), r.name_hash)).or_insert((table, Vec::new()));
                if !versions.iter().any(|v| v.digest == planned.digest) {
                    versions.push(planned.clone());
                }
            }
            let key = (bundle, r.type_hash, r.name_hash);
            let earlier = match slots.remove(&key) {
                Some((old, mut earlier)) => {
                    match &old.recipe {
                        // A whole bank replaces the clips below it, and whatever they went on.
                        Some(recipe) => {
                            earlier.extend(recipe.base.iter().map(|b| (b.owner.clone(), b.digest)));
                            for file in recipe.clips.values() {
                                if !earlier.iter().any(|(owner, _)| *owner == file.owner) {
                                    earlier.push((file.owner.clone(), [0; 32]));
                                }
                            }
                        }
                        None => earlier.push((old.owner, old.digest)),
                    }
                    earlier
                }
                None => Vec::new(),
            };
            slots.insert(key, (planned, earlier));
        }
        let resources = chosen.len();
        mods.push(ComposedMod { manifest: m, dir, values, resources, client_resources });
    }
    let mut out = Composition { mods, unplaced, unmet, sandbox: crate::saves::active_sandbox(lib.data_dir()).is_some(), ..Default::default() };
    // The game's master, which takes the clips of every recipe with Obsidian's bank beside it (overlay.rs).
    let master = if slots.values().any(|(p, _)| p.recipe.is_some()) { contents.and_then(game_master) } else { None };
    let mut overlaid = Vec::new();
    let unit = hash_name("unit");
    // A model is often in several bundles: each one is read once.
    let mut checked = BTreeSet::new();
    for ((bundle, type_hash, name_hash), (mut planned, earlier)) in slots {
        if with_data && type_hash == unit && checked.insert((planned.owner.clone(), name_hash, planned.digest)) {
            check_model(&planned, &out.mods)?;
        }
        if let Some((table, versions)) = table_versions.get(&(bundle.clone(), name_hash)).filter(|(_, v)| v.len() > 1 && planned.recipe.is_none()) {
            out.bundles.entry(bundle).or_default().extend(merge_table(table, versions, with_data)?);
            continue;
        }
        if let Some(recipe) = &planned.recipe {
            let base = match &recipe.base {
                Some(b) => Ok(b.digest),
                None => game_digest(contents.expect("a recipe has a game"), &recipe.first, name_hash),
            };
            let base = match base {
                Ok(d) => d,
                Err(e) if with_data => return Err(e),
                Err(_) => [0; 32],
            };
            planned.digest = recipe_digest(&base, recipe);
            // A bank in several bundles is one conflict.
            if recipe.first == bundle {
                let mut winners: Vec<&String> = recipe.lost.iter().map(|(_, w)| w).collect();
                winners.sort();
                winners.dedup();
                for winner in winners {
                    let mut losers: Vec<String> = recipe.lost.iter().filter(|(_, w)| w == winner).map(|(l, _)| l.clone()).collect();
                    losers.sort();
                    losers.dedup();
                    out.conflicts.push(Conflict { bundle: bundle.clone(), type_hash, name_hash, winner: winner.clone(), losers });
                }
            }
        }
        // A mod carrying the same data as the winner loses nothing.
        let losers: Vec<String> = earlier.into_iter().filter(|(_, digest)| *digest != planned.digest).map(|(owner, _)| owner).collect();
        if !losers.is_empty() {
            out.conflicts.push(Conflict { bundle: bundle.clone(), type_hash, name_hash, winner: planned.owner.clone(), losers });
        }
        if master.is_some() {
            if let Some(recipe) = planned.recipe.take() {
                // The clips go into the overlay. The bank stays as the game has it, or as a whole bank
                // of a mod below the clips has it.
                if let Some(b) = &recipe.base {
                    let mut whole = Planned::with_pieces(type_hash, name_hash, planned.flags, b.pieces.clone(), b.owner.clone());
                    whole.digest = b.digest;
                    out.bundles.entry(bundle.clone()).or_default().push(whole);
                }
                overlaid.push((bundle, name_hash, recipe, planned.digest));
                continue;
            }
        }
        out.bundles.entry(bundle).or_default().push(planned);
    }
    if let Some((bundle, name)) = master.filter(|_| !overlaid.is_empty()) {
        add_overlay(&mut out, contents.expect("a recipe has a game"), bundle, name, overlaid, with_data)?;
    }
    if worked_out {
        save_digests(lib.data_dir());
    }
    Ok(out)
}

/// Puts the clips of every recipe into the master, in the master's bundle on top of a whole master a mod
/// has there, and into a bank of Obsidian's beside each bank they replace, in every bundle that holds that
/// bank. `overlaid` is each recipe with its bundle, its bank and its digest, in the order of the slots.
fn add_overlay(out: &mut Composition, contents: &Path, bundle: String, name: u64, overlaid: Vec<(String, u64, Recipe, [u8; 32])>, with_data: bool) -> Result<()> {
    use sha2::{Digest, Sha256};
    let rank = |owner: &str| out.mods.iter().position(|m| m.manifest.id == owner);
    let mut clips: BTreeMap<u64, BTreeMap<u32, ClipFile>> = BTreeMap::new();
    let mut sources: Vec<Source> = Vec::new();
    let mut h = Sha256::new();
    h.update(b"timpani overlay");
    for (at, bank, recipe, digest) in overlaid {
        h.update(digest);
        for ((lang, clip), file) in &recipe.clips {
            let slot = clips.entry(*clip).or_default();
            if slot.get(lang).is_none_or(|old| rank(&old.owner) <= rank(&file.owner)) {
                slot.insert(*lang, file.clone());
            }
        }
        let wanted: Vec<(u32, u64, String)> = recipe.clips.iter().map(|((l, c), f)| (*l, *c, f.owner.clone())).collect();
        let base = recipe.base.map(|b| (b.digest, b.pieces));
        let key = base.as_ref().map(|(d, _)| *d);
        match sources.iter_mut().find(|s| s.bank == bank && s.base.as_ref().map(|(d, _)| *d) == key) {
            Some(s) => {
                let more: Vec<_> = wanted.into_iter().filter(|w| !s.wanted.contains(w)).collect();
                s.wanted.extend(more);
                if !s.bundles.contains(&at) {
                    s.bundles.push(at);
                }
            }
            None => sources.push(Source { bank, bundles: vec![at], base, wanted }),
        }
    }
    let overlay_digest: [u8; 32] = h.finalize().into();
    let list = out.bundles.entry(bundle.clone()).or_default();
    let master_type = hash_name("timpani_master");
    let base = list.iter().position(|p| (p.type_hash, p.name_hash) == (master_type, name)).map(|i| list.remove(i));
    let base_digest = match &base {
        Some(p) => Ok(p.digest),
        None => game_digest(contents, &bundle, name),
    };
    let base_digest = match base_digest {
        Ok(d) => d,
        Err(e) if with_data => return Err(e),
        Err(_) => [0; 32],
    };
    let mut h = Sha256::new();
    h.update(b"timpani master");
    h.update(base_digest);
    h.update(overlay_digest);
    let master_digest: [u8; 32] = h.finalize().into();
    let owner = clips.values().flat_map(|l| l.values()).max_by_key(|f| rank(&f.owner)).map(|f| f.owner.clone()).unwrap_or_default();
    let flags = base.as_ref().map_or(0, |p| p.flags);
    let master_base = base.filter(|_| with_data).map(|p| if p.pieces.is_empty() { p.data } else { p.pieces.into_iter().min_by_key(|x| x.lang).unwrap().data });
    // where each bank of new clips goes, and under which name: one per bank of the game, and one more
    // where a whole bank of a mod sits below the clips
    let placed: Vec<(Vec<String>, u64, [u8; 32])> = sources
        .iter()
        .map(|s| {
            let name = match &s.base {
                Some((d, _)) => format!("{}/{:016x}/{:02x}{:02x}{:02x}{:02x}", crate::overlay::BANK_NAME, s.bank, d[0], d[1], d[2], d[3]),
                None => format!("{}/{:016x}", crate::overlay::BANK_NAME, s.bank),
            };
            let mut h = Sha256::new();
            h.update(overlay_digest);
            h.update(name.as_bytes());
            (s.bundles.clone(), hash_name(&name), h.finalize().into())
        })
        .collect();
    let overlay = std::sync::Arc::new(Overlay { bundle: bundle.clone(), master: name, master_base, clips, sources, made: Made::default() });
    let recipe = |part| Some(Recipe { overlay: Some(part), ..Default::default() });
    let mut m = Planned { recipe: recipe(Part::Master(overlay.clone())), ..Planned::new(master_type, name, flags, Vec::new(), owner.clone()) };
    m.digest = master_digest;
    out.bundles.entry(bundle).or_default().push(m);
    for (i, (bundles, bank_name, digest)) in placed.into_iter().enumerate() {
        for at in bundles {
            let mut b = Planned { recipe: recipe(Part::Bank(overlay.clone(), i)), ..Planned::new(hash_name("timpani_bank"), bank_name, 0, Vec::new(), owner.clone()) };
            b.digest = digest;
            out.bundles.entry(at).or_default().push(b);
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::library::ProfileEntry;
    use crate::testutil::{put, spaced_tempdir};

    const VANILLA_BODY_HEX: &str = "1b4c4a0102450200020003000434000000250102003a0101004700010018323032302d31322d32322030393a33333a31341b4255494c445f444154455f494e464f524d4154494f4e075f4700";

    /// Installs a mod whose one resource is `lua/#..01` in bundle `..aa`, from `kind` = data/bytecode/source.
    fn add_mod(t: &std::path::Path, lib: &Library, id: &str, kind: &str, bytes: &[u8]) {
        let d = t.join(format!("stage-{id}"));
        let json = format!(
            r##"{{"obsidian":1,"id":"{id}","version":"1.0.0","name":{{"en":"{id}"}},
               "resources":[{{"type":"lua","name":"#0000000000000001","bundle":"00000000000000aa","{kind}":"r.bin"}}]}}"##
        );
        put(&d, "obsidian.json", json.as_bytes());
        put(&d, "r.bin", bytes);
        lib.install(&d).unwrap();
    }

    fn profile(ids: &[(&str, bool)]) -> Profile {
        Profile { mods: ids.iter().map(|(id, on)| ProfileEntry { id: id.to_string(), enabled: *on, folder: None }).collect(), ..Default::default() }
    }

    #[test]
    fn a_requirement_off_or_missing_is_named_and_the_mod_still_counts() {
        let p = profile(&[("base", false), ("top", true), ("lone", true), ("ok", true), ("lib", true)]);
        let requires = |id: &str| match id {
            "top" => Some(vec!["base".to_string()]),
            "lone" => Some(vec!["lib".to_string(), "gone".to_string()]),
            "ok" => Some(vec!["lib".to_string()]),
            "base" | "lib" => Some(vec![]),
            _ => None,
        };
        let unmet = unmet_requirements(&p, &requires);
        assert_eq!(unmet, vec![("top".to_string(), "base".to_string()), ("lone".to_string(), "gone".to_string())]);
    }

    fn hex(s: &str) -> Vec<u8> {
        (0..s.len()).step_by(2).map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap()).collect()
    }

    #[test]
    fn later_mod_wins_and_conflict_is_recorded() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        add_mod(t.path(), &lib, "first", "data", b"one");
        add_mod(t.path(), &lib, "second", "data", b"two");
        let c = compose(&lib, &profile(&[("first", true), ("second", true)])).unwrap();
        assert_eq!(c.bundles["00000000000000aa"][0].data, b"two");
        assert_eq!(c.conflicts.len(), 1);
        assert_eq!((c.conflicts[0].winner.as_str(), c.conflicts[0].losers.clone()), ("second", vec!["first".to_string()]));
    }

    /// A unit with no geometry, a graph of one node and one mesh that uses this geometry id. Id 1 is
    /// already one too many.
    fn broken_unit(geometry: u32) -> Vec<u8> {
        let mut words = vec![144, 0, 0, 1];
        words.extend([0u32; 15]);
        words.extend((0..16).map(|i| if i % 5 == 0 { 1f32.to_bits() } else { 0 }));
        words.extend([0, 0xABCD_EF01, 1, 0x7f84_df59, 0, geometry, 0, 3]);
        words.iter().flat_map(|w| w.to_le_bytes()).collect()
    }

    /// Installs a mod with one model, in two bundles.
    fn add_model_mod(t: &std::path::Path, lib: &Library, id: &str, payload: &str, bytes: &[u8]) {
        let d = t.join(format!("stage-{id}"));
        let json = format!(
            r##"{{"obsidian":1,"id":"{id}","version":"1.0.0","name":{{"en":"{id}"}},"resources":[
               {{"type":"unit","name":"test/helmet","bundle":"00000000000000aa",{payload}}},
               {{"type":"unit","name":"test/helmet","bundle":"00000000000000bb",{payload}}}]}}"##
        );
        put(&d, "obsidian.json", json.as_bytes());
        put(&d, "helmet.unit", bytes);
        lib.install(&d).unwrap();
    }

    #[test]
    fn a_broken_model_stops_the_deploy_and_is_named() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        add_model_mod(t.path(), &lib, "whole", r#""data":"helmet.unit""#, &broken_unit(2));
        add_model_mod(t.path(), &lib, "pieces", r#""variants":[{"lang":0,"data":"helmet.unit"}]"#, &broken_unit(2));
        for id in ["whole", "pieces"] {
            let p = profile(&[(id, true)]);
            let refused = |r: Result<Composition>| match r {
                Err(ObsidianError::BrokenModel { mod_id, file, why }) => {
                    assert_eq!((mod_id.as_str(), file.as_str()), (id, "helmet.unit"));
                    assert!(why.contains("geometry id 2"), "{why}");
                }
                other => panic!("{id}: {other:?}"),
            };
            refused(compose(&lib, &p));
            refused(compose_lazy(&lib, &p, None, &|_, _, _| {}));
            assert!(plan(&lib, &p).is_ok(), "the window still shows the library");
            assert!(compose(&lib, &profile(&[(id, false)])).is_ok(), "off, it stops nothing");
        }
    }

    #[test]
    fn a_broken_model_under_another_mod_stops_nothing() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        add_model_mod(t.path(), &lib, "broken", r#""data":"helmet.unit""#, &broken_unit(2));
        // Not a unit the check can read: left alone.
        add_model_mod(t.path(), &lib, "over", r#""data":"helmet.unit""#, b"unreadable");
        let p = profile(&[("broken", true), ("over", true)]);
        assert!(compose(&lib, &p).is_ok());
        assert!(compose_lazy(&lib, &p, None, &|_, _, _| {}).is_ok());
        assert!(matches!(compose(&lib, &profile(&[("over", true), ("broken", true)])), Err(ObsidianError::BrokenModel { .. })));
    }

    #[test]
    fn the_same_data_in_two_mods_is_no_conflict() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        add_mod(t.path(), &lib, "first", "data", b"same");
        add_mod(t.path(), &lib, "second", "data", b"same");
        add_mod(t.path(), &lib, "third", "data", b"other");
        let both = profile(&[("first", true), ("second", true)]);
        assert!(compose(&lib, &both).unwrap().conflicts.is_empty());
        assert!(plan(&lib, &both).unwrap().conflicts.is_empty());
        let c = compose(&lib, &profile(&[("first", true), ("second", true), ("third", true)])).unwrap();
        assert_eq!(c.conflicts.len(), 1);
        assert_eq!(c.conflicts[0].losers, ["first", "second"], "both lose to data that differs");
        let c = compose(&lib, &profile(&[("third", true), ("first", true), ("second", true)])).unwrap();
        assert_eq!(c.conflicts[0].losers, ["third"], "the mod that matches the winner stays out of the list");
    }

    #[test]
    fn disabled_mods_contribute_nothing() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        add_mod(t.path(), &lib, "first", "data", b"one");
        assert!(compose(&lib, &profile(&[("first", false)])).unwrap().bundles.is_empty());
    }

    #[test]
    fn bytecode_is_wrapped_and_checked() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        add_mod(t.path(), &lib, "bc", "bytecode", &hex(VANILLA_BODY_HEX));
        add_mod(t.path(), &lib, "bad", "bytecode", &[0x1b, 0x4c, 0x4a, 0x02, 0x02]);
        let c = compose(&lib, &profile(&[("bc", true)])).unwrap();
        assert_eq!(&c.bundles["00000000000000aa"][0].data[..8], &[76, 0, 0, 0, 2, 0, 0, 0]);
        assert!(matches!(compose(&lib, &profile(&[("bad", true)])), Err(ObsidianError::InvalidBytecode(_))));
    }

    fn add_table_mod(t: &std::path::Path, lib: &Library, id: &str, table: &str, bytes: &[u8]) {
        let d = t.join(format!("stage-{id}"));
        let json = format!(
            r##"{{"obsidian":1,"id":"{id}","version":"1.0.0","name":{{"en":"{id}"}},
               "resources":[{{"type":"lua","name":"{table}","bundle":"00000000000000aa","source":"r.bin"}}]}}"##
        );
        put(&d, "obsidian.json", json.as_bytes());
        put(&d, "r.bin", bytes);
        lib.install(&d).unwrap();
    }

    #[test]
    fn mods_changing_a_generated_table_merge_instead_of_conflicting() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        let table = "lua/generated/settings_paths";
        add_table_mod(t.path(), &lib, "one", table, b"return { 'game', 'one' }");
        add_table_mod(t.path(), &lib, "two", table, b"return { 'game', 'two' }");
        add_table_mod(t.path(), &lib, "same", table, b"return { 'game', 'two' }");
        let p = profile(&[("one", true), ("two", true), ("same", true)]);
        let c = compose(&lib, &p).unwrap();
        assert!(c.conflicts.is_empty(), "{:?}", c.conflicts);
        let list = &c.bundles["00000000000000aa"];
        assert_eq!(list.len(), 3, "the same bytes need one script");
        let lua = hash_name("lua");
        let name = |id: &str| hash_name(&format!("obsidian/merged/{id}/{table}"));
        assert!(list.iter().any(|r| r.type_hash == lua && r.name_hash == name("one")));
        assert!(list.iter().any(|r| r.type_hash == lua && r.name_hash == name("two")));
        let merged = list.iter().find(|r| r.name_hash == hash_name(table)).unwrap();
        crate::lua::check_bytecode(crate::lua::unwrap_resource(&merged.data).unwrap()).unwrap();
        // A plan with no data says the same, so a deploy isn't called for after one.
        let planned = plan(&lib, &p).unwrap();
        let again = planned.bundles["00000000000000aa"].iter().find(|r| r.name_hash == hash_name(table)).unwrap();
        assert_eq!(again.digest, merged.digest);
    }

    #[test]
    fn one_mod_on_a_generated_table_stays_as_it_is_and_other_scripts_still_conflict() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        add_table_mod(t.path(), &lib, "one", "lua/generated/unit_paths", b"return { 'game' }");
        let c = compose(&lib, &profile(&[("one", true)])).unwrap();
        assert_eq!(c.bundles["00000000000000aa"].len(), 1);
        add_table_mod(t.path(), &lib, "a", "lua/settings/perk_settings", b"return 1");
        add_table_mod(t.path(), &lib, "b", "lua/settings/perk_settings", b"return 2");
        let c = compose(&lib, &profile(&[("a", true), ("b", true)])).unwrap();
        assert_eq!(c.conflicts.len(), 1);
    }

    #[test]
    fn source_resource_is_compiled_and_wrapped() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        add_mod(t.path(), &lib, "src", "source", b"return 1");
        let c = compose(&lib, &profile(&[("src", true)])).unwrap();
        let res = &c.bundles["00000000000000aa"][0].data;
        crate::lua::check_bytecode(crate::lua::unwrap_resource(res).unwrap()).unwrap();
    }

    #[test]
    fn a_lazy_compose_reads_back_to_what_a_full_one_gives() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        let d = t.path().join("stage-lazy");
        let json = r##"{"obsidian":1,"id":"lazy","version":"1.0.0","name":{"en":"lazy"},"resources":[
            {"type":"lua","name":"#0000000000000001","bundle":"00000000000000aa","source":"s.lua"},
            {"type":"texture","name":"#0000000000000002","bundle":"00000000000000aa","data":"t.bin"},
            {"type":"texture","name":"#0000000000000003","bundle":"00000000000000bb","variants":[
                {"lang":0,"data":"v0.bin","stream":"v0.stream"},{"lang":2,"data":"v2.bin"}]}]}"##;
        put(&d, "obsidian.json", json.as_bytes());
        put(&d, "s.lua", b"return 1");
        put(&d, "t.bin", b"texture");
        put(&d, "v0.bin", b"head");
        put(&d, "v0.stream", b"streamed");
        put(&d, "v2.bin", b"other");
        lib.install(&d).unwrap();
        let p = profile(&[("lazy", true)]);
        let full = compose(&lib, &p).unwrap();
        let lazy = compose_lazy(&lib, &p, None, &|_, _, _| {}).unwrap();
        assert!(lazy.bundles.values().flatten().all(|r| r.data.is_empty() && r.pieces.is_empty() && r.load.is_some()), "nothing is read");
        assert_eq!(lazy.bundles.keys().collect::<Vec<_>>(), full.bundles.keys().collect::<Vec<_>>());
        for (bundle, planned) in &lazy.bundles {
            let read: Vec<Planned> = planned.iter().cloned().map(|r| loaded(r).unwrap()).collect();
            assert_eq!(&read, &full.bundles[bundle], "{bundle}");
            let digests: Vec<_> = planned.iter().map(|r| r.digest).collect();
            assert_eq!(digests, read.iter().map(|r| r.digest).collect::<Vec<_>>(), "the digests are known before reading");
        }
    }

    #[test]
    fn a_game_in_english_gets_variant_0_of_a_texture_alone() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        let d = t.path().join("stage-tex");
        let json = r##"{"obsidian":1,"id":"tex","version":"1.0.0","name":{"en":"tex"},"resources":[
            {"type":"texture","name":"#0000000000000003","bundle":"00000000000000bb","variants":[{"lang":0,"data":"v0.bin"},{"lang":32,"data":"v32.bin"}]},
            {"type":"material","name":"#0000000000000004","bundle":"00000000000000bb","variants":[{"lang":0,"data":"v0.bin"},{"lang":32,"data":"v32.bin"}]}]}"##;
        put(&d, "obsidian.json", json.as_bytes());
        put(&d, "v0.bin", b"base");
        put(&d, "v32.bin", b"other");
        lib.install(&d).unwrap();
        let p = profile(&[("tex", true)]);
        let contents = t.path().join("library/steamapps/common/Helldivers/contents");
        std::fs::create_dir_all(&contents).unwrap();
        let langs = |c: &Composition, kind: &str| -> Vec<u32> { c.bundles["00000000000000bb"].iter().find(|r| r.type_hash == hash_name(kind)).unwrap().pieces.iter().map(|x| x.lang).collect() };
        let manifest = |lang: &str| put(&t.path().join("library/steamapps"), "appmanifest_394510.acf", format!("\"AppState\"\n{{\n\t\"UserConfig\"\n\t{{\n\t\t\"language\"\t\t\"{lang}\"\n\t}}\n}}\n").as_bytes());
        manifest("english");
        let c = compose_for(&lib, &p, Some(&contents)).unwrap();
        assert_eq!(langs(&c, "texture"), [0]);
        assert_eq!(langs(&c, "material"), [0, 32], "only textures are trimmed");
        let planned = plan_for(&lib, &p, Some(&contents)).unwrap();
        let digest = |c: &Composition| c.bundles["00000000000000bb"].iter().find(|r| r.type_hash == hash_name("texture")).unwrap().digest;
        assert_eq!(digest(&planned), digest(&c), "the plan has the digest of what a deploy writes");
        manifest("french");
        let c = compose_for(&lib, &p, Some(&contents)).unwrap();
        assert_eq!(langs(&c, "texture"), [0, 32]);
        assert_ne!(digest(&plan_for(&lib, &p, Some(&contents)).unwrap()), digest(&planned), "another language is a change waiting");
    }

    #[test]
    fn source_error_names_the_mod_and_file() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        add_mod(t.path(), &lib, "src", "source", b"return (");
        match compose(&lib, &profile(&[("src", true)])) {
            Err(ObsidianError::CompileFailed { chunk, .. }) => assert_eq!(chunk, "src/r.bin"),
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn deploy_options_filter_resources() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        let d = t.path().join("stage");
        put(&d, "obsidian.json", br##"{"obsidian":1,"id":"opt","version":"1.0.0","name":{"en":"o"},
            "options":[{"id":"sky","type":"choice","default":"day","choices":["day","night"]}],
            "resources":[
              {"type":"lua","name":"#0000000000000001","bundle":"00000000000000aa","data":"day.bin","when":{"sky":"day"}},
              {"type":"lua","name":"#0000000000000001","bundle":"00000000000000aa","data":"night.bin","when":{"sky":"night"}}]}"##);
        put(&d, "day.bin", b"day");
        put(&d, "night.bin", b"night");
        lib.install(&d).unwrap();
        let mut p = profile(&[("opt", true)]);
        let c = compose(&lib, &p).unwrap();
        assert_eq!(c.bundles["00000000000000aa"].iter().map(|r| r.data.as_slice()).collect::<Vec<_>>(), vec![b"day".as_slice()]);
        assert!(c.conflicts.is_empty(), "an option switched off never reports a conflict");
        p.options.insert("opt".into(), [("sky".to_string(), serde_json::json!("night"))].into());
        assert_eq!(compose(&lib, &p).unwrap().bundles["00000000000000aa"][0].data, b"night");
    }

    #[test]
    fn reserved_resource_is_refused() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        let d = t.path().join("stage");
        put(&d, "obsidian.json", br##"{"obsidian":1,"id":"grab","version":"1.0.0","name":{"en":"g"},
            "resources":[{"type":"lua","name":"foundation/lua/build_date_information","bundle":"9cf71054ea26dddf","data":"r.bin"}]}"##);
        put(&d, "r.bin", b"x");
        lib.install(&d).unwrap();
        let e = compose(&lib, &profile(&[("grab", true)])).unwrap_err();
        assert!(matches!(e, ObsidianError::ReservedResource { ref mod_id, .. } if mod_id == "grab"), "{e}");
    }

    #[test]
    fn missing_mod_is_an_error() {
        let t = spaced_tempdir();
        let lib = Library::open(&t.path().join("data")).unwrap();
        assert!(matches!(compose(&lib, &profile(&[("ghost", true)])), Err(ObsidianError::ModMissing(_))));
    }
}
