//! Read-only Steam discovery, account-scoped history and existing screenshot inventory.
//! The Valve local files are implementation details; missing data stays unknown.
use super::vdf::{self, Object, Value};
use anyhow::{bail, ensure, Context, Result};
use serde::Serialize;
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File},
    io::Read,
    path::{Path, PathBuf},
};
const MAX_FILE: u64 = 32 * 1024 * 1024;
const MAX_DIR: usize = 50_000;
const MAX_LIBRARIES: usize = 128;
const MAX_ACCOUNTS: usize = 128;

#[derive(Debug, Clone, Serialize)]
pub struct InstalledApp {
    pub app_id: u32,
    pub title: String,
    pub build_id: Option<u64>,
    pub last_updated_unix: Option<u64>,
    pub directory_present: bool,
    #[serde(skip_serializing)]
    pub(crate) install_key: String,
}
#[derive(Debug, Clone, Serialize)]
pub struct History {
    pub app_id: u32,
    /// Steam's reported cumulative minutes, never an Agent session.
    pub cumulative_minutes: Option<u64>,
    pub last_played_unix: Option<u64>,
}
#[derive(Debug, Clone, Serialize)]
pub struct Shortcut {
    pub shortcut_id: u32,
    /// String: 64-bit Steam shortcut game IDs exceed JSON's safe integer range.
    pub shortcut_game_id: String,
    pub title: String,
    pub target_has_absolute_exe_path: bool,
    #[serde(skip_serializing)]
    pub(crate) target: Option<PathBuf>,
    pub last_played_unix: Option<u64>,
}
#[derive(Debug, Clone, Serialize)]
pub struct ScreenshotGroup {
    /// The exact Steam media directory identifier, not an inferred ownership ID.
    pub media_game_id: String,
    pub association: &'static str,
    pub image_count: usize,
    pub total_bytes: u64,
}
#[derive(Debug, Clone, Serialize)]
pub struct AccountInventory {
    /// Scoped to this scan; persisted inventory uses a stable random profile UUID.
    pub account_slot: usize,
    #[serde(skip_serializing)]
    pub(crate) account_id: u32,
    pub history: Vec<History>,
    pub shortcuts: Vec<Shortcut>,
    pub screenshots: Vec<ScreenshotGroup>,
}
#[derive(Debug, Clone, Serialize)]
pub struct Inventory {
    pub source: &'static str,
    pub library_count: usize,
    pub installed: Vec<InstalledApp>,
    pub accounts: Vec<AccountInventory>,
    pub warnings: BTreeMap<&'static str, usize>,
}
fn warn(warnings: &mut BTreeMap<&'static str, usize>, code: &'static str) {
    *warnings.entry(code).or_default() += 1;
}
#[derive(Clone, Copy)]
pub enum Accounts {
    None,
    All,
    One(u32),
}

/// Local IPC only. Unlike public previews the desktop needs directory names
/// for bounded executable discovery. Never include these in exchange output.
pub fn desktop_installations(scan: &Inventory) -> serde_json::Value {
    let mut rows = vec![];
    for app in &scan.installed {
        if app.directory_present {
            rows.push(
                serde_json::json!({"title":app.title,"product":app.app_id.to_string(),
                "root":app.install_key,"build":app.build_id.map(|n|n.to_string())}),
            );
        }
    }
    for account in &scan.accounts {
        for shortcut in &account.shortcuts {
            if let Some(target) = &shortcut.target {
                rows.push(
                    serde_json::json!({"title":shortcut.title, "product":shortcut.shortcut_game_id,
                    "target":target, "account":account.account_id.to_string()}),
                );
            }
        }
    }
    serde_json::json!({"games":rows,"warnings":scan.warnings})
}

/// Explicit root always wins. Standard Windows installations are a convenience,
/// not a full-disk search; custom installations must be selected by the user.
pub fn resolve_root(explicit: Option<&Path>) -> Result<PathBuf> {
    if let Some(path) = explicit {
        ensure!(
            local_absolute(path) || path.is_relative(),
            "Steam root must be local"
        );
        let root = path.canonicalize().context("Steam root unavailable")?;
        ensure!(local_absolute(&root), "Steam root must be local");
        ensure!(
            root.join("steamapps").is_dir(),
            "selected root has no steamapps directory"
        );
        return Ok(root);
    }
    #[cfg(windows)]
    {
        let mut roots = BTreeSet::new();
        for var in ["ProgramFiles(x86)", "ProgramFiles"] {
            if let Some(base) = std::env::var_os(var) {
                if let Ok(root) = PathBuf::from(base).join("Steam").canonicalize() {
                    if local_absolute(&root) && root.join("steamapps").is_dir() {
                        roots.insert(root);
                    }
                }
            }
        }
        if roots.len() == 1 {
            return Ok(roots.into_iter().next().unwrap());
        }
    }
    bail!("specify the Steam installation using --root")
}

fn inside(root: &Path, path: &Path) -> Result<PathBuf> {
    let canonical = path.canonicalize()?;
    ensure!(canonical.starts_with(root), "source escapes selected root");
    Ok(canonical)
}
fn read_file(root: &Path, path: &Path) -> Result<Vec<u8>> {
    let path = inside(root, path)?;
    let initial = fs::metadata(&path)?;
    ensure!(
        initial.is_file() && initial.len() <= MAX_FILE,
        "source file type or size invalid"
    );
    let mut f = File::open(path)?;
    let m = f.metadata()?;
    ensure!(
        m.is_file() && m.len() <= MAX_FILE,
        "source file type or size invalid"
    );
    let mut data = Vec::new();
    (&mut f).take(MAX_FILE + 1).read_to_end(&mut data)?;
    ensure!(data.len() as u64 <= MAX_FILE, "source exceeds size limit");
    let after = f.metadata()?;
    ensure!(
        m.len() == after.len()
            && m.modified().ok() == after.modified().ok()
            && data.len() as u64 == after.len(),
        "source changed while being read"
    );
    Ok(data)
}
fn exists(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok()
}
fn dirs(root: &Path, path: &Path) -> Result<Vec<PathBuf>> {
    let path = inside(root, path)?;
    ensure!(path.is_dir(), "not a directory");
    let mut out = Vec::new();
    for (n, entry) in fs::read_dir(path)?.enumerate() {
        ensure!(n < MAX_DIR, "directory entry limit exceeded");
        let entry = entry?;
        // Never follow directory symlinks/reparse redirects outside the selected root.
        if let Ok(resolved) = inside(root, &entry.path()) {
            if resolved.is_dir() && entry.file_type()?.is_dir() {
                out.push(entry.path());
            }
        }
    }
    out.sort();
    Ok(out)
}
fn valid_name(s: &str) -> bool {
    !s.trim().is_empty() && s.len() <= 512 && !s.chars().any(char::is_control)
}
fn simple_component(s: &str) -> bool {
    valid_name(s) && s != "." && s != ".." && !s.contains(['/', '\\', ':'])
}
fn app_id(s: &str) -> Option<u32> {
    if s.is_empty() || !s.bytes().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let id = s.parse::<u32>().ok()?;
    (id != 0).then_some(id)
}
fn numeric_name(path: &Path) -> Option<u32> {
    let raw = path.file_name()?.to_str()?;
    let id = app_id(raw)?;
    (raw == id.to_string()).then_some(id)
}
#[cfg(windows)]
fn local_absolute(p: &Path) -> bool {
    use std::path::{Component, Prefix};
    p.is_absolute()
        && matches!(p.components().next(),Some(Component::Prefix(p)) if matches!(p.kind(),Prefix::Disk(_) | Prefix::VerbatimDisk(_)))
}
#[cfg(not(windows))]
fn local_absolute(p: &Path) -> bool {
    p.is_absolute()
}
fn safe_i64(n: Option<u64>) -> Option<u64> {
    n.filter(|n| *n <= i64::MAX as u64)
}
fn timestamp(n: Option<u64>) -> Option<u64> {
    safe_i64(n).filter(|n| *n > 0 && *n < 253_402_300_800)
}
fn libraries(root: &Path, warnings: &mut BTreeMap<&'static str, usize>) -> BTreeSet<PathBuf> {
    let mut out = BTreeSet::from([root.to_owned()]);
    let file = root.join("steamapps/libraryfolders.vdf");
    if !exists(&file) {
        return out;
    }
    let obj = read_file(root, &file).and_then(|raw| vdf::text(&raw));
    let Ok(obj) = obj else {
        warn(warnings, "libraryfolders_unreadable");
        return out;
    };
    let Some(entries) = obj.object("libraryfolders") else {
        warn(warnings, "libraryfolders_invalid");
        return out;
    };
    for (key, val) in &entries.0 {
        if key.parse::<u32>().is_err() {
            continue;
        }
        if out.len() >= MAX_LIBRARIES {
            warn(warnings, "library_limit");
            break;
        }
        let raw = match val {
            Value::Text(s) => Some(s.as_str()),
            Value::Object(o) => o.text("path"),
            _ => None,
        };
        let Some(raw) = raw else {
            warn(warnings, "library_path_invalid");
            continue;
        };
        let path = Path::new(raw);
        if !local_absolute(path) {
            warn(warnings, "library_path_invalid");
            continue;
        }
        match path.canonicalize() {
            Ok(lib) if local_absolute(&lib) && lib.join("steamapps").is_dir() => {
                out.insert(lib);
            }
            _ => warn(warnings, "library_unavailable"),
        }
    }
    out
}
fn manifest(lib: &Path, path: &Path, id: u32) -> Result<InstalledApp> {
    let raw = read_file(lib, path)?;
    let obj = vdf::text(&raw)?;
    let state = obj.object("AppState").context("invalid app manifest")?;
    ensure!(
        state.number("appid") == Some(id as u64),
        "manifest ID mismatch"
    );
    let title = state
        .text("name")
        .filter(|s| valid_name(s))
        .context("invalid manifest title")?
        .to_owned();
    let dir = state
        .text("installdir")
        .filter(|s| simple_component(s))
        .context("invalid install directory")?;
    let common = lib.join("steamapps/common");
    let target = common.join(dir);
    let directory_present = inside(lib, &common)
        .ok()
        .and_then(|base| inside(&base, &target).ok())
        .is_some_and(|p| p.is_dir());
    // Keep private path only in local SQLite; never include it in a preview.
    let install_key = target
        .to_str()
        .context("unsupported path encoding")?
        .to_owned();
    Ok(InstalledApp {
        app_id: id,
        title,
        build_id: safe_i64(state.number("buildid")).filter(|x| *x != 0),
        last_updated_unix: timestamp(state.number("LastUpdated")),
        directory_present,
        install_key,
    })
}
fn scan_installed(
    lib: &Path,
    out: &mut Vec<InstalledApp>,
    warnings: &mut BTreeMap<&'static str, usize>,
) {
    let result = (|| -> Result<()> {
        let dir = inside(lib, &lib.join("steamapps"))?;
        for (n, entry) in fs::read_dir(dir)?.enumerate() {
            ensure!(n < MAX_DIR, "manifest directory limit");
            let entry = entry?;
            let name = entry.file_name();
            let Some(name) = name.to_str() else { continue };
            let Some(id) = name
                .strip_prefix("appmanifest_")
                .and_then(|s| s.strip_suffix(".acf"))
                .and_then(app_id)
            else {
                continue;
            };
            match manifest(lib, &entry.path(), id) {
                Ok(app) => out.push(app),
                Err(_) => warn(warnings, "manifest_invalid_or_unreadable"),
            }
        }
        Ok(())
    })();
    if result.is_err() {
        warn(warnings, "manifest_directory_incomplete");
    }
}
fn history(obj: &Object) -> Option<Vec<History>> {
    let apps = obj
        .object("UserLocalConfigStore")?
        .object("Software")?
        .object("Valve")?
        .object("Steam")?
        .object("Apps")?;
    let mut out = Vec::new();
    let mut counts = BTreeMap::new();
    for (key, _) in &apps.0 {
        if let Some(id) = app_id(key) {
            *counts.entry(id).or_insert(0usize) += 1;
        }
    }
    for (id, v) in &apps.0 {
        let Some(id) = app_id(id) else { continue };
        // Reject duplicate app IDs rather than merge ambiguous history.
        let Some(o) = v.object().filter(|_| counts.get(&id) == Some(&1)) else {
            continue;
        };
        let minutes = safe_i64(o.number("Playtime"));
        let last = timestamp(o.number("LastPlayed"));
        if minutes.is_some() || last.is_some() {
            out.push(History {
                app_id: id,
                cumulative_minutes: minutes,
                last_played_unix: last,
            });
        }
    }
    out.sort_by_key(|h| h.app_id);
    Some(out)
}
fn shortcuts(obj: &Object) -> Option<Vec<Shortcut>> {
    let root = obj.object("shortcuts")?;
    let mut all = BTreeMap::new();
    let mut duplicates = BTreeSet::new();
    for (_, v) in &root.0 {
        let Some(o) = v.object() else { continue };
        let Some(id) = o
            .number("appid")
            .and_then(|id| u32::try_from(id).ok())
            .filter(|x| *x >= 0x8000_0000)
        else {
            continue;
        };
        let Some(title) = o.text("AppName").filter(|x| valid_name(x)) else {
            continue;
        };
        let target = o.text("Exe").and_then(|s| {
            let p = PathBuf::from(
                s.strip_prefix('"')
                    .and_then(|s| s.strip_suffix('"'))
                    .unwrap_or(s),
            );
            // Never interpret arguments, commands, URIs or executable names on PATH.
            (local_absolute(&p) && p.extension().is_some_and(|e| e.eq_ignore_ascii_case("exe")))
                .then_some(p)
        });
        let item = Shortcut {
            shortcut_id: id,
            shortcut_game_id: (((id as u64) << 32) | 0x0200_0000).to_string(),
            title: title.to_owned(),
            target_has_absolute_exe_path: target.is_some(),
            target,
            last_played_unix: timestamp(o.number("LastPlayTime")),
        };
        if all.insert(id, item).is_some() {
            duplicates.insert(id);
        }
    }
    for id in duplicates {
        all.remove(&id);
    }
    Some(all.into_values().collect())
}
fn screenshots(
    root: &Path,
    account: &Path,
    installed: &BTreeSet<u32>,
    history: &[History],
    shortcuts: &[Shortcut],
    warnings: &mut BTreeMap<&'static str, usize>,
) -> Vec<ScreenshotGroup> {
    let remote = account.join("760/remote");
    if !exists(&remote) {
        return Vec::new();
    }
    let Ok(groups) = dirs(root, &remote) else {
        warn(warnings, "screenshot_directory_unreadable");
        return Vec::new();
    };
    let mut out = Vec::new();
    let known_apps: BTreeSet<_> = installed
        .iter()
        .copied()
        .chain(history.iter().map(|h| h.app_id))
        .collect();
    let known_shortcuts: BTreeSet<_> = shortcuts
        .iter()
        .map(|s| s.shortcut_game_id.as_str())
        .collect();
    for dir in groups {
        let Some(id) = dir
            .file_name()
            .and_then(|s| s.to_str())
            .filter(|x| x.parse::<u64>().is_ok() && x.bytes().all(|b| b.is_ascii_digit()))
        else {
            continue;
        };
        let association = if known_shortcuts.contains(id) {
            "shortcut_exact_id"
        } else if app_id(id).is_some_and(|i| known_apps.contains(&i)) {
            "steam_app_id"
        } else {
            "unresolved"
        };
        let images = dir.join("screenshots");
        if !exists(&images) {
            continue;
        }
        let result = (|| -> Result<ScreenshotGroup> {
            let images = inside(root, &images)?;
            let mut count = 0;
            let mut size = 0u64;
            for (n, entry) in fs::read_dir(images)?.enumerate() {
                ensure!(n < MAX_DIR, "media scan limit");
                let entry = entry?;
                if !entry.file_type()?.is_file()
                    || !entry.path().extension().is_some_and(|ext| {
                        ["jpg", "jpeg", "png", "webp"]
                            .iter()
                            .any(|x| ext.eq_ignore_ascii_case(x))
                    })
                {
                    continue;
                }
                let m = fs::metadata(inside(root, &entry.path())?)?;
                count += 1;
                size = size.saturating_add(m.len());
            }
            Ok(ScreenshotGroup {
                media_game_id: id.to_owned(),
                association,
                image_count: count,
                total_bytes: size,
            })
        })();
        match result {
            Ok(group) => out.push(group),
            Err(_) => warn(warnings, "screenshot_group_incomplete"),
        }
    }
    out
}
pub fn scan(root: &Path, selection: Accounts, include_media: bool) -> Result<Inventory> {
    let root = resolve_root(Some(root))?;
    ensure!(
        !include_media || !matches!(selection, Accounts::None),
        "media scan requires explicit account selection"
    );
    let mut warnings = BTreeMap::new();
    let libraries = libraries(&root, &mut warnings);
    let mut installed = Vec::new();
    for lib in &libraries {
        scan_installed(lib, &mut installed, &mut warnings);
    }
    installed.sort_by(|a, b| {
        a.app_id
            .cmp(&b.app_id)
            .then(a.install_key.cmp(&b.install_key))
    });
    let installed_ids = installed.iter().map(|a| a.app_id).collect::<BTreeSet<_>>();
    let mut accounts = Vec::new();
    if !matches!(selection, Accounts::None) {
        let userdata = root.join("userdata");
        let mut paths = if exists(&userdata) {
            dirs(&root, &userdata)?
        } else {
            Vec::new()
        };
        paths.retain(|p| {
            numeric_name(p).is_some_and(|id| {
                matches!(selection, Accounts::All)
                    || matches!(selection,Accounts::One(wanted) if wanted==id)
            })
        });
        ensure!(
            paths.len() <= MAX_ACCOUNTS,
            "account directory limit exceeded"
        );
        if matches!(selection, Accounts::One(_)) {
            ensure!(
                paths.len() == 1,
                "selected Steam account directory unavailable"
            );
        }
        for path in paths {
            let id = numeric_name(&path).unwrap();
            let account_root = inside(&root, &path)?;
            let cfg = account_root.join("config");
            let parse = |name: &str, binary: bool| -> Result<Option<Object>> {
                let p = cfg.join(name);
                if !exists(&p) {
                    return Ok(None);
                }
                let data = read_file(&account_root, &p)?;
                if binary {
                    vdf::binary(&data).map(Some)
                } else {
                    vdf::text(&data).map(Some)
                }
            };
            let history = match parse("localconfig.vdf", false) {
                Ok(Some(obj)) => history(&obj).unwrap_or_else(|| {
                    warn(&mut warnings, "history_structure_missing");
                    Vec::new()
                }),
                Ok(None) => {
                    warn(&mut warnings, "history_file_missing");
                    Vec::new()
                }
                Err(_) => {
                    warn(&mut warnings, "history_file_unreadable");
                    Vec::new()
                }
            };
            let shortcuts = match parse("shortcuts.vdf", true) {
                Ok(Some(obj)) => shortcuts(&obj).unwrap_or_else(|| {
                    warn(&mut warnings, "shortcut_structure_missing");
                    Vec::new()
                }),
                Ok(None) => Vec::new(),
                Err(_) => {
                    warn(&mut warnings, "shortcut_file_unreadable");
                    Vec::new()
                }
            };
            let screenshots = if include_media {
                screenshots(
                    &account_root,
                    &account_root,
                    &installed_ids,
                    &history,
                    &shortcuts,
                    &mut warnings,
                )
            } else {
                Vec::new()
            };
            accounts.push(AccountInventory {
                account_slot: accounts.len() + 1,
                account_id: id,
                history,
                shortcuts,
                screenshots,
            });
        }
    }
    Ok(Inventory {
        source: "steam_local_read_only",
        library_count: libraries.len(),
        installed,
        accounts,
        warnings,
    })
}
