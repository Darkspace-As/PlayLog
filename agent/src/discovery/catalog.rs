//! Bounded read-only installation discovery. No executable launches, credentials,
//! ownership inference, or whole-disk scanning.
use super::steam::{self, Accounts};
use crate::process;
use anyhow::{bail, ensure, Context, Result};
use serde::Serialize;
use serde_json::Value;
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File},
    io::Read,
    path::{Path, PathBuf},
};

const MAX_JSON: u64 = 32 * 1024 * 1024;
const MAX_ENTRIES: usize = 20_000;
const MAX_WALK: usize = 5_000;
const MAX_CANDIDATES: usize = 10_000;

#[derive(Clone, Debug, Serialize)]
pub struct Candidate {
    pub provider: String,
    pub product_id: Option<String>,
    pub title: String,
    pub source: String,
    pub executable_name: String,
    pub match_kind: &'static str,
    #[serde(skip_serializing)]
    pub(crate) root: String,
    #[serde(skip_serializing)]
    pub(crate) exe: String,
    #[serde(skip_serializing)]
    pub(crate) scope: String,
}
#[derive(Default, Debug, Serialize)]
pub struct Discovery {
    pub candidates: Vec<Candidate>,
    pub warnings: BTreeMap<String, usize>,
}
impl Discovery {
    fn warn(&mut self, key: &str) {
        *self.warnings.entry(key.to_owned()).or_default() += 1;
    }
    fn extend(&mut self, other: Self) {
        self.candidates.extend(other.candidates);
        for (key, n) in other.warnings {
            *self.warnings.entry(key).or_default() += n;
        }
    }
    fn finish(&mut self) -> Result<()> {
        ensure!(
            self.candidates.len() <= MAX_CANDIDATES,
            "candidate limit exceeded; choose narrower roots"
        );
        // A known exact manifest target beats a directory inference. If two
        // inferred directories overlap, retain only the most specific one;
        // equal-rank different identities remain separate pending confirmation.
        let mut ranks = BTreeMap::new();
        for c in &self.candidates {
            let rank = (
                c.match_kind == "exact",
                if c.match_kind == "exact" {
                    0
                } else {
                    Path::new(&c.root).components().count()
                },
            );
            ranks
                .entry(c.exe.clone())
                .and_modify(|r: &mut (bool, usize)| *r = (*r).max(rank))
                .or_insert(rank);
        }
        let mut seen = BTreeSet::new();
        self.candidates.retain(|c| {
            let rank = (
                c.match_kind == "exact",
                if c.match_kind == "exact" {
                    0
                } else {
                    Path::new(&c.root).components().count()
                },
            );
            ranks.get(&c.exe) == Some(&rank)
                && seen.insert((
                    c.provider.clone(),
                    c.product_id.clone(),
                    c.scope.clone(),
                    c.root.clone(),
                    c.exe.clone(),
                ))
        });
        self.candidates
            .sort_by(|a, b| (&a.title, &a.provider, &a.exe).cmp(&(&b.title, &b.provider, &b.exe)));
        Ok(())
    }
}
fn label(s: &str, max: usize) -> bool {
    !s.trim().is_empty() && s.len() <= max && !s.chars().any(char::is_control)
}
fn text(v: &Value, key: &str) -> Option<String> {
    v.get(key)?
        .as_str()
        .filter(|s| label(s, 512))
        .map(str::to_owned)
}
fn id(v: &Value, key: &str) -> Option<String> {
    let v = v.get(key)?;
    let s = match v {
        Value::String(s) => s.clone(),
        Value::Number(n) if n.is_u64() => n.to_string(),
        _ => return None,
    };
    label(&s, 256).then_some(s)
}
fn local_absolute(p: &Path) -> bool {
    #[cfg(windows)]
    {
        use std::path::{Component, Prefix};
        p.is_absolute()
            && matches!(p.components().next(),Some(Component::Prefix(x)) if matches!(x.kind(),Prefix::Disk(_) | Prefix::VerbatimDisk(_)))
    }
    #[cfg(not(windows))]
    {
        p.is_absolute()
    }
}
fn chosen_dir(path: &Path) -> Result<PathBuf> {
    let p = path
        .canonicalize()
        .context("selected directory unavailable")?;
    ensure!(
        local_absolute(&p) && p.is_dir() && p.parent().is_some(),
        "select a specific local game or launcher directory"
    );
    // Never use the home, Windows directory or volume root as a discovery scope.
    for env in ["USERPROFILE", "HOME", "WINDIR", "SystemRoot"] {
        if let Some(value) = std::env::var_os(env) {
            if let Ok(broad) = PathBuf::from(value).canonicalize() {
                ensure!(
                    p != broad && !broad.starts_with(&p),
                    "directory scope is too broad"
                );
                if matches!(env, "WINDIR" | "SystemRoot") {
                    ensure!(!p.starts_with(&broad), "system directory refused");
                }
            }
        }
    }
    Ok(p)
}
fn game_dir(s: &str) -> Result<PathBuf> {
    let p = Path::new(s);
    ensure!(local_absolute(p), "install path is not local absolute");
    chosen_dir(p)
}
pub(crate) fn allowed_exe(path: &Path) -> bool {
    if !path
        .extension()
        .is_some_and(|x| x.eq_ignore_ascii_case("exe"))
    {
        return false;
    }
    let Some(name) = path
        .file_stem()
        .and_then(|x| x.to_str())
        .map(str::to_ascii_lowercase)
    else {
        return false;
    };
    ![
        "crashreport",
        "crashpad",
        "crashhandler",
        "unins",
        "uninstall",
        "setup",
        "redist",
        "launcher",
        "cefsubprocess",
        "webhelper",
        "anticheat",
        "easyanticheat",
        "battleye",
        "vc_runtime",
        "dxsetup",
        "bootstrapper",
    ]
    .iter()
    .any(|s| name.contains(s))
        && ![
            "steam",
            "epicgameslauncher",
            "galaxyclient",
            "goggalaxy",
            "heroic",
        ]
        .contains(&name.as_str())
}
fn actual_exe(root: &Path, exe: &Path) -> Result<(PathBuf, String)> {
    ensure!(allowed_exe(exe), "auxiliary or non-EXE candidate refused");
    let actual = exe.canonicalize()?;
    ensure!(
        actual.starts_with(root) && actual.is_file() && allowed_exe(&actual),
        "executable leaves game directory or is excluded"
    );
    let key = process::executable_key(&actual).context("unsupported executable path")?;
    Ok((actual, key))
}
pub(crate) fn recheck(root: &str, exe: &str) -> Result<String> {
    let root = chosen_dir(Path::new(root))?;
    let (_, key) = actual_exe(&root, Path::new(exe))?;
    ensure!(key == exe, "executable moved; rescan before confirming");
    Ok(key)
}
fn files(
    root: &Path,
    dir: &Path,
    ext: &str,
    depth: usize,
    budget: &mut usize,
    out: &mut Vec<PathBuf>,
) -> Result<()> {
    for entry in fs::read_dir(dir)? {
        ensure!(*budget > 0, "directory scan limit exceeded");
        *budget -= 1;
        let entry = entry?;
        let ty = entry.file_type()?;
        if ty.is_symlink() {
            continue;
        }
        let path = entry.path();
        let canonical = path.canonicalize()?;
        if !canonical.starts_with(root) {
            continue;
        }
        if ty.is_dir() && depth > 0 {
            let name = entry.file_name().to_string_lossy().to_ascii_lowercase();
            if ![
                ".git",
                "redist",
                "_commonredist",
                "support",
                "installer",
                "installers",
                "uninstall",
                "webcache",
                "node_modules",
            ]
            .contains(&name.as_str())
            {
                files(root, &canonical, ext, depth - 1, budget, out)?;
            }
        } else if ty.is_file()
            && path
                .extension()
                .is_some_and(|x| x.eq_ignore_ascii_case(ext))
        {
            out.push(canonical);
        }
    }
    Ok(())
}
fn json(root: &Path, path: &Path) -> Result<Value> {
    let path = path.canonicalize()?;
    ensure!(path.starts_with(root), "manifest outside selected scope");
    let meta = fs::metadata(&path)?;
    ensure!(
        meta.is_file() && meta.len() <= MAX_JSON,
        "invalid manifest size or type"
    );
    let mut raw = Vec::new();
    File::open(path)?.take(MAX_JSON + 1).read_to_end(&mut raw)?;
    ensure!(raw.len() as u64 <= MAX_JSON, "manifest size exceeded");
    Ok(serde_json::from_slice(
        raw.strip_prefix(&[0xef, 0xbb, 0xbf]).unwrap_or(&raw),
    )?)
}
fn manifest_paths(root: &Path, ext: &str, depth: usize) -> Result<Vec<PathBuf>> {
    let mut out = Vec::new();
    files(root, root, ext, depth, &mut MAX_WALK.clone(), &mut out)?;
    Ok(out)
}
struct Game<'a> {
    provider: &'a str,
    product: Option<String>,
    title: String,
    source: &'a str,
    scope: String,
}
fn add_game(
    result: &mut Discovery,
    game: Game<'_>,
    root: &Path,
    exact: Option<&Path>,
) -> Result<()> {
    ensure!(label(&game.title, 512), "invalid game title");
    let root = chosen_dir(root)?;
    let root_key = process::executable_key(&root).context("unsupported installation path")?;
    let (list, kind) = if let Some(exe) = exact {
        let path = if exe.is_absolute() {
            exe.to_path_buf()
        } else {
            root.join(exe)
        };
        match actual_exe(&root, &path) {
            Ok((path, _)) => (vec![path], "exact"),
            Err(_) => {
                result.warn("manifest_target_unavailable_or_excluded");
                return Ok(());
            }
        }
    } else {
        let mut candidates = Vec::new();
        if files(
            &root,
            &root,
            "exe",
            5,
            &mut MAX_WALK.clone(),
            &mut candidates,
        )
        .is_err()
        {
            result.warn("executable_scan_incomplete");
        }
        (candidates, "directory_candidate")
    };
    for p in list {
        if let Ok((actual, exe)) = actual_exe(&root, &p) {
            let name = actual
                .file_name()
                .and_then(|n| n.to_str())
                .context("unsupported executable name")?
                .to_owned();
            ensure!(
                result.candidates.len() < MAX_CANDIDATES,
                "candidate limit exceeded"
            );
            result.candidates.push(Candidate {
                provider: game.provider.into(),
                product_id: game.product.clone(),
                title: game.title.clone(),
                source: game.source.into(),
                executable_name: name,
                match_kind: kind,
                root: root_key.clone(),
                exe,
                scope: game.scope.clone(),
            });
        }
    }
    Ok(())
}
/// Validate an exact target selected in the desktop discovery UI. This
/// confirms a local observation rule only, never account or license ownership.
pub fn desktop_target(
    provider: &str,
    product: &str,
    title: &str,
    root: &Path,
    exe: &Path,
    scope: &str,
) -> Result<Discovery> {
    ensure!(
        matches!(
            provider,
            "Steam" | "SteamShortcut" | "Epic" | "GOG" | "Amazon" | "Xbox" | "Local"
        ),
        "unknown desktop provider"
    );
    ensure!(
        label(product, 256) && local_absolute(root) && local_absolute(exe),
        "invalid product or path"
    );
    if provider == "SteamShortcut" {
        ensure!(
            scope.parse::<u32>().is_ok_and(|v| v > 0) && product.parse::<u64>().is_ok(),
            "invalid shortcut scope"
        );
    } else {
        ensure!(scope.is_empty(), "unexpected account");
    }
    if provider == "Steam" {
        ensure!(
            product.parse::<u32>().is_ok_and(|v| v > 0),
            "invalid Steam AppID"
        );
    }
    let mut result = Discovery::default();
    add_game(
        &mut result,
        Game {
            provider,
            product: (provider != "Local").then(|| product.into()),
            title: title.into(),
            source: "desktop_library",
            scope: scope.into(),
        },
        root,
        Some(exe),
    )?;
    ensure!(
        result.candidates.len() == 1,
        "unavailable or excluded executable"
    );
    Ok(result)
}
fn epic(root: &Path) -> Result<Discovery> {
    let root = chosen_dir(root)?;
    let mut result = Discovery::default();
    for path in manifest_paths(&root, "item", 0)? {
        let processed = (|| -> Result<()> {
            let v = json(&root, &path)?;
            if v.get("bIsIncompleteInstall").and_then(Value::as_bool) == Some(true)
                || v.get("bIsExecutable").and_then(Value::as_bool) == Some(false)
            {
                return Ok(());
            }
            let product = id(&v, "CatalogItemId")
                .or_else(|| id(&v, "AppName").map(|s| format!("app:{s}")))
                .context("missing Epic ID")?;
            let title = text(&v, "DisplayName").context("missing Epic title")?;
            let install =
                game_dir(&text(&v, "InstallLocation").context("missing Epic install path")?)?;
            let exe = text(&v, "LaunchExecutable").context("missing Epic target")?;
            add_game(
                &mut result,
                Game {
                    provider: "Epic",
                    product: Some(product),
                    title,
                    source: "epic_manifest",
                    scope: String::new(),
                },
                &install,
                Some(Path::new(&exe)),
            )
        })();
        if processed.is_err() {
            result.warn("epic_manifest_skipped");
        }
    }
    Ok(result)
}
fn gog(root: &Path) -> Result<Discovery> {
    let root = chosen_dir(root)?;
    let mut result = Discovery::default();
    let mut paths = Vec::new();
    let mut budget = MAX_WALK;
    if files(&root, &root, "info", 1, &mut budget, &mut paths).is_err() {
        result.warn("gog_manifest_scan_incomplete");
    }
    for path in paths {
        if !path
            .file_name()
            .is_some_and(|x| x.to_string_lossy().starts_with("goggame-"))
        {
            continue;
        }
        let processed = (|| -> Result<()> {
            let v = json(&root, &path)?;
            let product = id(&v, "gameId").context("missing GOG ID")?;
            let title = text(&v, "name").context("missing GOG title")?;
            let install = path.parent().context("missing GOG installation")?;
            let primary = v
                .get("playTasks")
                .and_then(Value::as_array)
                .and_then(|tasks| {
                    tasks.iter().find(|x| {
                        x.get("isPrimary").and_then(Value::as_bool) == Some(true)
                            && x.get("type").and_then(Value::as_str) == Some("FileTask")
                    })
                })
                .and_then(|x| text(x, "path"));
            add_game(
                &mut result,
                Game {
                    provider: "GOG",
                    product: Some(product),
                    title,
                    source: "gog_game_manifest",
                    scope: String::new(),
                },
                install,
                primary.as_deref().map(Path::new),
            )
        })();
        if processed.is_err() {
            result.warn("gog_manifest_skipped");
        }
    }
    Ok(result)
}
#[cfg(windows)]
fn gog_registry() -> Discovery {
    use std::{
        ffi::OsStr,
        os::windows::ffi::OsStrExt,
        ptr::{null, null_mut},
    };
    use windows_sys::Win32::{
        Foundation::ERROR_NO_MORE_ITEMS,
        System::Registry::{
            RegCloseKey, RegEnumKeyExW, RegOpenKeyExW, RegQueryValueExW, HKEY, HKEY_LOCAL_MACHINE,
            KEY_READ, KEY_WOW64_32KEY, KEY_WOW64_64KEY, REG_SZ,
        },
    };
    struct Key(HKEY);
    impl Drop for Key {
        fn drop(&mut self) {
            unsafe {
                RegCloseKey(self.0);
            }
        }
    }
    fn wide(x: &str) -> Vec<u16> {
        OsStr::new(x).encode_wide().chain(Some(0)).collect()
    }
    fn open(root: HKEY, path: &str, view: u32) -> Option<Key> {
        let mut key = null_mut();
        (unsafe { RegOpenKeyExW(root, wide(path).as_ptr(), 0, KEY_READ | view, &mut key) } == 0
            && !key.is_null())
        .then(|| Key(key))
    }
    fn string(key: HKEY, name: &str) -> Option<String> {
        let mut data = vec![0u16; 32768];
        let mut n = (data.len() * 2) as u32;
        let mut kind = 0;
        let res = unsafe {
            RegQueryValueExW(
                key,
                wide(name).as_ptr(),
                null(),
                &mut kind,
                data.as_mut_ptr().cast(),
                &mut n,
            )
        };
        if res != 0 || kind != REG_SZ || !n.is_multiple_of(2) || n as usize > data.len() * 2 {
            return None;
        }
        let n = n as usize / 2;
        let end = data[..n].iter().position(|x| *x == 0).unwrap_or(n);
        String::from_utf16(&data[..end])
            .ok()
            .filter(|s| label(s, 32768))
    }
    let mut result = Discovery::default();
    for view in [KEY_WOW64_32KEY, KEY_WOW64_64KEY] {
        let Some(root) = open(HKEY_LOCAL_MACHINE, r"SOFTWARE\GOG.com\Games", view) else {
            continue;
        };
        for index in 0..MAX_ENTRIES as u32 {
            let mut buf = [0u16; 256];
            let mut len = buf.len() as u32;
            let res = unsafe {
                RegEnumKeyExW(
                    root.0,
                    index,
                    buf.as_mut_ptr(),
                    &mut len,
                    null(),
                    null_mut(),
                    null_mut(),
                    null_mut(),
                )
            };
            if res == ERROR_NO_MORE_ITEMS {
                break;
            }
            if res != 0 {
                result.warn("gog_registry_entry_skipped");
                continue;
            }
            let Ok(id) = String::from_utf16(&buf[..len as usize]) else {
                continue;
            };
            if id.is_empty() || !id.bytes().all(|x| x.is_ascii_digit()) {
                continue;
            }
            let Some(key) = open(root.0, &id, view) else {
                continue;
            };
            let Some(title) = string(key.0, "gameName") else {
                continue;
            };
            let Some(raw) = string(key.0, "path") else {
                continue;
            };
            let Ok(install) = game_dir(&raw) else {
                result.warn("gog_registry_install_unavailable");
                continue;
            };
            let exe = string(key.0, "exe");
            if add_game(
                &mut result,
                Game {
                    provider: "GOG",
                    product: Some(id),
                    title,
                    source: "gog_registry",
                    scope: String::new(),
                },
                &install,
                exe.as_deref().map(Path::new),
            )
            .is_err()
            {
                result.warn("gog_registry_entry_skipped");
            }
        }
    }
    result
}
fn heroic(root: &Path) -> Result<Discovery> {
    let root = chosen_dir(root)?;
    let mut result = Discovery::default();
    for (provider, library, manifest, key) in [
        (
            "Epic",
            "store_cache/legendary_library.json",
            "legendaryConfig/legendary/installed.json",
            "app_name",
        ),
        (
            "GOG",
            "store_cache/gog_library.json",
            "gog_store/installed.json",
            "appName",
        ),
    ] {
        let location = root.join(manifest);
        if !location.is_file() {
            continue;
        }
        let raw = match json(&root, &location) {
            Ok(x) => x,
            Err(_) => {
                result.warn("heroic_manifest_unreadable");
                continue;
            }
        };
        let list: Vec<&Value> = if let Some(a) = raw.as_array() {
            a.iter().collect()
        } else if let Some(a) = raw.get("installed").and_then(Value::as_array) {
            a.iter().collect()
        } else if let Some(o) = raw.as_object() {
            o.values().collect()
        } else {
            result.warn("heroic_manifest_invalid");
            continue;
        };
        ensure!(list.len() <= MAX_ENTRIES, "Heroic install limit exceeded");
        let cache = json(&root, &root.join(library)).ok();
        let mut games = BTreeMap::new();
        if let Some(cache) = cache.as_ref() {
            if let Some(rows) = cache
                .as_array()
                .or_else(|| cache.get("games").and_then(Value::as_array))
            {
                ensure!(rows.len() <= MAX_ENTRIES, "Heroic library limit exceeded");
                for row in rows {
                    if let Some(id) = id(row, "app_name") {
                        games.insert(id, row);
                    }
                }
            }
        }
        for row in list {
            if row.get("is_dlc").and_then(Value::as_bool) == Some(true) {
                continue;
            }
            let processed = (|| -> Result<()> {
                let app = id(row, key).context("missing Heroic ID")?;
                let info = games.get(&app).copied().unwrap_or(row);
                if info.get("is_dlc").and_then(Value::as_bool) == Some(true) {
                    return Ok(());
                }
                let product = if provider == "Epic" {
                    id(info, "catalog_item_id")
                        .or_else(|| id(info, "catalogItemId"))
                        .unwrap_or_else(|| format!("app:{app}"))
                } else {
                    app
                };
                let title = text(info, "title")
                    .or_else(|| text(row, "title"))
                    .context("missing Heroic title")?;
                let install =
                    game_dir(&text(row, "install_path").context("missing Heroic install path")?)?;
                ensure!(
                    !install.starts_with(&root) && !root.starts_with(&install),
                    "launcher data is not game install"
                );
                let exe = text(row, "executable");
                add_game(
                    &mut result,
                    Game {
                        provider,
                        product: Some(product),
                        title,
                        source: "heroic_manifest",
                        scope: String::new(),
                    },
                    &install,
                    exe.as_deref().map(Path::new),
                )
            })();
            if processed.is_err() {
                result.warn("heroic_install_skipped");
            }
        }
    }
    Ok(result)
}
fn steam_games(root: &Path, accounts: Accounts) -> Result<Discovery> {
    let inventory = steam::scan(root, accounts, false)?;
    let mut result = Discovery::default();
    for (code, n) in inventory.warnings {
        result.warnings.insert(code.to_owned(), n);
    }
    for app in inventory.installed {
        if !app.directory_present {
            continue;
        }
        if add_game(
            &mut result,
            Game {
                provider: "Steam",
                product: Some(app.app_id.to_string()),
                title: app.title,
                source: "steam_acf",
                scope: String::new(),
            },
            Path::new(&app.install_key),
            None,
        )
        .is_err()
        {
            result.warn("steam_install_skipped");
        }
    }
    for account in inventory.accounts {
        for s in account.shortcuts {
            let Some(exe) = s.target else {
                continue;
            };
            let Some(dir) = exe.parent() else { continue };
            if add_game(
                &mut result,
                Game {
                    provider: "SteamShortcut",
                    product: Some(s.shortcut_game_id),
                    title: s.title,
                    source: "steam_shortcut",
                    scope: account.account_id.to_string(),
                },
                dir,
                Some(&exe),
            )
            .is_err()
            {
                result.warn("steam_shortcut_skipped");
            }
        }
    }
    Ok(result)
}
fn local(root: &Path, title: Option<&str>, exe: Option<&Path>) -> Result<Discovery> {
    let root = chosen_dir(root)?;
    let title = title
        .or_else(|| root.file_name().and_then(|n| n.to_str()))
        .context("provide a game title")?;
    let mut result = Discovery::default();
    // A local title alone is not a product identity; user may link on confirmation.
    add_game(
        &mut result,
        Game {
            provider: "Local",
            product: None,
            title: title.to_owned(),
            source: "user_directory",
            scope: String::new(),
        },
        &root,
        exe,
    )?;
    Ok(result)
}
pub fn scan(
    source: &str,
    root: Option<&Path>,
    accounts: Accounts,
    title: Option<&str>,
    exe: Option<&Path>,
) -> Result<Discovery> {
    let mut result = match source {
        "steam" => steam_games(&steam::resolve_root(root)?, accounts)?,
        "epic" => epic(root.context("provide Epic manifest directory")?)?,
        "gog" => {
            if let Some(root) = root {
                gog(root)?
            } else {
                #[cfg(windows)]
                {
                    gog_registry()
                }
                #[cfg(not(windows))]
                {
                    bail!("provide GOG installation or library directory")
                }
            }
        }
        "heroic" => heroic(root.context("provide Heroic config directory")?)?,
        "local" => local(root.context("provide a game directory")?, title, exe)?,
        "auto" => {
            ensure!(
                root.is_none() && title.is_none() && exe.is_none(),
                "auto scans standard launcher locations only"
            );
            let mut d = Discovery::default();
            if let Ok(root) = steam::resolve_root(None) {
                match steam_games(&root, accounts) {
                    Ok(x) => d.extend(x),
                    Err(_) => d.warn("steam_discovery_unavailable"),
                }
            }
            #[cfg(windows)]
            {
                d.extend(gog_registry());
                let roots = [
                    (
                        "epic",
                        std::env::var_os("PROGRAMDATA").map(|x| {
                            PathBuf::from(x).join("Epic/EpicGamesLauncher/Data/Manifests")
                        }),
                    ),
                    (
                        "heroic",
                        std::env::var_os("APPDATA").map(|x| PathBuf::from(x).join("heroic")),
                    ),
                    (
                        "gog",
                        std::env::var_os("ProgramFiles(x86)")
                            .map(|x| PathBuf::from(x).join("GOG Galaxy/Games")),
                    ),
                ];
                for (source, root) in roots {
                    if let Some(root) = root.filter(|p| p.is_dir()) {
                        let found = match source {
                            "epic" => epic(&root),
                            "heroic" => heroic(&root),
                            _ => gog(&root),
                        };
                        match found {
                            Ok(x) => d.extend(x),
                            Err(_) => d.warn("standard_launcher_discovery_unavailable"),
                        }
                    }
                }
            }
            d
        }
        _ => bail!("unknown discovery source"),
    };
    result.finish()?;
    Ok(result)
}
