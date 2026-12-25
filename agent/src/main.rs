use anyhow::{bail, ensure, Context, Result};
use fs2::FileExt;
use playlog_agent::{
    archive, capture,
    core::{ClockSample, Engine},
    desktop,
    discovery::catalog,
    discovery::steam::{self, Accounts},
    exchange, legacy, process,
    storage::Database,
    sync as syncer,
};
use serde::Serialize;
use std::{
    env,
    fs::{self, File, OpenOptions},
    io::Write,
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use uuid::Uuid;

const HELP: &str = "PlayLog Agent — local-first Windows game recorder
Usage: playlog-agent [--data-dir DIR] COMMAND
  register --title NAME --exe PATH [--platform NAME]
  register --game-id UUID [--installation-id UUID] --exe PATH   attach another verified executable
  list | scan | status | export-preview
  steam-scan [--root PATH] [--account all|ID] [--media yes]
  steam-import [--root PATH] [--account all|ID] [--media yes]
  steam-catalog
  discover | discover-save --source auto|steam|epic|gog|heroic|local [--root PATH] [--account all|ID] [--title NAME] [--exe PATH]
  candidates | identities
  confirm --candidate UUID [--game-id UUID] [--profile-id UUID] [--switch-profile yes]
  rename --game-id UUID --title NAME
  steam-details-import --file PATH | steam-details
  profile-add --platform NAME --label NAME
  legacy-scan | legacy-import --file PATH
  legacy-catalog
  archive-add --game-id UUID --kind screenshot|recording|artwork|save|config --file PATH [--installation-id UUID] [--profile-id UUID] [--session-id UUID]
  capture-add --kind screenshot|recording|save|config --root PATH --game-id UUID [--installation-id UUID] [--profile-id UUID] [--file RELATIVE]
  capture-steam-add --root STEAM_ROOT --account ID
  capture-list | capture-enable --source UUID | capture-disable --source UUID
  capture-preview --source UUID | capture-scan [--source UUID]
  ludusavi-preview --file JSON | --exe LUDUSAVI_EXE (with --root PATH --title NAME)
  ludusavi-add --file JSON | --exe LUDUSAVI_EXE (with --root PATH --title NAME --game-id UUID) [--installation-id UUID] [--profile-id UUID]
  thumbnail-export --asset UUID --destination NEW_JPEG
  restore-preview --version UUID | restore-copy --version UUID --destination NEW_DIRECTORY
  capture-retention [--keep-days N]
  archive-list | archive-doctor
  archive-backup --destination NEW_DIRECTORY
  archive-policy [--max-bytes N] [--keep-days N] | changes [--since N]
  package-preview [--include sessions,media,saves,history] [--files none|thumbnails|media|saves|all] [--games UUID,UUID] [--from UNIX] [--to UNIX] [--since N]
  package-export --destination NEW_ZIP [same selection flags] [--achievements-json SNAPSHOTS_V2]
  package-json --destination NEW_JSON [same selection flags, --files none]
  package-verify --file ZIP | package-ack --file ZIP | package-receipts
  legacy-events-preview [--games UUID,UUID] [--from UNIX] [--to UNIX]
  sync-config --kind folder|webdav --destination ROOT_OR_HTTPS --interval-sec 60..86400 [selection flags except --since]
  sync-list | sync-enable --target UUID | sync-disable --target UUID
  sync-now --target UUID | sync-now-all | sync-verify-ready --file READY_JSON
  webdav-credential --target UUID --username NAME | webdav-forget --target UUID
  desktop-steam --root PATH --local-paths yes [--account all|ID] (private desktop paths)
  desktop-package --product AUMID --title NAME
  desktop-traces --origin Steam|SaveRule --apps APPID,...
  desktop-bind --platform NAME --product ID --root DIR --exe PATH --title NAME [--account ID] [--game-id UUID] [--old-owner UUID --replace PATH]
  desktop-watch --kind screenshot|recording|save|steam --root DIR [--game-id UUID] [--account ID] [--file FILENAME]
  tray | autostart-status | autostart-enable | autostart-disable
  enable UUID | disable UUID
  run [--poll-ms 500..10000] [--capture-poll-ms 2000..60000] | stop
Linux adapter is for tests; Windows is the intended product target.
export-preview writes experimental JSON to stdout, NOT the mobile import format.";

fn default_dir() -> Result<PathBuf> {
    #[cfg(windows)]
    {
        Ok(PathBuf::from(
            env::var_os("LOCALAPPDATA").context("LOCALAPPDATA unavailable; use --data-dir")?,
        )
        .join("PlayLogAgent"))
    }
    #[cfg(not(windows))]
    {
        if let Some(base) = env::var_os("XDG_DATA_HOME") {
            return Ok(PathBuf::from(base).join("playlog-agent"));
        }
        Ok(
            PathBuf::from(env::var_os("HOME").context("HOME unavailable; use --data-dir")?)
                .join(".local/share/playlog-agent"),
        )
    }
}

fn print_json<T: Serialize>(value: &T) -> Result<()> {
    println!("{}", serde_json::to_string_pretty(value)?);
    Ok(())
}

fn flag(args: &[String], name: &str) -> Option<String> {
    args.as_chunks::<2>()
        .0
        .iter()
        .find(|p| p[0] == name)
        .map(|p| p[1].clone())
}

fn check_flags(args: &[String], valid: &[&str]) -> Result<()> {
    let (pairs, remainder) = args.as_chunks::<2>();
    ensure!(remainder.is_empty(), "flag requires a value");
    let mut found = std::collections::BTreeSet::new();
    for p in pairs {
        ensure!(valid.contains(&p[0].as_str()), "unknown flag {}", p[0]);
        ensure!(found.insert(p[0].as_str()), "duplicate flag {}", p[0]);
        ensure!(!p[1].is_empty(), "empty flag value");
    }
    Ok(())
}

fn clock(start: Instant) -> Result<ClockSample> {
    let wall = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .context("clock before Unix epoch")?;
    #[cfg(windows)]
    let monotonic_ms = {
        // QPC may span sleep. Unbiased interrupt time excludes suspended time.
        let _ = start;
        let mut ticks = 0;
        ensure!(
            unsafe {
                windows_sys::Win32::System::WindowsProgramming::QueryUnbiasedInterruptTime(
                    &mut ticks,
                )
            } != 0,
            "awake time unavailable"
        );
        ticks / 10_000
    };
    #[cfg(not(windows))]
    let monotonic_ms = u64::try_from(start.elapsed().as_millis())?;
    Ok(ClockSample {
        wall_ms: i64::try_from(wall.as_millis())?,
        monotonic_ms,
    })
}

struct RecorderLock {
    file: File,
}
impl RecorderLock {
    fn open(dir: &Path) -> Result<Self> {
        let file = OpenOptions::new()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(dir.join("recorder.lock"))?;
        FileExt::try_lock_exclusive(&file)
            .context("a recorder already holds the data directory lock")?;
        Ok(Self { file })
    }
}
impl Drop for RecorderLock {
    fn drop(&mut self) {
        let _ = FileExt::unlock(&self.file);
    }
}

fn run(dir: &Path, poll_ms: u64, capture_poll_ms: u64) -> Result<()> {
    ensure!(
        (2000..=60000).contains(&capture_poll_ms),
        "capture poll interval out of range"
    );
    ensure!(
        (500..=10_000).contains(&poll_ms),
        "poll interval out of range"
    );
    let _lock = RecorderLock::open(dir)?;
    let state = dir.join("run.state");
    if state.exists() {
        fs::remove_file(&state)?;
    }
    let generation = Uuid::new_v4();
    let request = dir.join(format!("stop-{generation}.request"));
    let mut db = Database::open(&dir.join("agent.db"))?;
    let recovered = db.recover_open_sessions()?;
    let stop = Arc::new(AtomicBool::new(false));
    let signal = Arc::clone(&stop);
    ctrlc::set_handler(move || {
        signal.store(true, Ordering::SeqCst);
    })
    .context("install clean-stop signal handler")?;
    // Separate generation marker: a Windows byte-range lock can prevent other
    // handles from reading the locked file itself.
    let mut marker = OpenOptions::new()
        .create_new(true)
        .write(true)
        .open(&state)?;
    marker.write_all(generation.to_string().as_bytes())?;
    marker.sync_all()?;
    drop(marker);
    let _ = writeln!(
        std::io::stderr(),
        "Agent running locally (recovered {recovered} unfinished sessions)."
    );
    let start = Instant::now();
    let mut engine = Engine::new(
        db.device_id().to_owned(),
        (poll_ms * 3).clamp(3_000, 15_000),
    );
    // File collection runs independently of time sampling. A slow copy cannot
    // artificially stretch a game session; the worker owns its own connection.
    let rescan = Arc::new(std::sync::atomic::AtomicBool::new(false));
    let wake = Arc::clone(&rescan);
    let capture_stop = Arc::clone(&stop);
    let capture_dir = dir.to_path_buf();
    let capture_request = request.clone();
    let collector = thread::spawn(move || {
        let mut collector = capture::Collector::new();
        let mut quick = false;
        while !capture_stop.load(Ordering::SeqCst) && !capture_request.exists() {
            let result = (|| -> Result<()> {
                let mut db = Database::open(&capture_dir.join("agent.db"))?;
                let reports = collector.scan(
                    &mut db,
                    &capture_dir,
                    if quick { Some("saves") } else { None },
                    unix_now()?,
                )?;
                if reports.iter().any(|r| r.errors > 0) {
                    event(&capture_dir, "capture_warning");
                }
                if reports.iter().any(|r| r.archived > 0) {
                    event(&capture_dir, "capture_collected");
                }
                Ok(())
            })();
            if result.is_err() {
                event(&capture_dir, "capture_warning");
            }
            let delay = if quick { 23 } else { capture_poll_ms / 100 };
            quick = false;
            for _ in 0..delay {
                if wake.swap(false, Ordering::SeqCst) {
                    quick = true;
                    break;
                }
                if capture_stop.load(Ordering::SeqCst) || capture_request.exists() {
                    break;
                }
                thread::sleep(Duration::from_millis(100));
            }
        }
    });
    // Synchronization is opt-in and independent of the recorder and media worker.
    let sync_stop = Arc::clone(&stop);
    let sync_dir = dir.to_path_buf();
    let sync_request = request.clone();
    let sync_worker = thread::spawn(move || {
        while !sync_stop.load(Ordering::SeqCst) && !sync_request.exists() {
            if let (Ok(db), Ok(now)) = (Database::open(&sync_dir.join("agent.db")), unix_now()) {
                if let Ok(ids) = syncer::due(&db, now) {
                    for id in ids {
                        if sync_stop.load(Ordering::SeqCst) || sync_request.exists() {
                            break;
                        }
                        let _ = syncer::sync_now(&db, &sync_dir, &id, now);
                    }
                }
            }
            for _ in 0..50 {
                if sync_stop.load(Ordering::SeqCst) || sync_request.exists() {
                    break;
                }
                thread::sleep(Duration::from_millis(100));
            }
        }
    });
    event(
        dir,
        if recovered > 0 {
            "recorder_recovered"
        } else {
            "recorder_started"
        },
    );
    let result = (|| -> Result<()> {
        let mut unavailable = false;
        while !stop.load(Ordering::SeqCst) && !request.exists() {
            let rules = db.rules()?;
            let snap = if rules.is_empty() {
                playlog_agent::core::Snapshot {
                    complete: true,
                    ..Default::default()
                }
            } else {
                process::snapshot_for(&rules)
            };
            let failed = !snap.complete || (cfg!(windows) && !snap.unresolved_pids.is_empty());
            if failed && !unavailable {
                event(dir, "process_warning");
            }
            unavailable = failed;
            let sample = clock(start)?;
            let changes = engine.observe(sample, &snap, &rules);
            db.persist(&changes)?;
            if changes.iter().any(|s| s.end_reason.is_some()) {
                rescan.store(true, Ordering::SeqCst);
            }
            // Responsive exit without busy-spinning or inferring extra playtime.
            let deadline = Instant::now() + Duration::from_millis(poll_ms);
            while Instant::now() < deadline {
                if stop.load(Ordering::SeqCst) || request.exists() {
                    break;
                }
                let remaining = deadline.saturating_duration_since(Instant::now());
                thread::sleep(remaining.min(Duration::from_millis(100)));
            }
        }
        db.persist(&engine.finish("agent_stopped"))?;
        Ok(())
    })();
    stop.store(true, Ordering::SeqCst);
    if collector.join().is_err() {
        event(dir, "capture_warning");
    }
    let _ = sync_worker.join();
    // On an I/O error, leave last committed observations for restart recovery.
    // Do not attempt to flush a possibly uncommitted in-memory state.
    if request.exists() {
        let _ = fs::remove_file(&request);
    }
    event(
        dir,
        if result.is_ok() {
            "recorder_stopped"
        } else {
            "recorder_error"
        },
    );
    let _ = fs::remove_file(&state);
    result
}

fn unix_now() -> Result<i64> {
    Ok(i64::try_from(
        SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs(),
    )?)
}
fn account_selection(args: &[String]) -> Result<Accounts> {
    Ok(match flag(args, "--account").as_deref() {
        None => Accounts::None,
        Some("all") => Accounts::All,
        Some(id) => {
            let id = id
                .parse::<u32>()
                .context("account must be numeric or all")?;
            ensure!(id > 0, "account must be positive");
            Accounts::One(id)
        }
    })
}
fn event(dir: &Path, name: &str) {
    if let Ok(now) = unix_now() {
        if archive::log_event(dir, name, now).is_err() {
            let _ = writeln!(
                std::io::stderr(),
                "Diagnostic log unavailable; committed data is retained."
            );
        }
    }
}
fn ludusavi_input(args: &[String], root: &Path, title: &str) -> Result<capture::LudusaviPreview> {
    match (flag(args, "--file"), flag(args, "--exe")) {
        (Some(file), None) => capture::ludusavi_preview(Path::new(&file), root, title),
        (None, Some(exe)) => capture::ludusavi_run(Path::new(&exe), root, title),
        _ => bail!("specify exactly one of --file or --exe"),
    }
}
fn selection(args: &[String]) -> Result<exchange::Selection> {
    let mut s = exchange::Selection::default();
    if let Some(include) = flag(args, "--include") {
        s.sessions = false;
        let mut seen = std::collections::BTreeSet::new();
        for kind in include.split(',') {
            ensure!(seen.insert(kind), "duplicate category");
            match kind {
                "sessions" => s.sessions = true,
                "media" => s.media = true,
                "saves" => s.saves = true,
                "history" => s.history = true,
                _ => bail!("unknown export category"),
            }
        }
    }
    match flag(args, "--files").as_deref().unwrap_or("none") {
        "none" => {}
        "thumbnails" => s.thumbnails = true,
        "media" => {
            s.thumbnails = true;
            s.media_files = true
        }
        "saves" => s.save_files = true,
        "all" => {
            s.thumbnails = true;
            s.media_files = true;
            s.save_files = true
        }
        _ => bail!("invalid file selection"),
    }
    if let Some(ids) = flag(args, "--games") {
        s.game_ids = ids.split(',').map(str::to_owned).collect();
    }
    s.from_unix = flag(args, "--from").map(|x| x.parse()).transpose()?;
    s.to_unix = flag(args, "--to").map(|x| x.parse()).transpose()?;
    s.normalize()?;
    Ok(s)
}
fn since(args: &[String]) -> Result<Option<i64>> {
    Ok(flag(args, "--since").map(|s| s.parse()).transpose()?)
}
fn main_impl() -> Result<()> {
    let mut args: Vec<String> = env::args().skip(1).collect();
    #[cfg(windows)]
    if args.is_empty() {
        args.push("tray".into());
    }
    if args.is_empty() || args == ["--help"] || args == ["-h"] {
        println!("{HELP}");
        return Ok(());
    }
    let dir = if args.first().map(String::as_str) == Some("--data-dir") {
        ensure!(args.len() >= 3, "--data-dir requires path and command");
        let p = PathBuf::from(args.remove(1));
        args.remove(0);
        p
    } else {
        default_dir()?
    };
    let command = args.remove(0);
    if command == "--help" {
        println!("{HELP}");
        return Ok(());
    }
    if command == "stop" {
        ensure!(args.is_empty(), "stop has no extra arguments");
        desktop::request_stop(&dir)?;
        let _ = writeln!(
            std::io::stderr(),
            "Stop requested; records close at the last confirmed observation."
        );
        return Ok(());
    }
    if command == "run" {
        check_flags(&args, &["--poll-ms", "--capture-poll-ms"])?;
        let poll = flag(&args, "--poll-ms")
            .map(|s| s.parse::<u64>())
            .transpose()?
            .unwrap_or(2_500);
        fs::create_dir_all(&dir)?;
        let capture_poll = flag(&args, "--capture-poll-ms")
            .map(|s| s.parse::<u64>())
            .transpose()?
            .unwrap_or(15000);
        return run(&dir, poll, capture_poll);
    }
    if command == "desktop-steam" {
        check_flags(&args, &["--root", "--local-paths", "--account"])?;
        ensure!(
            flag(&args, "--local-paths").as_deref() == Some("yes"),
            "local path consent required"
        );
        let path = PathBuf::from(flag(&args, "--root").context("root required")?);
        let root = steam::resolve_root(Some(&path))?;
        let inv = steam::scan(&root, account_selection(&args)?, false)?;
        return print_json(&steam::desktop_installations(&inv));
    }
    // A read-only Steam scan does not create or migrate an Agent database.
    if command == "steam-scan" || command == "steam-import" {
        check_flags(&args, &["--root", "--account", "--media"])?;
        let selection = match flag(&args, "--account").as_deref() {
            None => Accounts::None,
            Some("all") => Accounts::All,
            Some(id) => {
                let id = id
                    .parse::<u32>()
                    .context("account must be a numeric local folder ID or all")?;
                ensure!(id > 0, "account must be positive");
                Accounts::One(id)
            }
        };
        let media = match flag(&args, "--media").as_deref() {
            None => false,
            Some("yes") => true,
            _ => bail!("--media accepts yes; omit to skip media"),
        };
        let root_arg = flag(&args, "--root").map(PathBuf::from);
        let root = steam::resolve_root(root_arg.as_deref())?;
        let inventory = steam::scan(&root, selection, media)?;
        if command == "steam-import" {
            // Explicit import, never modifies the Steam source. No media copied yet.
            fs::create_dir_all(&dir)?;
            let mut db = Database::open(&dir.join("agent.db"))?;
            let seconds = i64::try_from(SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs())?;
            db.import_steam(&inventory, seconds)?;
            event(&dir, "steam_import");
        }
        return print_json(&inventory);
    }
    // Read-only previews do not create Agent data directories.
    if matches!(command.as_str(), "discover" | "discover-save") {
        check_flags(
            &args,
            &["--source", "--root", "--account", "--title", "--exe"],
        )?;
        let source = flag(&args, "--source").context("--source required")?;
        let root = flag(&args, "--root").map(PathBuf::from);
        let exe = flag(&args, "--exe").map(PathBuf::from);
        let title = flag(&args, "--title");
        ensure!(
            source == "local" || (title.is_none() && exe.is_none()),
            "--title and --exe are local discovery only"
        );
        ensure!(
            matches!(source.as_str(), "steam" | "auto") || flag(&args, "--account").is_none(),
            "--account only applies to Steam"
        );
        let found = catalog::scan(
            &source,
            root.as_deref(),
            account_selection(&args)?,
            title.as_deref(),
            exe.as_deref(),
        )?;
        if command == "discover" {
            return print_json(&found);
        }
        fs::create_dir_all(&dir)?;
        let mut db = Database::open(&dir.join("agent.db"))?;
        db.import_candidates(&found, unix_now()?)?;
        event(&dir, "candidate_import");
        return print_json(
            &serde_json::json!({"candidates":db.candidates()?,"warnings":found.warnings}),
        );
    }
    if matches!(command.as_str(), "legacy-scan" | "legacy-import") {
        check_flags(&args, &["--file"])?;
        let file = flag(&args, "--file").context("--file required")?;
        let preview = legacy::preview(Path::new(&file))?;
        if command == "legacy-scan" {
            return print_json(&preview);
        }
        fs::create_dir_all(&dir)?;
        let mut db = Database::open(&dir.join("agent.db"))?;
        let result = legacy::apply(&mut db, &preview, unix_now()?)?;
        event(&dir, "legacy_import");
        return print_json(&result);
    }
    if command == "ludusavi-preview" {
        check_flags(&args, &["--file", "--exe", "--root", "--title"])?;
        let root = flag(&args, "--root").context("--root required")?;
        let title = flag(&args, "--title").context("--title required")?;
        return print_json(&ludusavi_input(&args, Path::new(&root), &title)?);
    }
    if command == "package-verify" || command == "sync-verify-ready" {
        check_flags(&args, &["--file"])?;
        let file = flag(&args, "--file").context("--file required")?;
        return if command == "package-verify" {
            print_json(&exchange::inspect(Path::new(&file))?)
        } else {
            print_json(&syncer::verify_ready(Path::new(&file))?)
        };
    }
    if command == "tray"
        || matches!(
            command.as_str(),
            "autostart-status" | "autostart-enable" | "autostart-disable"
        )
    {
        check_flags(&args, &[])?;
        return if command == "tray" {
            desktop::tray(&dir)
        } else {
            print_json(&desktop::autostart(
                &dir,
                match command.as_str() {
                    "autostart-enable" => Some(true),
                    "autostart-disable" => Some(false),
                    _ => None,
                },
            )?)
        };
    }
    // Open/create only for supported local commands.
    ensure!(
        [
            "desktop-package",
            "desktop-traces",
            "desktop-bind",
            "desktop-watch",
            "register",
            "list",
            "scan",
            "status",
            "export-preview",
            "enable",
            "disable",
            "steam-catalog",
            "candidates",
            "identities",
            "confirm",
            "rename",
            "steam-details-import",
            "steam-details",
            "profile-add",
            "legacy-catalog",
            "archive-add",
            "archive-list",
            "archive-doctor",
            "archive-backup",
            "archive-policy",
            "changes",
            "capture-add",
            "capture-steam-add",
            "capture-list",
            "capture-enable",
            "capture-disable",
            "capture-preview",
            "capture-scan",
            "ludusavi-add",
            "thumbnail-export",
            "restore-preview",
            "restore-copy",
            "capture-retention",
            "package-preview",
            "package-export",
            "package-json",
            "package-ack",
            "package-receipts",
            "legacy-events-preview",
            "sync-config",
            "sync-list",
            "sync-enable",
            "sync-disable",
            "sync-now",
            "sync-now-all",
            "webdav-credential",
            "webdav-forget"
        ]
        .contains(&command.as_str()),
        "unknown command; use --help"
    );
    fs::create_dir_all(&dir)?;
    let mut db = Database::open(&dir.join("agent.db"))?;
    match command.as_str() {
        "desktop-package" => {
            check_flags(&args, &["--product", "--title"])?;
            let product = flag(&args, "--product").context("missing package entry")?;
            let title = flag(&args, "--title").context("missing display name")?;
            print_json(&db.desktop_package(&product, &title)?)
        }
        "desktop-traces" => {
            check_flags(&args, &["--origin", "--apps", "--labels"])?;
            use base64::Engine;
            let labels = match flag(&args, "--labels") {
                Some(encoded) => serde_json::from_slice(
                    &base64::engine::general_purpose::STANDARD.decode(encoded)?,
                )?,
                None => std::collections::BTreeMap::new(),
            };
            let source = flag(&args, "--origin").context("missing origin")?;
            let apps = flag(&args, "--apps").context("no evidence IDs")?;
            print_json(&db.desktop_traces(&source, &apps, &labels)?)
        }
        "desktop-bind" => {
            check_flags(
                &args,
                &[
                    "--platform",
                    "--product",
                    "--root",
                    "--exe",
                    "--title",
                    "--account",
                    "--game-id",
                    "--old-owner",
                    "--replace",
                ],
            )?;
            let get = |key| flag(&args, key).context("missing desktop binding field");
            let scan = catalog::desktop_target(
                &get("--platform")?,
                &get("--product")?,
                &get("--title")?,
                Path::new(&get("--root")?),
                Path::new(&get("--exe")?),
                &flag(&args, "--account").unwrap_or_default(),
            )?;
            let target = flag(&args, "--game-id");
            let bound = match (flag(&args, "--old-owner"), flag(&args, "--replace")) {
                (None, None) => db.bind_desktop(&scan, unix_now()?, target.as_deref())?,
                (Some(owner), Some(path)) => {
                    let _paused =
                        RecorderLock::open(&dir).context("pause before replacing a rule")?;
                    db.edit_desktop_binding(
                        &scan,
                        unix_now()?,
                        target.as_deref(),
                        Some((&owner, &path)),
                    )?
                }
                _ => bail!("both previous owner and path required"),
            };
            print_json(&bound)
        }
        "desktop-watch" => {
            check_flags(
                &args,
                &["--kind", "--root", "--game-id", "--account", "--file"],
            )?;
            let root = PathBuf::from(flag(&args, "--root").context("root required")?);
            let kind = flag(&args, "--kind").context("kind required")?;
            let account = flag(&args, "--account")
                .map(|s| s.parse::<u32>())
                .transpose()?;
            let source = capture::watch_directory(
                &db,
                &dir,
                &root,
                &kind,
                flag(&args, "--game-id").as_deref(),
                account,
                flag(&args, "--file"),
            )?;
            event(&dir, "capture_source");
            print_json(&source)
        }
        "register" => {
            check_flags(
                &args,
                &[
                    "--title",
                    "--exe",
                    "--platform",
                    "--game-id",
                    "--installation-id",
                ],
            )?;
            let exe = flag(&args, "--exe").context("--exe required")?;
            let title = flag(&args, "--title");
            let platform = flag(&args, "--platform");
            let game = flag(&args, "--game-id");
            ensure!(
                game.is_none() || (title.is_none() && platform.is_none()),
                "attach rule using --game-id without metadata"
            );
            let key = process::registered_executable(Path::new(&exe))?;
            let registered = if let Some(installation) = flag(&args, "--installation-id") {
                db.attach_installation(
                    game.as_deref()
                        .context("--game-id required for installation")?,
                    &installation,
                    &key,
                )?
            } else {
                db.register(title.as_deref(), platform.as_deref(), game.as_deref(), &key)?
            };
            print_json(&registered)
        }
        "candidates" => {
            ensure!(args.is_empty(), "no arguments");
            print_json(&db.candidates()?)
        }
        "identities" => {
            ensure!(args.is_empty(), "no arguments");
            print_json(&db.identity_catalog()?)
        }
        "confirm" => {
            check_flags(
                &args,
                &[
                    "--candidate",
                    "--game-id",
                    "--profile-id",
                    "--switch-profile",
                ],
            )?;
            let id = flag(&args, "--candidate").context("--candidate required")?;
            let game = flag(&args, "--game-id");
            let profile = flag(&args, "--profile-id");
            let result = match flag(&args, "--switch-profile").as_deref() {
                None => db.confirm_candidate(&id, game.as_deref(), profile.as_deref())?,
                Some("yes") => {
                    let _recorder = RecorderLock::open(&dir)
                        .context("stop recorder before switching profiles")?;
                    db.switch_candidate_profile(
                        &id,
                        game.as_deref().context("--game-id required")?,
                        profile.as_deref(),
                    )?
                }
                _ => bail!("--switch-profile accepts yes"),
            };
            event(&dir, "candidate_confirm");
            print_json(&result)
        }
        "rename" => {
            check_flags(&args, &["--game-id", "--title"])?;
            db.rename_game(
                &flag(&args, "--game-id").context("--game-id required")?,
                &flag(&args, "--title").context("--title required")?,
            )?;
            print_json(&db.games()?)
        }
        "steam-details-import" => {
            check_flags(&args, &["--file"])?;
            let path = flag(&args, "--file").context("--file required")?;
            let result = playlog_agent::metadata::import(&mut db, Path::new(&path), unix_now()?)?;
            print_json(&result)
        }
        "steam-details" => {
            ensure!(args.is_empty(), "no arguments");
            print_json(&playlog_agent::metadata::catalog(&db)?)
        }
        "profile-add" => {
            check_flags(&args, &["--platform", "--label"])?;
            let provider = flag(&args, "--platform").context("--platform required")?;
            let label = flag(&args, "--label").context("--label required")?;
            print_json(&db.create_profile(&provider, &label)?)
        }
        "legacy-catalog" => {
            ensure!(args.is_empty(), "no arguments");
            print_json(&legacy::catalog(&db)?)
        }
        "capture-add" | "ludusavi-add" => {
            let ludusavi = command == "ludusavi-add";
            check_flags(
                &args,
                if ludusavi {
                    &[
                        "--file",
                        "--exe",
                        "--root",
                        "--title",
                        "--game-id",
                        "--installation-id",
                        "--profile-id",
                    ]
                } else {
                    &[
                        "--kind",
                        "--root",
                        "--game-id",
                        "--installation-id",
                        "--profile-id",
                        "--file",
                    ]
                },
            )?;
            let root = PathBuf::from(flag(&args, "--root").context("--root required")?);
            let game = flag(&args, "--game-id").context("--game-id required")?;
            let profile = flag(&args, "--profile-id");
            let installation = flag(&args, "--installation-id");
            let kind = if ludusavi {
                "save".to_owned()
            } else {
                flag(&args, "--kind").context("--kind required")?
            };
            let selected = if ludusavi {
                let title = flag(&args, "--title").context("--title required")?;
                let preview = ludusavi_input(&args, &root, &title)?;
                ensure!(preview.selected_count > 0, "no eligible files");
                preview.selected
            } else {
                flag(&args, "--file")
                    .map(|x| vec![x.replace('\\', "/")])
                    .unwrap_or_default()
            };
            let _recorder = RecorderLock::open(&dir)
                .context("stop recorder before configuring capture sources")?;
            let source = capture::add_source(
                &db,
                &dir,
                capture::SourceSpec {
                    kind: &kind,
                    game: Some(&game),
                    profile: profile.as_deref(),
                    installation: installation.as_deref(),
                    root: &root,
                    selected,
                },
            )?;
            event(&dir, "capture_source");
            print_json(&source)
        }
        "capture-steam-add" => {
            check_flags(&args, &["--root", "--account"])?;
            let root = steam::resolve_root(flag(&args, "--root").as_deref().map(Path::new))?;
            let account = flag(&args, "--account")
                .context("--account required")?
                .parse::<u32>()?;
            ensure!(account > 0, "invalid account");
            let _recorder = RecorderLock::open(&dir)
                .context("stop recorder before configuring capture sources")?;
            let inventory = steam::scan(&root, Accounts::One(account), false)?;
            ensure!(inventory.accounts.len() == 1, "Steam account not found");
            db.import_steam(&inventory, unix_now()?)?;
            let source = capture::add_steam_source(&db, &dir, &root, account)?;
            event(&dir, "capture_source");
            print_json(&source)
        }
        "capture-list" => {
            check_flags(&args, &[])?;
            print_json(&capture::catalog(&db)?)
        }
        "capture-enable" | "capture-disable" => {
            check_flags(&args, &["--source"])?;
            let id = flag(&args, "--source").context("--source required")?;
            let _recorder = RecorderLock::open(&dir)
                .context("stop recorder before configuring capture sources")?;
            capture::enable(&db, &id, command == "capture-enable")?;
            print_json(&capture::list_sources(&db)?)
        }
        "capture-preview" => {
            check_flags(&args, &["--source"])?;
            let id = flag(&args, "--source").context("--source required")?;
            print_json(&capture::preview(&db, &id)?)
        }
        "capture-scan" => {
            check_flags(&args, &["--source"])?;
            let id = flag(&args, "--source");
            let _recorder = RecorderLock::open(&dir)
                .context("stop recorder before manual scan; running Agent already scans")?;
            let mut collector = capture::Collector::new();
            collector.scan(&mut db, &dir, id.as_deref(), unix_now()?)?;
            thread::sleep(Duration::from_millis(2100));
            let reports = collector.scan(&mut db, &dir, id.as_deref(), unix_now()?)?;
            print_json(&reports)?;
            ensure!(
                !reports.iter().any(|r| r.errors > 0),
                "one or more sources need attention"
            );
            Ok(())
        }
        "thumbnail-export" => {
            check_flags(&args, &["--asset", "--destination"])?;
            capture::thumbnail_export(
                &db,
                &flag(&args, "--asset").context("--asset required")?,
                Path::new(&flag(&args, "--destination").context("--destination required")?),
            )
        }
        "package-preview" | "package-export" | "package-json" => {
            check_flags(
                &args,
                if command != "package-preview" {
                    &[
                        "--achievements-json",
                        "--destination",
                        "--include",
                        "--files",
                        "--games",
                        "--from",
                        "--to",
                        "--since",
                    ]
                } else {
                    &[
                        "--include",
                        "--files",
                        "--games",
                        "--from",
                        "--to",
                        "--since",
                    ]
                },
            )?;
            let selection = selection(&args)?;
            let since = since(&args)?;
            if command == "package-preview" {
                print_json(&exchange::preview(&db, &dir, selection, since)?)
            } else {
                let dest = flag(&args, "--destination").context("--destination required")?;
                let export = if command == "package-json" {
                    exchange::export_json_with
                } else {
                    exchange::export_with
                };
                print_json(&export(
                    &db,
                    &dir,
                    Path::new(&dest),
                    selection,
                    since,
                    flag(&args, "--achievements-json").as_deref().map(Path::new),
                )?)
            }
        }
        "package-ack" => {
            check_flags(&args, &["--file"])?;
            let f = flag(&args, "--file").context("--file required")?;
            print_json(&exchange::acknowledge(&mut db, Path::new(&f), unix_now()?)?)
        }
        "package-receipts" => {
            check_flags(&args, &[])?;
            print_json(&exchange::receipts(&db)?)
        }
        "legacy-events-preview" => {
            check_flags(&args, &["--games", "--from", "--to"])?;
            print_json(&exchange::legacy_events(
                &db,
                &dir,
                selection(&args)?,
                unix_now()?,
            )?)
        }
        "sync-config" => {
            check_flags(
                &args,
                &[
                    "--kind",
                    "--destination",
                    "--interval-sec",
                    "--include",
                    "--files",
                    "--games",
                    "--from",
                    "--to",
                ],
            )?;
            let kind = flag(&args, "--kind").context("--kind required")?;
            let dest = flag(&args, "--destination").context("--destination required")?;
            let interval = flag(&args, "--interval-sec")
                .map(|x| x.parse())
                .transpose()?
                .unwrap_or(300);
            print_json(&syncer::configure(
                &db,
                &dir,
                &kind,
                &dest,
                selection(&args)?,
                interval,
            )?)
        }
        "sync-list" => {
            check_flags(&args, &[])?;
            print_json(&syncer::list(&db)?)
        }
        "sync-enable" | "sync-disable" => {
            check_flags(&args, &["--target"])?;
            let id = flag(&args, "--target").context("--target required")?;
            syncer::enable(&db, &id, command == "sync-enable")?;
            print_json(&syncer::list(&db)?)
        }
        "sync-now" => {
            check_flags(&args, &["--target"])?;
            let id = flag(&args, "--target").context("--target required")?;
            print_json(&syncer::sync_now(&db, &dir, &id, unix_now()?)?)
        }
        "sync-now-all" => {
            check_flags(&args, &[])?;
            let mut reports = Vec::new();
            for t in syncer::list(&db)?.into_iter().filter(|t| t.enabled) {
                match syncer::sync_now(&db, &dir, &t.id, unix_now()?) {
                    Ok(r) => reports.push(serde_json::to_value(r)?),
                    Err(_) => {
                        reports.push(serde_json::json!({"target_id":t.id,"status":"retry_needed"}))
                    }
                }
            }
            print_json(&reports)
        }
        "webdav-credential" => {
            check_flags(&args, &["--target", "--username"])?;
            syncer::set_credential(
                &db,
                &flag(&args, "--target").context("--target required")?,
                &flag(&args, "--username").context("--username required")?,
            )
        }
        "webdav-forget" => {
            check_flags(&args, &["--target"])?;
            syncer::forget_credential(&db, &flag(&args, "--target").context("--target required")?)
        }
        "capture-retention" => {
            check_flags(&args, &["--keep-days"])?;
            let days = flag(&args, "--keep-days")
                .map(|x| x.parse::<u32>())
                .transpose()?;
            print_json(&capture::version_retention(&db, unix_now()?, days)?)
        }
        "restore-preview" | "restore-copy" => {
            let version = flag(&args, "--version").context("--version required")?;
            if command == "restore-preview" {
                check_flags(&args, &["--version"])?;
                print_json(&capture::restore_preview(&db, &dir, &version)?)
            } else {
                check_flags(&args, &["--version", "--destination"])?;
                let dest = flag(&args, "--destination").context("--destination required")?;
                let _recorder = RecorderLock::open(&dir)
                    .context("stop recorder before restoring a verified copy")?;
                print_json(&capture::restore_copy(
                    &db,
                    &dir,
                    &version,
                    Path::new(&dest),
                )?)
            }
        }
        "archive-add" => {
            check_flags(
                &args,
                &[
                    "--game-id",
                    "--kind",
                    "--file",
                    "--installation-id",
                    "--profile-id",
                    "--session-id",
                ],
            )?;
            let game = flag(&args, "--game-id").context("--game-id required")?;
            let kind = flag(&args, "--kind").context("--kind required")?;
            let file = flag(&args, "--file").context("--file required")?;
            let result = archive::add_associated(
                &mut db,
                &dir,
                &game,
                &kind,
                Path::new(&file),
                unix_now()?,
                archive::Association {
                    installation_id: flag(&args, "--installation-id"),
                    profile_id: flag(&args, "--profile-id"),
                    session_id: flag(&args, "--session-id"),
                },
            )?;
            if kind == "screenshot"
                && result.session_id.is_some()
                && capture::thumbnail(&db, &dir, &result).is_err()
            {
                event(&dir, "thumbnail_unavailable");
            }
            event(&dir, "archive_add");
            print_json(&result)
        }
        "archive-list" => {
            ensure!(args.is_empty(), "no arguments");
            print_json(&archive::list(&db)?)
        }
        "archive-doctor" => {
            ensure!(args.is_empty(), "no arguments");
            let report = archive::doctor(&db, &dir)?;
            print_json(&report)?;
            ensure!(report.healthy, "archive verification reported problems");
            Ok(())
        }
        "archive-backup" => {
            check_flags(&args, &["--destination"])?;
            let dest = flag(&args, "--destination").context("--destination required")?;
            let _recorder = RecorderLock::open(&dir)
                .context("stop recorder before copying the data directory")?;
            let result = archive::backup(&db, &dir, Path::new(&dest))?;
            event(&dir, "archive_backup");
            print_json(&result)
        }
        "archive-policy" => {
            check_flags(&args, &["--max-bytes", "--keep-days"])?;
            let max = flag(&args, "--max-bytes")
                .map(|x| x.parse::<u64>())
                .transpose()?;
            let days = flag(&args, "--keep-days")
                .map(|x| x.parse::<u32>())
                .transpose()?;
            let result = archive::retention(&mut db, max, days, unix_now()?)?;
            if max.is_some() || days.is_some() {
                event(&dir, "retention_update");
            }
            print_json(&result)
        }
        "changes" => {
            check_flags(&args, &["--since"])?;
            let since = flag(&args, "--since")
                .map(|x| x.parse::<i64>())
                .transpose()?
                .unwrap_or(0);
            print_json(&archive::changes(&db, since)?)
        }
        "enable" | "disable" => {
            ensure!(args.len() == 1, "requires one game UUID");
            db.set_enabled(&args[0], command == "enable")?;
            print_json(&db.status()?)
        }
        "list" => {
            ensure!(args.is_empty(), "list has no arguments");
            print_json(&db.games()?)
        }
        "status" => {
            ensure!(args.is_empty(), "status has no arguments");
            print_json(&db.status()?)
        }
        "steam-catalog" => {
            ensure!(args.is_empty(), "steam-catalog has no arguments");
            print_json(&db.steam_catalog()?)
        }
        "export-preview" => {
            ensure!(args.is_empty(), "export-preview has no arguments");
            print_json(&db.preview()?)
        }
        "scan" => {
            ensure!(args.is_empty(), "scan has no arguments");
            let rules = db.rules()?;
            let snap = process::snapshot_for(&rules);
            ensure!(snap.complete, "process enumeration unavailable");
            let games = snap
                .processes
                .iter()
                .filter_map(|p| rules.get(&p.executable_key))
                .collect::<std::collections::BTreeSet<_>>();
            print_json(&games)
        }
        _ => unreachable!(),
    }
}

fn main() {
    if let Err(e) = main_impl() {
        // Do not dump context chains that could contain private absolute paths.
        #[cfg(windows)]
        if env::args().len() == 1
            || matches!(env::args().skip(1).collect::<Vec<_>>().as_slice(), [cmd] | [_, _, cmd] if cmd == "tray")
        {
            desktop::startup_error(&e.to_string());
        }
        let _ = writeln!(std::io::stderr(), "Agent: {e}");
        std::process::exit(1);
    }
}
