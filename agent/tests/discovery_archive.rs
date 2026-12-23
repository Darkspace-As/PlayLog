use playlog_agent::{
    archive,
    core::Session,
    discovery::{catalog, steam::Accounts},
    legacy,
    storage::Database,
};
use rusqlite::Connection;
use serde_json::{json, Value};
use std::{fs, path::Path, process::Command};
use tempfile::tempdir;
use uuid::Uuid;
fn put(path: &Path, data: impl AsRef<[u8]>) {
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, data).unwrap();
}
fn doc(path: &Path, value: Value) {
    put(path, serde_json::to_vec(&value).unwrap());
}
fn epic_manifest(dir: &Path, install: &Path, title: &str, prod: &str, exe: &str) {
    doc(
        &dir.join(format!("{prod}.item")),
        json!({"CatalogItemId":prod,"DisplayName":title,"InstallLocation":install,"LaunchExecutable":exe}),
    );
}
#[test]
fn discover_epic_gog_heroic_and_local_read_only() {
    let t = tempdir().unwrap();
    let root = t.path();
    let epic = root.join("manifests");
    let e = root.join("E游戏");
    put(&e.join("bin/one.exe"), b"synthetic");
    put(&e.join("bin/setup.exe"), b"helper");
    epic_manifest(&epic, &e, "One", "epic-product", "bin/one.exe");
    epic_manifest(&epic, &e, "Helper", "bad-helper", "bin/setup.exe");
    epic_manifest(&epic, &e, "Traversal", "bad-traversal", "../external.exe");
    put(&root.join("external.exe"), b"outside");
    put(&epic.join("broken.item"), b"{");
    let result = catalog::scan("epic", Some(&epic), Accounts::None, None, None).unwrap();
    assert_eq!(result.candidates.len(), 1);
    assert_eq!(
        result.candidates[0].product_id.as_deref(),
        Some("epic-product")
    );
    assert_eq!(result.candidates[0].match_kind, "exact");
    let encoded = serde_json::to_string(&result).unwrap();
    assert!(
        !encoded.contains("InstallLocation")
            && !encoded.contains("E游戏")
            && !encoded.contains("root_key")
    );
    let gog = root.join("GOG");
    let game = gog.join("Two");
    put(&game.join("two.exe"), b"test");
    doc(
        &game.join("goggame-123.info"),
        json!({"gameId":"123","name":"Two","playTasks":[{"type":"FileTask","path":"two.exe","isPrimary":true}]}),
    );
    let found = catalog::scan("gog", Some(&gog), Accounts::None, None, None).unwrap();
    assert_eq!(found.candidates.len(), 1);
    assert_eq!(found.candidates[0].provider, "GOG");
    let heroic = root.join("Heroic");
    let other = root.join("third");
    put(&other.join("three.exe"), b"test");
    doc(
        &heroic.join("store_cache/legendary_library.json"),
        json!({"games":[{"app_name":"app","catalog_item_id":"epic-third","title":"Three"}]}),
    );
    doc(
        &heroic.join("legendaryConfig/legendary/installed.json"),
        json!({"app":{"app_name":"app","install_path":other,"executable":"three.exe"}}),
    );
    let h = catalog::scan("heroic", Some(&heroic), Accounts::None, None, None).unwrap();
    assert_eq!(h.candidates.len(), 1);
    assert_eq!(h.candidates[0].product_id.as_deref(), Some("epic-third"));
    let local = catalog::scan("local", Some(&e), Accounts::None, Some("Local One"), None).unwrap();
    assert_eq!(local.candidates.len(), 1);
    assert_eq!(local.candidates[0].executable_name, "one.exe");
    assert_eq!(fs::read(e.join("bin/one.exe")).unwrap(), b"synthetic");
}
#[test]
fn candidate_confirm_reinstall_product_identity_and_ambiguity() {
    let t = tempdir().unwrap();
    let manifests = t.path().join("manifests");
    let old = t.path().join("old");
    let new = t.path().join("new");
    put(&old.join("game.exe"), b"one");
    epic_manifest(&manifests, &old, "First title", "stable", "game.exe");
    let mut db = Database::open(&t.path().join("agent.db")).unwrap();
    let scan = catalog::scan("epic", Some(&manifests), Accounts::None, None, None).unwrap();
    db.import_candidates(&scan, 1).unwrap();
    db.import_candidates(&scan, 2).unwrap();
    assert_eq!(db.candidates().unwrap().len(), 1);
    assert!(db.rules().unwrap().is_empty());
    let c = db.candidates().unwrap().remove(0);
    let key = db.confirm_candidate(&c.id, None, None).unwrap();
    assert_eq!(db.confirm_candidate(&c.id, None, None).unwrap(), key);
    put(&new.join("game.exe"), b"two");
    epic_manifest(&manifests, &new, "Renamed title", "stable", "game.exe");
    db.import_candidates(
        &catalog::scan("epic", Some(&manifests), Accounts::None, None, None).unwrap(),
        3,
    )
    .unwrap();
    let second = db
        .candidates()
        .unwrap()
        .into_iter()
        .find(|c| c.confirmed_installation.is_none())
        .unwrap();
    let second = db.confirm_candidate(&second.id, None, None).unwrap();
    assert_eq!(key.game_id, second.game_id);
    assert_ne!(key.installation_id, second.installation_id);
    assert_eq!(db.identity_catalog().unwrap().products.len(), 1);
    assert_eq!(db.rules().unwrap().len(), 2);
    // A second product uses exactly the same executable. Explicit conflicting
    // attribution cannot silently reassign the running rule.
    epic_manifest(&manifests, &new, "Unrelated", "other", "game.exe");
    db.import_candidates(
        &catalog::scan("epic", Some(&manifests), Accounts::None, None, None).unwrap(),
        4,
    )
    .unwrap();
    let other = db
        .candidates()
        .unwrap()
        .into_iter()
        .find(|c| c.product_id.as_deref() == Some("other"))
        .unwrap();
    assert!(other.ambiguous);
    assert!(db.confirm_candidate(&other.id, None, None).is_err());
    assert_eq!(db.rules().unwrap().len(), 2);
    assert_eq!(db.identity_catalog().unwrap().products.len(), 1);
}
#[test]
fn local_confirmation_profiles_and_stale_exe() {
    let t = tempdir().unwrap();
    let game = t.path().join("game");
    put(&game.join("run.exe"), b"test");
    let mut db = Database::open(&t.path().join("agent.db")).unwrap();
    let scan = catalog::scan("local", Some(&game), Accounts::None, None, None).unwrap();
    db.import_candidates(&scan, 1).unwrap();
    let wrong = db.create_profile("Epic", "Not local").unwrap();
    let local = db.create_profile("Local", "Personal").unwrap();
    let c = db.candidates().unwrap().remove(0);
    assert!(db.confirm_candidate(&c.id, None, Some(&wrong.id)).is_err());
    fs::remove_file(game.join("run.exe")).unwrap();
    assert!(db.confirm_candidate(&c.id, None, Some(&local.id)).is_err());
    put(&game.join("run.exe"), b"new");
    let k = db.confirm_candidate(&c.id, None, Some(&local.id)).unwrap();
    assert_eq!(
        db.identity_catalog().unwrap().installations[0]
            .profile_id
            .as_deref(),
        Some(local.id.as_str())
    );
    assert_eq!(db.rules().unwrap().values().next(), Some(&k));
}
#[test]
fn legacy_whitelist_preview_and_conflicts() {
    let t = tempdir().unwrap();
    let db_path = t.path().join("old.db");
    let conn = Connection::open(&db_path).unwrap();
    conn.execute_batch("CREATE TABLE queue(id TEXT PRIMARY KEY,body TEXT);CREATE TABLE active(path TEXT,body TEXT);").unwrap();
    let event = json!({"id":"event-1","title":"Game","platform":"Steam","appId":"100","device":"PRIVATE_DEVICE","account":"PRIVATE_ACCOUNT","note":"PRIVATE_NOTE","password":"SECRET","start":100,"end":200,"rev":1});
    conn.execute(
        "INSERT INTO queue VALUES('event-1',?1)",
        [event.to_string()],
    )
    .unwrap();
    conn.execute("INSERT INTO active VALUES('/private/path','private')", [])
        .unwrap();
    drop(conn);
    let before = fs::read(&db_path).unwrap();
    let preview = legacy::preview(&db_path).unwrap();
    assert_eq!(preview.records.len(), 1);
    assert!(!serde_json::to_string(&preview).unwrap().contains("PRIVATE"));
    let mut db = Database::open(&t.path().join("agent.db")).unwrap();
    assert_eq!(legacy::apply(&mut db, &preview, 1000).unwrap().imported, 1);
    assert_eq!(
        legacy::apply(&mut db, &preview, 1001).unwrap().duplicates,
        1
    );
    assert_eq!(fs::read(&db_path).unwrap(), before);
    let path = t.path().join("library.json");
    let mut conflict = event;
    conflict["end"] = json!(300);
    doc(
        &path,
        json!([conflict,{"id":"lib-example","kind":"library","title":"Game","platform":"Steam","appId":"100","start":0,"end":0,"minutes":500,"rev":0}]),
    );
    let preview = legacy::preview(&path).unwrap();
    let imported = legacy::apply(&mut db, &preview, 1002).unwrap();
    assert_eq!(imported.conflicts, 1);
    assert_eq!(imported.imported, 1);
    let rows = legacy::catalog(&db).unwrap();
    assert_eq!(rows.len(), 2);
    assert!(rows
        .iter()
        .any(|r| r.record.cumulative_minutes == Some(500)));
    assert_eq!(db.status().unwrap().observed_run_ms, 0);
    assert!(db.preview().unwrap().sessions.is_empty());
    assert!(!serde_json::to_string(&rows).unwrap().contains("PRIVATE"));
}
fn new_archive(root: &Path) -> (Database, playlog_agent::core::GameKey) {
    fs::create_dir_all(root).unwrap();
    let mut db = Database::open(&root.join("agent.db")).unwrap();
    let game = db
        .register(Some("Synthetic"), None, None, "/fixture/game.exe")
        .unwrap();
    (db, game)
}
#[test]
fn archive_hash_dedup_associations_and_verified_backup() {
    let t = tempdir().unwrap();
    let root = t.path().join("数据");
    let (mut db, game) = new_archive(&root);
    let src = t.path().join("图.png");
    put(&src, b"synthetic image bytes");
    let first = archive::add(&mut db, &root, &game.game_id, "screenshot", &src, 100).unwrap();
    let again = archive::add(&mut db, &root, &game.game_id, "screenshot", &src, 200).unwrap();
    assert_eq!(first.id, again.id);
    let session = Session {
        id: Uuid::new_v4().to_string(),
        game: game.clone(),
        device_id: db.device_id().into(),
        start_ms: 1,
        end_ms: 10,
        observed_run_ms: 9,
        foreground_observed_ms: 0,
        foreground_known_ms: 0,
        end_reason: Some("process_exited".into()),
    };
    db.persist(std::slice::from_ref(&session)).unwrap();
    let second = archive::add_associated(
        &mut db,
        &root,
        &game.game_id,
        "screenshot",
        &src,
        300,
        archive::Association {
            session_id: Some(session.id.clone()),
            ..Default::default()
        },
    )
    .unwrap();
    assert_ne!(first.id, second.id);
    assert_eq!(first.sha256, second.sha256);
    assert_eq!(
        second.installation_id.as_deref(),
        Some(game.installation_id.as_str())
    );
    assert_eq!(archive::list(&db).unwrap().len(), 2);
    assert_eq!(archive::doctor(&db, &root).unwrap().objects_checked, 1);
    let save = t.path().join("state.sav");
    put(&save, b"save bytes");
    archive::add(&mut db, &root, &game.game_id, "save", &save, 400).unwrap();
    let target = t.path().join("新目录");
    let report = archive::backup(&db, &root, &target).unwrap();
    assert!(report.verified);
    assert_eq!(report.objects_copied, 2);
    let copied = Database::open(&target.join("agent.db")).unwrap();
    assert_eq!(copied.device_id(), db.device_id());
    assert_eq!(copied.preview().unwrap().sessions, vec![session]);
    assert!(archive::doctor(&copied, &target).unwrap().healthy);
    assert!(archive::doctor(&db, &root).unwrap().healthy);
    assert!(archive::backup(&db, &root, &target).is_err());
    assert_eq!(fs::read(src).unwrap(), b"synthetic image bytes");
}
#[test]
fn archive_quota_corruption_retention_receipts_and_log_rotation() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, game) = new_archive(&root);
    let src = t.path().join("save.sav");
    put(&src, b"12345678");
    archive::retention(&mut db, Some(8), Some(1), 100).unwrap();
    let asset = archive::add(&mut db, &root, &game.game_id, "save", &src, 100).unwrap();
    let second = t.path().join("other.sav");
    put(&second, b"abcdef");
    assert!(archive::add(&mut db, &root, &game.game_id, "save", &second, 101).is_err());
    let policy = archive::retention(&mut db, None, None, 200000).unwrap();
    assert_eq!(policy.older_objects, 1);
    assert!(!policy.automatic_deletion);
    assert_eq!(policy.used_bytes, 8);
    let id = Uuid::new_v4().to_string();
    assert!(
        archive::record_receipt(&mut db, &id, &asset.sha256, "validated_package", 100).unwrap()
    );
    assert!(
        !archive::record_receipt(&mut db, &id, &asset.sha256, "validated_package", 101).unwrap()
    );
    assert!(
        archive::record_receipt(&mut db, &id, &"0".repeat(64), "validated_package", 102).is_err()
    );
    assert!(!archive::changes(&db, 0).unwrap().is_empty());
    let object = root
        .join("games")
        .join(game.game_id)
        .join("objects")
        .join(asset.sha256);
    put(&object, b"tampered");
    let report = archive::doctor(&db, &root).unwrap();
    assert!(!report.healthy);
    assert_eq!(report.problems.len(), 1);
    assert!(archive::backup(&db, &root, &t.path().join("bad-copy")).is_err());
    assert!(!t.path().join("bad-copy").exists());
    assert_eq!(fs::read(src).unwrap(), b"12345678");
    archive::log_event(&root, "archive_add", 100).unwrap();
    put(&root.join("logs/events.log"), vec![b'x'; 256 * 1024]);
    archive::log_event(&root, "archive_add", 101).unwrap();
    assert!(root.join("logs/events.1.log").exists());
    assert_eq!(
        fs::read_to_string(root.join("logs/events.log")).unwrap(),
        "101 archive_add\n"
    );
}
#[test]
fn read_only_discovery_cli_does_not_create_data() {
    let t = tempdir().unwrap();
    let game = t.path().join("local");
    put(&game.join("run.exe"), b"fixture");
    let data = t.path().join("agent");
    let run = |cmd: &str| {
        Command::new(env!("CARGO_BIN_EXE_playlog-agent"))
            .arg("--data-dir")
            .arg(&data)
            .arg(cmd)
            .args(["--source", "local", "--root"])
            .arg(&game)
            .output()
            .unwrap()
    };
    assert!(run("discover").status.success());
    assert!(!data.exists());
    let out = run("discover-save");
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    assert!(data.join("agent.db").exists());
}

#[test]
fn switch_profile_keeps_historical_installation_and_rename_preserves_work() {
    let t = tempdir().unwrap();
    let game_dir = t.path().join("game");
    put(&game_dir.join("game.exe"), b"test");
    let mut db = Database::open(&t.path().join("agent.db")).unwrap();
    db.import_candidates(
        &catalog::scan("local", Some(&game_dir), Accounts::None, None, None).unwrap(),
        100,
    )
    .unwrap();
    let candidate = db.candidates().unwrap().remove(0);
    let p1 = db.create_profile("Local", "first").unwrap();
    let p2 = db.create_profile("Local", "second").unwrap();
    let first = db
        .confirm_candidate(&candidate.id, None, Some(&p1.id))
        .unwrap();
    let session = Session {
        id: Uuid::new_v4().to_string(),
        game: first.clone(),
        device_id: db.device_id().into(),
        start_ms: 0,
        end_ms: 12,
        observed_run_ms: 12,
        foreground_observed_ms: 0,
        foreground_known_ms: 0,
        end_reason: Some("process_exited".into()),
    };
    db.persist(std::slice::from_ref(&session)).unwrap();
    assert!(db
        .confirm_candidate(&candidate.id, Some(&first.game_id), Some(&p2.id))
        .is_err());
    let next = db
        .switch_candidate_profile(&candidate.id, &first.game_id, Some(&p2.id))
        .unwrap();
    assert_eq!(first.game_id, next.game_id);
    assert_ne!(first.installation_id, next.installation_id);
    assert_eq!(db.rules().unwrap().values().next(), Some(&next));
    assert_eq!(db.preview().unwrap().sessions[0], session);
    let back = db
        .switch_candidate_profile(&candidate.id, &first.game_id, Some(&p1.id))
        .unwrap();
    assert_eq!(back, first);
    db.rename_game(&first.game_id, "New title").unwrap();
    assert!(db.games().unwrap().iter().all(|g| g.title == "New title"));
}
#[test]
fn offline_steam_details_whitelist_and_older_snapshot() {
    use playlog_agent::metadata;
    let t = tempdir().unwrap();
    let mut db = Database::open(&t.path().join("agent.db")).unwrap();
    let data = t.path().join("details.json");
    doc(
        &data,
        json!({"100":{"success":true,"data":{"steam_appid":100,"name":"Game","developers":["Developer"],"genres":[{"description":"Action"}],"header_image":"https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/100/header.jpg","private":"not exported"}},"200":{"success":true,"data":{"steam_appid":201,"name":"Wrong"}},"300":{"success":true,"data":{"steam_appid":300,"name":"Other","header_image":"https://not-steam.example/private.jpg"}}}),
    );
    let result = metadata::import(&mut db, &data, 200).unwrap();
    assert_eq!(result.imported, 2);
    assert_eq!(result.skipped, 1);
    let rows = metadata::catalog(&db).unwrap();
    assert_eq!(rows.len(), 2);
    assert_eq!(
        rows[0].details["header_image"],
        "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/100/header.jpg"
    );
    assert!(rows[1].details["header_image"].is_null());
    assert!(!serde_json::to_string(&rows)
        .unwrap()
        .contains("not exported"));
    doc(
        &data,
        json!({"100":{"success":true,"data":{"steam_appid":100,"name":"Old title"}}}),
    );
    metadata::import(&mut db, &data, 100).unwrap();
    assert_eq!(metadata::catalog(&db).unwrap()[0].details["title"], "Game");
}
#[cfg(unix)]
#[test]
fn archive_refuses_redirected_managed_directory() {
    use std::os::unix::fs::symlink;
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, game) = new_archive(&root);
    let outside = t.path().join("outside");
    fs::create_dir(&outside).unwrap();
    symlink(&outside, root.join("games")).unwrap();
    let src = t.path().join("shot.png");
    put(&src, b"synthetic");
    assert!(archive::add(&mut db, &root, &game.game_id, "screenshot", &src, 10).is_err());
    assert_eq!(fs::read_dir(outside).unwrap().count(), 0);
}
