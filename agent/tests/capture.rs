use playlog_agent::{
    archive,
    capture::{self, Collector, SourceSpec},
    core::{GameKey, Session},
    storage::Database,
};
use rusqlite::Connection;
use std::{
    fs,
    path::Path,
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};
use tempfile::tempdir;
use uuid::Uuid;
fn write(path: &Path, bytes: &[u8]) {
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, bytes).unwrap();
}
fn setup(root: &Path) -> (Database, GameKey) {
    fs::create_dir_all(root).unwrap();
    let mut db = Database::open(&root.join("agent.db")).unwrap();
    let g = db
        .register(Some("Fixture"), Some("Local"), None, "fixture-game-exe-key")
        .unwrap();
    (db, g)
}
fn source(db: &Database, root: &Path, game: &GameKey, path: &Path, kind: &str) -> capture::Source {
    capture::add_source(
        db,
        root,
        SourceSpec {
            kind,
            game: Some(&game.game_id),
            profile: None,
            installation: Some(&game.installation_id),
            root: path,
            selected: vec![],
        },
    )
    .unwrap()
}
fn second(
    c: &mut Collector,
    db: &mut Database,
    root: &Path,
    id: &str,
    now: i64,
) -> capture::Report {
    c.scan(db, root, Some(id), now).unwrap();
    thread::sleep(Duration::from_millis(2100));
    c.scan(db, root, Some(id), now + 3).unwrap().remove(0)
}
fn png(path: &Path) {
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    image::RgbImage::from_pixel(800, 400, image::Rgb([20, 100, 200]))
        .save(path)
        .unwrap();
}
#[test]
fn stable_media_with_thumbnail_duplicate_and_new_file() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = setup(&root);
    let p = t.path().join("captures");
    png(&p.join("one.png"));
    fs::copy(p.join("one.png"), p.join("two.png")).unwrap();
    let s = source(&db, &root, &g, &p, "screenshot");
    assert_eq!(capture::preview(&db, &s.id).unwrap().discovered, 2);
    let mut c = Collector::new();
    assert_eq!(
        c.scan(&mut db, &root, Some(&s.id), 100).unwrap()[0].deferred,
        2
    );
    thread::sleep(Duration::from_millis(2100));
    let r = c.scan(&mut db, &root, Some(&s.id), 103).unwrap().remove(0);
    assert_eq!((r.archived, r.thumbnails, r.errors), (2, 1, 0));
    let cat = capture::catalog(&db).unwrap();
    assert_eq!(cat.media.len(), 2);
    assert!(cat
        .media
        .iter()
        .all(|x| x.thumbnail && x.time_source == "file_modified"));
    assert_eq!(cat.media[0].asset_id, cat.media[1].asset_id);
    let dst = t.path().join("thumb.jpg");
    capture::thumbnail_export(&db, &cat.media[0].asset_id, &dst).unwrap();
    assert!(image::open(&dst).unwrap().width() <= 480);
    assert!(capture::thumbnail_export(&db, &cat.media[0].asset_id, &dst).is_err());
    assert_eq!(
        c.scan(&mut db, &root, Some(&s.id), 104).unwrap()[0].unchanged,
        2
    );
    assert!(p.join("one.png").exists());
    assert_eq!(archive::list(&db).unwrap().len(), 1);
    assert!(!serde_json::to_string(&cat).unwrap().contains("one.png"));
}
#[test]
fn steam_index_and_unknown_group_separate_accounts() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = setup(&root);
    let steam = t.path().join("SteamFixture");
    let account = steam.join("userdata/123/760");
    png(&account.join("remote/42/screenshots/known.png"));
    png(&account.join("remote/99/screenshots/unknown.png"));
    png(&account.join("remote/12345678901234567890/screenshots/shortcut.png"));
    png(&account.join("remote/42/screenshots/thumbnails/skip.png"));
    png(&steam.join("userdata/124/760/remote/42/screenshots/private.png"));
    write(&account.join("screenshots.vdf"),br#""Screenshots" { "42" { "0" { "filename" "42/screenshots/known.png" "gameid" "42" "creation" "12345" "caption" "private" } } }"#);
    let conn = Connection::open(root.join("agent.db")).unwrap();
    let profile = Uuid::new_v4().to_string();
    conn.execute("INSERT INTO steam_profiles VALUES(123,?1)", [&profile])
        .unwrap();
    conn.execute(
        "INSERT INTO profiles VALUES(?1,'Steam','test','123')",
        [&profile],
    )
    .unwrap();
    conn.execute(
        "INSERT INTO identities VALUES('Steam','42','',?1)",
        [&g.game_id],
    )
    .unwrap();
    conn.execute(
        "INSERT INTO identities VALUES('SteamShortcut','12345678901234567890',?1,?2)",
        rusqlite::params![profile, g.game_id],
    )
    .unwrap();
    conn.execute(
        "INSERT INTO install_details VALUES(?1,?2,'fixture-root',?3,'fixture')",
        rusqlite::params![g.installation_id, g.game_id, profile],
    )
    .unwrap();
    drop(conn);
    let session = Session {
        id: Uuid::new_v4().to_string(),
        game: g.clone(),
        device_id: db.device_id().into(),
        start_ms: 12344000,
        end_ms: 12346000,
        observed_run_ms: 2000,
        foreground_observed_ms: 0,
        foreground_known_ms: 0,
        end_reason: Some("process_exited".into()),
    };
    db.persist(std::slice::from_ref(&session)).unwrap();
    let s = capture::add_steam_source(&db, &root, &steam.canonicalize().unwrap(), 123).unwrap();
    let r = second(&mut Collector::new(), &mut db, &root, &s.id, 200);
    assert_eq!((r.archived, r.discovered, r.errors), (2, 3, 0));
    assert_eq!(r.pending.get("99"), Some(&1));
    let cat = capture::catalog(&db).unwrap();
    let indexed = cat
        .media
        .iter()
        .find(|m| m.time_source == "steam_index")
        .unwrap();
    assert_eq!(indexed.captured_at, Some(12345));
    assert!(archive::list(&db)
        .unwrap()
        .iter()
        .any(|a| a.id == indexed.asset_id && a.session_id.as_deref() == Some(session.id.as_str())));
    assert_eq!(cat.pending.len(), 1);
    let json = serde_json::to_string(&cat).unwrap();
    assert!(!json.contains("private") && !json.contains("known.png") && !json.contains("userdata"));
    assert_eq!(
        archive::list(&db).unwrap()[0].profile_id.as_deref(),
        Some(profile.as_str())
    );
}
#[test]
fn save_versions_incremental_and_restore_no_overwrite() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = setup(&root);
    let p = t.path().join("savefiles");
    write(&p.join("slot/one.sav"), b"first");
    write(&p.join("slot/two.sav"), b"same");
    write(&p.join("credentials.json"), b"not a save");
    let s = source(&db, &root, &g, &p, "save");
    let mut c = Collector::new();
    let r = second(&mut c, &mut db, &root, &s.id, 100);
    assert_eq!((r.archived, r.errors), (2, 0));
    let v1 = r.version_id.unwrap();
    write(&p.join("slot/one.sav"), b"second-longer");
    let r = second(&mut c, &mut db, &root, &s.id, 200);
    assert_eq!((r.archived, r.errors), (2, 0));
    let v2 = r.version_id.unwrap();
    assert_ne!(v1, v2);
    assert_eq!(capture::catalog(&db).unwrap().versions.len(), 2);
    let policy = capture::version_retention(&db, 1000000, Some(1)).unwrap();
    assert_eq!(
        (
            policy.versions,
            policy.latest_protected,
            policy.older_than_policy,
            policy.delete_performed
        ),
        (2, 1, 1, false)
    );
    assert_eq!(archive::list(&db).unwrap().len(), 3);
    assert_eq!(
        capture::restore_preview(&db, &root, &v1)
            .unwrap()
            .file_count,
        2
    );
    let dst = t.path().join("restored");
    capture::restore_copy(&db, &root, &v1, &dst).unwrap();
    assert_eq!(fs::read(dst.join("slot/one.sav")).unwrap(), b"first");
    assert_eq!(fs::read(p.join("slot/one.sav")).unwrap(), b"second-longer");
    assert!(!dst.join("credentials.json").exists());
    assert!(capture::restore_copy(&db, &root, &v2, &dst).is_err());
    let dest = t.path().join("archive-copy");
    archive::backup(&db, &root, &dest).unwrap();
    let backup = Database::open(&dest.join("agent.db")).unwrap();
    assert_eq!(capture::catalog(&backup).unwrap().versions.len(), 2);
    assert!(
        capture::restore_preview(&backup, &dest, &v1)
            .unwrap()
            .verified
    );
}
#[test]
fn active_session_defers_save_and_quota_failure_no_version() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = setup(&root);
    let p = t.path().join("savefiles");
    write(&p.join("one.sav"), b"abc");
    write(&p.join("two.sav"), b"defg");
    let s = source(&db, &root, &g, &p, "save");
    let mut session = Session {
        id: Uuid::new_v4().to_string(),
        game: g,
        device_id: db.device_id().into(),
        start_ms: 10,
        end_ms: 11,
        observed_run_ms: 1,
        foreground_observed_ms: 0,
        foreground_known_ms: 0,
        end_reason: None,
    };
    db.persist(std::slice::from_ref(&session)).unwrap();
    let mut c = Collector::new();
    let r = second(&mut c, &mut db, &root, &s.id, 100);
    assert_eq!(r.deferred, 2);
    assert!(capture::catalog(&db).unwrap().versions.is_empty());
    session.end_reason = Some("process_exited".into());
    db.persist(&[session]).unwrap();
    archive::retention(&mut db, Some(3), None, 105).unwrap();
    let r = second(&mut c, &mut db, &root, &s.id, 110);
    assert_eq!(r.errors, 1);
    assert!(capture::catalog(&db).unwrap().versions.is_empty());
    assert_eq!(fs::read(p.join("two.sav")).unwrap(), b"defg");
    archive::retention(&mut db, Some(1000), None, 115).unwrap();
    let r = c.scan(&mut db, &root, Some(&s.id), 120).unwrap().remove(0);
    assert!(r.version_id.is_some());
}
#[test]
fn ludusavi_api_explicit_root_and_ignored_registry() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (db, g) = setup(&root);
    let p = t.path().join("saves");
    let save = p.join("slot.custom");
    let ignored = p.join("ignored.sav");
    let denied = p.join("tokens.json");
    let outside = t.path().join("outside.sav");
    for x in [&save, &ignored, &denied, &outside] {
        write(x, b"fixture")
    }
    let input = t.path().join("preview.json");
    let json = serde_json::json!({"games":{"Fixture":{"decision":"Processed","files":{
        save.to_str().unwrap():{"bytes":7},ignored.to_str().unwrap():{"ignored":true},denied.to_str().unwrap():{},outside.to_str().unwrap():{}
    },"registry":{"HKEY_CURRENT_USER/Software/Fixture":{}}}}});
    write(&input, json.to_string().as_bytes());
    let r = capture::ludusavi_preview(&input, &p, "Fixture").unwrap();
    assert_eq!(
        (r.selected_count, r.excluded_count, r.registry_count),
        (1, 3, 1)
    );
    assert_eq!(r.selected, vec!["slot.custom"]);
    let s = capture::add_source(
        &db,
        &root,
        SourceSpec {
            kind: "save",
            game: Some(&g.game_id),
            profile: None,
            installation: Some(&g.installation_id),
            root: &p,
            selected: r.selected,
        },
    )
    .unwrap();
    assert_eq!(capture::preview(&db, &s.id).unwrap().discovered, 1);
    assert!(capture::ludusavi_preview(&input, &p, "Other").is_err());
}
#[test]
fn capture_reject_overlaps_and_redirected_source() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = setup(&root);
    let p = t.path().join("saves");
    write(&p.join("one.sav"), b"abc");
    let s = source(&db, &root, &g, &p, "save");
    let g2 = db.register(Some("Other"), None, None, "other-exe").unwrap();
    assert!(capture::add_source(
        &db,
        &root,
        SourceSpec {
            kind: "save",
            game: Some(&g2.game_id),
            profile: None,
            installation: None,
            root: &p,
            selected: vec![]
        }
    )
    .is_err());
    assert!(capture::add_source(
        &db,
        &root,
        SourceSpec {
            kind: "save",
            game: Some(&g.game_id),
            profile: None,
            installation: None,
            root: &root,
            selected: vec![]
        }
    )
    .is_err());
    let captures = t.path().join("captures");
    png(&captures.join("one.png"));
    png(&captures.join("two.png"));
    source(&db, &root, &g, &captures, "screenshot");
    assert!(capture::add_source(
        &db,
        &root,
        SourceSpec {
            kind: "screenshot",
            game: Some(&g2.game_id),
            profile: None,
            installation: None,
            root: &captures,
            selected: vec!["two.png".into()]
        }
    )
    .is_err());
    capture::enable(&db, &s.id, false).unwrap();
    assert!(Collector::new()
        .scan(&mut db, &root, Some(&s.id), 10)
        .is_err());
    #[cfg(unix)]
    {
        let outside = t.path().join("other");
        write(&outside.join("two.sav"), b"outside");
        std::os::unix::fs::symlink(outside.join("two.sav"), p.join("link.sav")).unwrap();
        assert_eq!(capture::preview(&db, &s.id).unwrap().discovered, 1);
        fs::rename(&p, t.path().join("old")).unwrap();
        std::os::unix::fs::symlink(&outside, &p).unwrap();
        assert!(capture::preview(&db, &s.id).is_err());
    }
}
#[test]
fn migration_v3_backup_retains_objects() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = setup(&root);
    let p = t.path().join("one.sav");
    write(&p, b"original");
    let a = archive::add(&mut db, &root, &g.game_id, "save", &p, 10).unwrap();
    drop(db);
    let conn = Connection::open(root.join("agent.db")).unwrap();
    conn.execute_batch("DROP TABLE sync_targets; DROP TABLE capture_version_files; DROP TABLE capture_versions; DROP TABLE capture_entries; DROP TABLE capture_pending; DROP TABLE capture_thumbnails; DROP TABLE capture_sources; PRAGMA user_version=3;").unwrap();
    drop(conn);
    let db = Database::open(&root.join("agent.db")).unwrap();
    assert_eq!(archive::list(&db).unwrap()[0].id, a.id);
    assert!(archive::doctor(&db, &root).unwrap().healthy);
    let backup = fs::read_dir(root.join("backups"))
        .unwrap()
        .next()
        .unwrap()
        .unwrap()
        .path();
    let old = Connection::open(backup).unwrap();
    assert_eq!(
        old.pragma_query_value(None, "user_version", |r| r.get::<_, i64>(0))
            .unwrap(),
        3
    );
}
#[test]
fn worker_collects_without_blocking_recorder() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (db, g) = setup(&root);
    let p = t.path().join("captures");
    png(&p.join("initial.png"));
    source(&db, &root, &g, &p, "screenshot");
    drop(db);
    let bin = env!("CARGO_BIN_EXE_playlog-agent");
    let mut child = Command::new(bin)
        .arg("--data-dir")
        .arg(&root)
        .args(["run", "--poll-ms", "500", "--capture-poll-ms", "2000"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let start = Instant::now();
    let observed = loop {
        let db = Database::open(&root.join("agent.db")).unwrap();
        if !capture::catalog(&db).unwrap().media.is_empty() {
            break true;
        }
        if start.elapsed() > Duration::from_secs(12) || child.try_wait().unwrap().is_some() {
            break false;
        }
        thread::sleep(Duration::from_millis(150));
    };
    let _ = Command::new(bin)
        .arg("--data-dir")
        .arg(&root)
        .arg("stop")
        .output();
    let deadline = Instant::now() + Duration::from_secs(5);
    while child.try_wait().unwrap().is_none() && Instant::now() < deadline {
        thread::sleep(Duration::from_millis(50))
    }
    let exited = child.try_wait().unwrap();
    if exited.is_none() {
        let _ = child.kill();
        let _ = child.wait();
    }
    assert!(observed, "background worker did not collect screenshot");
    assert!(
        exited.is_some_and(|s| s.success()),
        "recorder did not stop cleanly"
    );
}

#[cfg(unix)]
#[test]
fn installed_ludusavi_adapter_uses_fixed_preview_arguments() {
    use std::os::unix::fs::PermissionsExt;
    let t = tempdir().unwrap();
    let game = t.path().join("saves");
    let p = game.join("slot.sav");
    write(&p, b"fixture");
    let json = t.path().join("api.json");
    write(&json,serde_json::json!({"games":{"Fixture":{"decision":"Processed","files":{p.to_str().unwrap():{}}}}}).to_string().as_bytes());
    let exe = t.path().join("ludusavi");
    let script=format!("#!/bin/sh\n[ \"$#\" = 7 ] && [ \"$1\" = --no-manifest-update ] && [ \"$2\" = backup ] && [ \"$3\" = --preview ] && [ \"$4\" = --api ] && [ \"$5\" = --no-cloud-sync ] && [ \"$6\" = -- ] && [ \"$7\" = Fixture ] || exit 2\ncat '{}'\n",json.display());
    write(&exe, script.as_bytes());
    fs::set_permissions(&exe, fs::Permissions::from_mode(0o700)).unwrap();
    let r = capture::ludusavi_run(&exe, &game, "Fixture").unwrap();
    assert_eq!(r.selected, vec!["slot.sav"]);
    assert!(capture::ludusavi_run(&exe, &game, "Other").is_err());
}

#[test]
fn recording_copy_and_corrupt_restore_refused() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let (mut db, g) = setup(&root);
    let recording = t.path().join("clips");
    write(&recording.join("export.mp4"), b"synthetic mp4 bytes");
    let s = source(&db, &root, &g, &recording, "recording");
    let r = second(&mut Collector::new(), &mut db, &root, &s.id, 100);
    assert_eq!((r.archived, r.thumbnails, r.errors), (1, 0, 0));
    let assets = archive::list(&db).unwrap();
    assert_eq!(assets[0].kind, "recording");
    assert_eq!(
        fs::read(recording.join("export.mp4")).unwrap(),
        b"synthetic mp4 bytes"
    );
    let saves = t.path().join("saves");
    write(&saves.join("one.sav"), b"save data");
    let s = source(&db, &root, &g, &saves, "save");
    let r = second(&mut Collector::new(), &mut db, &root, &s.id, 200);
    let version = r.version_id.unwrap();
    let asset = archive::list(&db)
        .unwrap()
        .into_iter()
        .find(|x| x.kind == "save")
        .unwrap();
    let obj = root
        .join("games")
        .join(&g.game_id)
        .join("objects")
        .join(asset.sha256);
    write(&obj, b"corrupted");
    let dest = t.path().join("restore");
    assert!(capture::restore_preview(&db, &root, &version).is_err());
    assert!(capture::restore_copy(&db, &root, &version, &dest).is_err());
    assert!(!dest.exists());
    assert_eq!(fs::read(saves.join("one.sav")).unwrap(), b"save data");
    assert!(!archive::doctor(&db, &root).unwrap().healthy);
}
