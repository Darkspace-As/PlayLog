use anyhow::{bail, ensure, Context, Result};
use fs2::FileExt;
use playlog_agent::{
    archive,
    core::{ClockSample, Engine},
    discovery::catalog,
    discovery::steam::{self, Accounts},
    legacy, process,
    storage::Database,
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

const HELP: &str = "PlayLog Agent alpha — local-only observation prototype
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
  archive-list | archive-doctor
  archive-backup --destination NEW_DIRECTORY
  archive-policy [--max-bytes N] [--keep-days N] | changes [--since N]
  enable UUID | disable UUID
  run [--poll-ms 500..10000] | stop
Linux adapter is for tests; Windows is the intended product target.
export-preview writes experimental JSON to stdout, NOT the mobile import format.";

fn default_dir() -> Result<PathBuf> {
    #[cfg(windows)]
    {
        return Ok(PathBuf::from(
            env::var_os("LOCALAPPDATA").context("LOCALAPPDATA unavailable; use --data-dir")?,
        )
        .join("PlayLogAgent"));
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
    args.windows(2).find(|p| p[0] == name).map(|p| p[1].clone())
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
    Ok(ClockSample {
        wall_ms: i64::try_from(wall.as_millis())?,
        monotonic_ms: u64::try_from(start.elapsed().as_millis())?,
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

fn run(dir: &Path, poll_ms: u64) -> Result<()> {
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
    eprintln!("Agent running locally (recovered {recovered} unfinished sessions).");
    let start = Instant::now();
    let mut engine = Engine::new(
        db.device_id().to_owned(),
        (poll_ms * 3).clamp(3_000, 15_000),
    );
    let result = (|| -> Result<()> {
        while !stop.load(Ordering::SeqCst) && !request.exists() {
            let rules = db.rules()?;
            let snap = if rules.is_empty() {
                playlog_agent::core::Snapshot {
                    complete: true,
                    ..Default::default()
                }
            } else {
                process::snapshot()
            };
            let sample = clock(start)?;
            let changes = engine.observe(sample, &snap, &rules);
            db.persist(&changes)?;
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
    // On an I/O error, leave last committed observations for restart recovery.
    // Do not attempt to flush a possibly uncommitted in-memory state.
    if request.exists() {
        let _ = fs::remove_file(&request);
    }
    let _ = fs::remove_file(&state);
    result
}

fn request_stop(dir: &Path) -> Result<()> {
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .open(dir.join("recorder.lock"))
        .context("no recorder lock found")?;
    // If we can take the lock the recorder is not running. Only an actual
    // contention error indicates a live owner; permissions are not evidence.
    match FileExt::try_lock_exclusive(&file) {
        Ok(()) => {
            FileExt::unlock(&file)?;
            bail!("recorder is not running");
        }
        Err(e)
            if e.kind() == std::io::ErrorKind::WouldBlock
                || e.raw_os_error() == fs2::lock_contended_error().raw_os_error() => {}
        Err(e) => return Err(e).context("cannot inspect recorder lock"),
    }
    let raw =
        fs::read_to_string(dir.join("run.state")).context("recorder is starting; retry shortly")?;
    let generation = Uuid::parse_str(raw.trim()).context("recorder is starting; retry shortly")?;
    let path = dir.join(format!("stop-{generation}.request"));
    match OpenOptions::new().write(true).create_new(true).open(path) {
        Ok(_) => eprintln!("Stop requested; records close at the last confirmed observation."),
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {
            eprintln!("Stop already requested.")
        }
        Err(e) => return Err(e.into()),
    }
    Ok(())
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
            eprintln!("Diagnostic log unavailable; committed data is retained.");
        }
    }
}
fn main_impl() -> Result<()> {
    let mut args: Vec<String> = env::args().skip(1).collect();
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
        return request_stop(&dir);
    }
    if command == "run" {
        check_flags(&args, &["--poll-ms"])?;
        let poll = flag(&args, "--poll-ms")
            .map(|s| s.parse::<u64>())
            .transpose()?
            .unwrap_or(2_500);
        fs::create_dir_all(&dir)?;
        return run(&dir, poll);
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
    // Open/create only for supported local commands.
    ensure!(
        [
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
            "changes"
        ]
        .contains(&command.as_str()),
        "unknown command; use --help"
    );
    fs::create_dir_all(&dir)?;
    let mut db = Database::open(&dir.join("agent.db"))?;
    match command.as_str() {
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
            let snap = process::snapshot();
            ensure!(snap.complete, "process enumeration unavailable");
            let rules = db.rules()?;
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
        eprintln!("Agent: {e}");
        std::process::exit(1);
    }
}
