// Actual process observation smoke. Run natively on each supported test OS.
#![cfg(any(windows, target_os = "linux"))]
use serde_json::Value;
use std::{
    fs,
    path::Path,
    process::{Child, Command, Stdio},
    thread,
    time::{Duration, Instant},
};
use tempfile::tempdir;

struct Managed(Child);
impl Drop for Managed {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}
fn cli(data: &Path) -> Command {
    let mut c = Command::new(env!("CARGO_BIN_EXE_playlog-agent"));
    c.arg("--data-dir").arg(data);
    c
}
fn json(data: &Path, args: &[&str]) -> Value {
    let out = cli(data).args(args).output().unwrap();
    assert!(
        out.status.success(),
        "command failed: {}",
        String::from_utf8_lossy(&out.stderr)
    );
    serde_json::from_slice(&out.stdout).unwrap()
}
fn wait_for(mut f: impl FnMut() -> bool) {
    let end = Instant::now() + Duration::from_secs(15);
    while Instant::now() < end {
        if f() {
            return;
        }
        thread::sleep(Duration::from_millis(100));
    }
    panic!("timed out awaiting actual process observation");
}

// Only a child test executable invoked by fixture_process runs this.
#[test]
#[ignore = "fixture child, not a standalone test"]
fn fixture_wait() {
    thread::sleep(Duration::from_secs(40));
}

fn fixture_process(path: &Path) -> Managed {
    Managed(
        Command::new(path)
            .args(["--ignored", "--exact", "fixture_wait"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap(),
    )
}

#[test]
fn record_independent_process_two_instances_and_stop() {
    let temp = tempdir().unwrap();
    let data = temp.path().join("data");
    let source = std::env::current_exe().unwrap();
    let game = temp
        .path()
        .join(format!("假游戏.{}", std::env::consts::EXE_EXTENSION));
    fs::copy(source, &game).unwrap();
    let reg = cli(&data)
        .args(["register", "--title", "Fixture game", "--exe"])
        .arg(&game)
        .output()
        .unwrap();
    assert!(reg.status.success());
    let mut a = fixture_process(&game);
    let mut recorder = Managed(
        cli(&data)
            .args(["run", "--poll-ms", "500"])
            .spawn()
            .unwrap(),
    );
    wait_for(|| {
        assert!(
            recorder.0.try_wait().unwrap().is_none(),
            "recorder quit before observing child"
        );
        assert!(a.0.try_wait().unwrap().is_none(), "fixture exited early");
        json(&data, &["status"])["open_sessions"] == 1
    });
    let second = cli(&data)
        .args(["run", "--poll-ms", "500"])
        .output()
        .unwrap();
    assert!(!second.status.success());
    let mut b = fixture_process(&game);
    wait_for(|| {
        json(&data, &["status"])["observed_run_ms"]
            .as_i64()
            .unwrap()
            >= 1000
    });
    a.0.kill().unwrap();
    a.0.wait().unwrap();
    thread::sleep(Duration::from_millis(1000));
    assert_eq!(json(&data, &["status"])["open_sessions"], 1);
    b.0.kill().unwrap();
    b.0.wait().unwrap();
    wait_for(|| json(&data, &["status"])["closed_sessions"] == 1);
    let stop = cli(&data).arg("stop").output().unwrap();
    assert!(
        stop.status.success(),
        "{}",
        String::from_utf8_lossy(&stop.stderr)
    );
    wait_for(|| recorder.0.try_wait().unwrap().is_some());
    let out = json(&data, &["export-preview"]);
    assert_eq!(out["sessions"].as_array().unwrap().len(), 1);
    assert!(out["sessions"][0]["observed_run_ms"].as_i64().unwrap() >= 1000);
    assert_eq!(out["sessions"][0]["end_reason"], "process_exited");
    let encoded = out.to_string();
    assert!(!encoded.contains(&game.to_string_lossy().to_string()));
    assert!(!encoded.contains("executable_key"));
}
#[test]
fn crash_reopen_and_shutdown_preserve_only_committed_intervals() {
    let temp = tempdir().unwrap();
    let data = temp.path().join("本地 档案");
    let game = temp.path().join("合成 游戏.exe");
    let unrelated = temp.path().join("other").join("合成 游戏.exe");
    fs::create_dir(unrelated.parent().unwrap()).unwrap();
    fs::copy(std::env::current_exe().unwrap(), &game).unwrap();
    fs::copy(&game, &unrelated).unwrap();
    json(
        &data,
        &[
            "register",
            "--title",
            "观察",
            "--exe",
            game.to_str().unwrap(),
        ],
    );
    let _other = fixture_process(&unrelated);
    assert_eq!(json(&data, &["scan"]), serde_json::json!([]));
    let _game = fixture_process(&game);
    let start = || {
        Managed(
            cli(&data)
                .args(["run", "--poll-ms", "500"])
                .spawn()
                .unwrap(),
        )
    };
    let mut first = start();
    wait_for(|| {
        json(&data, &["status"])["observed_run_ms"]
            .as_u64()
            .unwrap()
            >= 500
    });
    first.0.kill().unwrap();
    first.0.wait().unwrap();
    let committed = json(&data, &["status"])["observed_run_ms"].clone();
    thread::sleep(Duration::from_millis(1100));
    let mut second = start();
    wait_for(|| json(&data, &["status"])["closed_sessions"] == 1);
    wait_for(|| json(&data, &["status"])["observed_run_ms"].as_u64() > committed.as_u64());
    assert!(cli(&data).arg("stop").status().unwrap().success());
    wait_for(|| second.0.try_wait().unwrap().is_some());
    let out = json(&data, &["export-preview"]);
    let sessions = out["sessions"].as_array().unwrap();
    assert_eq!(sessions.len(), 2);
    let before = sessions
        .iter()
        .find(|s| s["end_reason"] == "agent_restarted")
        .unwrap();
    assert_eq!(before["observed_run_ms"], committed);
    let after = sessions
        .iter()
        .find(|s| s["end_reason"] == "agent_stopped")
        .unwrap();
    assert!(after["start_ms"].as_i64().unwrap() - before["end_ms"].as_i64().unwrap() >= 1000);
    assert!(!data.join("run.state").exists());
    assert_eq!(json(&data, &["status"])["open_sessions"], 0);
}
