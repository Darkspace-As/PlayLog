//! A7: opt-in immutable package publication; a cursor advances only after the
//! package and ready marker are both verified. Never synchronizes the live DB.
use crate::{
    exchange::{self, PackageReport, Selection},
    storage::Database,
};
use anyhow::{bail, ensure, Context, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use fs2::FileExt;
use rusqlite::{params, OptionalExtension};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File, OpenOptions},
    io::{Read, Write},
    path::{Path, PathBuf},
    time::Duration,
};
use url::Url;
use uuid::Uuid;

pub(crate) const SCHEMA:&str="
CREATE TABLE sync_targets(id TEXT PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN ('folder','webdav')),locator TEXT NOT NULL,
 selection_json TEXT NOT NULL,scope_sha256 TEXT NOT NULL,interval_sec INTEGER NOT NULL CHECK(interval_sec BETWEEN 60 AND 86400),
 enabled INTEGER NOT NULL CHECK(enabled IN (0,1)),cursor INTEGER,last_package TEXT,last_success INTEGER,last_attempt INTEGER,
 failures INTEGER NOT NULL DEFAULT 0,status TEXT NOT NULL, UNIQUE(kind,locator,scope_sha256));
PRAGMA user_version=5;";
#[derive(Debug, Serialize, Clone)]
pub struct Target {
    pub id: String,
    pub kind: String,
    #[serde(skip)]
    locator: String,
    pub selection: Selection,
    pub scope_sha256: String,
    pub interval_sec: i64,
    pub enabled: bool,
    pub cursor: Option<i64>,
    pub last_package: Option<String>,
    pub last_success: Option<i64>,
    pub last_attempt: Option<i64>,
    pub failures: i64,
    pub status: String,
}
#[derive(Debug, Serialize, Deserialize, PartialEq, Eq, Clone)]
#[serde(deny_unknown_fields)]
pub struct Ready {
    pub format: String,
    pub device_id: String,
    pub package_id: String,
    pub filename: String,
    pub sha256: String,
    pub bytes: u64,
    pub scope_sha256: String,
    pub from_cursor: Option<i64>,
    pub through_cursor: i64,
}
#[derive(Serialize, Debug)]
pub struct SyncReport {
    pub target_id: String,
    pub status: String,
    pub published: Option<Ready>,
    pub cursor: Option<i64>,
}
fn read_targets(db: &Database) -> Result<Vec<Target>> {
    let mut q=db.connection().prepare("SELECT id,kind,locator,selection_json,scope_sha256,interval_sec,enabled,cursor,last_package,last_success,last_attempt,failures,status FROM sync_targets ORDER BY id")?;
    let mut out = Vec::new();
    for row in q.query_map([], |r| {
        Ok((
            r.get(0)?,
            r.get(1)?,
            r.get(2)?,
            r.get::<_, String>(3)?,
            r.get(4)?,
            r.get(5)?,
            r.get(6)?,
            r.get(7)?,
            r.get(8)?,
            r.get(9)?,
            r.get(10)?,
            r.get(11)?,
            r.get(12)?,
        ))
    })? {
        let (
            id,
            kind,
            locator,
            s,
            scope_sha256,
            interval_sec,
            enabled,
            cursor,
            last_package,
            last_success,
            last_attempt,
            failures,
            status,
        ) = row?;
        let selection: Selection = serde_json::from_str(&s)?;
        ensure!(
            selection.scope()? == scope_sha256,
            "sync configuration scope mismatch"
        );
        out.push(Target {
            id,
            kind,
            locator,
            selection,
            scope_sha256,
            interval_sec,
            enabled,
            cursor,
            last_package,
            last_success,
            last_attempt,
            failures,
            status,
        })
    }
    Ok(out)
}
pub fn list(db: &Database) -> Result<Vec<Target>> {
    read_targets(db)
}
fn normal_dir(p: &Path) -> Result<PathBuf> {
    let m = fs::symlink_metadata(p)?;
    ensure!(
        m.is_dir() && !m.file_type().is_symlink(),
        "not a normal directory"
    );
    let p = p.canonicalize()?;
    Ok(p)
}
fn folder_root(db: &Database, managed: &Path, path: &Path) -> Result<PathBuf> {
    let path = normal_dir(path)?;
    let m = managed.canonicalize()?;
    ensure!(
        !path.starts_with(&m)
            && !m.starts_with(&path)
            && path.parent().and_then(Path::parent).is_some(),
        "sync folder must be independent of active archive and not a volume root"
    );
    // Do not publish into a capture root (especially an approved save directory).
    let mut q = db
        .connection()
        .prepare("SELECT root FROM capture_sources")?;
    for r in q.query_map([], |r| r.get::<_, String>(0))? {
        let p = PathBuf::from(r?);
        ensure!(
            !path.starts_with(&p) && !p.starts_with(&path),
            "sync destination overlaps capture source"
        )
    }
    Ok(path)
}
fn dav_url(raw: &str) -> Result<Url> {
    let mut url = Url::parse(raw).context("invalid WebDAV HTTPS URL")?;
    ensure!(
        url.scheme() == "https"
            && url.host_str().is_some()
            && url.username().is_empty()
            && url.password().is_none()
            && url.query().is_none()
            && url.fragment().is_none()
            && url.path().len() <= 2048,
        "HTTPS base URL without embedded credentials/query required"
    );
    if !url.path().ends_with('/') {
        let p = format!("{}/", url.path());
        url.set_path(&p);
    }
    Ok(url)
}
pub fn configure(
    db: &Database,
    root: &Path,
    kind: &str,
    locator: &str,
    mut selection: Selection,
    interval: i64,
) -> Result<Target> {
    selection.normalize()?;
    ensure!(
        (60..=86400).contains(&interval),
        "interval must be 60..86400 seconds"
    );
    let locator = match kind {
        "folder" => folder_root(db, root, Path::new(locator))?
            .to_str()
            .context("non-UTF8 folder")?
            .to_owned(),
        "webdav" => dav_url(locator)?.to_string(),
        _ => bail!("unsupported sync target"),
    };
    let scope = selection.scope()?;
    let existing: Option<String> = db
        .connection()
        .query_row(
            "SELECT id FROM sync_targets WHERE kind=?1 AND locator=?2 AND scope_sha256=?3",
            params![kind, locator, scope],
            |r| r.get(0),
        )
        .optional()?;
    let id = if let Some(id) = existing {
        db.connection().execute(
            "UPDATE sync_targets SET interval_sec=?1 WHERE id=?2",
            params![interval, id],
        )?;
        id
    } else {
        ensure!(read_targets(db)?.len() < 32, "sync target limit");
        let id = Uuid::new_v4().to_string();
        db.connection().execute("INSERT INTO sync_targets(id,kind,locator,selection_json,scope_sha256,interval_sec,enabled,status) VALUES(?1,?2,?3,?4,?5,?6,0,'disabled')",params![id,kind,locator,serde_json::to_string(&selection)?,scope,interval])?;
        id
    };
    read_targets(db)?
        .into_iter()
        .find(|t| t.id == id)
        .context("sync target missing")
}
pub fn enable(db: &Database, id: &str, on: bool) -> Result<()> {
    ensure!(
        db.connection().execute(
            "UPDATE sync_targets SET enabled=?1,status=?2,failures=0,last_attempt=NULL WHERE id=?3",
            params![on, if on { "ready" } else { "disabled" }, id]
        )? == 1,
        "sync target not found"
    );
    Ok(())
}
fn target(db: &Database, id: &str) -> Result<Target> {
    read_targets(db)?
        .into_iter()
        .find(|t| t.id == id)
        .context("sync target not found")
}
fn directory(parent: &Path, name: &str) -> Result<PathBuf> {
    ensure!(
        Uuid::parse_str(name).is_ok_and(|x| x.to_string() == name),
        "invalid device ID"
    );
    let d = parent.join(name);
    match fs::create_dir(&d) {
        Ok(()) => {}
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {}
        Err(e) => return Err(e.into()),
    }
    ensure!(normal_dir(&d)? == d, "sync device directory redirected");
    Ok(d)
}
fn sync_lock(root: &Path) -> Result<File> {
    let path = root.join("sync.lock");
    if let Ok(m) = fs::symlink_metadata(&path) {
        ensure!(
            m.is_file() && !m.file_type().is_symlink(),
            "invalid sync lock"
        )
    }
    let lock = OpenOptions::new()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(path)?;
    FileExt::try_lock_exclusive(&lock).context("sync operation already running")?;
    Ok(lock)
}
fn ready(p: &PackageReport, name: String) -> Ready {
    Ready {
        format: "playlog.agent.ready.v1".into(),
        device_id: p.device_id.clone(),
        package_id: p.package_id.clone(),
        filename: name,
        sha256: p.sha256.clone(),
        bytes: p.bytes,
        scope_sha256: p.scope_sha256.clone(),
        from_cursor: p.from_cursor,
        through_cursor: p.through_cursor,
    }
}
fn immutable_bytes(path: &Path, bytes: &[u8]) -> Result<()> {
    if let Ok(m) = fs::symlink_metadata(path) {
        ensure!(
            m.is_file()
                && !m.file_type().is_symlink()
                && m.len() == bytes.len() as u64
                && fs::read(path)? == bytes,
            "existing ready marker conflicts"
        );
        return Ok(());
    }
    let parent = path.parent().context("marker directory missing")?;
    let temp = parent.join(format!(".playlog-ready-{}.partial", Uuid::new_v4()));
    let result = (|| -> Result<()> {
        let mut f = OpenOptions::new()
            .create_new(true)
            .write(true)
            .open(&temp)?;
        f.write_all(bytes)?;
        f.sync_all()?;
        drop(f);
        exchange::publish_new(&temp, path)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(temp);
    }
    result
}
pub fn verify_ready(path: &Path) -> Result<Ready> {
    let m = fs::symlink_metadata(path)?;
    ensure!(
        m.is_file() && !m.file_type().is_symlink() && m.len() <= 64 * 1024,
        "invalid ready marker"
    );
    let mut bytes = Vec::new();
    File::open(path)?
        .take(64 * 1024 + 1)
        .read_to_end(&mut bytes)?;
    ensure!(bytes.len() <= 64 * 1024, "ready marker too large");
    let ready: Ready = serde_json::from_slice(&bytes)?;
    ensure!(
        ready.format == "playlog.agent.ready.v1"
            && Uuid::parse_str(&ready.package_id).is_ok_and(|x| x.to_string() == ready.package_id)
            && Uuid::parse_str(&ready.device_id).is_ok_and(|x| x.to_string() == ready.device_id),
        "invalid ready marker identity"
    );
    let local = format!("{}.zip", ready.package_id);
    let remote = format!("{}-{}.zip", ready.device_id, ready.package_id);
    ensure!(
        ready.filename == local || ready.filename == remote,
        "unsafe pack filename"
    );
    let p = exchange::inspect(
        &path
            .parent()
            .context("ready directory missing")?
            .join(&ready.filename),
    )?;
    ensure!(
        ready == self::ready(&p, ready.filename.clone()),
        "ready marker checksum or metadata mismatch"
    );
    Ok(ready)
}
fn upload_folder(db: &Database, root: &Path, t: &Target) -> Result<Ready> {
    let parent = folder_root(db, root, Path::new(&t.locator))?;
    ensure!(
        parent == Path::new(&t.locator),
        "configured destination redirected"
    );
    let folder = directory(&parent, db.device_id())?;
    let pkg = exchange::export_named(db, root, &folder, t.selection.clone(), t.cursor)?;
    let ready = ready(&pkg, format!("{}.zip", pkg.package_id));
    let marker = folder.join(format!("{}.ready.json", pkg.package_id));
    immutable_bytes(&marker, &serde_json::to_vec(&ready)?)?;
    ensure!(verify_ready(&marker)? == ready, "ready verification failed");
    Ok(ready)
}

/// Remote interface tested via an in-memory implementation. No credentials or
/// endpoint details in errors/status. A remote existing object is reused only
/// after verified equality; creation must be conditional.
trait Remote {
    fn get(&mut self, name: &str, expected_size: u64) -> Result<Option<String>>;
    fn put_new(&mut self, name: &str, source: &mut dyn Read, size: u64) -> Result<()>;
}
fn ensure_remote(
    remote: &mut dyn Remote,
    name: &str,
    source: &mut dyn Read,
    bytes: u64,
    digest: &str,
) -> Result<()> {
    if let Some(existing) = remote.get(name, bytes)? {
        ensure!(existing == digest, "remote immutable file conflicts");
        return Ok(());
    }
    remote.put_new(name, source, bytes)?;
    ensure!(
        remote.get(name, bytes)?.as_deref() == Some(digest),
        "remote verification failed"
    );
    Ok(())
}
struct Credentials {
    username: String,
    password: String,
}
impl Drop for Credentials {
    fn drop(&mut self) {
        use zeroize::Zeroize;
        self.password.zeroize();
    }
}
struct Dav {
    base: Url,
    agent: ureq::Agent,
    authorization: String,
}
impl Drop for Dav {
    fn drop(&mut self) {
        use zeroize::Zeroize;
        self.authorization.zeroize();
    }
}
impl Dav {
    fn new(base: &str, secret: Credentials) -> Result<Self> {
        let base = dav_url(base)?;
        ensure!(
            !secret.username.contains(':')
                && !secret.username.is_empty()
                && !secret.password.is_empty(),
            "invalid WebDAV credential"
        );
        let mut text = format!("{}:{}", secret.username, secret.password);
        let authorization = format!("Basic {}", STANDARD.encode(text.as_bytes()));
        use zeroize::Zeroize;
        text.zeroize();
        let tls = native_tls::TlsConnector::builder()
            .min_protocol_version(Some(native_tls::Protocol::Tlsv12))
            .build()
            .context("TLS initialization failed")?;
        let agent = ureq::AgentBuilder::new()
            .redirects(0)
            .timeout_connect(Duration::from_secs(15))
            .timeout_read(Duration::from_secs(30))
            .timeout_write(Duration::from_secs(30))
            .timeout(Duration::from_secs(180))
            .tls_connector(std::sync::Arc::new(tls))
            .build();
        Ok(Self {
            base,
            agent,
            authorization,
        })
    }
    fn url(&self, name: &str) -> Result<String> {
        ensure!(
            !name.is_empty()
                && name.len() <= 128
                && name
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.'))
                && !name.contains(".."),
            "unsafe remote file name"
        );
        Ok(self.base.join(name)?.to_string())
    }
}
impl Remote for Dav {
    fn get(&mut self, name: &str, expected_size: u64) -> Result<Option<String>> {
        let url = self.url(name)?;
        let result = self
            .agent
            .get(&url)
            .set("Authorization", &self.authorization)
            .set("Accept-Encoding", "identity")
            .call();
        let response = match result {
            Ok(r) if r.status() == 200 => r,
            Err(ureq::Error::Status(404, _)) => return Ok(None),
            _ => bail!("WebDAV GET failed"),
        };
        if let Some(s) = response.header("Content-Length") {
            ensure!(
                s.parse::<u64>().ok() == Some(expected_size),
                "remote content size mismatch"
            )
        }
        let mut r = response.into_reader();
        let mut h = Sha256::new();
        let mut n = 0u64;
        let mut buf = [0u8; 65536];
        loop {
            let count = r.read(&mut buf).context("WebDAV read failed")?;
            if count == 0 {
                break;
            }
            n += count as u64;
            ensure!(n <= expected_size, "remote content exceeds expected size");
            h.update(&buf[..count]);
        }
        ensure!(n == expected_size, "remote content truncated");
        Ok(Some(format!("{:x}", h.finalize())))
    }
    fn put_new(&mut self, name: &str, source: &mut dyn Read, size: u64) -> Result<()> {
        let url = self.url(name)?;
        let result = self
            .agent
            .put(&url)
            .set("Authorization", &self.authorization)
            .set("If-None-Match", "*")
            .set("Content-Length", &size.to_string())
            .set("Content-Type", "application/octet-stream")
            .send(source);
        match result {
            Ok(r) if r.status() == 201 => Ok(()),
            Err(ureq::Error::Status(412, _)) => Ok(()),
            _ => bail!("WebDAV conditional create failed; server must support non-overwriting PUT"),
        }
    }
}
fn upload_dav(db: &Database, root: &Path, t: &Target) -> Result<Ready> {
    let secret = credentials::read(&t.id)?;
    let mut remote = Dav::new(&t.locator, secret)?;
    let (path, pkg) = exchange::export_spool(db, root, t.selection.clone(), t.cursor)?;
    let filename = format!("{}-{}.zip", pkg.device_id, pkg.package_id);
    let marker_name = format!("{}-{}.ready.json", pkg.device_id, pkg.package_id);
    let ready = ready(&pkg, filename.clone());
    ensure_remote(
        &mut remote,
        &filename,
        &mut File::open(&path)?,
        pkg.bytes,
        &pkg.sha256,
    )?;
    let marker = serde_json::to_vec(&ready)?;
    ensure_remote(
        &mut remote,
        &marker_name,
        &mut marker.as_slice(),
        marker.len() as u64,
        &exchange::digest(&marker),
    )?;
    // Only our verified temporary export may be removed, never archived data.
    let _ = fs::remove_file(path);
    Ok(ready)
}
fn do_sync(db: &Database, root: &Path, t: &Target) -> Result<Option<Ready>> {
    let high = exchange::high_cursor(db)?;
    ensure!(
        t.cursor.is_none_or(|c| c <= high),
        "sync cursor ahead of database"
    );
    if t.cursor == Some(high) {
        return Ok(None);
    }
    match t.kind.as_str() {
        "folder" => Ok(Some(upload_folder(db, root, t)?)),
        "webdav" => Ok(Some(upload_dav(db, root, t)?)),
        _ => bail!("unknown sync kind"),
    }
}
pub fn sync_now(db: &Database, root: &Path, id: &str, now: i64) -> Result<SyncReport> {
    ensure!(now >= 0, "invalid time");
    let _lock = sync_lock(root)?;
    let t = target(db, id)?;
    ensure!(t.enabled, "sync target not enabled");
    db.connection().execute(
        "UPDATE sync_targets SET last_attempt=?1,status='publishing' WHERE id=?2",
        params![now, id],
    )?;
    match do_sync(db, root, &t) {
        Ok(ready) => {
            let cursor = ready.as_ref().map(|p| p.through_cursor).or(t.cursor);
            let package = ready
                .as_ref()
                .map(|p| p.package_id.clone())
                .or(t.last_package);
            db.connection().execute("UPDATE sync_targets SET cursor=?1,last_package=?2,last_success=?3,failures=0,status=?4 WHERE id=?5",params![cursor,package,now,if ready.is_some(){"published"}else{"up_to_date"},id])?;
            Ok(SyncReport {
                target_id: id.into(),
                status: if ready.is_some() {
                    "published".into()
                } else {
                    "up_to_date".into()
                },
                published: ready,
                cursor,
            })
        }
        Err(_) => {
            db.connection().execute("UPDATE sync_targets SET failures=MIN(failures+1,10),status='retry_needed' WHERE id=?1",[id])?;
            // Do not leak personal source names, URL, HTTP bodies, credentials.
            bail!("sync failed; original data/cursor retained; check destination, quota, credentials or conflict")
        }
    }
}
pub fn due(db: &Database, now: i64) -> Result<Vec<String>> {
    Ok(read_targets(db)?
        .into_iter()
        .filter(|t| {
            t.enabled
                && t.last_attempt.is_none_or(|a| {
                    now < a
                        || now - a
                            >= t.interval_sec
                                .saturating_mul(1i64 << t.failures.clamp(0, 5))
                                .min(86400)
                })
        })
        .map(|t| t.id)
        .collect())
}
pub fn set_credential(db: &Database, id: &str, user: &str) -> Result<()> {
    let t = target(db, id)?;
    ensure!(t.kind == "webdav", "credential target must be WebDAV");
    ensure!(
        !user.is_empty() && !user.contains([':', '\0']) && user.len() <= 256,
        "invalid username"
    );
    credentials::prompt_write(id, user)
}
pub fn forget_credential(db: &Database, id: &str) -> Result<()> {
    let t = target(db, id)?;
    ensure!(t.kind == "webdav", "credential target must be WebDAV");
    enable(db, id, false)?;
    credentials::forget(id)
}
#[cfg(not(windows))]
mod credentials {
    use super::*;
    pub(super) fn read(_: &str) -> Result<Credentials> {
        bail!("WebDAV credentials require Windows Credential Manager")
    }
    pub(super) fn prompt_write(_: &str, _: &str) -> Result<()> {
        bail!("Windows Credential Manager required")
    }
    pub(super) fn forget(_: &str) -> Result<()> {
        bail!("Windows Credential Manager required")
    }
}
#[cfg(windows)]
mod credentials {
    use super::*;
    use std::ptr::null_mut;
    use windows_sys::Win32::Security::Credentials::{
        CredDeleteW, CredFree, CredReadW, CredWriteW, CREDENTIALW, CRED_PERSIST_LOCAL_MACHINE,
        CRED_TYPE_GENERIC,
    };
    use zeroize::Zeroize;
    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(Some(0)).collect()
    }
    fn name(id: &str) -> Vec<u16> {
        wide(&format!("PlayLogAgent.WebDAV.{id}"))
    }
    pub(super) fn prompt_write(id: &str, user: &str) -> Result<()> {
        let mut password = rpassword::prompt_password("WebDAV app password (not echoed): ")?;
        let result = (|| -> Result<()> {
            ensure!(
                !password.is_empty() && password.len() <= 2048,
                "invalid password"
            );
            let mut name = name(id);
            let mut user = wide(user);
            let mut cred: CREDENTIALW = unsafe { std::mem::zeroed() };
            cred.Type = CRED_TYPE_GENERIC;
            cred.TargetName = name.as_mut_ptr();
            cred.UserName = user.as_mut_ptr();
            cred.Persist = CRED_PERSIST_LOCAL_MACHINE;
            cred.CredentialBlobSize = password.len() as u32;
            cred.CredentialBlob = password.as_mut_ptr();
            ensure!(
                unsafe { CredWriteW(&cred, 0) } != 0,
                "Credential Manager write failed"
            );
            Ok(())
        })();
        password.zeroize();
        result
    }
    pub(super) fn read(id: &str) -> Result<Credentials> {
        let name = name(id);
        let mut ptr: *mut CREDENTIALW = null_mut();
        ensure!(
            unsafe { CredReadW(name.as_ptr(), CRED_TYPE_GENERIC, 0, &mut ptr) } != 0
                && !ptr.is_null(),
            "WebDAV credential is not configured"
        );
        let result = (|| -> Result<Credentials> {
            let c = unsafe { &*ptr };
            ensure!(
                !c.UserName.is_null()
                    && !c.CredentialBlob.is_null()
                    && c.CredentialBlobSize > 0
                    && c.CredentialBlobSize <= 2048,
                "invalid stored credential"
            );
            let len = (0..=256)
                .find(|&i| unsafe { *c.UserName.add(i) } == 0)
                .context("invalid username")?;
            let username =
                String::from_utf16(unsafe { std::slice::from_raw_parts(c.UserName, len) })?;
            let password = String::from_utf8(
                unsafe {
                    std::slice::from_raw_parts(c.CredentialBlob, c.CredentialBlobSize as usize)
                }
                .to_vec(),
            )?;
            Ok(Credentials { username, password })
        })();
        unsafe { CredFree(ptr.cast()) };
        result
    }
    pub(super) fn forget(id: &str) -> Result<()> {
        let n = name(id);
        ensure!(
            unsafe { CredDeleteW(n.as_ptr(), CRED_TYPE_GENERIC, 0) } != 0,
            "Credential Manager deletion failed or already absent"
        );
        Ok(())
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;
    #[derive(Default)]
    struct Fake {
        files: BTreeMap<String, Vec<u8>>,
        fail: bool,
    }
    impl Remote for Fake {
        fn get(&mut self, name: &str, n: u64) -> Result<Option<String>> {
            if let Some(b) = self.files.get(name) {
                ensure!(b.len() as u64 == n, "size mismatch");
                Ok(Some(exchange::digest(b)))
            } else {
                Ok(None)
            }
        }
        fn put_new(&mut self, name: &str, r: &mut dyn Read, _: u64) -> Result<()> {
            ensure!(
                !self.fail && !self.files.contains_key(name),
                "conditional failure"
            );
            let mut b = Vec::new();
            r.read_to_end(&mut b)?;
            self.files.insert(name.into(), b);
            Ok(())
        }
    }
    #[test]
    fn immutable_remote_reuses_exact_and_rejects_conflict() {
        let mut f = Fake::default();
        let b = b"fixture";
        let sha = exchange::digest(b);
        ensure_remote(&mut f, "file.zip", &mut b.as_slice(), b.len() as u64, &sha).unwrap();
        ensure_remote(&mut f, "file.zip", &mut b.as_slice(), b.len() as u64, &sha).unwrap();
        assert!(ensure_remote(
            &mut f,
            "file.zip",
            &mut b"changed".as_slice(),
            7,
            &exchange::digest(b"changed")
        )
        .is_err());
        f.fail = true;
        assert!(ensure_remote(&mut f, "new.zip", &mut b.as_slice(), 7, &sha).is_err());
        assert!(!f.files.contains_key("new.zip"));
    }
    #[test]
    fn dav_rejects_plaintext_and_embedded_secret() {
        assert!(dav_url("http://example.com/dav").is_err());
        assert!(dav_url("https://me:secret@example.com/").is_err());
        assert!(dav_url("https://example.com/dav?token=x").is_err());
        assert_eq!(
            dav_url("https://example.com/dav").unwrap().as_str(),
            "https://example.com/dav/"
        );
    }
}
