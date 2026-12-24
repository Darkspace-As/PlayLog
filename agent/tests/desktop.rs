use playlog_agent::{
    capture,
    discovery::{catalog, steam},
    storage::Database,
};
use std::{fs, process::Command};
use tempfile::tempdir;
#[test]
fn desktop_keeps_identity_and_disabled_state_and_rejects_outside_target() {
    let t = tempdir().unwrap();
    let root = t.path().join("中文 游戏");
    fs::create_dir(&root).unwrap();
    let mut db = Database::open(&t.path().join("agent.db")).unwrap();
    let exe = root.join("main.exe");
    fs::write(&exe, b"fixture").unwrap();
    let candidate =
        catalog::desktop_target("Xbox", "family", "local title", &root, &exe, "").unwrap();
    let first = db.bind_desktop(&candidate, 100, None).unwrap();
    db.set_enabled(&first.game_id, false).unwrap();
    let second = db.bind_desktop(&candidate, 101, None).unwrap();
    assert_eq!(first, second);
    assert!(!db.games().unwrap()[0].enabled);
    let bad = catalog::desktop_target("Amazon", "product", "conflict", &root, &exe, "").unwrap();
    assert!(db.bind_desktop(&bad, 102, None).is_err());
    assert_eq!(db.candidates().unwrap().len(), 1);
    let outside = t.path().join("other.exe");
    fs::write(&outside, b"fixture").unwrap();
    assert!(catalog::desktop_target("Steam", "123", "other", &root, &outside, "").is_err());
}
#[test]
fn desktop_private_locations_require_explicit_flag_and_stay_out_of_standard_output() {
    let t = tempdir().unwrap();
    let apps = t.path().join("steamapps");
    fs::create_dir_all(apps.join("common/private-dir")).unwrap();
    fs::write(
        apps.join("appmanifest_123.acf"),
        r#""AppState" {"appid" "123" "name" "Game" "installdir" "private-dir" "buildid" "88"}"#,
    )
    .unwrap();
    let inv = steam::scan(t.path(), steam::Accounts::None, false).unwrap();
    assert!(!serde_json::to_string(&inv).unwrap().contains("private-dir"));
    assert_eq!(
        steam::desktop_installations(&inv)["games"][0]["build"],
        "88"
    );
    assert!(!Command::new(env!("CARGO_BIN_EXE_playlog-agent"))
        .args(["desktop-steam", "--root"])
        .arg(t.path())
        .output()
        .unwrap()
        .status
        .success());
}
#[test]
fn additive_media_sources_reuse_same_config_and_refuse_cross_game_overlap() {
    let t = tempdir().unwrap();
    let root = t.path().join("data");
    let dir = t.path().join("captures");
    fs::create_dir(&root).unwrap();
    fs::create_dir(&dir).unwrap();
    let mut db = Database::open(&root.join("agent.db")).unwrap();
    let one = db.register(Some("Game"), None, None, "fixture").unwrap();
    let two = db.register(Some("Other"), None, None, "other").unwrap();
    let add = |game: &str| {
        capture::watch_directory(&db, &root, &dir, "recording", Some(game), None, None)
    };
    assert_eq!(add(&one.game_id).unwrap().id, add(&one.game_id).unwrap().id);
    assert!(add(&two.game_id).is_err());
    assert_eq!(capture::list_sources(&db).unwrap().len(), 1);
}
