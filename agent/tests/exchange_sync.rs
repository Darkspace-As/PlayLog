use playlog_agent::{
    archive,
    capture::{self, Collector, SourceSpec},
    core::{GameKey, Session},
    exchange::{self, Selection},
    storage::Database,
    sync,
};
use rusqlite::Connection;
use std::{
    fs,
    io::{Read, Write},
    path::Path,
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};
use tempfile::tempdir;
use uuid::Uuid;
use zip::{write::SimpleFileOptions, ZipArchive, ZipWriter};
fn db(root: &Path) -> (Database, GameKey) {
    fs::create_dir_all(root).unwrap();
    let mut db = Database::open(&root.join("agent.db")).unwrap();
    let g = db
        .register(
            Some("Fixture"),
            Some("Local"),
            None,
            "private-exe-path-not-exported",
        )
        .unwrap();
    (db, g)
}
fn session(db: &Database, g: &GameKey, start: i64, closed: bool, continuous: bool) -> Session {
    Session {
        id: Uuid::new_v4().to_string(),
        game: g.clone(),
        device_id: db.device_id().into(),
        start_ms: start,
        end_ms: start + 5000,
        observed_run_ms: if continuous { 5000 } else { 3000 },
        foreground_observed_ms: 1000,
        foreground_known_ms: 2000,
        end_reason: closed.then(|| "process_exited".into()),
    }
}
fn write(p: &Path, b: &[u8]) {
    fs::create_dir_all(p.parent().unwrap()).unwrap();
    fs::write(p, b).unwrap()
}
fn create_media_and_save(db: &mut Database, root: &Path, g: &GameKey, base: &Path) {
    let screenshot = base.join("screens");
    fs::create_dir_all(&screenshot).unwrap();
    image::RgbImage::from_pixel(32, 32, image::Rgb([100, 200, 0]))
        .save(screenshot.join("private-filename.png"))
        .unwrap();
    let save = base.join("saves");
    write(&save.join("private-save-name.sav"), b"saved-data");
    for (kind, p) in [("screenshot", screenshot), ("save", save)] {
        capture::add_source(
            db,
            root,
            SourceSpec {
                kind,
                game: Some(&g.game_id),
                profile: None,
                installation: Some(&g.installation_id),
                root: &p,
                selected: vec![],
            },
        )
        .unwrap();
    }
    let mut c = Collector::new();
    c.scan(db, root, None, 100).unwrap();
    thread::sleep(Duration::from_millis(2100));
    let r = c.scan(db, root, None, 103).unwrap();
    assert!(r.iter().all(|x| x.errors == 0));
    assert_eq!(capture::catalog(db).unwrap().versions.len(), 1);
}
fn zip_entries(path: &Path) -> Vec<(String, Vec<u8>)> {
    let mut z = ZipArchive::new(fs::File::open(path).unwrap()).unwrap();
    (0..z.len())
        .map(|i| {
            let mut f = z.by_index(i).unwrap();
            let name = f.name().into();
            let mut bytes = Vec::new();
            f.read_to_end(&mut bytes).unwrap();
            (name, bytes)
        })
        .collect()
}
fn rewrite(path: &Path, entries: Vec<(String, Vec<u8>)>) {
    let mut z = ZipWriter::new(fs::File::create(path).unwrap());
    for (n, b) in entries {
        z.start_file(n, SimpleFileOptions::default()).unwrap();
        z.write_all(&b).unwrap()
    }
    z.finish().unwrap();
}
#[test]
fn full_zip_opaque_paths_deterministic_media_saves_and_filters() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = db(&root);
    let g2 = db
        .register(Some("Other"), None, None, "other-private-path")
        .unwrap();
    let a = session(&db, &g, 1000, true, false);
    let b = session(&db, &g2, 2000, true, true);
    db.persist(&[a, b]).unwrap();
    create_media_and_save(&mut db, &root, &g, t.path());
    let s = Selection {
        game_ids: vec![g.game_id.clone()],
        media: true,
        saves: true,
        thumbnails: true,
        media_files: true,
        save_files: true,
        ..Default::default()
    };
    let first = t.path().join("first.zip");
    let second = t.path().join("second.zip");
    let r = exchange::export(&db, &root, &first, s.clone(), None).unwrap();
    let r2 = exchange::export(&db, &root, &second, s, None).unwrap();
    assert_eq!(
        (
            r.games,
            r.sessions,
            r.media,
            r.save_versions,
            r.payload_files
        ),
        (1, 1, 1, 1, 3)
    );
    assert_eq!(r.package_id, r2.package_id);
    assert_eq!(r.sha256, r2.sha256);
    assert_eq!(exchange::inspect(&first).unwrap().sha256, r.sha256);
    let entries = zip_entries(&first);
    assert_eq!(entries.len(), 5);
    let records = entries.iter().find(|(n, _)| n == "records.json").unwrap();
    let text = String::from_utf8(records.1.clone()).unwrap();
    assert!(
        !text.contains("private-filename")
            && !text.contains("private-save-name")
            && !text.contains("private-exe-path")
            && !text.contains("relative_name")
            && !text.contains("Other")
    );
    assert!(text.contains("observed_run_ms") && text.contains("\"observed_run_ms\":3000"));
    assert!(exchange::export(&db, &root, &first, Selection::default(), None).is_err());
    assert!(!root.join("first.zip").exists());
    let nofiles = exchange::preview(
        &db,
        &root,
        Selection {
            media: true,
            saves: true,
            ..Default::default()
        },
        None,
    )
    .unwrap();
    assert_eq!(nofiles["manifest"]["files"].as_array().unwrap().len(), 1);
    assert!(nofiles["records"]["assets"]
        .as_array()
        .unwrap()
        .iter()
        .all(|x| x["object"].is_null() && x["thumbnail"].is_null()));
}
#[test]
fn delta_closed_later_and_legacy_safe_mapping() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = db(&root);
    let first = session(&db, &g, 1000, true, true);
    let mut later = session(&db, &g, 20000, false, true);
    let partial = session(&db, &g, 30000, true, false);
    db.persist(&[first.clone(), later.clone(), partial.clone()])
        .unwrap();
    let p = exchange::export(
        &db,
        &root,
        &t.path().join("initial.zip"),
        Selection::default(),
        None,
    )
    .unwrap();
    assert_eq!(p.sessions, 2);
    later.end_reason = Some("process_exited".into());
    db.persist(std::slice::from_ref(&later)).unwrap();
    let q = exchange::export(
        &db,
        &root,
        &t.path().join("delta.zip"),
        Selection::default(),
        Some(p.through_cursor),
    )
    .unwrap();
    assert_eq!(q.sessions, 1);
    assert_eq!(q.from_cursor, Some(p.through_cursor));
    assert!(q.through_cursor > p.through_cursor);
    let v = exchange::preview(&db, &root, Selection::default(), Some(p.through_cursor)).unwrap();
    assert_eq!(v["records"]["sessions"][0]["id"], later.id);
    let legacy = exchange::legacy_events(&db, &root, Selection::default(), 100).unwrap();
    assert_eq!(legacy["events"].as_array().unwrap().len(), 2);
    assert_eq!(legacy["skipped"], 1);
    assert!(legacy["events"]
        .as_array()
        .unwrap()
        .iter()
        .all(|x| x["id"] != partial.id && !x.as_object().unwrap().contains_key("observed_run_ms")));
    assert!(exchange::preview(&db, &root, Selection::default(), Some(i64::MAX)).is_err());
    let filtered = exchange::preview(
        &db,
        &root,
        Selection {
            from_unix: Some(20),
            to_unix: Some(30),
            ..Default::default()
        },
        None,
    )
    .unwrap();
    assert_eq!(filtered["records"]["sessions"].as_array().unwrap().len(), 1);
}
#[test]
fn malformed_zip_paths_hashes_duplicate_and_unknown_entries_refused() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = db(&root);
    let s = session(&db, &g, 1000, true, true);
    db.persist(&[s]).unwrap();
    let good = t.path().join("good.zip");
    exchange::export(&db, &root, &good, Selection::default(), None).unwrap();
    let original = zip_entries(&good);
    let mut bad = original.clone();
    bad.iter_mut()
        .find(|(n, _)| n == "records.json")
        .unwrap()
        .1
        .push(b' ');
    let p = t.path().join("bad.zip");
    rewrite(&p, bad);
    assert!(exchange::inspect(&p).is_err());
    for name in [
        "../escape",
        "/absolute",
        "extra.json",
        "records.json",
        "RECORDS.JSON",
    ] {
        let mut bad = original.clone();
        bad.push((name.into(), b"no".to_vec()));
        // ZIP writer itself rejects some duplicate names; create remaining archives.
        if name == "records.json" {
            continue;
        }
        let p = t.path().join(format!("bad-{}.zip", Uuid::new_v4()));
        rewrite(&p, bad);
        assert!(exchange::inspect(&p).is_err(), "{name}");
    }
    let mut bad = original;
    let entry = bad.iter_mut().find(|(n, _)| n == "manifest.json").unwrap();
    let mut m: serde_json::Value = serde_json::from_slice(&entry.1).unwrap();
    m["schema_version"] = 99.into();
    entry.1 = serde_json::to_vec(&m).unwrap();
    let p = t.path().join("future.zip");
    rewrite(&p, bad);
    assert!(exchange::inspect(&p).is_err());
    assert!(!t.path().join("escape").exists());
    assert!(exchange::inspect(&good).is_ok());
}
#[test]
fn package_receipt_idempotent_and_verification_no_db_creation() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, _) = db(&root);
    let out = t.path().join("pack.zip");
    let p = exchange::export(&db, &root, &out, Selection::default(), None).unwrap();
    assert_eq!(
        exchange::acknowledge(&mut db, &out, 10).unwrap()["new_receipt"],
        true
    );
    assert_eq!(
        exchange::acknowledge(&mut db, &out, 11).unwrap()["new_receipt"],
        false
    );
    assert_eq!(exchange::receipts(&db).unwrap().len(), 1);
    let absent = t.path().join("absent");
    let r = Command::new(env!("CARGO_BIN_EXE_playlog-agent"))
        .arg("--data-dir")
        .arg(&absent)
        .arg("package-verify")
        .arg("--file")
        .arg(&out)
        .output()
        .unwrap();
    assert!(r.status.success());
    assert!(!absent.exists());
    let conn = Connection::open(root.join("agent.db")).unwrap();
    conn.execute(
        "UPDATE transfer_receipts SET sha256=?1 WHERE package_id=?2",
        rusqlite::params!["a".repeat(64), p.package_id],
    )
    .unwrap();
    drop(conn);
    assert!(exchange::acknowledge(&mut db, &out, 12).is_err());
}
#[test]
fn folder_sync_initial_delta_noop_and_scope_conflict() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = db(&root);
    let cloud = t.path().join("cloud");
    fs::create_dir(&cloud).unwrap();
    let x = session(&db, &g, 1000, true, true);
    db.persist(&[x]).unwrap();
    let target = sync::configure(
        &db,
        &root,
        "folder",
        cloud.to_str().unwrap(),
        Selection::default(),
        60,
    )
    .unwrap();
    assert!(!target.enabled);
    assert!(sync::sync_now(&db, &root, &target.id, 100).is_err());
    assert!(sync::due(&db, 100).unwrap().is_empty());
    sync::enable(&db, &target.id, true).unwrap();
    assert_eq!(sync::due(&db, 100).unwrap(), vec![target.id.clone()]);
    let first = sync::sync_now(&db, &root, &target.id, 100)
        .unwrap()
        .published
        .unwrap();
    let folder = cloud.join(db.device_id());
    let marker = folder.join(format!("{}.ready.json", first.package_id));
    assert_eq!(sync::verify_ready(&marker).unwrap(), first);
    let s = session(&db, &g, 7000, true, true);
    db.persist(&[s]).unwrap();
    let second = sync::sync_now(&db, &root, &target.id, 120)
        .unwrap()
        .published
        .unwrap();
    assert_eq!(second.from_cursor, Some(first.through_cursor));
    assert!(second.through_cursor > first.through_cursor);
    assert!(sync::sync_now(&db, &root, &target.id, 130)
        .unwrap()
        .published
        .is_none());
    assert!(sync::verify_ready(&marker).is_ok());
    assert_eq!(fs::read_dir(&folder).unwrap().count(), 4);
    let changed = sync::configure(
        &db,
        &root,
        "folder",
        cloud.to_str().unwrap(),
        Selection {
            media: true,
            ..Default::default()
        },
        60,
    )
    .unwrap();
    assert_ne!(target.id, changed.id);
    assert!(changed.cursor.is_none());
    assert!(sync::configure(
        &db,
        &root,
        "folder",
        root.to_str().unwrap(),
        Selection::default(),
        60
    )
    .is_err());
    sync::enable(&db, &target.id, false).unwrap();
    assert!(sync::due(&db, 10000).unwrap().is_empty());
}
#[test]
fn sync_reuses_orphan_pack_and_refuses_conflicting_marker_without_advancing() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (db, _) = db(&root);
    let cloud = t.path().join("cloud");
    fs::create_dir(&cloud).unwrap();
    let folder = cloud.join(db.device_id());
    fs::create_dir(&folder).unwrap();
    let target = sync::configure(
        &db,
        &root,
        "folder",
        cloud.to_str().unwrap(),
        Selection::default(),
        60,
    )
    .unwrap();
    sync::enable(&db, &target.id, true).unwrap();
    let pack = exchange::export_named(&db, &root, &folder, Selection::default(), None).unwrap();
    let marker = folder.join(format!("{}.ready.json", pack.package_id));
    write(&marker, b"conflict");
    assert!(sync::sync_now(&db, &root, &target.id, 100).is_err());
    assert_eq!(fs::read(&marker).unwrap(), b"conflict");
    let state = sync::list(&db).unwrap().remove(0);
    assert!(state.cursor.is_none());
    assert_eq!(state.status, "retry_needed");
    assert!(sync::due(&db, 101).unwrap().is_empty());
    fs::remove_file(&marker).unwrap();
    let r = sync::sync_now(&db, &root, &target.id, 300)
        .unwrap()
        .published
        .unwrap();
    assert_eq!(r.package_id, pack.package_id);
    assert!(sync::verify_ready(&marker).is_ok());
}
#[test]
fn schema4_migration_preserves_previous_records_and_backup() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = db(&root);
    let p = t.path().join("save.sav");
    write(&p, b"data");
    let asset = archive::add(&mut db, &root, &g.game_id, "save", &p, 5).unwrap();
    drop(db);
    let c = Connection::open(root.join("agent.db")).unwrap();
    c.execute_batch("DROP TABLE sync_targets; PRAGMA user_version=4;")
        .unwrap();
    drop(c);
    let db = Database::open(&root.join("agent.db")).unwrap();
    assert_eq!(archive::list(&db).unwrap()[0].id, asset.id);
    assert!(sync::list(&db).unwrap().is_empty());
    let old = fs::read_dir(root.join("backups"))
        .unwrap()
        .next()
        .unwrap()
        .unwrap()
        .path();
    let c = Connection::open(old).unwrap();
    assert_eq!(
        c.pragma_query_value(None, "user_version", |r| r.get::<_, i64>(0))
            .unwrap(),
        4
    );
}
#[test]
fn recorder_worker_publishes_enabled_folder_without_ui() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (db, _) = db(&root);
    let cloud = t.path().join("cloud");
    fs::create_dir(&cloud).unwrap();
    let target = sync::configure(
        &db,
        &root,
        "folder",
        cloud.to_str().unwrap(),
        Selection::default(),
        60,
    )
    .unwrap();
    sync::enable(&db, &target.id, true).unwrap();
    drop(db);
    let exe = env!("CARGO_BIN_EXE_playlog-agent");
    let mut child = Command::new(exe)
        .arg("--data-dir")
        .arg(&root)
        .args(["run", "--poll-ms", "500"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let start = Instant::now();
    let observed = loop {
        let db = Database::open(&root.join("agent.db")).unwrap();
        let state = sync::list(&db).unwrap().remove(0);
        if state.status == "published" {
            break true;
        }
        if start.elapsed() > Duration::from_secs(12) || child.try_wait().unwrap().is_some() {
            break false;
        }
        thread::sleep(Duration::from_millis(100));
    };
    let _ = Command::new(exe)
        .arg("--data-dir")
        .arg(&root)
        .arg("stop")
        .output();
    let deadline = Instant::now() + Duration::from_secs(6);
    while child.try_wait().unwrap().is_none() && Instant::now() < deadline {
        thread::sleep(Duration::from_millis(50))
    }
    let exited = child.try_wait().unwrap();
    if exited.is_none() {
        let _ = child.kill();
        let _ = child.wait();
    }
    assert!(observed);
    assert!(exited.is_some_and(|s| s.success()));
}

#[test]
fn local_backup_never_auto_enables_duplicate_sync_device() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (db, g) = db(&root);
    let cloud = t.path().join("cloud");
    fs::create_dir(&cloud).unwrap();
    let cfg = sync::configure(
        &db,
        &root,
        "folder",
        cloud.to_str().unwrap(),
        Selection::default(),
        60,
    )
    .unwrap();
    sync::enable(&db, &cfg.id, true).unwrap();
    let source_inside = cloud.join("captures");
    fs::create_dir(&source_inside).unwrap();
    assert!(capture::add_source(
        &db,
        &root,
        SourceSpec {
            kind: "screenshot",
            game: Some(&g.game_id),
            installation: None,
            profile: None,
            root: &source_inside,
            selected: vec![]
        }
    )
    .is_err());
    let copied = t.path().join("copy");
    archive::backup(&db, &root, &copied).unwrap();
    let copy = Database::open(&copied.join("agent.db")).unwrap();
    assert!(sync::list(&db).unwrap()[0].enabled);
    assert!(!sync::list(&copy).unwrap()[0].enabled);
    assert_eq!(copy.device_id(), db.device_id());
}
#[test]
fn zip_eocd_size_limits_before_parsing() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (db, _) = db(&root);
    let p = t.path().join("pack.zip");
    exchange::export(&db, &root, &p, Selection::default(), None).unwrap();
    let mut bytes = fs::read(&p).unwrap();
    let len = bytes.len();
    assert_eq!(&bytes[len - 22..len - 18], b"PK\x05\x06");
    bytes[len - 12..len - 10].copy_from_slice(&65535u16.to_le_bytes());
    let bad = t.path().join("bad-eocd.zip");
    write(&bad, &bytes);
    assert!(exchange::inspect(&bad).is_err());
    let mut bytes = fs::read(&p).unwrap();
    bytes.extend_from_slice(b"trailing");
    write(&bad, &bytes);
    assert!(exchange::inspect(&bad).is_err());
}

#[test]
fn history_shortcut_and_offline_details_only_whitelisted() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = db(&root);
    let profile = Uuid::new_v4().to_string();
    let c = Connection::open(root.join("agent.db")).unwrap();
    c.execute("INSERT INTO steam_profiles VALUES(123,?1)", [&profile])
        .unwrap();
    c.execute(
        "INSERT INTO profiles VALUES(?1,'Steam','PRIVATE_ACCOUNT_ALIAS','123')",
        [&profile],
    )
    .unwrap();
    let sid: u32 = 1234;
    let long = (((sid as u64) << 32) | 0x0200_0000).to_string();
    c.execute(
        "INSERT INTO identities VALUES('SteamShortcut',?1,?2,?3)",
        rusqlite::params![long, profile, g.game_id],
    )
    .unwrap();
    c.execute(
        "INSERT INTO steam_shortcuts VALUES(?1,?2,?3,'Synthetic Shortcut',1,30,40)",
        rusqlite::params![profile, sid, long],
    )
    .unwrap();
    c.execute(
        "INSERT INTO identities VALUES('Steam','42','',?1)",
        [&g.game_id],
    )
    .unwrap();
    c.execute(
        "INSERT INTO steam_history VALUES(?1,42,50,30,40,40)",
        [&profile],
    )
    .unwrap();
    drop(c);
    let input = t.path().join("details.json");
    write(&input,serde_json::json!({"42":{"success":true,"data":{"steam_appid":42,"name":"Synthetic Demo","developers":["Studio"],"header_image":"https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/42/header.jpg?secret=hidden","release_date":{"date":"2024"},"extra":"not-exported"}}}).to_string().as_bytes());
    playlog_agent::metadata::import(&mut db, &input, 50).unwrap();
    let sel = Selection {
        history: true,
        ..Default::default()
    };
    let out = t.path().join("pack.zip");
    let p = exchange::export(&db, &root, &out, sel, None).unwrap();
    assert_eq!(p.history, 3);
    let entries = zip_entries(&out);
    let bytes = &entries.iter().find(|(n, _)| n == "records.json").unwrap().1;
    let v: serde_json::Value = serde_json::from_slice(bytes).unwrap();
    assert_eq!(v["steam_history"][0]["cumulative_minutes"], 50);
    assert_eq!(v["steam_shortcuts"][0]["shortcut_game_id"], long);
    assert_eq!(
        v["steam_details"][0]["header_image"],
        "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/42/header.jpg"
    );
    let text = String::from_utf8(bytes.clone()).unwrap();
    assert!(
        !text.contains("PRIVATE_ACCOUNT_ALIAS")
            && !text.contains("secret=")
            && !text.contains("not-exported")
    );
    assert_eq!(exchange::inspect(&out).unwrap().history, 3);
}

#[test]
fn published_synthetic_fixture_verifies() {
    let t = tempdir().unwrap();
    let path = t.path().join("fixture.zip");
    rewrite(
        &path,
        vec![
            (
                "manifest.json".into(),
                include_bytes!("../examples/fixture/manifest.json").to_vec(),
            ),
            (
                "records.json".into(),
                include_bytes!("../examples/fixture/records.json").to_vec(),
            ),
        ],
    );
    let report = exchange::inspect(&path).unwrap();
    assert!(report.verified);
    assert_eq!((report.games, report.sessions, report.history), (1, 1, 0));
}

#[test]
fn offline_folder_backoff_does_not_skip_local_changes_or_publish_live_database() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, game) = db(&root);
    let folder = t.path().join("cloud");
    fs::create_dir(&folder).unwrap();
    let target = sync::configure(
        &db,
        &root,
        "folder",
        folder.to_str().unwrap(),
        Selection::default(),
        60,
    )
    .unwrap();
    sync::enable(&db, &target.id, true).unwrap();
    db.persist(&[session(&db, &game, 1000, true, true)])
        .unwrap();
    let first = sync::sync_now(&db, &root, &target.id, 100)
        .unwrap()
        .published
        .unwrap();
    let missing = t.path().join("disconnected");
    fs::rename(&folder, &missing).unwrap();
    db.persist(&[session(&db, &game, 10000, true, true)])
        .unwrap();
    assert!(sync::sync_now(&db, &root, &target.id, 160).is_err());
    let failed = sync::list(&db).unwrap().remove(0);
    assert_eq!(failed.status, "retry_needed");
    assert_eq!(failed.cursor, Some(first.through_cursor));
    assert!(sync::due(&db, 279).unwrap().is_empty());
    db.persist(&[session(&db, &game, 20000, true, true)])
        .unwrap();
    fs::rename(&missing, &folder).unwrap();
    assert_eq!(sync::due(&db, 280).unwrap(), vec![target.id.clone()]);
    let next = sync::sync_now(&db, &root, &target.id, 280)
        .unwrap()
        .published
        .unwrap();
    assert_eq!(next.from_cursor, Some(first.through_cursor));
    assert_eq!(sync::list(&db).unwrap()[0].failures, 0);
    let device = folder.join(db.device_id());
    assert_eq!(
        exchange::inspect(&device.join(&next.filename))
            .unwrap()
            .sessions,
        2
    );
    for file in fs::read_dir(&device).unwrap() {
        let name = file.unwrap().file_name().into_string().unwrap();
        assert!(name.ends_with(".zip") || name.ends_with(".ready.json"));
    }
    let marker = device.join(format!("{}.ready.json", next.package_id));
    fs::remove_file(device.join(next.filename)).unwrap();
    assert!(sync::verify_ready(&marker).is_err());
}

#[test]
fn native_json_full_delta_and_no_overwrite() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, game) = db(&root);
    let emit = |db: &Database, path: &Path, cursor| {
        exchange::export_json(db, &root, path, Selection::default(), cursor)
    };
    db.persist(&[session(&db, &game, 1000, true, true)])
        .unwrap();
    let full = t.path().join("完整.json");
    let first = emit(&db, &full, None).unwrap();
    let bytes = fs::read(&full).unwrap();
    assert_eq!(exchange::digest(&bytes), first.sha256);
    assert!(emit(&db, &full, None).is_err());
    assert_eq!(fs::read(&full).unwrap(), bytes);
    assert!(emit(&db, &root.join("unsafe.json"), None).is_err());
    db.persist(&[session(&db, &game, 12000, true, true)])
        .unwrap();
    let delta = t.path().join("增量.json");
    let next = emit(&db, &delta, Some(first.through_cursor)).unwrap();
    assert_eq!(next.sessions, 1);
    assert_eq!(next.from_cursor, Some(first.through_cursor));
    let raw: serde_json::Value = serde_json::from_slice(&fs::read(&delta).unwrap()).unwrap();
    assert_eq!(raw["manifest"]["kind"], "delta");
    assert_eq!(raw["records"]["sessions"][0]["start_ms"], 12000);
    let payload = Selection {
        media: true,
        media_files: true,
        ..Default::default()
    };
    assert!(
        exchange::export_json(&db, &root, &t.path().join("objects.json"), payload, None).is_err()
    );
}
