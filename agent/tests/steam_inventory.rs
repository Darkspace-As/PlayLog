//! No real Steam or account data; all fixtures are created in temp directories.
use playlog_agent::{
    discovery::steam::{self, Accounts},
    storage::Database,
};
use rusqlite::Connection;
use std::{
    fs,
    path::{Path, PathBuf},
    process::Command,
};
use tempfile::{tempdir, TempDir};

fn put(path: &Path, data: impl AsRef<[u8]>) {
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, data).unwrap();
}
fn vdf_escape(s: &str) -> String {
    s.replace('\\', "\\\\").replace('"', "\\\"")
}
fn manifest(root: &Path, id: u32, title: &str, dir: &str, build: u64) {
    put(
        &root.join(format!("steamapps/appmanifest_{id}.acf")),
        format!(
            r#""AppState" {{ "appid" "{id}" "name" "{title}" "installdir" "{dir}" "buildid" "{build}" "LastUpdated" "1700000000" }}"#
        ),
    );
}
fn history(root: &Path, account: u32, fields: &str) {
    put(
        &root.join(format!("userdata/{account}/config/localconfig.vdf")),
        format!(
            r#""UserLocalConfigStore" {{ "Software" {{ "Valve" {{ "Steam" {{ "Apps" {{ "100" {{ {fields} }} "200" {{ "Playtime" "0" }} }} }} }} }} "UnrelatedPrivateField" "fixture-secret-not-exported" }}"#
        ),
    );
}
fn binary_text(buf: &mut Vec<u8>, key: &str, value: &str) {
    buf.push(1);
    buf.extend(key.as_bytes());
    buf.push(0);
    buf.extend(value.as_bytes());
    buf.push(0);
}
fn shortcut(root: &Path, account: u32, id: u32) {
    let mut buf = b"\x00shortcuts\x00\x000\x00\x02appid\x00".to_vec();
    buf.extend(id.to_le_bytes());
    binary_text(&mut buf, "AppName", "Local fixture");
    binary_text(
        &mut buf,
        "Exe",
        &format!("\"{}\"", root.join("private-fixture.exe").display()),
    );
    binary_text(&mut buf, "LaunchOptions", "--fixture-private-argument");
    buf.extend([8, 8, 8]);
    put(
        &root.join(format!("userdata/{account}/config/shortcuts.vdf")),
        buf,
    );
}
fn fixture() -> (TempDir, PathBuf, PathBuf) {
    let t = tempdir().unwrap();
    let root = t.path().join("Steam");
    let extra = t.path().join("第二库");
    fs::create_dir_all(root.join("steamapps/common/One")).unwrap();
    fs::create_dir_all(extra.join("steamapps/common/Two")).unwrap();
    let escaped = vdf_escape(extra.to_str().unwrap());
    put(
        &root.join("steamapps/libraryfolders.vdf"),
        format!(
            r#""libraryfolders" {{ "1" {{ "path" "{escaped}" "apps" {{ "200" "12" }} }} "2" {{ "path" "{escaped}" }} }}"#
        ),
    );
    manifest(&root, 100, "One", "One", 12345);
    manifest(&extra, 200, "Two", "Two", 45678);
    // Invalid manifest, traversal and unrelated files must not poison valid entries.
    manifest(&extra, 300, "Bad", "../escape", 1);
    put(
        &root.join("steamapps/appmanifest_999.acf"),
        b"\"AppState\" {",
    );
    history(
        &root,
        111111111,
        r#""Playtime" "125" "LastPlayed" "1700000000""#,
    );
    history(
        &root,
        222222222,
        r#""Playtime" "30" "LastPlayed" "1700000010""#,
    );
    shortcut(&root, 111111111, 0x80000001);
    let long = ((0x80000001u64 << 32) | 0x02000000).to_string();
    for name in ["100".to_owned(), long, "987654321012345".to_owned()] {
        let dir = root.join(format!("userdata/111111111/760/remote/{name}/screenshots"));
        put(&dir.join("shot.JPG"), b"fixture image metadata only");
        put(&dir.join("thumbnails/shot.jpg"), b"not an original");
        put(&dir.join("random.txt"), b"not an image extension");
    }
    (t, root, extra)
}
#[test]
fn multilibrary_accounts_shortcuts_media_privacy_and_readonly() {
    let (_t, root, _extra) = fixture();
    let online = steam::scan(&root, Accounts::None, false).unwrap();
    assert_eq!(online.library_count, 2);
    assert_eq!(online.installed.len(), 2);
    assert!(online.accounts.is_empty());
    assert_eq!(online.installed[0].build_id, Some(12345));
    assert_eq!(online.warnings["manifest_invalid_or_unreadable"], 2);
    assert!(steam::scan(&root, Accounts::None, true).is_err());
    let file = root.join("userdata/111111111/config/localconfig.vdf");
    let original = fs::read(&file).unwrap();
    let scan = steam::scan(&root, Accounts::All, true).unwrap();
    assert_eq!(scan.accounts.len(), 2);
    assert_eq!(scan.accounts[0].history[0].cumulative_minutes, Some(125));
    assert_eq!(scan.accounts[0].history[1].cumulative_minutes, Some(0));
    assert_eq!(scan.accounts[1].history[0].cumulative_minutes, Some(30));
    assert_eq!(scan.accounts[0].shortcuts.len(), 1);
    assert_eq!(scan.accounts[0].shortcuts[0].shortcut_id, 0x80000001);
    assert!(scan.accounts[0].shortcuts[0].target_has_absolute_exe_path);
    let groups = &scan.accounts[0].screenshots;
    assert_eq!(groups.len(), 3);
    for kind in ["steam_app_id", "shortcut_exact_id", "unresolved"] {
        assert!(groups
            .iter()
            .any(|s| s.association == kind && s.image_count == 1));
    }
    let json = serde_json::to_string(&scan).unwrap();
    for forbidden in [
        "111111111",
        "222222222",
        "install_key",
        "fixture-secret-not-exported",
        "fixture-private-argument",
        "private-fixture.exe",
    ] {
        assert!(!json.contains(forbidden), "{forbidden}")
    }
    assert_eq!(fs::read(file).unwrap(), original);
}
#[test]
fn repeat_import_history_is_not_sessions_and_missing_is_not_zero() {
    let (t, root, _extra) = fixture();
    let path = t.path().join("agent.db");
    let mut db = Database::open(&path).unwrap();
    let scan = steam::scan(&root, Accounts::All, false).unwrap();
    db.import_steam(&scan, 1000).unwrap();
    db.import_steam(&scan, 1000).unwrap();
    let first = db.steam_catalog().unwrap();
    assert_eq!(first.installations.len(), 2);
    assert_eq!(first.history.len(), 4);
    assert_eq!(first.shortcuts.len(), 1);
    assert_ne!(first.history[0].profile_id, first.history[2].profile_id);
    let profile = first
        .history
        .iter()
        .find(|r| r.cumulative_minutes == Some(125))
        .unwrap()
        .profile_id
        .clone();
    history(&root, 111111111, r#""LastPlayed" "1700000020""#);
    let next = steam::scan(&root, Accounts::One(111111111), false).unwrap();
    db.import_steam(&next, 2000).unwrap();
    // Older observation cannot replace more recent last-played.
    db.import_steam(&scan, 500).unwrap();
    let after = db.steam_catalog().unwrap();
    let h = after
        .history
        .iter()
        .find(|r| r.profile_id == profile && r.app_id == 100)
        .unwrap();
    assert_eq!(h.cumulative_minutes, Some(125));
    assert_eq!(h.minutes_observed_at_unix, Some(1000));
    assert_eq!(h.last_played_unix, Some(1700000020));
    assert_eq!(h.last_played_observed_at_unix, Some(2000));
    assert_eq!(db.status().unwrap().observed_run_ms, 0);
    assert!(db.preview().unwrap().sessions.is_empty());
    let json = serde_json::to_string(&after).unwrap();
    assert!(
        !json.contains("111111111") && !json.contains("222222222") && !json.contains("install_key")
    );
    drop(db);
    assert_eq!(
        Database::open(&path)
            .unwrap()
            .steam_catalog()
            .unwrap()
            .history
            .len(),
        4
    );
}
#[test]
fn corrupt_account_does_not_erase_other_or_persisted_history() {
    let (t, root, _extra) = fixture();
    let mut db = Database::open(&t.path().join("agent.db")).unwrap();
    db.import_steam(&steam::scan(&root, Accounts::All, false).unwrap(), 100)
        .unwrap();
    put(
        &root.join("userdata/111111111/config/localconfig.vdf"),
        b"broken {",
    );
    put(
        &root.join("userdata/111111111/config/shortcuts.vdf"),
        [0, 1],
    );
    let next = steam::scan(&root, Accounts::All, false).unwrap();
    assert_eq!(next.warnings["history_file_unreadable"], 1);
    assert_eq!(next.warnings["shortcut_file_unreadable"], 1);
    assert_eq!(next.accounts[1].history.len(), 2);
    db.import_steam(&next, 200).unwrap();
    assert_eq!(db.steam_catalog().unwrap().history.len(), 4);
    assert_eq!(db.steam_catalog().unwrap().shortcuts.len(), 1);
}
#[test]
fn schema1_upgrade_preserves_game_and_device() {
    let t = tempdir().unwrap();
    let path = t.path().join("agent.db");
    let mut db = Database::open(&path).unwrap();
    let device = db.device_id().to_owned();
    let game = db
        .register(Some("fixture"), None, None, "/fixture/game.exe")
        .unwrap();
    drop(db);
    // Exact v1 shape: remove only tables and triggers introduced after v1.
    let conn = Connection::open(&path).unwrap();
    remove_v3(&conn);
    conn.execute_batch("DROP TABLE steam_history; DROP TABLE steam_shortcuts; DROP TABLE steam_profiles; DROP TABLE steam_installations; PRAGMA user_version=1;").unwrap();
    drop(conn);
    let db = Database::open(&path).unwrap();
    assert_eq!(db.device_id(), device);
    assert_eq!(db.rules().unwrap().values().next(), Some(&game));
    assert!(db.steam_catalog().unwrap().history.is_empty());
    drop(db);
    let conn = Connection::open(&path).unwrap();
    let version: i64 = conn
        .pragma_query_value(None, "user_version", |r| r.get(0))
        .unwrap();
    assert_eq!(version, 5);
    let backup = fs::read_dir(t.path().join("backups"))
        .unwrap()
        .find_map(|e| {
            let p = e.ok()?.path();
            (p.extension()?.to_str()? == "db").then_some(p)
        })
        .unwrap();
    let backup = Connection::open(backup).unwrap();
    let old: i64 = backup
        .pragma_query_value(None, "user_version", |r| r.get(0))
        .unwrap();
    assert_eq!(old, 1);
    let count: i64 = backup
        .query_row("SELECT COUNT(*) FROM games", [], |r| r.get(0))
        .unwrap();
    assert_eq!(count, 1);
}
#[test]
fn cli_scan_does_not_create_database_and_import_is_explicit() {
    let (t, root, _) = fixture();
    let dir = t.path().join("agent-data");
    let cli = |command: &str| {
        Command::new(env!("CARGO_BIN_EXE_playlog-agent"))
            .arg("--data-dir")
            .arg(&dir)
            .arg(command)
            .args(["--root", root.to_str().unwrap(), "--account", "all"])
            .output()
            .unwrap()
    };
    let scan = cli("steam-scan");
    assert!(
        scan.status.success(),
        "{}",
        String::from_utf8_lossy(&scan.stderr)
    );
    assert!(!dir.exists());
    let import = cli("steam-import");
    assert!(
        import.status.success(),
        "{}",
        String::from_utf8_lossy(&import.stderr)
    );
    assert!(dir.join("agent.db").exists());
    let db = Database::open(&dir.join("agent.db")).unwrap();
    assert_eq!(db.steam_catalog().unwrap().history.len(), 4);
}
#[cfg(unix)]
#[test]
fn rejects_link_outside_account_directory() {
    use std::os::unix::fs::symlink;
    let (t, root, _) = fixture();
    let cfg = root.join("userdata/111111111/config/localconfig.vdf");
    let external = t.path().join("outside.vdf");
    fs::rename(&cfg, &external).unwrap();
    symlink(&external, &cfg).unwrap();
    let scan = steam::scan(&root, Accounts::One(111111111), false).unwrap();
    assert!(scan.accounts[0].history.is_empty());
    assert_eq!(scan.warnings["history_file_unreadable"], 1);
}

#[test]
fn steam_discovery_confirms_product_and_account_scoped_shortcut() {
    use playlog_agent::discovery::catalog;
    let (t, root, extra) = fixture();
    put(&root.join("steamapps/common/One/one.exe"), b"fixture");
    put(&extra.join("steamapps/common/Two/two.exe"), b"fixture");
    put(&root.join("private-fixture.exe"), b"fixture");
    let mut db = Database::open(&t.path().join("agent.db")).unwrap();
    let inventory = steam::scan(&root, Accounts::All, false).unwrap();
    db.import_steam(&inventory, 100).unwrap();
    let candidates = catalog::scan("steam", Some(&root), Accounts::All, None, None).unwrap();
    assert_eq!(candidates.candidates.len(), 3);
    db.import_candidates(&candidates, 100).unwrap();
    let candidates = db.candidates().unwrap();
    let app = candidates
        .iter()
        .find(|c| c.provider == "Steam" && c.product_id.as_deref() == Some("100"))
        .unwrap();
    let game = db.confirm_candidate(&app.id, None, None).unwrap();
    let shortcut = candidates
        .iter()
        .find(|c| c.provider == "SteamShortcut")
        .unwrap();
    let shortcut_game = db.confirm_candidate(&shortcut.id, None, None).unwrap();
    let catalog = db.steam_catalog().unwrap();
    assert_eq!(
        catalog.installations[0].linked_game_id.as_deref(),
        Some(game.game_id.as_str())
    );
    assert!(catalog
        .history
        .iter()
        .filter(|h| h.app_id == 100)
        .all(|h| h.linked_game_id.as_deref() == Some(game.game_id.as_str())));
    assert_eq!(
        catalog.shortcuts[0].linked_game_id.as_deref(),
        Some(shortcut_game.game_id.as_str())
    );
    let identities = db.identity_catalog().unwrap();
    assert!(identities
        .products
        .iter()
        .any(|p| p.provider == "SteamShortcut" && p.profile_id.is_some()));
    assert_eq!(db.rules().unwrap().len(), 2);
}

fn remove_v3(conn: &Connection) {
    conn.execute_batch("DROP TABLE sync_targets; DROP TABLE capture_version_files; DROP TABLE capture_versions; DROP TABLE capture_entries; DROP TABLE capture_pending; DROP TABLE capture_thumbnails; DROP TABLE capture_sources;").unwrap();
    conn.execute_batch("DROP TRIGGER steam_app_insert; DROP TRIGGER steam_app_update; DROP TRIGGER steam_history_insert; DROP TRIGGER steam_history_update; DROP TRIGGER steam_shortcut_insert; DROP TRIGGER steam_shortcut_update; DROP TRIGGER session_insert; DROP TRIGGER session_update; DROP TRIGGER game_insert; DROP TRIGGER game_update; DROP TRIGGER installation_insert; DROP TRIGGER profile_insert; DROP TRIGGER identity_insert; DROP TRIGGER install_profile_guard; DROP TRIGGER identity_profile_guard; DROP TABLE media; DROP TABLE save_snapshots; DROP TABLE objects; DROP TABLE steam_details; DROP TABLE retention_policy; DROP TABLE transfer_receipts; DROP TABLE legacy_records; DROP TABLE candidates; DROP TABLE install_details; DROP TABLE identities; DROP TABLE profiles; DROP TABLE observations; DROP TABLE devices; DROP TABLE change_log; PRAGMA user_version=2;").unwrap();
}

#[test]
fn schema2_preserves_steam_history_and_backup() {
    let (t, root, _) = fixture();
    let path = t.path().join("agent.db");
    let mut db = Database::open(&path).unwrap();
    db.import_steam(&steam::scan(&root, Accounts::All, false).unwrap(), 100)
        .unwrap();
    let old = db.steam_catalog().unwrap().history[0].profile_id.clone();
    drop(db);
    let conn = Connection::open(&path).unwrap();
    remove_v3(&conn);
    drop(conn);
    let db = Database::open(&path).unwrap();
    let catalog = db.steam_catalog().unwrap();
    assert_eq!(catalog.history.len(), 4);
    assert!(db
        .identity_catalog()
        .unwrap()
        .profiles
        .iter()
        .any(|p| p.id == old));
    let files = fs::read_dir(t.path().join("backups"))
        .unwrap()
        .collect::<Vec<_>>();
    assert_eq!(files.len(), 1);
}
