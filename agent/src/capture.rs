//! Opt-in file collection. No global disk scanning, recording or online calls.
//! Source paths and relative save names remain local; public reports use UUIDs.
use crate::{archive, discovery::vdf, process, storage::Database};
use anyhow::{bail, ensure, Context, Result};
use rusqlite::{params, OptionalExtension};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File, OpenOptions},
    io::{BufReader, Cursor, Read, Write},
    path::{Component, Path, PathBuf},
    time::{Duration, UNIX_EPOCH},
};
use uuid::Uuid;

pub(crate) const SCHEMA: &str = "
CREATE TABLE capture_sources(id TEXT PRIMARY KEY, kind TEXT NOT NULL, game_id TEXT REFERENCES games(id),
 profile_id TEXT REFERENCES profiles(id), installation_id TEXT REFERENCES installations(id),
 root TEXT NOT NULL, selection_json TEXT NOT NULL, enabled INTEGER NOT NULL CHECK(enabled IN (0,1)),
 UNIQUE(kind,root,selection_json));
CREATE TABLE capture_entries(id TEXT PRIMARY KEY,source_id TEXT NOT NULL REFERENCES capture_sources(id),
 file_key TEXT NOT NULL, game_id TEXT NOT NULL REFERENCES games(id), asset_id TEXT NOT NULL REFERENCES media(id),
 signature TEXT NOT NULL,captured_at INTEGER,time_source TEXT NOT NULL, observed_at INTEGER NOT NULL,
 UNIQUE(source_id,file_key,signature));
CREATE TABLE capture_pending(source_id TEXT NOT NULL REFERENCES capture_sources(id),media_game_id TEXT NOT NULL,
 file_count INTEGER NOT NULL, PRIMARY KEY(source_id,media_game_id));
CREATE TABLE capture_thumbnails(game_id TEXT NOT NULL, sha256 TEXT NOT NULL, jpeg BLOB NOT NULL,
 PRIMARY KEY(game_id,sha256),FOREIGN KEY(game_id,sha256) REFERENCES objects(game_id,sha256));
CREATE TABLE capture_versions(id TEXT PRIMARY KEY, source_id TEXT NOT NULL REFERENCES capture_sources(id),
 game_id TEXT NOT NULL REFERENCES games(id),profile_id TEXT REFERENCES profiles(id),
 installation_id TEXT REFERENCES installations(id),created_at INTEGER NOT NULL,fingerprint TEXT NOT NULL,
 file_count INTEGER NOT NULL, total_bytes INTEGER NOT NULL);
CREATE INDEX capture_versions_by_source ON capture_versions(source_id,created_at);
CREATE TABLE capture_version_files(version_id TEXT NOT NULL REFERENCES capture_versions(id),
 relative_name TEXT NOT NULL,asset_id TEXT NOT NULL REFERENCES save_snapshots(id),
 PRIMARY KEY(version_id,relative_name));
CREATE TRIGGER capture_entry_insert AFTER INSERT ON capture_entries BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('media_event',new.id,'created'); END;
CREATE TRIGGER capture_entry_update AFTER UPDATE ON capture_entries BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('media_event',new.id,'updated'); END;
CREATE TRIGGER capture_version_insert AFTER INSERT ON capture_versions BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('save_version',new.id,'created'); END;
PRAGMA user_version=4;";

const MAX_FILES: usize = 10_000;
const MAX_SAVES: usize = 2048;
const MAX_SAVE_BYTES: u64 = 2 * 1024 * 1024 * 1024;
const MAX_INPUT: u64 = 32 * 1024 * 1024;
const MAX_OBJECT: u64 = 8 * 1024 * 1024 * 1024;
const MAX_DEPTH: usize = 12;
const STABLE_SECONDS: u64 = 2;

#[derive(Debug, Clone, Serialize)]
pub struct Source {
    pub id: String,
    pub kind: String,
    pub game_id: Option<String>,
    pub profile_id: Option<String>,
    pub installation_id: Option<String>,
    #[serde(skip)]
    root: PathBuf,
    #[serde(skip)]
    selection: Vec<String>,
    pub enabled: bool,
}
#[derive(Debug, Default, Serialize)]
pub struct Report {
    pub source_id: String,
    pub discovered: usize,
    pub archived: usize,
    pub unchanged: usize,
    pub deferred: usize,
    pub pending: BTreeMap<String, usize>,
    pub errors: usize,
    pub thumbnails: usize,
    pub thumbnail_unavailable: usize,
    pub version_id: Option<String>,
}
#[derive(Debug, Clone, PartialEq, Eq)]
struct Stamp {
    len: u64,
    modified_ns: u128,
}
impl Stamp {
    fn signature(&self) -> String {
        format!("{}:{}", self.len, self.modified_ns)
    }
    fn seconds(&self) -> Option<i64> {
        i64::try_from(self.modified_ns / 1_000_000_000).ok()
    }
}
#[derive(Debug, Clone)]
struct Item {
    relative: String,
    stamp: Stamp,
    game: Option<String>,
    steam_id: Option<String>,
    captured: Option<i64>,
    time_source: &'static str,
}
fn hash_text(s: &str) -> String {
    format!("{:x}", Sha256::digest(s.as_bytes()))
}
fn save_kind(kind: &str) -> bool {
    matches!(kind, "save" | "config")
}
fn media_kind(kind: &str) -> bool {
    matches!(kind, "screenshot" | "recording" | "steam")
}
fn safe_relative(s: &str) -> bool {
    !s.is_empty()
        && s.len() <= 2048
        && s.split('/').all(|p| {
            !p.is_empty()
                && p != "."
                && p != ".."
                && !p.ends_with([' ', '.'])
                && !p.contains(['\\', ':', '\0', '<', '>', '"', '|', '?', '*'])
                && !p.bytes().any(|b| b < 32)
                && !matches!(
                    p.split('.')
                        .next()
                        .unwrap_or("")
                        .to_ascii_uppercase()
                        .as_str(),
                    "CON"
                        | "PRN"
                        | "AUX"
                        | "NUL"
                        | "COM1"
                        | "COM2"
                        | "COM3"
                        | "COM4"
                        | "COM5"
                        | "COM6"
                        | "COM7"
                        | "COM8"
                        | "COM9"
                        | "LPT1"
                        | "LPT2"
                        | "LPT3"
                        | "LPT4"
                        | "LPT5"
                        | "LPT6"
                        | "LPT7"
                        | "LPT8"
                        | "LPT9"
                )
        })
}
fn relative(root: &Path, path: &Path) -> Result<String> {
    let p = path.strip_prefix(root)?;
    let parts = p
        .components()
        .map(|c| match c {
            Component::Normal(x) => x.to_str().context("non-UTF8 source path"),
            _ => bail!("unsafe relative path"),
        })
        .collect::<Result<Vec<_>>>()?;
    let s = parts.join("/");
    ensure!(safe_relative(&s), "unsafe relative path");
    Ok(s)
}
fn redirected(m: &fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        m.file_type().is_symlink() || m.file_attributes() & 0x400 != 0
    }
    #[cfg(not(windows))]
    {
        m.file_type().is_symlink()
    }
}
fn check_root(path: &Path, managed: &Path) -> Result<PathBuf> {
    let m = fs::symlink_metadata(path)?;
    ensure!(
        m.is_dir() && !redirected(&m),
        "source must be a normal directory"
    );
    let root = path.canonicalize()?;
    let managed = managed.canonicalize()?;
    ensure!(
        !root.starts_with(&managed) && !managed.starts_with(&root),
        "source overlaps Agent storage"
    );
    ensure!(
        root.parent().and_then(Path::parent).is_some(),
        "whole volume source refused"
    );
    for var in [
        "HOME",
        "USERPROFILE",
        "APPDATA",
        "LOCALAPPDATA",
        "WINDIR",
        "SystemRoot",
        "ProgramData",
    ] {
        if let Some(v) = std::env::var_os(var) {
            if let Ok(p) = PathBuf::from(v).canonicalize() {
                ensure!(
                    root != p && !p.starts_with(&root),
                    "broad personal/system source refused"
                );
                if matches!(var, "WINDIR" | "SystemRoot") {
                    ensure!(!root.starts_with(&p), "system source refused");
                }
            }
        }
    }
    ensure!(root.to_str().is_some(), "non-UTF8 root");
    let leaf = root
        .file_name()
        .and_then(|x| x.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    ensure!(
        !matches!(
            leaf.as_str(),
            "documents"
                | "downloads"
                | "desktop"
                | "appdata"
                | "roaming"
                | "local"
                | "userdata"
                | "steam"
                | "saved games"
                | "games"
                | "program files"
                | "program files (x86)"
        ),
        "select a game-specific directory, not a broad source"
    );
    Ok(root)
}
fn checked_path(root: &Path, rel: &str) -> Result<PathBuf> {
    ensure!(safe_relative(rel), "unsafe relative path");
    ensure!(
        root.canonicalize()? == root && !redirected(&fs::symlink_metadata(root)?),
        "source root changed"
    );
    let mut p = root.to_path_buf();
    for c in rel.split('/') {
        p.push(c);
        let m = fs::symlink_metadata(&p)?;
        ensure!(!redirected(&m), "redirected source refused");
    }
    ensure!(p.canonicalize()? == p, "source path redirected");
    Ok(p)
}
fn stamp(path: &Path) -> Result<Stamp> {
    let m = fs::symlink_metadata(path)?;
    ensure!(
        m.is_file() && !redirected(&m) && m.len() > 0 && m.len() <= MAX_OBJECT,
        "invalid source file"
    );
    Ok(Stamp {
        len: m.len(),
        modified_ns: m.modified()?.duration_since(UNIX_EPOCH)?.as_nanos(),
    })
}
fn sensitive(rel: &str) -> bool {
    rel.split('/').any(|p| {
        let p = p.to_ascii_lowercase();
        p.starts_with('.')
            || [
                "credential",
                "password",
                "cookie",
                "token",
                "login",
                "secret",
                "private_key",
                "wallet",
                "auth",
                "sessionstore",
                "browser",
            ]
            .iter()
            .any(|x| p.contains(x))
            || matches!(
                p.as_str(),
                "config.vdf"
                    | "agent.db"
                    | "userdata"
                    | "thumbnails"
                    | "cache"
                    | "logs"
                    | "temp"
                    | "tmp"
            )
            || p.ends_with(".key")
            || p.ends_with(".pem")
            || p.ends_with(".pfx")
    })
}
fn allowed(rel: &str, kind: &str, exact: bool) -> bool {
    if !safe_relative(rel) || sensitive(rel) {
        return false;
    }
    let path = Path::new(rel);
    if archive::allowed_source(path, if kind == "steam" { "screenshot" } else { kind }).is_err() {
        return false;
    }
    if save_kind(kind) && !exact {
        return matches!(
            path.extension()
                .and_then(|x| x.to_str())
                .unwrap_or("")
                .to_ascii_lowercase()
                .as_str(),
            "sav"
                | "save"
                | "dat"
                | "bin"
                | "json"
                | "xml"
                | "ini"
                | "cfg"
                | "srm"
                | "state"
                | "bak"
                | "slot"
                | "es3"
        );
    }
    true
}
fn sources(db: &Database) -> Result<Vec<Source>> {
    let mut q=db.connection().prepare("SELECT id,kind,game_id,profile_id,installation_id,root,selection_json,enabled FROM capture_sources ORDER BY id")?;
    let out = q
        .query_map([], |r| {
            Ok((
                r.get(0)?,
                r.get(1)?,
                r.get(2)?,
                r.get(3)?,
                r.get(4)?,
                r.get::<_, String>(5)?,
                r.get::<_, String>(6)?,
                r.get::<_, bool>(7)?,
            ))
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    out.into_iter()
        .map(
            |(id, kind, game_id, profile_id, installation_id, root, sel, enabled)| {
                Ok(Source {
                    id,
                    kind,
                    game_id,
                    profile_id,
                    installation_id,
                    root: root.into(),
                    selection: serde_json::from_str(&sel)?,
                    enabled,
                })
            },
        )
        .collect()
}
pub fn list_sources(db: &Database) -> Result<Vec<Source>> {
    sources(db)
}
pub fn enable(db: &Database, id: &str, on: bool) -> Result<()> {
    ensure!(
        db.connection().execute(
            "UPDATE capture_sources SET enabled=?1 WHERE id=?2",
            params![on, id]
        )? == 1,
        "source not found"
    );
    Ok(())
}
pub struct SourceSpec<'a> {
    pub kind: &'a str,
    pub game: Option<&'a str>,
    pub profile: Option<&'a str>,
    pub installation: Option<&'a str>,
    pub root: &'a Path,
    pub selected: Vec<String>,
}
pub fn add_source(db: &Database, managed: &Path, spec: SourceSpec<'_>) -> Result<Source> {
    let SourceSpec {
        kind,
        game,
        profile,
        installation,
        root,
        mut selected,
    } = spec;
    ensure!(
        media_kind(kind) || save_kind(kind),
        "unsupported capture kind"
    );
    let root = check_root(root, managed)?;
    {
        let mut q = db
            .connection()
            .prepare("SELECT locator FROM sync_targets WHERE kind='folder'")?;
        for loc in q.query_map([], |r| r.get::<_, String>(0))? {
            let p = PathBuf::from(loc?);
            ensure!(
                !root.starts_with(&p) && !p.starts_with(&root),
                "capture source overlaps sync folder"
            );
        }
    }
    if kind == "steam" {
        ensure!(
            game.is_none() && installation.is_none() && profile.is_some() && selected.is_empty(),
            "Steam source requires one account profile"
        );
        let account: u32 = db
            .connection()
            .query_row(
                "SELECT local_account_id FROM steam_profiles WHERE profile_id=?1",
                [profile],
                |r| r.get(0),
            )
            .context("Steam profile not imported")?;
        ensure!(
            root.file_name().and_then(|x| x.to_str()) == Some("760")
                && root
                    .parent()
                    .and_then(Path::file_name)
                    .and_then(|x| x.to_str())
                    == Some(account.to_string().as_str())
                && root
                    .parent()
                    .and_then(Path::parent)
                    .and_then(Path::file_name)
                    .and_then(|x| x.to_str())
                    == Some("userdata"),
            "select exact Steam account 760 directory"
        );
    } else {
        let game = game.context("game required")?;
        ensure!(
            db.connection()
                .query_row("SELECT COUNT(*) FROM games WHERE id=?1", [game], |r| r
                    .get::<_, i64>(0))?
                == 1,
            "unknown game"
        );
        let resolved: Option<String> = if let Some(i) = installation {
            let (g,p):(String,Option<String>)=db.connection().query_row("SELECT i.game_id,NULLIF(d.profile_scope,'') FROM installations i LEFT JOIN install_details d ON i.id=d.installation_id WHERE i.id=?1",[i],|r|Ok((r.get(0)?,r.get(1)?)))?;
            ensure!(
                g == game && p.as_deref().is_none_or(|x| profile.is_none_or(|y| x == y)),
                "installation or profile mismatch"
            );
            p
        } else {
            None
        };
        if let Some(ref p) = resolved {
            // Validate and persist the resolved profile within this branch.
            if profile.is_none() {
                return add_source(
                    db,
                    managed,
                    SourceSpec {
                        kind,
                        game: Some(game),
                        profile: Some(p),
                        installation,
                        root: &root,
                        selected,
                    },
                );
            }
        }
        if let Some(p) = profile {
            ensure!(
                db.connection().query_row(
                    "SELECT COUNT(*) FROM profiles WHERE id=?1",
                    [p],
                    |r| r.get::<_, i64>(0)
                )? == 1,
                "unknown profile"
            )
        }
        if save_kind(kind) && profile.is_some() {
            ensure!(
                installation.is_some() && resolved.as_deref() == profile,
                "profile-specific save source requires its matching confirmed installation"
            )
        }
    }
    selected.sort();
    selected.dedup();
    ensure!(selected.len() <= MAX_SAVES, "too many selected files");
    for rel in &selected {
        ensure!(
            allowed(rel, kind, true),
            "unsafe or unsupported selected file"
        );
        stamp(&checked_path(&root, rel)?)?;
    }
    let sel = serde_json::to_string(&selected)?;
    let root_str = root.to_str().unwrap();
    let prior_sources = sources(db)?;
    for prior in &prior_sources {
        if prior.root == root && prior.kind == kind && prior.selection == selected {
            ensure!(
                prior.game_id.as_deref() == game
                    && prior.profile_id.as_deref() == profile
                    && prior.installation_id.as_deref() == installation,
                "source already belongs to another identity"
            );
            return Ok(prior.clone());
        }
        if save_kind(kind)
            && prior.kind == kind
            && prior.root == root
            && !prior.selection.is_empty()
            && !selected.is_empty()
        {
            ensure!(
                prior.game_id.as_deref() == game
                    && prior.profile_id.as_deref() == profile
                    && prior.installation_id.as_deref() == installation,
                "source already belongs to different identity"
            );
            db.connection().execute(
                "UPDATE capture_sources SET selection_json=?1 WHERE id=?2",
                params![sel, prior.id],
            )?;
            return sources(db)?
                .into_iter()
                .find(|x| x.id == prior.id)
                .context("updated source missing");
        }
        // Mixed capture folders are only safe when individually selected
        // files are disjoint; reject broad overlapping game assignments.
        if kind == prior.kind
            && media_kind(kind)
            && (root.starts_with(&prior.root) || prior.root.starts_with(&root))
            && (prior.game_id.as_deref() != game
                || prior.profile_id.as_deref() != profile
                || prior.installation_id.as_deref() != installation)
        {
            let disjoint = !selected.is_empty()
                && !prior.selection.is_empty()
                && !selected.iter().any(|a| {
                    prior
                        .selection
                        .iter()
                        .any(|b| root.join(a) == prior.root.join(b))
                });
            ensure!(
                disjoint,
                "overlapping media capture sources for different identities"
            );
        }
        if (save_kind(&prior.kind) || save_kind(kind))
            && (root.starts_with(&prior.root) || prior.root.starts_with(&root))
        {
            ensure!(
                prior.game_id.as_deref() == game
                    && prior.profile_id.as_deref() == profile
                    && prior.installation_id.as_deref() == installation,
                "overlapping source for different identity refused"
            );
        }
    }
    let id = Uuid::new_v4().to_string();
    db.connection().execute(
        "INSERT INTO capture_sources VALUES(?1,?2,?3,?4,?5,?6,?7,1)",
        params![id, kind, game, profile, installation, root_str, sel],
    )?;
    sources(db)?
        .into_iter()
        .find(|x| x.id == id)
        .context("new source missing")
}
// Rules 2026.12-r1. Exact file consent is checked by add_source. Auto-discovered
// residual folders have narrower signatures than a manually authorized save folder.
fn container_root(root: &Path) -> bool {
    root.parent().is_some_and(|p| {
        p.ends_with("wgs") && p.parent().is_some_and(|d| d.ends_with("SystemAppData"))
    })
}
fn container_file(relative: &str) -> bool {
    if relative.eq_ignore_ascii_case("containers.index") {
        return true;
    }
    let Some((dir, file)) = relative.split_once('/') else {
        return false;
    };
    let guid = |s: &str| s.len() == 32 && s.bytes().all(|c| c.is_ascii_hexdigit());
    guid(dir)
        && (guid(file)
            || file
                .to_ascii_lowercase()
                .strip_prefix("container.")
                .is_some_and(|n| !n.is_empty() && n.bytes().all(|c| c.is_ascii_digit())))
}
fn directory_match(root: &Path, rel: &str, kind: &str) -> bool {
    if kind != "save" {
        return allowed(rel, kind, false);
    }
    if !allowed(rel, kind, true) {
        return false;
    }
    let name = rel.to_ascii_lowercase();
    let path = root
        .to_string_lossy()
        .replace('\\', "/")
        .to_ascii_lowercase();
    let last = path.rsplit('/').next().unwrap_or("");
    let ext = Path::new(&name)
        .extension()
        .and_then(|x| x.to_str())
        .unwrap_or("");
    let direct = !name.contains('/');
    if path.contains("/stardewvalley/saves/") {
        return direct
            && (name == last
                || name == format!("{last}_old")
                || matches!(name.as_str(), "savegameinfo" | "savegameinfo_old"));
    }
    if path.contains("/eldenring/") && last.bytes().all(|x| x.is_ascii_digit()) {
        return direct && name.starts_with("er") && (ext == "sl2" || name.ends_with(".sl2.bak"));
    }
    if path.ends_with("/my games/skyrim special edition/saves") {
        return matches!(ext, "ess" | "skse");
    }
    if path.ends_with("/my games/fallout4/saves") {
        return matches!(ext, "fos" | "f4se");
    }
    if path.contains("/larian studios/baldur's gate 3/playerprofiles/")
        && path.contains("/savegames/story/")
    {
        return direct && ext == "lsv";
    }
    let leaf = name.rsplit('/').next().unwrap_or("");
    if ext.is_empty() {
        return ["slot", "save", "autosave", "quicksave"]
            .iter()
            .any(|prefix| {
                leaf.strip_prefix(prefix).is_some_and(|tail| {
                    tail.len() <= 12
                        && tail
                            .bytes()
                            .all(|c| c.is_ascii_digit() || matches!(c, b'_' | b'-'))
                })
            });
    }
    matches!(
        ext,
        "sl2" | "ess" | "fos" | "lsv" | "celeste" | "skse" | "f4se"
    ) || allowed(rel, kind, false)
}
// Bundle mode applies only to separately confirmed game-specific directories.
fn group_member(rel: &str) -> bool {
    let path = Path::new(rel);
    let ext = path
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    allowed(rel, "save", true)
        && matches!(
            ext.as_str(),
            "" | "sav"
                | "save"
                | "dat"
                | "bin"
                | "json"
                | "xml"
                | "ini"
                | "cfg"
                | "srm"
                | "state"
                | "bak"
                | "slot"
                | "es3"
                | "sl2"
                | "ess"
                | "fos"
                | "lsv"
                | "celeste"
                | "skse"
                | "f4se"
                | "history"
                | "menu_state"
                | "sokoban_status"
                | "old"
                | "backup"
                | "game"
                | "bytes"
                | "txt"
                | "vcfg"
                | "lst"
                | "s"
                | "dt"
                | "sgd"
                | "aws"
                | "png"
                | "jpg"
                | "jpeg"
                | "profile"
                | "idx"
                | "data"
                | "rpgsave"
                | "rmmzsave"
                | "sav2"
                | "db"
        )
}
fn walk(
    root: &Path,
    dir: &Path,
    kind: &str,
    depth: usize,
    items: &mut Vec<Item>,
    game: Option<&str>,
    visited: &mut usize,
) -> Result<()> {
    ensure!(depth <= MAX_DEPTH, "source nesting limit");
    for ent in fs::read_dir(dir)? {
        let ent = ent?;
        *visited += 1;
        ensure!(*visited <= MAX_FILES, "source scan limit");
        let p = ent.path();
        let rel = relative(root, &p)?;
        let m = fs::symlink_metadata(&p)?;
        if kind == "bundle" {
            let leaf = ent.file_name().to_string_lossy().to_ascii_lowercase();
            ensure!(!redirected(&m), "redirected group member");
            if m.is_file()
                && (leaf == "steam_autocloud.vdf"
                    || leaf == "desktop.ini"
                    || leaf.ends_with(".log"))
            {
                continue;
            }
            ensure!(
                !sensitive(&rel) && (m.is_dir() || (m.is_file() && group_member(&rel))),
                "unsupported group member"
            );
        }
        if kind == "save" && container_root(root) {
            ensure!(
                !redirected(&m)
                    && !sensitive(&rel)
                    && ((m.is_dir()
                        && rel.len() == 32
                        && rel.bytes().all(|x| x.is_ascii_hexdigit()))
                        || (m.is_file() && container_file(&rel) && allowed(&rel, kind, true))),
                "unsupported or incomplete WGS container"
            );
        }
        if redirected(&m) || sensitive(&rel) {
            continue;
        }
        if m.is_dir() {
            walk(root, &p, kind, depth + 1, items, game, visited)?
        } else if m.is_file()
            && (kind == "bundle"
                || (kind == "save" && container_root(root))
                || directory_match(root, &rel, kind))
        {
            let path = checked_path(root, &rel)?;
            if kind != "bundle" && !save_kind(kind) && m.len() == 0 {
                continue;
            }
            let stamp = stamp(&path)?;
            items.push(Item {
                relative: rel,
                captured: stamp.seconds(),
                time_source: "file_modified",
                stamp,
                game: game.map(str::to_owned),
                steam_id: None,
            });
        }
    }
    Ok(())
}
fn read_bounded(path: &Path) -> Result<Vec<u8>> {
    let m = fs::symlink_metadata(path)?;
    ensure!(
        m.is_file() && !redirected(&m) && m.len() <= MAX_INPUT,
        "input file invalid"
    );
    let mut b = Vec::new();
    File::open(path)?.take(MAX_INPUT + 1).read_to_end(&mut b)?;
    ensure!(b.len() as u64 <= MAX_INPUT, "input exceeds limit");
    Ok(b)
}
fn steam_index(root: &Path) -> BTreeMap<String, i64> {
    fn visit(o: &vdf::Object, out: &mut BTreeMap<String, Option<i64>>) {
        if let (Some(f), Some(g), Some(t)) =
            (o.text("filename"), o.text("gameid"), o.number("creation"))
        {
            let f = f.replace('\\', "/");
            if safe_relative(&f)
                && f.starts_with(&format!("{g}/screenshots/"))
                && g.parse::<u64>().is_ok()
                && t > 0
                && t <= i64::MAX as u64
            {
                let t = t as i64;
                out.entry(f)
                    .and_modify(|x| {
                        if *x != Some(t) {
                            *x = None
                        }
                    })
                    .or_insert(Some(t));
            }
        }
        for (_, v) in &o.0 {
            if let Some(o) = v.object() {
                visit(o, out)
            }
        }
    }
    let result = checked_path(root, "screenshots.vdf")
        .and_then(|p| read_bounded(&p))
        .and_then(|b| vdf::text(&b));
    let mut out = BTreeMap::new();
    if let Ok(o) = result {
        visit(&o, &mut out)
    }
    out.into_iter()
        .filter_map(|(k, v)| v.map(|v| (k, v)))
        .collect()
}
fn linked_game(db: &Database, profile: &str, id: &str) -> Result<Option<String>> {
    // Steam retail AppID and non-Steam long GameID have different identities.
    let mut q=db.connection().prepare("SELECT DISTINCT game_id FROM identities WHERE (lower(provider)='steam' AND product_id=?1 AND scope='') OR (lower(provider)='steamshortcut' AND scope=?2 AND product_id=?1)")?;
    let v = q
        .query_map(params![id, profile], |r| r.get::<_, String>(0))?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(if v.len() == 1 {
        v.into_iter().next()
    } else {
        None
    })
}
fn enumerate(db: &Database, s: &Source) -> Result<Vec<Item>> {
    let root = &s.root;
    ensure!(
        root.canonicalize()? == *root && !redirected(&fs::symlink_metadata(root)?),
        "source root changed"
    );
    let mut items = Vec::new();
    if s.kind == "steam" {
        let index = steam_index(root);
        // Steam can create a 760 index before the first screenshot directory.
        if !root.join("remote").try_exists()? {
            return Ok(items);
        }
        let remote = checked_path(root, "remote")?;
        let mut visited = 0;
        for group in fs::read_dir(remote)? {
            let group = group?;
            visited += 1;
            ensure!(visited <= MAX_FILES, "source scan limit");
            let id = group.file_name().to_string_lossy().into_owned();
            if id.parse::<u64>().is_err() || id.len() > 20 {
                continue;
            }
            let rel = format!("remote/{id}/screenshots");
            let Ok(dir) = checked_path(root, &rel) else {
                continue;
            };
            if !dir.is_dir() {
                continue;
            }
            let game = linked_game(
                db,
                s.profile_id.as_deref().context("missing Steam profile")?,
                &id,
            )?;
            for ent in fs::read_dir(dir)? {
                let ent = ent?;
                visited += 1;
                ensure!(visited <= MAX_FILES, "source scan limit");
                let p = ent.path();
                let rel = relative(root, &p)?;
                let m = fs::symlink_metadata(&p)?;
                if !m.is_file() || redirected(&m) || !allowed(&rel, "steam", false) {
                    continue;
                }
                let path = checked_path(root, &rel)?;
                if m.len() == 0 {
                    continue;
                }
                let stamp = stamp(&path)?;
                let indexed = index.get(rel.strip_prefix("remote/").unwrap()).copied();
                items.push(Item {
                    relative: rel,
                    captured: indexed.or(stamp.seconds()),
                    time_source: if indexed.is_some() {
                        "steam_index"
                    } else {
                        "file_modified"
                    },
                    stamp,
                    game: game.clone(),
                    steam_id: Some(id.clone()),
                });
            }
        }
    } else if s.selection.is_empty() {
        let bundle = s.kind == "save"
            && !container_root(root)
            && db.connection().query_row(
                "SELECT EXISTS(SELECT 1 FROM meta WHERE key=?1 AND value='1')",
                [format!("desktop.bundle.{}", s.id)],
                |r| r.get::<_, bool>(0),
            )?;
        walk(
            root,
            root,
            if bundle { "bundle" } else { &s.kind },
            0,
            &mut items,
            s.game_id.as_deref(),
            &mut 0,
        )?;
    } else {
        for rel in &s.selection {
            // Missing selected save is an error, not an empty/deleted snapshot.
            let path = checked_path(root, rel)?;
            let stamp = stamp(&path)?;
            items.push(Item {
                relative: rel.clone(),
                captured: stamp.seconds(),
                time_source: "file_modified",
                stamp,
                game: s.game_id.clone(),
                steam_id: None,
            });
        }
    }
    if s.kind == "save" && container_root(root) {
        ensure!(
            s.selection.is_empty()
                && items
                    .iter()
                    .any(|x| x.relative.eq_ignore_ascii_case("containers.index")),
            "missing WGS index"
        );
        let mut sets = BTreeMap::new();
        for item in &items {
            ensure!(item.stamp.len > 0, "empty WGS item");
            if let Some((group, name)) = item.relative.split_once('/') {
                let flags = sets.entry(group).or_insert(0);
                *flags |= if name.to_ascii_lowercase().starts_with("container.") {
                    1
                } else {
                    2
                };
            }
        }
        ensure!(
            !sets.is_empty() && sets.values().all(|n| *n == 3),
            "incomplete WGS set"
        );
    }
    items.sort_by(|a, b| a.relative.cmp(&b.relative));
    ensure!(items.len() <= MAX_FILES, "source file limit");
    if save_kind(&s.kind) {
        ensure!(
            items.len() <= MAX_SAVES
                && items.iter().map(|x| x.stamp.len).sum::<u64>() <= MAX_SAVE_BYTES,
            "save snapshot limits exceeded"
        )
    }
    Ok(items)
}

#[derive(Default)]
pub struct Collector {
    seen: BTreeMap<(String, String), (Stamp, std::time::Instant)>,
    snapshot_checks: BTreeMap<String, (String, std::time::Instant)>,
}
impl Collector {
    pub fn new() -> Self {
        Self::default()
    }
    fn stable(&mut self, s: &Source, i: &Item, now: std::time::Instant) -> bool {
        let key = (s.id.clone(), i.relative.clone());
        if let Some((prior, first)) = self.seen.get(&key) {
            if prior == &i.stamp {
                return now.duration_since(*first) >= Duration::from_secs(STABLE_SECONDS);
            }
        }
        self.seen.insert(key, (i.stamp.clone(), now));
        false
    }
    pub fn scan(
        &mut self,
        db: &mut Database,
        managed: &Path,
        only: Option<&str>,
        now: i64,
    ) -> Result<Vec<Report>> {
        let sources = sources(db)?;
        let saves_only = only == Some("saves");
        if let Some(id) = only.filter(|_| !saves_only) {
            ensure!(
                sources.iter().any(|s| s.id == id && s.enabled),
                "enabled source not found"
            )
        }
        let selected = sources
            .into_iter()
            .filter(|s| {
                s.enabled
                    && (if saves_only {
                        s.kind == "save"
                    } else {
                        only.is_none_or(|id| id == s.id)
                    })
            })
            .collect::<Vec<_>>();
        let instant = std::time::Instant::now();
        let mut reports = Vec::new();
        for s in selected {
            let mut r = Report {
                source_id: s.id.clone(),
                ..Default::default()
            };
            let mut failure = "unavailable";
            match check_root(&s.root, managed).and_then(|p| {
                ensure!(p == s.root, "source root redirected");
                enumerate(db, &s)
            }) {
                Ok(items) => {
                    r.discovered = items.len();
                    let keys = items
                        .iter()
                        .map(|i| i.relative.as_str())
                        .collect::<BTreeSet<_>>();
                    self.seen
                        .retain(|(id, rel), _| id != &s.id || keys.contains(rel.as_str()));
                    if save_kind(&s.kind) && !game_quiet(db, &s).unwrap_or(false) {
                        self.seen.retain(|(id, _), _| id != &s.id);
                        self.snapshot_checks.remove(&s.id);
                        r.deferred = items.len();
                        db.connection().execute("INSERT INTO meta(key,value) VALUES(?1,?2) ON CONFLICT(key) DO UPDATE SET value=excluded.value WHERE value!=excluded.value",params![format!("desktop.scan.{}",s.id),format!("busy:{}",r.discovered)])?;
                        reports.push(r);
                        continue;
                    }
                    let stable = items
                        .iter()
                        .map(|i| self.stable(&s, i, instant))
                        .collect::<Vec<_>>();
                    if save_kind(&s.kind) {
                        if !items.is_empty() && stable.iter().all(|v| *v) {
                            let stat_key = hash_text(&serde_json::to_string(
                                &items
                                    .iter()
                                    .map(|i| (&i.relative, i.stamp.signature()))
                                    .collect::<Vec<_>>(),
                            )?);
                            if self.snapshot_checks.get(&s.id).is_some_and(|(k, t)| {
                                k == &stat_key
                                    && instant.duration_since(*t) < Duration::from_secs(300)
                            }) {
                                r.unchanged = items.len();
                            } else if snapshot(db, managed, &s, &items, now, &mut r).is_err() {
                                failure = "unstable";
                                self.snapshot_checks.remove(&s.id);
                                r.errors += 1
                            } else {
                                self.snapshot_checks
                                    .insert(s.id.clone(), (stat_key, instant));
                            }
                        } else {
                            r.deferred = items.len()
                        }
                    } else {
                        for (i, stable) in items.iter().zip(stable) {
                            if i.game.is_none() {
                                if let Some(id) = &i.steam_id {
                                    *r.pending.entry(id.clone()).or_default() += 1
                                };
                                continue;
                            }
                            if !stable {
                                r.deferred += 1;
                                continue;
                            }
                            if capture_media(db, managed, &s, i, now, &mut r).is_err() {
                                r.errors += 1
                            }
                        }
                        let tx = db.connection_mut().transaction()?;
                        tx.execute("DELETE FROM capture_pending WHERE source_id=?1", [&s.id])?;
                        for (id, count) in &r.pending {
                            tx.execute(
                                "INSERT INTO capture_pending VALUES(?1,?2,?3)",
                                params![s.id, id, count],
                            )?;
                        }
                        tx.commit()?;
                    }
                }
                Err(e) => {
                    r.errors += 1;
                    self.snapshot_checks.remove(&s.id);
                    self.seen.retain(|(id, _), _| id != &s.id);
                    if let Some(io) = e.downcast_ref::<std::io::Error>() {
                        failure = match io.kind() {
                            std::io::ErrorKind::NotFound => "offline",
                            std::io::ErrorKind::PermissionDenied => "denied",
                            _ => "unavailable",
                        }
                    } else if e.to_string().contains("limit") {
                        failure = "limit";
                    } else if e.to_string().contains("group member")
                        || e.to_string().contains("WGS")
                    {
                        failure = "unsupported";
                    }
                }
            }
            let state = if r.errors > 0 {
                failure
            } else if r.deferred > 0 {
                "waiting"
            } else if r.discovered == 0 {
                "empty"
            } else {
                "ready"
            };
            db.connection().execute("INSERT INTO meta(key,value) VALUES(?1,?2) ON CONFLICT(key) DO UPDATE SET value=excluded.value WHERE value!=excluded.value",params![format!("desktop.scan.{}",s.id),format!("{}:{}",state,r.discovered)])?;
            reports.push(r);
        }
        Ok(reports)
    }
}
fn game_quiet(db: &Database, s: &Source) -> Result<bool> {
    let game = s.game_id.as_deref().context("game required")?;
    let rules = db.rules()?;
    let game_rules = rules
        .iter()
        .filter(|(_, g)| g.game_id == game)
        .collect::<Vec<_>>();
    if game_rules.is_empty() {
        // A trace-only work has no known executable. Permit stable snapshots only for
        // enabled traces that have never had an installation. Disabled games stay off.
        return Ok(s.profile_id.is_none() && s.installation_id.is_none() && db.connection().query_row(
            "SELECT EXISTS(SELECT 1 FROM games g WHERE (EXISTS(SELECT 1 FROM meta m WHERE m.value=g.id AND m.key GLOB 'desktop.trace.*') OR EXISTS(SELECT 1 FROM identities i WHERE i.game_id=g.id AND i.provider='MicrosoftStore')) AND g.enabled=1 AND g.id=?1 AND NOT EXISTS(SELECT 1 FROM installations i WHERE i.game_id=g.id) AND NOT EXISTS(SELECT 1 FROM sessions s WHERE s.game_id=g.id AND s.end_reason IS NULL))",
            [game],|r|r.get::<_,bool>(0))?);
    }
    if let Some(install) = &s.installation_id {
        if !game_rules
            .iter()
            .any(|(_, g)| &g.installation_id == install)
        {
            return Ok(false);
        }
    }
    // A formerly unassigned source must not silently collect a newly
    // assigned account, and an account-specific source must stay assigned.
    for (_, g) in &game_rules {
        if s.installation_id
            .as_deref()
            .is_some_and(|x| x != g.installation_id)
        {
            continue;
        }
        let profile: Option<String> = db
            .connection()
            .query_row(
                "SELECT NULLIF(profile_scope,'') FROM install_details WHERE installation_id=?1",
                [&g.installation_id],
                |r| r.get::<_, Option<String>>(0),
            )
            .optional()?
            .flatten();
        if profile != s.profile_id {
            return Ok(false);
        }
    }
    if db.connection().query_row(
        "SELECT COUNT(*) FROM sessions WHERE game_id=?1 AND end_reason IS NULL",
        [game],
        |r| r.get::<_, i64>(0),
    )? != 0
    {
        return Ok(false);
    }
    let for_game = game_rules
        .iter()
        .map(|(k, v)| ((*k).clone(), (*v).clone()))
        .collect();
    let snap = process::snapshot_for(&for_game);
    // On Windows the unresolved set is restricted to matching basenames.
    // A protected game is not proof of a quiet save directory.
    if !snap.complete || (cfg!(windows) && !snap.unresolved_pids.is_empty()) {
        return Ok(false);
    }
    Ok(!snap
        .processes
        .iter()
        .any(|p| game_rules.iter().any(|(key, _)| **key == p.executable_key)))
}
fn association(db: &Database, s: &Source, i: &Item) -> Result<archive::Association> {
    let game = i.game.as_deref().context("unmapped game")?;
    let mut a = archive::Association {
        installation_id: s.installation_id.clone(),
        profile_id: s.profile_id.clone(),
        session_id: None,
    };
    // Only a Steam index timestamp is capture-time evidence, not filesystem mtime.
    if i.time_source == "steam_index" {
        if let Some(ms) = i.captured.and_then(|t| t.checked_mul(1000)) {
            let mut q=db.connection().prepare("SELECT s.id,s.installation_id FROM sessions s LEFT JOIN install_details d ON d.installation_id=s.installation_id WHERE s.game_id=?1 AND s.start_ms<=?2 AND s.end_ms>=?2 AND (s.installation_id=?3 OR ?3 IS NULL) AND (NULLIF(d.profile_scope,'')=?4 OR ?4 IS NULL)")?;
            let v = q
                .query_map(params![game, ms, a.installation_id, a.profile_id], |r| {
                    Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                })?
                .collect::<rusqlite::Result<Vec<_>>>()?;
            if v.len() == 1 {
                a.session_id = Some(v[0].0.clone());
                a.installation_id = Some(v[0].1.clone())
            }
        }
    }
    Ok(a)
}
pub fn thumbnail(db: &Database, managed: &Path, asset: &archive::Asset) -> Result<bool> {
    if db.connection().query_row(
        "SELECT COUNT(*) FROM capture_thumbnails WHERE game_id=?1 AND sha256=?2",
        params![asset.game_id, asset.sha256],
        |r| r.get::<_, i64>(0),
    )? > 0
    {
        return Ok(false);
    }
    if asset.bytes > 32 * 1024 * 1024 {
        return Ok(false);
    }
    let root = managed.canonicalize()?;
    let path = archive::object_path(&root, &asset.game_id, &asset.sha256, false)?;
    archive::verify(&path, &asset.sha256, asset.bytes)?;
    let (width, height) = image::ImageReader::new(BufReader::new(File::open(&path)?))
        .with_guessed_format()?
        .into_dimensions()?;
    ensure!(
        u64::from(width) * u64::from(height) <= 24_000_000,
        "thumbnail pixel limit"
    );
    let mut reader =
        image::ImageReader::new(BufReader::new(File::open(path)?)).with_guessed_format()?;
    let mut limits = image::Limits::default();
    limits.max_image_width = Some(12000);
    limits.max_image_height = Some(12000);
    limits.max_alloc = Some(96 * 1024 * 1024);
    reader.limits(limits);
    let image = reader.decode()?.thumbnail(480, 480);
    let mut data = Cursor::new(Vec::new());
    image.write_to(&mut data, image::ImageFormat::Jpeg)?;
    let bytes = data.into_inner();
    ensure!(bytes.len() <= 512 * 1024, "thumbnail limit");
    db.connection().execute(
        "INSERT OR IGNORE INTO capture_thumbnails VALUES(?1,?2,?3)",
        params![asset.game_id, asset.sha256, bytes],
    )?;
    Ok(true)
}
fn capture_media(
    db: &mut Database,
    managed: &Path,
    s: &Source,
    i: &Item,
    now: i64,
    r: &mut Report,
) -> Result<()> {
    let game = i.game.as_deref().context("game required")?;
    let key = hash_text(&i.relative);
    let signature = i.stamp.signature();
    let exists: i64 = db.connection().query_row(
        "SELECT COUNT(*) FROM capture_entries WHERE source_id=?1 AND file_key=?2 AND signature=?3",
        params![s.id, key, signature],
        |r| r.get(0),
    )?;
    if exists > 0 {
        if i.time_source == "steam_index" {
            db.connection().execute("UPDATE capture_entries SET captured_at=?1,time_source='steam_index' WHERE source_id=?2 AND file_key=?3 AND signature=?4 AND time_source='file_modified'",params![i.captured,s.id,key,signature])?;
        }
        r.unchanged += 1;
        return Ok(());
    }
    let path = checked_path(&s.root, &i.relative)?;
    ensure!(stamp(&path)? == i.stamp, "source changed");
    let a = association(db, s, i)?;
    let kind = if s.kind == "steam" {
        "screenshot"
    } else {
        &s.kind
    };
    let asset = archive::add_associated(db, managed, game, kind, &path, now, a)?;
    ensure!(stamp(&path)? == i.stamp, "source changed during collection");
    db.connection().execute(
        "INSERT OR IGNORE INTO capture_entries VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9)",
        params![
            Uuid::new_v4().to_string(),
            s.id,
            key,
            game,
            asset.id,
            signature,
            i.captured,
            i.time_source,
            now
        ],
    )?;
    r.archived += 1;
    if kind == "screenshot" {
        match thumbnail(db, managed, &asset) {
            Ok(true) => r.thumbnails += 1,
            Ok(false) => {}
            Err(_) => {
                r.thumbnail_unavailable += 1;
            }
        }
    }
    Ok(())
}
fn snapshot(
    db: &mut Database,
    managed: &Path,
    s: &Source,
    items: &[Item],
    now: i64,
    r: &mut Report,
) -> Result<()> {
    let game = s.game_id.as_deref().context("game required")?;
    let mut files = Vec::new();
    for i in items {
        let p = checked_path(&s.root, &i.relative)?;
        ensure!(stamp(&p)? == i.stamp, "save changed");
        let (hash, size) = archive::hash_file(&p)?;
        files.push((i, hash, size));
    }
    let fingerprint = hash_text(&serde_json::to_string(
        &files
            .iter()
            .map(|(i, h, n)| (&i.relative, h, n))
            .collect::<Vec<_>>(),
    )?);
    let prior:Option<String>=db.connection().query_row("SELECT fingerprint FROM capture_versions WHERE source_id=?1 ORDER BY rowid DESC LIMIT 1",[&s.id],|r|r.get(0)).optional()?;
    if prior.as_deref() == Some(&fingerprint) {
        r.unchanged = items.len();
        return Ok(());
    }
    let mut entries = Vec::new();
    for (i, hash, bytes) in files {
        let path = checked_path(&s.root, &i.relative)?;
        ensure!(stamp(&path)? == i.stamp, "save changed before copy");
        let a = archive::Association {
            profile_id: s.profile_id.clone(),
            installation_id: s.installation_id.clone(),
            session_id: None,
        };
        let asset = archive::add_associated(db, managed, game, &s.kind, &path, now, a)?;
        ensure!(
            asset.sha256 == hash && asset.bytes == bytes && stamp(&path)? == i.stamp,
            "save changed during copy"
        );
        entries.push((i, asset.id, hash, bytes));
    }
    // Validate complete set after all copies; no partial version becomes visible.
    ensure!(game_quiet(db, s)?, "game started during backup");
    let after = enumerate(db, s)?;
    ensure!(
        after.len() == items.len()
            && after
                .iter()
                .zip(items)
                .all(|(a, b)| a.relative == b.relative && a.stamp == b.stamp),
        "save set changed"
    );
    for (i, _, h, n) in &entries {
        let path = checked_path(&s.root, &i.relative)?;
        ensure!(
            archive::hash_file(&path)? == (h.clone(), *n),
            "save changed before commit"
        )
    }
    ensure!(game_quiet(db, s)?, "game started before snapshot commit");
    let version = Uuid::new_v4().to_string();
    let tx = db.connection_mut().transaction()?;
    tx.execute(
        "INSERT INTO capture_versions VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9)",
        params![
            version,
            s.id,
            game,
            s.profile_id,
            s.installation_id,
            now,
            fingerprint,
            entries.len(),
            entries.iter().map(|x| x.3).sum::<u64>()
        ],
    )?;
    for (i, a, _, _) in &entries {
        tx.execute(
            "INSERT INTO capture_version_files VALUES(?1,?2,?3)",
            params![version, i.relative, a],
        )?;
    }
    tx.commit()?;
    r.archived = entries.len();
    r.version_id = Some(version);
    Ok(())
}

#[derive(Serialize)]
pub struct MediaEvent {
    pub id: String,
    pub source_id: String,
    pub game_id: String,
    pub asset_id: String,
    pub captured_at: Option<i64>,
    pub time_source: String,
    pub observed_at: i64,
    pub thumbnail: bool,
}
#[derive(Serialize)]
pub struct Version {
    pub id: String,
    pub source_id: String,
    pub game_id: String,
    pub profile_id: Option<String>,
    pub installation_id: Option<String>,
    pub created_at: i64,
    pub file_count: usize,
    pub total_bytes: u64,
}
#[derive(Serialize)]
pub struct Catalog {
    pub sources: Vec<Source>,
    pub media: Vec<MediaEvent>,
    pub versions: Vec<Version>,
    pub pending: Vec<(String, String, usize)>,
}
pub fn catalog(db: &Database) -> Result<Catalog> {
    let mut q=db.connection().prepare("SELECT e.id,e.source_id,e.game_id,e.asset_id,e.captured_at,e.time_source,e.observed_at,EXISTS(SELECT 1 FROM capture_thumbnails t JOIN media m ON m.game_id=t.game_id AND m.sha256=t.sha256 WHERE m.id=e.asset_id) FROM capture_entries e ORDER BY observed_at,id")?;
    let media = q
        .query_map([], |r| {
            Ok(MediaEvent {
                id: r.get(0)?,
                source_id: r.get(1)?,
                game_id: r.get(2)?,
                asset_id: r.get(3)?,
                captured_at: r.get(4)?,
                time_source: r.get(5)?,
                observed_at: r.get(6)?,
                thumbnail: r.get(7)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    let mut q=db.connection().prepare("SELECT id,source_id,game_id,profile_id,installation_id,created_at,file_count,total_bytes FROM capture_versions ORDER BY created_at,id")?;
    let versions = q
        .query_map([], |r| {
            Ok(Version {
                id: r.get(0)?,
                source_id: r.get(1)?,
                game_id: r.get(2)?,
                profile_id: r.get(3)?,
                installation_id: r.get(4)?,
                created_at: r.get(5)?,
                file_count: r.get(6)?,
                total_bytes: r.get(7)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    let mut q=db.connection().prepare("SELECT source_id,media_game_id,file_count FROM capture_pending ORDER BY source_id,media_game_id")?;
    let pending = q
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(Catalog {
        sources: sources(db)?,
        media,
        versions,
        pending,
    })
}
pub fn thumbnail_export(db: &Database, asset: &str, destination: &Path) -> Result<()> {
    let bytes:Vec<u8>=db.connection().query_row("SELECT t.jpeg FROM capture_thumbnails t JOIN media m ON m.game_id=t.game_id AND m.sha256=t.sha256 WHERE m.id=?1",[asset],|r|r.get(0)).context("thumbnail not available")?;
    let mut f = OpenOptions::new()
        .create_new(true)
        .write(true)
        .open(destination)?;
    f.write_all(&bytes)?;
    f.sync_all()?;
    Ok(())
}

#[derive(Serialize)]
pub struct LudusaviPreview {
    pub title: String,
    pub selected_count: usize,
    pub excluded_count: usize,
    pub registry_count: usize,
    pub total_bytes: u64,
    #[serde(skip)]
    pub selected: Vec<String>,
}
#[derive(Deserialize)]
struct Ludusavi {
    games: BTreeMap<String, LuduGame>,
    #[serde(default)]
    errors: Option<serde_json::Value>,
}
#[derive(Deserialize)]
struct LuduGame {
    decision: String,
    files: BTreeMap<String, LuduFile>,
    #[serde(default)]
    registry: BTreeMap<String, serde_json::Value>,
}
#[derive(Deserialize)]
struct LuduFile {
    #[serde(default)]
    ignored: bool,
    #[serde(default)]
    failed: bool,
    #[serde(default)]
    change: Option<String>,
}
pub fn ludusavi_preview(file: &Path, root: &Path, title: &str) -> Result<LudusaviPreview> {
    let raw = read_bounded(file)?;
    parse_ludusavi(&raw, root, title)
}
fn parse_ludusavi(raw: &[u8], root: &Path, title: &str) -> Result<LudusaviPreview> {
    let raw = raw.strip_prefix(&[0xef, 0xbb, 0xbf]).unwrap_or(raw);
    let parsed: Ludusavi = serde_json::from_slice(raw).context("invalid Ludusavi API JSON")?;
    ensure!(
        parsed.errors.as_ref().is_none_or(|x| x.is_null()
            || x.as_object()
                .is_some_and(|o| o.values().all(|v| v == &serde_json::Value::Bool(false)))),
        "Ludusavi reported errors"
    );
    let g = parsed
        .games
        .get(title)
        .context("requested game not present in Ludusavi result")?;
    ensure!(
        g.decision == "Processed" && g.files.len() <= MAX_FILES,
        "Ludusavi game not processed or too many files"
    );
    let root = root.canonicalize()?;
    let mut selected = Vec::new();
    let mut excluded = 0;
    let mut total = 0;
    for (path, f) in &g.files {
        if f.ignored || f.failed || f.change.as_deref() == Some("Removed") {
            excluded += 1;
            continue;
        }
        let path = Path::new(path);
        if !path.is_absolute() {
            excluded += 1;
            continue;
        }
        let Ok(canonical) = path.canonicalize() else {
            excluded += 1;
            continue;
        };
        let Ok(rel) = relative(&root, &canonical) else {
            excluded += 1;
            continue;
        };
        if !allowed(&rel, "save", true)
            || checked_path(&root, &rel).is_err()
            || redirected(&fs::symlink_metadata(path)?)
        {
            excluded += 1;
            continue;
        }
        let stamp = stamp(&canonical)?;
        total += stamp.len;
        selected.push(rel);
    }
    selected.sort();
    selected.dedup();
    ensure!(
        selected.len() <= MAX_SAVES && total <= MAX_SAVE_BYTES,
        "Ludusavi selection too large"
    );
    Ok(LudusaviPreview {
        title: title.into(),
        selected_count: selected.len(),
        excluded_count: excluded,
        registry_count: g.registry.len(),
        total_bytes: total,
        selected,
    })
}
#[derive(Serialize)]
pub struct RestorePreview {
    pub version_id: String,
    pub game_id: String,
    pub file_count: usize,
    pub total_bytes: u64,
    pub verified: bool,
}
struct RestoreFile {
    rel: String,
    game: String,
    hash: String,
    size: u64,
}
fn restore_files(
    db: &Database,
    managed: &Path,
    version: &str,
) -> Result<(RestorePreview, Vec<RestoreFile>)> {
    let (game, count, total): (String, usize, u64) = db
        .connection()
        .query_row(
            "SELECT game_id,file_count,total_bytes FROM capture_versions WHERE id=?1",
            [version],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .context("snapshot not found")?;
    let mut q=db.connection().prepare("SELECT f.relative_name,a.game_id,a.sha256,o.bytes FROM capture_version_files f JOIN save_snapshots a ON a.id=f.asset_id JOIN objects o ON o.game_id=a.game_id AND o.sha256=a.sha256 WHERE f.version_id=?1 ORDER BY f.relative_name")?;
    let files = q
        .query_map([version], |r| {
            Ok(RestoreFile {
                rel: r.get(0)?,
                game: r.get(1)?,
                hash: r.get(2)?,
                size: r.get(3)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    ensure!(
        count == files.len() && count > 0 && total == files.iter().map(|f| f.size).sum::<u64>(),
        "incomplete snapshot index"
    );
    let root = managed.canonicalize()?;
    let mut names = BTreeSet::new();
    for f in &files {
        ensure!(
            f.game == game
                && safe_relative(&f.rel)
                && !sensitive(&f.rel)
                && names.insert(f.rel.to_lowercase()),
            "unsafe or duplicate restore path"
        );
        archive::verify(
            &archive::object_path(&root, &game, &f.hash, false)?,
            &f.hash,
            f.size,
        )?
    }
    Ok((
        RestorePreview {
            version_id: version.into(),
            game_id: game,
            file_count: count,
            total_bytes: total,
            verified: true,
        },
        files,
    ))
}
pub fn restore_preview(db: &Database, managed: &Path, version: &str) -> Result<RestorePreview> {
    Ok(restore_files(db, managed, version)?.0)
}
pub fn restore_copy(
    db: &Database,
    managed: &Path,
    version: &str,
    destination: &Path,
) -> Result<RestorePreview> {
    let (report, files) = restore_files(db, managed, version)?;
    ensure!(
        fs::symlink_metadata(destination).is_err_and(|e| e.kind() == std::io::ErrorKind::NotFound),
        "restore destination must not exist"
    );
    let parent = destination
        .parent()
        .context("restore destination needs parent")?
        .canonicalize()?;
    let managed = managed.canonicalize()?;
    ensure!(
        !parent.starts_with(&managed),
        "restore destination inside managed archive"
    );
    for s in sources(db)? {
        ensure!(
            !parent.starts_with(&s.root),
            "restore destination inside a capture source"
        )
    }
    let name = destination
        .file_name()
        .and_then(|s| s.to_str())
        .context("invalid restore destination")?;
    ensure!(safe_relative(name), "invalid restore destination name");
    let dest = parent.join(name);
    for s in sources(db)? {
        ensure!(
            !dest.starts_with(&s.root) && !s.root.starts_with(&dest),
            "restore destination overlaps an approved source"
        );
    }
    archive::check_space(&parent, report.total_bytes)?;
    let stage = parent.join(format!(".playlog-restore-{}", Uuid::new_v4()));
    fs::create_dir(&stage)?;
    let result = (|| -> Result<()> {
        for f in files {
            let p = stage.join(&f.rel);
            fs::create_dir_all(p.parent().context("invalid restore path")?)?;
            let mut input = File::open(archive::object_path(&managed, &f.game, &f.hash, false)?)?;
            let mut output = OpenOptions::new().create_new(true).write(true).open(&p)?;
            ensure!(
                std::io::copy(&mut input, &mut output)? == f.size,
                "restore size mismatch"
            );
            output.sync_all()?;
            drop(output);
            archive::verify(&p, &f.hash, f.size)?;
        }
        ensure!(
            fs::symlink_metadata(&dest).is_err_and(|e| e.kind() == std::io::ErrorKind::NotFound),
            "destination appeared"
        );
        fs::rename(&stage, &dest)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_dir_all(&stage);
    }
    result?;
    Ok(report)
}

/// The running collector reloads sources on each pass. This operation can
/// only attach a folder or a single media file, never replace a save selection.
/// Serialize overlap validation and insertion together with other writers.
pub fn watch_directory(
    db: &Database,
    managed: &Path,
    root: &Path,
    kind: &str,
    game: Option<&str>,
    account: Option<u32>,
    file: Option<String>,
) -> Result<Source> {
    ensure!(
        file.is_none() || matches!(kind, "recording" | "screenshot" | "save"),
        "select a media or save file"
    );
    let tx = rusqlite::Transaction::new_unchecked(
        db.connection(),
        rusqlite::TransactionBehavior::Immediate,
    )?;
    let bundle = kind == "save-group";
    ensure!(!bundle || file.is_none(), "group requires a directory");
    let kind = if bundle { "save" } else { kind };
    let source = if kind == "steam" {
        ensure!(game.is_none(), "unexpected game for Steam account");
        add_steam_source(
            db,
            managed,
            &crate::discovery::steam::resolve_root(Some(root))?,
            account.context("Steam account required")?,
        )?
    } else {
        ensure!(account.is_none(), "unexpected account for directory");
        let mut selected: Vec<_> = file.into_iter().collect();
        if kind == "save" && !selected.is_empty() {
            let exact_root = check_root(root, managed)?;
            for prior in sources(db)? {
                if prior.kind == "save"
                    && prior.root == exact_root
                    && prior.game_id.as_deref() == game
                {
                    selected.extend(prior.selection);
                }
            }
        }
        add_source(
            db,
            managed,
            SourceSpec {
                kind,
                game,
                profile: None,
                installation: None,
                root,
                selected,
            },
        )?
    };
    if bundle {
        ensure!(
            !container_root(&source.root) && source.selection.is_empty(),
            "invalid group scope"
        );
        tx.execute(
            "INSERT OR IGNORE INTO meta(key,value) VALUES(?1,'1')",
            [format!("desktop.bundle.{}", source.id)],
        )?;
        ensure!(!enumerate(db, &source)?.is_empty(), "empty group");
    }
    tx.commit()?;
    Ok(source)
}

pub fn add_steam_source(
    db: &Database,
    managed: &Path,
    steam_root: &Path,
    account: u32,
) -> Result<Source> {
    let profile: String = db.connection().query_row(
        "SELECT profile_id FROM steam_profiles WHERE local_account_id=?1",
        [account],
        |r| r.get(0),
    )?;
    let root = checked_path(steam_root, &format!("userdata/{account}/760"))?;
    add_source(
        db,
        managed,
        SourceSpec {
            kind: "steam",
            game: None,
            profile: Some(&profile),
            installation: None,
            root: &root,
            selected: vec![],
        },
    )
}
pub fn preview(db: &Database, id: &str) -> Result<Report> {
    let s = sources(db)?
        .into_iter()
        .find(|s| s.id == id)
        .context("source not found")?;
    let items = enumerate(db, &s)?;
    let mut report = Report {
        source_id: s.id,
        discovered: items.len(),
        ..Default::default()
    };
    for i in items {
        if i.game.is_none() {
            if let Some(id) = i.steam_id {
                *report.pending.entry(id).or_default() += 1
            }
        }
    }
    Ok(report)
}

#[derive(Serialize)]
pub struct VersionRetention {
    pub keep_days: Option<u32>,
    pub versions: usize,
    pub latest_protected: usize,
    pub older_than_policy: usize,
    pub delete_performed: bool,
}
/// Always preview. Shared objects and the last version are never deleted here.
pub fn version_retention(db: &Database, now: i64, days: Option<u32>) -> Result<VersionRetention> {
    let days = match days {
        Some(n) => Some(n),
        None => db.connection().query_row(
            "SELECT keep_days FROM retention_policy WHERE id=1",
            [],
            |r| r.get(0),
        )?,
    };
    let (versions,protected,older):(usize,usize,usize)=db.connection().query_row("WITH ranked AS (SELECT created_at,ROW_NUMBER() OVER(PARTITION BY source_id ORDER BY rowid DESC) AS rank FROM capture_versions) SELECT COUNT(*),COALESCE(SUM(rank=1),0),COALESCE(SUM(rank>1 AND ?1 IS NOT NULL AND created_at<?1),0) FROM ranked",[days.map(|d|now.saturating_sub(i64::from(d)*86400))],|r|Ok((r.get(0)?,r.get(1)?,r.get(2)?)))?;
    Ok(VersionRetention {
        keep_days: days,
        versions,
        latest_protected: protected,
        older_than_policy: older,
        delete_performed: false,
    })
}

/// Explicitly invoked, user-installed Ludusavi only. No shell, download,
/// automatic manifest updates, restore, cloud commands or broad game scan.
pub fn ludusavi_run(exe: &Path, root: &Path, title: &str) -> Result<LudusaviPreview> {
    use std::{
        process::{Command, Stdio},
        sync::mpsc,
        thread,
        time::Instant,
    };
    ensure!(
        exe.is_absolute() && title.len() <= 512 && !title.trim().is_empty(),
        "absolute trusted Ludusavi executable and one game title required"
    );
    let m = fs::symlink_metadata(exe)?;
    ensure!(
        m.is_file() && !redirected(&m),
        "normal Ludusavi executable required"
    );
    let exe = exe.canonicalize()?;
    let name = exe.file_name().and_then(|x| x.to_str()).unwrap_or("");
    ensure!(
        name.eq_ignore_ascii_case(if cfg!(windows) {
            "ludusavi.exe"
        } else {
            "ludusavi"
        }),
        "select installed Ludusavi executable"
    );
    let mut child = Command::new(exe)
        .args([
            "--no-manifest-update",
            "backup",
            "--preview",
            "--api",
            "--no-cloud-sync",
            "--",
            title,
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .context("start installed Ludusavi")?;
    let stdout = child
        .stdout
        .take()
        .context("Ludusavi output pipe missing")?;
    let (tx, rx) = mpsc::channel();
    thread::spawn(move || {
        let mut data = Vec::new();
        let result = stdout
            .take(MAX_INPUT + 1)
            .read_to_end(&mut data)
            .map(|_| data);
        let _ = tx.send(result);
    });
    let deadline = Instant::now() + Duration::from_secs(120);
    let status = loop {
        match child.try_wait() {
            Ok(Some(s)) => break s,
            Ok(None) if Instant::now() < deadline => thread::sleep(Duration::from_millis(50)),
            _ => {
                let _ = child.kill();
                let _ = child.wait();
                bail!("Ludusavi preview timed out or failed")
            }
        }
    };
    ensure!(status.success(), "Ludusavi preview reported failure");
    let raw = rx
        .recv_timeout(Duration::from_secs(2))
        .context("Ludusavi output not available")??;
    ensure!(
        !raw.is_empty() && raw.len() as u64 <= MAX_INPUT,
        "Ludusavi API output invalid or too large"
    );
    parse_ludusavi(&raw, root, title)
}
