use playlog_agent::core::*;
use std::collections::BTreeSet;

fn key(id: &str) -> GameKey {
    GameKey {
        game_id: id.to_owned(),
        installation_id: format!("{id}-installed"),
    }
}

fn rules() -> Rules {
    [
        ("game".to_string(), key("a")),
        ("game-helper".to_string(), key("a")),
        ("another".to_string(), key("b")),
    ]
    .into_iter()
    .collect()
}

fn p(pid: u32, created: u64, exe: &str) -> ObservedProcess {
    ObservedProcess {
        key: ProcessKey { pid, created },
        executable_key: exe.to_owned(),
    }
}
fn snap(processes: Vec<ObservedProcess>, foreground: Option<u32>) -> Snapshot {
    Snapshot {
        processes,
        complete: true,
        foreground_pid: foreground,
        ..Default::default()
    }
}
fn t(ms: u64) -> ClockSample {
    ClockSample {
        wall_ms: 1_000_000 + ms as i64,
        monotonic_ms: ms,
    }
}
fn engine() -> Engine {
    Engine::new("device".into(), 15_000)
}

#[test]
fn no_unregistered_software() {
    assert!(engine()
        .observe(t(0), &snap(vec![p(1, 10, "unrelated.exe")], None), &rules())
        .is_empty());
}

#[test]
fn multiple_registered_processes_share_one_session_and_handoff() {
    let mut e = engine();
    let r = rules();
    let first = e.observe(t(0), &snap(vec![p(1, 10, "game")], Some(1)), &r);
    assert_eq!(first.len(), 1);
    let id = &first[0].id;
    let second = e.observe(
        t(2500),
        &snap(vec![p(1, 10, "game"), p(2, 22, "game-helper")], Some(2)),
        &r,
    );
    assert_eq!(second.len(), 1);
    assert_eq!(&second[0].id, id);
    assert_eq!(second[0].observed_run_ms, 2500);
    assert_eq!(second[0].foreground_observed_ms, 2500);
    let next = e.observe(t(5000), &snap(vec![p(2, 22, "game-helper")], None), &r);
    assert_eq!(&next[0].id, id);
    assert_eq!(next[0].observed_run_ms, 5000);
    assert_eq!(next[0].foreground_known_ms, 2500);
    let ended = e.observe(t(7500), &snap(vec![], None), &r);
    assert_eq!(ended[0].end_ms, t(5000).wall_ms);
    assert_eq!(ended[0].end_reason.as_deref(), Some("process_exited"));
    assert_eq!(ended[0].observed_run_ms, 5000);
}

#[test]
fn pid_reuse_and_unobserved_handoff_never_bridge() {
    let mut e = engine();
    let r = rules();
    let first = e.observe(t(0), &snap(vec![p(1, 10, "game")], None), &r);
    let changes = e.observe(t(2000), &snap(vec![p(1, 11, "game")], None), &r);
    assert_eq!(changes.len(), 2);
    let close = &changes[0];
    assert_eq!(close.id, first[0].id);
    assert_eq!(close.observed_run_ms, 0);
    assert_eq!(
        close.end_reason.as_deref(),
        Some("process_identity_changed")
    );
    assert_ne!(changes[1].id, close.id);
}

#[test]
fn scan_failure_and_permission_loss_close_at_last_sample() {
    let mut e = engine();
    let r = rules();
    e.observe(t(0), &snap(vec![p(8, 10, "game")], None), &r);
    e.observe(t(3000), &snap(vec![p(8, 10, "game")], None), &r);
    let lost = Snapshot {
        complete: true,
        unresolved_pids: BTreeSet::from([8]),
        ..Default::default()
    };
    let closed = e.observe(t(6000), &lost, &r);
    assert_eq!(closed[0].observed_run_ms, 3000);
    assert_eq!(closed[0].end_reason.as_deref(), Some("process_access_lost"));
    e.observe(t(9000), &snap(vec![p(8, 10, "game")], None), &r);
    let failed = e.observe(t(12000), &Snapshot::default(), &r);
    assert_eq!(failed[0].end_reason.as_deref(), Some("scan_unavailable"));
    let restarted = e.observe(t(15000), &snap(vec![p(8, 10, "game")], None), &r);
    assert_eq!(restarted[0].observed_run_ms, 0);
}

#[test]
fn sleep_and_wall_clock_changes_never_count_unknown_time() {
    let mut e = engine();
    let r = rules();
    let s = snap(vec![p(1, 1, "game")], None);
    e.observe(t(0), &s, &r);
    e.observe(t(3000), &s, &r);
    let gap = e.observe(t(1_000_000), &s, &r);
    assert_eq!(gap.len(), 2);
    assert_eq!(gap[0].observed_run_ms, 3000);
    assert_eq!(gap[0].end_reason.as_deref(), Some("clock_or_sleep_gap"));
    let adjusted = ClockSample {
        wall_ms: 123,
        monotonic_ms: 1_003_000,
    };
    let gap = e.observe(adjusted, &s, &r);
    assert_eq!(gap[0].end_reason.as_deref(), Some("clock_or_sleep_gap"));
    assert_eq!(gap[1].start_ms, 123);
}

#[test]
fn multiple_games_are_independent_and_disable_ends_one() {
    let mut e = engine();
    let mut r = rules();
    let s = snap(vec![p(1, 1, "game"), p(2, 2, "another")], Some(1));
    let opened = e.observe(t(0), &s, &r);
    assert_eq!(opened.len(), 2);
    e.observe(t(2000), &s, &r);
    r.retain(|_, v| v != &key("a"));
    let updates = e.observe(t(4000), &s, &r);
    assert_eq!(updates.len(), 2);
    assert_eq!(
        updates
            .iter()
            .find(|x| x.game == key("a"))
            .unwrap()
            .end_reason
            .as_deref(),
        Some("mapping_disabled")
    );
    assert_eq!(
        updates
            .iter()
            .find(|x| x.game == key("b"))
            .unwrap()
            .observed_run_ms,
        4000
    );
    let stop = e.finish("agent_stopped");
    assert_eq!(stop.len(), 1);
    assert_eq!(stop[0].game, key("b"));
    assert_eq!(stop[0].end_ms, t(4000).wall_ms);
}
#[test]
fn installations_of_one_work_never_run_two_clocks() {
    let mut e = engine();
    let mut r = rules();
    let mut other = key("a");
    other.installation_id = "other".into();
    r.insert("copy".into(), other.clone());
    let both = snap(vec![p(1, 1, "game"), p(2, 1, "copy")], None);
    assert!(e.observe(t(0), &both, &r).is_empty());
    let one = snap(vec![p(1, 1, "game")], Some(1));
    let id = e.observe(t(1000), &one, &r)[0].id.clone();
    let running = e.observe(t(2000), &both, &r);
    assert_eq!(running.len(), 1);
    assert_eq!(running[0].id, id);
    assert_eq!(running[0].foreground_known_ms, 0);
    let change = e.observe(t(3000), &snap(vec![p(2, 1, "copy")], None), &r);
    assert_eq!(change.len(), 2);
    assert_eq!(change[0].observed_run_ms, 1000);
    assert_eq!(change[1].game, other);
    assert_eq!(change[1].observed_run_ms, 0);
}
