use playlog_agent::{core::*, storage::Database};
use rusqlite::Connection;
use tempfile::tempdir;
use uuid::Uuid;

fn observed(game: GameKey, device: &str) -> Session {
    Session {
        id: Uuid::new_v4().to_string(),
        game,
        device_id: device.to_owned(),
        start_ms: 10000,
        end_ms: 12000,
        observed_run_ms: 2000,
        foreground_observed_ms: 0,
        foreground_known_ms: 0,
        end_reason: None,
    }
}

#[test]
fn identity_and_mapping_are_durable_and_no_paths_in_preview() {
    let data = tempdir().unwrap();
    let path = data.path().join("test.db");
    let mut db = Database::open(&path).unwrap();
    let id = db.device_id().to_owned();
    let game = db
        .register(Some("Synthetic"), None, None, "/private/example/game.exe")
        .unwrap();
    assert_eq!(
        db.register(Some("Synthetic"), None, None, "/private/example/game.exe")
            .unwrap(),
        game
    );
    assert_eq!(
        db.register(None, None, Some(&game.game_id), "/private/helper.exe")
            .unwrap(),
        game
    );
    assert!(db
        .register(Some("another"), None, None, "/private/example/game.exe")
        .is_err());
    db.set_enabled(&game.game_id, false).unwrap();
    assert!(db.rules().unwrap().is_empty());
    db.set_enabled(&game.game_id, true).unwrap();
    assert_eq!(db.rules().unwrap().len(), 2);
    let mut s = observed(game.clone(), &id);
    db.persist(std::slice::from_ref(&s)).unwrap();
    assert!(db.preview().unwrap().sessions.is_empty());
    s.end_reason = Some("process_exited".into());
    db.persist(std::slice::from_ref(&s)).unwrap();
    drop(db);
    let db = Database::open(&path).unwrap();
    assert_eq!(db.device_id(), id);
    assert_eq!(db.preview().unwrap().sessions, vec![s]);
    let out = serde_json::to_string(&db.preview().unwrap()).unwrap();
    assert!(!out.contains("/private") && !out.contains("executable_key"));
}

#[test]
fn restart_ends_at_committed_heartbeat_and_finalized_records_immutable() {
    let data = tempdir().unwrap();
    let path = data.path().join("test.db");
    let mut db = Database::open(&path).unwrap();
    let game = db
        .register(Some("Synthetic"), None, None, "/fixture/exe")
        .unwrap();
    let s = observed(game, db.device_id());
    db.persist(std::slice::from_ref(&s)).unwrap();
    drop(db);
    let mut reopened = Database::open(&path).unwrap();
    assert_eq!(reopened.recover_open_sessions().unwrap(), 1);
    assert_eq!(reopened.recover_open_sessions().unwrap(), 0);
    let p = reopened.preview().unwrap();
    assert_eq!(p.sessions[0].end_ms, s.end_ms);
    assert_eq!(p.sessions[0].end_reason.as_deref(), Some("agent_restarted"));
    let mut invalid = s.clone();
    invalid.end_ms += 10000;
    invalid.observed_run_ms += 10000;
    assert!(reopened.persist(&[invalid]).is_err());
    assert_eq!(reopened.preview().unwrap().sessions[0].end_ms, s.end_ms);
}

#[test]
fn failed_batch_rolls_back_entire_transaction() {
    let data = tempdir().unwrap();
    let mut db = Database::open(&data.path().join("test.db")).unwrap();
    let game = db
        .register(Some("Synthetic"), None, None, "/fixture/exe")
        .unwrap();
    let one = observed(game.clone(), db.device_id());
    let mut bad = observed(game, db.device_id());
    bad.device_id = "different".into();
    assert!(db.persist(&[one, bad]).is_err());
    assert_eq!(db.status().unwrap().open_sessions, 0);
}

#[test]
fn refuses_unknown_schema_without_overwriting() {
    let data = tempdir().unwrap();
    let path = data.path().join("foreign.db");
    let conn = Connection::open(&path).unwrap();
    conn.execute_batch("CREATE TABLE unrelated(x INTEGER); INSERT INTO unrelated VALUES(42);")
        .unwrap();
    drop(conn);
    assert!(Database::open(&path).is_err());
    let conn = Connection::open(&path).unwrap();
    assert_eq!(
        conn.query_row("SELECT x FROM unrelated", [], |r| r.get::<_, i32>(0))
            .unwrap(),
        42
    );
    // Unknown future version is also rejected.
    conn.pragma_update(None, "user_version", 99).unwrap();
    drop(conn);
    assert!(Database::open(&path).is_err());
}

#[test]
fn missing_index_or_corrupt_database_never_reinitializes_an_archive() {
    let tmp = tempdir().unwrap();
    let path = tmp.path().join("agent.db");
    let orphan = tmp.path().join("agent.db-wal");
    std::fs::write(&orphan, b"preserve orphan").unwrap();
    assert!(Database::open(&path).is_err());
    assert!(!path.exists());
    assert_eq!(std::fs::read(&orphan).unwrap(), b"preserve orphan");
    std::fs::remove_file(&orphan).unwrap();
    std::fs::create_dir(tmp.path().join("games")).unwrap();
    assert!(Database::open(&path).is_err());
    assert!(!path.exists());
    for data in [b"".as_slice(), b"not a database"] {
        std::fs::write(&path, data).unwrap();
        assert!(Database::open(&path).is_err());
        assert_eq!(std::fs::read(&path).unwrap(), data);
    }
}
