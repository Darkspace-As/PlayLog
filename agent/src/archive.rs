//! ID-addressed verified local storage. SQLite is authoritative; source files
//! are never removed. Copy and backup are explicit, not automatic media capture.
use crate::storage::Database;
use anyhow::{ensure, Context, Result};
use fs2::FileExt;
use rusqlite::{params, Connection, DatabaseName, OptionalExtension};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeSet,
    fs::{self, File, OpenOptions},
    io::{Read, Write},
    path::{Path, PathBuf},
};
use uuid::Uuid;
const MAX_OBJECT: u64 = 8 * 1024 * 1024 * 1024;
const MAX_LOG: u64 = 256 * 1024;

fn valid_uuid(s: &str) -> bool {
    Uuid::parse_str(s).is_ok_and(|id| id.to_string() == s)
}
fn valid_hash(s: &str) -> bool {
    s.len() == 64
        && s.bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}
fn create_private_dir(path: &Path) -> Result<()> {
    let dir = fs::DirBuilder::new();
    #[cfg(unix)]
    let dir = {
        let mut dir = dir;
        use std::os::unix::fs::DirBuilderExt;
        dir.mode(0o700);
        dir
    };
    dir.create(path)?;
    Ok(())
}
fn directory(parent: &Path, name: &str) -> Result<PathBuf> {
    ensure!(
        !name.is_empty() && !name.contains(['/', '\\', ':']) && !matches!(name, "." | ".."),
        "invalid managed directory component"
    );
    let path = parent.join(name);
    match fs::symlink_metadata(&path) {
        Ok(m) => ensure!(
            m.is_dir() && !m.file_type().is_symlink(),
            "managed directory is not a normal directory"
        ),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
            if let Err(e) = create_private_dir(&path) {
                if !e
                    .downcast_ref::<std::io::Error>()
                    .is_some_and(|e| e.kind() == std::io::ErrorKind::AlreadyExists)
                {
                    return Err(e);
                }
            }
        }
        Err(e) => return Err(e.into()),
    }
    let canonical = path.canonicalize()?;
    ensure!(
        canonical.parent() == Some(parent),
        "managed directory escapes parent"
    );
    Ok(canonical)
}
fn object_dir(root: &Path, game: &str, create: bool) -> Result<PathBuf> {
    ensure!(valid_uuid(game), "invalid game UUID");
    if create {
        let games = directory(root, "games")?;
        let work = directory(&games, game)?;
        directory(&work, "objects")
    } else {
        let intended = root.join("games").join(game).join("objects");
        let mut p = root.to_owned();
        for part in ["games", game, "objects"] {
            p = p.join(part);
            let m = fs::symlink_metadata(&p)?;
            ensure!(
                m.is_dir() && !m.file_type().is_symlink(),
                "managed path is not a normal directory"
            );
        }
        let canonical = intended.canonicalize()?;
        ensure!(canonical == intended, "object directory redirected");
        Ok(canonical)
    }
}
pub(crate) fn object_path(root: &Path, game: &str, hash: &str, create: bool) -> Result<PathBuf> {
    ensure!(valid_hash(hash), "invalid object hash");
    Ok(object_dir(root, game, create)?.join(hash))
}
fn regular(path: &Path) -> Result<fs::Metadata> {
    let m = fs::symlink_metadata(path)?;
    ensure!(
        m.is_file() && !m.file_type().is_symlink(),
        "source is not a regular file"
    );
    Ok(m)
}
pub(crate) fn hash_file(path: &Path) -> Result<(String, u64)> {
    let before = regular(path)?;
    ensure!(before.len() <= MAX_OBJECT, "file exceeds size limit");
    let mut reader = File::open(path)?;
    let mut hash = Sha256::new();
    let mut total = 0u64;
    let mut buf = [0; 64 * 1024];
    loop {
        let n = reader.read(&mut buf)?;
        if n == 0 {
            break;
        }
        total += n as u64;
        ensure!(total <= MAX_OBJECT, "file exceeds size limit");
        hash.update(&buf[..n]);
    }
    let after = reader.metadata()?;
    ensure!(
        before.len() == after.len()
            && before.modified().ok() == after.modified().ok()
            && total == after.len(),
        "source changed during read"
    );
    Ok((format!("{:x}", hash.finalize()), total))
}
pub(crate) fn verify(path: &Path, expected: &str, size: u64) -> Result<()> {
    let (hash, len) = hash_file(path)?;
    ensure!(
        hash == expected && len == size,
        "object checksum or size mismatch"
    );
    Ok(())
}
fn lock(root: &Path) -> Result<File> {
    let path = root.join("archive.lock");
    if fs::symlink_metadata(&path).is_ok() {
        regular(&path)?;
    }
    let file = OpenOptions::new()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(path)?;
    FileExt::try_lock_exclusive(&file).context("another archive operation is running")?;
    Ok(file)
}
pub(crate) fn check_space(dir: &Path, bytes: u64) -> Result<()> {
    ensure!(
        fs2::available_space(dir)? >= bytes.saturating_add(1024 * 1024),
        "insufficient free space for verified copy"
    );
    Ok(())
}
fn sql_check(conn: &Connection) -> Result<()> {
    let quick: String = conn.pragma_query_value(None, "integrity_check", |r| r.get(0))?;
    ensure!(
        quick == "ok",
        "SQLite integrity check failed; original preserved"
    );
    let bad: i64 = conn.query_row("SELECT COUNT(*) FROM pragma_foreign_key_check", [], |r| {
        r.get(0)
    })?;
    ensure!(
        bad == 0,
        "SQLite foreign key check failed; original preserved"
    );
    Ok(())
}
fn backup_db(conn: &Connection, destination: &Path) -> Result<()> {
    // Reserve a never-before-used file, then use SQLite's snapshot API.
    let file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(destination)?;
    drop(file);
    let result = (|| -> Result<()> {
        conn.backup(DatabaseName::Main, destination, None)?;
        let copy = Connection::open(destination)?;
        copy.pragma_update(None, "journal_mode", "DELETE")?;
        sql_check(&copy)?;
        drop(copy);
        // FlushFileBuffers requires a writable handle on Windows. Reopen
        // the verified SQLite copy without creating or truncating anything.
        OpenOptions::new()
            .write(true)
            .open(destination)?
            .sync_all()?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(destination);
    }
    result
}
pub(crate) fn migration_backup(conn: &Connection, path: &Path, version: i64) -> Result<()> {
    sql_check(conn)?;
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."))
        .canonicalize()?;
    let dir = directory(&parent, "backups")?;
    let bytes = fs::metadata(path)?.len();
    check_space(&dir, bytes.saturating_mul(2))?;
    backup_db(
        conn,
        &dir.join(format!("schema-v{version}-{}.db", Uuid::new_v4())),
    )
}
#[derive(Debug, Serialize)]
pub struct Asset {
    pub id: String,
    pub game_id: String,
    pub kind: String,
    pub sha256: String,
    pub bytes: u64,
    pub created_at_unix: i64,
    pub file_ext: String,
    pub installation_id: Option<String>,
    pub profile_id: Option<String>,
    pub session_id: Option<String>,
}
fn is_media(kind: &str) -> bool {
    matches!(kind, "screenshot" | "recording" | "artwork")
}
fn valid_kind(kind: &str) -> bool {
    is_media(kind) || matches!(kind, "save" | "config")
}
pub(crate) fn allowed_source(path: &Path, kind: &str) -> Result<()> {
    let name = path
        .file_name()
        .and_then(|n| n.to_str())
        .context("invalid file name")?
        .to_ascii_lowercase();
    ensure!(
        !name.starts_with(".env")
            && ![
                "loginusers.vdf",
                "config.vdf",
                "cookies",
                "login data",
                "credentials.json",
                "tokens.json",
                "agent.db"
            ]
            .contains(&name.as_str()),
        "credential or database source refused"
    );
    let ext = path
        .extension()
        .and_then(|x| x.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    let okay = match kind {
        "screenshot" | "artwork" => matches!(ext.as_str(), "png" | "jpg" | "jpeg" | "webp" | "bmp"),
        "recording" => matches!(ext.as_str(), "mp4" | "mkv" | "webm" | "mov"),
        "save" | "config" => !matches!(
            ext.as_str(),
            "exe" | "dll" | "msi" | "bat" | "cmd" | "ps1" | "url" | "lnk"
        ),
        _ => false,
    };
    ensure!(okay, "file extension not allowed for archive category");
    Ok(())
}
#[derive(Debug, Default, Clone)]
pub struct Association {
    pub installation_id: Option<String>,
    pub profile_id: Option<String>,
    pub session_id: Option<String>,
}
pub fn add(
    db: &mut Database,
    root: &Path,
    game: &str,
    kind: &str,
    source: &Path,
    now: i64,
) -> Result<Asset> {
    add_associated(db, root, game, kind, source, now, Association::default())
}
pub fn add_associated(
    db: &mut Database,
    root: &Path,
    game: &str,
    kind: &str,
    source: &Path,
    now: i64,
    mut association: Association,
) -> Result<Asset> {
    ensure!(
        valid_uuid(game) && valid_kind(kind) && now >= 0,
        "invalid archive target"
    );
    let root = root.canonicalize()?;
    let _lock = lock(&root)?;
    let exists: i64 =
        db.connection()
            .query_row("SELECT COUNT(*) FROM games WHERE id=?1", [game], |r| {
                r.get(0)
            })?;
    ensure!(
        exists == 1,
        "unknown game; confirm or register it before archiving"
    );
    // Resolve a supplied session to its exact installation and reject cross-game links.
    if let Some(session) = association.session_id.as_deref() {
        let (session_game, install): (String, String) = db
            .connection()
            .query_row(
                "SELECT game_id,installation_id FROM sessions WHERE id=?1",
                [session],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .context("session not found")?;
        ensure!(
            session_game == game
                && association
                    .installation_id
                    .as_deref()
                    .is_none_or(|x| x == install),
            "session is for a different game or installation"
        );
        association.installation_id = Some(install);
    }
    if let Some(installation) = association.installation_id.as_deref() {
        let (actual,profile):(String,Option<String>)=db.connection().query_row("SELECT i.game_id,NULLIF(d.profile_scope,'') FROM installations i LEFT JOIN install_details d ON i.id=d.installation_id WHERE i.id=?1",[installation],|r|Ok((r.get(0)?,r.get(1)?))).context("installation not found")?;
        ensure!(actual == game, "installation is for another game");
        if let Some(profile) = profile {
            ensure!(
                association
                    .profile_id
                    .as_deref()
                    .is_none_or(|x| x == profile),
                "profile conflicts with installation"
            );
            association.profile_id = Some(profile);
        }
    }
    if let Some(id) = association.profile_id.as_deref() {
        let exists: i64 =
            db.connection()
                .query_row("SELECT COUNT(*) FROM profiles WHERE id=?1", [id], |r| {
                    r.get(0)
                })?;
        ensure!(exists == 1, "profile not found");
    }
    let association_key = format!(
        "{}|{}|{}",
        association.installation_id.as_deref().unwrap_or(""),
        association.profile_id.as_deref().unwrap_or(""),
        association.session_id.as_deref().unwrap_or("")
    );
    allowed_source(source, kind)?;
    let ext = source
        .extension()
        .and_then(|s| s.to_str())
        .filter(|s| s.len() <= 16 && s.bytes().all(|b| b.is_ascii_alphanumeric()))
        .unwrap_or("")
        .to_ascii_lowercase();
    let meta = regular(source)?;
    let source = source.canonicalize()?;
    ensure!(
        !source.starts_with(&root),
        "cannot reimport Agent managed data as source"
    );
    ensure!(
        meta.len() > 0 && meta.len() <= MAX_OBJECT,
        "invalid archive source size"
    );
    let (hash, size) = hash_file(&source)?;
    let dest = object_path(&root, game, &hash, true)?;
    let existing: Option<u64> = db
        .connection()
        .query_row(
            "SELECT bytes FROM objects WHERE game_id=?1 AND sha256=?2",
            params![game, hash],
            |r| r.get(0),
        )
        .optional()?;
    if let Some(old) = existing {
        ensure!(old == size, "stored object size mismatch");
    }
    if existing.is_none() {
        let total: u64 =
            db.connection()
                .query_row("SELECT COALESCE(SUM(bytes),0) FROM objects", [], |r| {
                    r.get(0)
                })?;
        let quota: Option<u64> = db.connection().query_row(
            "SELECT max_bytes FROM retention_policy WHERE id=1",
            [],
            |r| r.get(0),
        )?;
        ensure!(
            quota.is_none_or(|q| total.saturating_add(size) <= q),
            "archive quota exceeded; no files deleted"
        );
    }
    if fs::symlink_metadata(&dest).is_ok() {
        verify(&dest, &hash, size)?;
    } else {
        let parent = dest.parent().context("invalid destination")?;
        check_space(parent, size)?;
        let tmp = parent.join(format!(".partial-{}", Uuid::new_v4()));
        let result = (|| -> Result<()> {
            let mut input = File::open(&source)?;
            let mut output = OpenOptions::new().create_new(true).write(true).open(&tmp)?;
            let copied = std::io::copy(&mut Read::by_ref(&mut input).take(size + 1), &mut output)?;
            ensure!(copied == size, "source changed during copy");
            output.sync_all()?;
            drop(output);
            verify(&tmp, &hash, size)?;
            ensure!(
                fs::symlink_metadata(&dest).is_err(),
                "object appeared during copy"
            );
            fs::rename(&tmp, &dest)?;
            #[cfg(unix)]
            File::open(parent)?.sync_all()?;
            verify(&dest, &hash, size)
        })();
        if result.is_err() {
            let _ = fs::remove_file(tmp);
        }
        result?;
    }
    let tx = db
        .connection_mut()
        .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
    tx.execute(
        "INSERT OR IGNORE INTO objects VALUES(?1,?2,?3,?4)",
        params![game, hash, size, now],
    )?;
    let table = if is_media(kind) {
        "media"
    } else {
        "save_snapshots"
    };
    let q=format!("SELECT id,created_at,file_ext FROM {table} WHERE game_id=?1 AND sha256=?2 AND kind=?3 AND association_key=?4 ORDER BY created_at,id LIMIT 1");
    let prior: Option<(String, i64, String)> = tx
        .query_row(&q, params![game, hash, kind, association_key], |r| {
            Ok((r.get(0)?, r.get(1)?, r.get(2)?))
        })
        .optional()?;
    let (id, created, file_ext) = if let Some(prior) = prior {
        prior
    } else {
        let id = Uuid::new_v4().to_string();
        let q = format!("INSERT INTO {table} VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10)");
        tx.execute(
            &q,
            params![
                id,
                game,
                hash,
                kind,
                now,
                association.installation_id,
                association.profile_id,
                association.session_id,
                association_key,
                ext
            ],
        )?;
        (id, now, ext)
    };
    tx.commit()?;
    Ok(Asset {
        id,
        game_id: game.into(),
        kind: kind.into(),
        sha256: hash,
        bytes: size,
        created_at_unix: created,
        file_ext,
        installation_id: association.installation_id,
        profile_id: association.profile_id,
        session_id: association.session_id,
    })
}
pub fn list(db: &Database) -> Result<Vec<Asset>> {
    let mut q=db.connection().prepare("SELECT a.id,a.game_id,a.kind,a.sha256,o.bytes,a.created_at,a.installation_id,a.profile_id,a.session_id,a.file_ext FROM (SELECT * FROM media UNION ALL SELECT * FROM save_snapshots) a JOIN objects o ON o.game_id=a.game_id AND o.sha256=a.sha256 ORDER BY a.created_at,a.id")?;
    let out = q
        .query_map([], |r| {
            Ok(Asset {
                id: r.get(0)?,
                game_id: r.get(1)?,
                kind: r.get(2)?,
                sha256: r.get(3)?,
                bytes: r.get(4)?,
                created_at_unix: r.get(5)?,
                installation_id: r.get(6)?,
                profile_id: r.get(7)?,
                session_id: r.get(8)?,
                file_ext: r.get(9)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(out)
}
#[derive(Debug, Serialize)]
pub struct Problem {
    pub game_id: String,
    pub sha256: String,
    pub reason: &'static str,
}
#[derive(Debug, Serialize)]
pub struct Doctor {
    pub database_ok: bool,
    pub objects_checked: usize,
    pub problems: Vec<Problem>,
    pub unindexed_files: usize,
    pub healthy: bool,
}
fn objects(conn: &Connection) -> Result<Vec<(String, String, u64)>> {
    let mut q = conn.prepare("SELECT game_id,sha256,bytes FROM objects ORDER BY game_id,sha256")?;
    let out = q
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(out)
}
fn doctor_conn(conn: &Connection, root: &Path) -> Result<Doctor> {
    sql_check(conn)?;
    let objects = objects(conn)?;
    let mut problems = Vec::new();
    let version: i64 = conn.pragma_query_value(None, "user_version", |r| r.get(0))?;
    if version >= 4 {
        // Foreign keys alone cannot enforce matching game/profile/aggregate count.
        let mut q=conn.prepare("SELECT v.game_id,v.id FROM capture_versions v LEFT JOIN capture_version_files f ON f.version_id=v.id LEFT JOIN save_snapshots a ON a.id=f.asset_id LEFT JOIN objects o ON o.game_id=a.game_id AND o.sha256=a.sha256 GROUP BY v.id HAVING COUNT(f.asset_id)!=v.file_count OR COALESCE(SUM(o.bytes),0)!=v.total_bytes OR v.file_count<=0 OR SUM(CASE WHEN a.game_id!=v.game_id OR a.profile_id IS NOT v.profile_id OR a.installation_id IS NOT v.installation_id THEN 1 ELSE 0 END)>0")?;
        let invalid = q
            .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        for (game, _id) in invalid {
            problems.push(Problem {
                game_id: game,
                sha256: String::new(),
                reason: "inconsistent_save_version",
            });
        }
        let mut q=conn.prepare("SELECT e.game_id FROM capture_entries e JOIN media m ON m.id=e.asset_id WHERE e.game_id!=m.game_id")?;
        for game in q.query_map([], |r| r.get::<_, String>(0))? {
            problems.push(Problem {
                game_id: game?,
                sha256: String::new(),
                reason: "inconsistent_media_association",
            });
        }
    }
    let mut known = BTreeSet::new();
    for (game, hash, size) in &objects {
        known.insert((game.clone(), hash.clone()));
        let outcome = object_path(root, game, hash, false).and_then(|p| verify(&p, hash, *size));
        if outcome.is_err() {
            problems.push(Problem {
                game_id: game.clone(),
                sha256: hash.clone(),
                reason: "missing_unreadable_or_checksum_mismatch",
            });
        }
    }
    let mut unindexed = 0;
    let games = root.join("games");
    if games.exists() {
        let m = fs::symlink_metadata(&games)?;
        ensure!(
            m.is_dir() && !m.file_type().is_symlink() && games.canonicalize()? == games,
            "games directory redirected"
        );
        for entry in fs::read_dir(games)? {
            let entry = entry?;
            let Some(game) = entry.file_name().to_str().map(str::to_owned) else {
                continue;
            };
            if !valid_uuid(&game) {
                continue;
            }
            if let Ok(dir) = object_dir(root, &game, false) {
                for item in fs::read_dir(dir)? {
                    let item = item?;
                    let n = item.file_name().to_string_lossy().into_owned();
                    if !known.contains(&(game.clone(), n)) {
                        unindexed += 1;
                    }
                }
            }
        }
    }
    Ok(Doctor {
        database_ok: true,
        objects_checked: objects.len(),
        healthy: problems.is_empty() && unindexed == 0,
        problems,
        unindexed_files: unindexed,
    })
}
pub fn doctor(db: &Database, root: &Path) -> Result<Doctor> {
    let root = root.canonicalize()?;
    let _lock = lock(&root)?;
    doctor_conn(db.connection(), &root)
}
#[derive(Debug, Serialize)]
pub struct CopyReport {
    pub objects_copied: usize,
    pub bytes_copied: u64,
    pub verified: bool,
    pub original_retained: bool,
}
pub fn backup(db: &Database, root: &Path, destination: &Path) -> Result<CopyReport> {
    let root = root.canonicalize()?;
    let _lock = lock(&root)?;
    ensure!(
        !destination.exists() && fs::symlink_metadata(destination).is_err(),
        "destination must not exist"
    );
    let parent = destination
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."))
        .canonicalize()?;
    let target = parent.join(
        destination
            .file_name()
            .context("invalid backup destination")?,
    );
    ensure!(
        !target.starts_with(&root),
        "choose a destination outside active data directory"
    );
    sql_check(db.connection())?;
    let stage = parent.join(format!(".playlog-copy-{}", Uuid::new_v4()));
    create_private_dir(&stage)?;
    let result = (|| -> Result<CopyReport> {
        let total: u64 =
            db.connection()
                .query_row("SELECT COALESCE(SUM(bytes),0) FROM objects", [], |r| {
                    r.get(0)
                })?;
        check_space(
            &parent,
            total.saturating_add(fs::metadata(root.join("agent.db"))?.len().saturating_mul(2)),
        )?;
        backup_db(db.connection(), &stage.join("agent.db"))?;
        let snap = Connection::open(stage.join("agent.db"))?;
        let schema: i64 = snap.pragma_query_value(None, "user_version", |r| r.get(0))?;
        if schema >= 5 {
            // A verified local copy is not permission to automatically
            // publish from a duplicate device. Preserve targets/cursors but
            // require explicit re-enabling from the copy.
            snap.execute(
                "UPDATE sync_targets SET enabled=0,status='disabled',last_attempt=NULL",
                [],
            )?;
        }
        let objects = objects(&snap)?;
        let mut bytes = 0u64;
        for (game, hash, size) in &objects {
            let src = object_path(&root, game, hash, false)?;
            verify(&src, hash, *size)?;
            let target = object_path(&stage, game, hash, true)?;
            let mut input = File::open(src)?;
            let mut output = OpenOptions::new()
                .create_new(true)
                .write(true)
                .open(&target)?;
            ensure!(
                std::io::copy(&mut Read::by_ref(&mut input).take(size + 1), &mut output)? == *size,
                "object changed during backup"
            );
            output.sync_all()?;
            drop(output);
            verify(&target, hash, *size)?;
            bytes = bytes.saturating_add(*size);
        }
        let report = doctor_conn(&snap, &stage)?;
        ensure!(report.healthy, "backup verification failed");
        drop(snap);
        ensure!(
            fs::symlink_metadata(&target).is_err(),
            "destination appeared during backup"
        );
        fs::rename(&stage, &target)?;
        Ok(CopyReport {
            objects_copied: objects.len(),
            bytes_copied: bytes,
            verified: true,
            original_retained: true,
        })
    })();
    if result.is_err() {
        let _ = fs::remove_dir_all(&stage);
    }
    result
}
#[derive(Debug, Serialize)]
pub struct Policy {
    pub max_bytes: Option<u64>,
    pub keep_days: Option<u32>,
    pub used_bytes: u64,
    pub over_quota: bool,
    pub older_objects: usize,
    pub automatic_deletion: bool,
}
pub fn retention(
    db: &mut Database,
    max: Option<u64>,
    days: Option<u32>,
    now: i64,
) -> Result<Policy> {
    if max.is_some() || days.is_some() {
        ensure!(
            max.is_none_or(|v| v > 0 && v <= i64::MAX as u64)
                && days.is_none_or(|v| v > 0 && v <= 36_500),
            "invalid retention settings"
        );
        db.connection_mut().execute("UPDATE retention_policy SET max_bytes=COALESCE(?1,max_bytes),keep_days=COALESCE(?2,keep_days) WHERE id=1",params![max,days])?;
    }
    let (limit, age): (Option<u64>, Option<u32>) = db.connection().query_row(
        "SELECT max_bytes,keep_days FROM retention_policy WHERE id=1",
        [],
        |r| Ok((r.get(0)?, r.get(1)?)),
    )?;
    let used: u64 =
        db.connection()
            .query_row("SELECT COALESCE(SUM(bytes),0) FROM objects", [], |r| {
                r.get(0)
            })?;
    let older = if let Some(days) = age {
        let cutoff = now.saturating_sub(i64::from(days) * 86400);
        db.connection().query_row(
            "SELECT COUNT(*) FROM objects WHERE created_at<?1",
            [cutoff],
            |r| r.get(0),
        )?
    } else {
        0
    };
    Ok(Policy {
        max_bytes: limit,
        keep_days: age,
        used_bytes: used,
        over_quota: limit.is_some_and(|l| used > l),
        older_objects: older,
        automatic_deletion: false,
    })
}
#[derive(Debug, Serialize)]
pub struct Change {
    pub sequence: i64,
    pub entity: String,
    pub id: String,
    pub operation: String,
    pub changed_at_unix: i64,
}
pub fn changes(db: &Database, since: i64) -> Result<Vec<Change>> {
    ensure!(since >= 0, "invalid change cursor");
    let mut q=db.connection().prepare("SELECT seq,entity,entity_id,operation,changed_at FROM change_log WHERE seq>?1 ORDER BY seq LIMIT 1000")?;
    let out = q
        .query_map([since], |r| {
            Ok(Change {
                sequence: r.get(0)?,
                entity: r.get(1)?,
                id: r.get(2)?,
                operation: r.get(3)?,
                changed_at_unix: r.get(4)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(out)
}
/// Registry for future validated transfer ingestion, not a mobile import API.
/// Same package id + digest is idempotent; conflicting receipts fail closed.
pub fn record_receipt(
    db: &mut Database,
    id: &str,
    digest: &str,
    source: &str,
    now: i64,
) -> Result<bool> {
    ensure!(
        valid_uuid(id)
            && valid_hash(digest)
            && matches!(source, "validated_package" | "local_backup")
            && now >= 0,
        "invalid transfer receipt"
    );
    let tx = db
        .connection_mut()
        .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
    let prior: Option<(String, String)> = tx
        .query_row(
            "SELECT sha256,source FROM transfer_receipts WHERE package_id=?1",
            [id],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()?;
    if let Some(prior) = prior {
        ensure!(
            prior == (digest.to_owned(), source.to_owned()),
            "conflicting transfer receipt"
        );
        return Ok(false);
    }
    tx.execute(
        "INSERT INTO transfer_receipts VALUES(?1,?2,?3,?4)",
        params![id, digest, now, source],
    )?;
    tx.execute("INSERT INTO change_log(entity,entity_id,operation) VALUES('transfer_receipt',?1,'created')",[id])?;
    tx.commit()?;
    Ok(true)
}
/// Small sanitized operational log. Does not contain paths, game titles or
/// account identifiers. Rotate only this expendable diagnostic log.
pub fn log_event(root: &Path, event: &str, now: i64) -> Result<()> {
    ensure!(
        matches!(
            event,
            "recorder_started"
                | "recorder_recovered"
                | "recorder_stopped"
                | "recorder_error"
                | "process_warning"
                | "candidate_import"
                | "candidate_confirm"
                | "legacy_import"
                | "steam_import"
                | "archive_add"
                | "archive_backup"
                | "retention_update"
                | "capture_source"
                | "capture_warning"
                | "capture_collected"
        ),
        "unknown log event"
    );
    let root = root.canonicalize()?;
    let dir = directory(&root, "logs")?;
    let lock_path = dir.join("events.lock");
    if fs::symlink_metadata(&lock_path).is_ok() {
        regular(&lock_path)?;
    }
    let log_lock = OpenOptions::new()
        .create(true)
        .read(true)
        .write(true)
        .truncate(false)
        .open(lock_path)?;
    FileExt::try_lock_exclusive(&log_lock).context("log busy")?;
    for name in ["events.log", "events.1.log", "events.2.log"] {
        let p = dir.join(name);
        if fs::symlink_metadata(&p).is_ok() {
            regular(&p)?;
        }
    }
    let log = dir.join("events.log");
    if fs::metadata(&log).is_ok_and(|m| m.len() >= MAX_LOG) {
        let oldest = dir.join("events.2.log");
        if oldest.exists() {
            fs::remove_file(&oldest)?;
        }
        let older = dir.join("events.1.log");
        if older.exists() {
            fs::rename(&older, &oldest)?;
        }
        fs::rename(&log, &older)?;
    }
    let mut f = OpenOptions::new().append(true).create(true).open(log)?;
    writeln!(f, "{now} {event}")?;
    Ok(())
}
