use anyhow::{ensure, Context, Result};
use rusqlite::{params, Connection, OpenFlags, OptionalExtension, Transaction};
use serde::Serialize;
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{collections::BTreeMap, fs::File, io::Read, path::Path};
const MAX_BYTES: u64 = 32 * 1024 * 1024;
const MAX_ROWS: usize = 50_000;
#[derive(Clone, Debug, Serialize, PartialEq)]
pub struct Record {
    pub id: String,
    pub kind: String,
    pub title: String,
    pub platform: String,
    pub product_id: Option<String>,
    pub start_unix: Option<i64>,
    pub end_unix: Option<i64>,
    pub cumulative_minutes: Option<i64>,
    pub revision: i64,
    #[serde(skip_serializing)]
    scope: Option<String>,
}
#[derive(Debug, Serialize)]
pub struct Preview {
    pub source: &'static str,
    pub records: Vec<Record>,
    pub skipped: usize,
    pub conflicts: usize,
}
fn label(v: &Value, key: &str, max: usize) -> Option<String> {
    v.get(key)?
        .as_str()
        .filter(|x| !x.trim().is_empty() && x.len() <= max && !x.chars().any(char::is_control))
        .map(str::to_owned)
}
fn parse(v: &Value) -> Option<Record> {
    if v.get("deleted") == Some(&Value::Bool(true)) {
        return None;
    }
    let id = label(v, "id", 80)?;
    if !id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-') {
        return None;
    }
    let title = label(v, "title", 512)?;
    let platform = label(v, "platform", 64)?;
    let product_id = label(v, "appId", 256);
    let revision = v.get("rev")?.as_i64().filter(|x| *x >= 0)?;
    let start = v.get("start")?.as_i64()?;
    let end = v.get("end")?.as_i64()?;
    let kind = v.get("kind").and_then(Value::as_str);
    let (kind, start_unix, end_unix, minutes) = if kind == Some("library") {
        if start != 0 || end != 0 {
            return None;
        }
        let minutes = v
            .get("minutes")
            .and_then(Value::as_i64)
            .filter(|x| (0..=100_000_000).contains(x));
        ("library", None, None, minutes)
    } else if kind.is_none() || kind == Some("session") {
        if start <= 0 || end < start || end > 253_402_300_799 {
            return None;
        }
        ("session", Some(start), Some(end), None)
    } else {
        return None;
    };
    // Only a private hash of the old alias, never the original account/device
    // name or note/cover/secret fields. Exported profiles are random UUIDs.
    let scope =
        label(v, "account", 2000).map(|s| format!("legacy:{:x}", Sha256::digest(s.as_bytes())));
    Some(Record {
        id,
        kind: kind.to_owned(),
        title,
        platform,
        product_id,
        start_unix,
        end_unix,
        cumulative_minutes: minutes,
        revision,
        scope,
    })
}
fn read_json(path: &Path) -> Result<Vec<Value>> {
    let meta = std::fs::metadata(path)?;
    ensure!(
        meta.is_file() && meta.len() <= MAX_BYTES,
        "invalid legacy JSON size/type"
    );
    let mut data = Vec::new();
    File::open(path)?
        .take(MAX_BYTES + 1)
        .read_to_end(&mut data)?;
    ensure!(data.len() as u64 <= MAX_BYTES, "legacy JSON exceeds limit");
    Ok(serde_json::from_slice(
        data.strip_prefix(&[0xef, 0xbb, 0xbf]).unwrap_or(&data),
    )?)
}
pub fn preview(path: &Path) -> Result<Preview> {
    let ext = path.extension().and_then(|x| x.to_str()).unwrap_or("");
    let (source, values, malformed) = if ext.eq_ignore_ascii_case("json") {
        ("legacy_json", read_json(path)?, 0usize)
    } else if ["db", "sqlite", "sqlite3"]
        .iter()
        .any(|x| ext.eq_ignore_ascii_case(x))
    {
        ensure!(path.is_file(), "legacy database unavailable");
        let db = Connection::open_with_flags(
            path,
            OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )?;
        db.pragma_update(None, "query_only", true)?;
        db.pragma_update(None, "trusted_schema", false)?;
        let is_table: i64 = db.query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='queue'",
            [],
            |r| r.get(0),
        )?;
        ensure!(is_table == 1, "not a recognized legacy tracker queue");
        let mut q = db.prepare("SELECT id,body FROM queue ORDER BY id LIMIT 50001")?;
        let mut rows = q.query([])?;
        let mut values = Vec::new();
        let mut malformed = 0;
        let mut total = 0usize;
        let mut count = 0;
        while let Some(row) = rows.next()? {
            count += 1;
            ensure!(count <= MAX_ROWS, "legacy row limit exceeded");
            let id: String = row.get(0)?;
            let raw: String = row.get(1)?;
            total = total
                .checked_add(raw.len())
                .context("legacy size overflow")?;
            ensure!(
                total as u64 <= MAX_BYTES,
                "legacy queue exceeds preview limit"
            );
            match serde_json::from_str::<Value>(&raw) {
                Ok(v) if v.get("id").and_then(Value::as_str) == Some(&id) => values.push(v),
                _ => malformed += 1,
            }
        }
        ("legacy_queue", values, malformed)
    } else {
        anyhow::bail!("select old tracker .db/.sqlite or local-library.json")
    };
    ensure!(values.len() <= MAX_ROWS, "legacy row limit exceeded");
    let mut groups: BTreeMap<String, Option<Record>> = BTreeMap::new();
    let mut skipped = malformed;
    let mut conflicts = 0;
    for v in values {
        let Some(row) = parse(&v) else {
            skipped += 1;
            continue;
        };
        match groups.entry(row.id.clone()) {
            std::collections::btree_map::Entry::Vacant(e) => {
                e.insert(Some(row));
            }
            std::collections::btree_map::Entry::Occupied(mut e) => {
                if e.get().as_ref() != Some(&row) {
                    if e.get().is_some() {
                        conflicts += 1;
                    }
                    e.insert(None);
                }
            }
        }
    }
    Ok(Preview {
        source,
        records: groups.into_values().flatten().collect(),
        skipped,
        conflicts,
    })
}
#[derive(Debug, Serialize)]
pub struct ImportResult {
    pub imported: usize,
    pub duplicates: usize,
    pub skipped: usize,
    pub conflicts: usize,
}
type LegacyFields = (
    String,
    String,
    String,
    Option<String>,
    Option<String>,
    Option<i64>,
    Option<i64>,
    Option<i64>,
    i64,
);
pub(crate) fn import(tx: &Transaction<'_>, preview: &Preview, now: i64) -> Result<ImportResult> {
    let mut result = ImportResult {
        imported: 0,
        duplicates: 0,
        skipped: preview.skipped,
        conflicts: preview.conflicts,
    };
    for r in &preview.records {
        let profile = r
            .scope
            .as_deref()
            .map(|scope| crate::identity::profile(tx, &r.platform, "Legacy profile", scope))
            .transpose()?;
        let old:Option<LegacyFields>=tx.query_row("SELECT kind,title,platform,product_id,profile_id,start_unix,end_unix,cumulative_minutes,revision FROM legacy_records WHERE id=?1",[&r.id],|q|Ok((q.get(0)?,q.get(1)?,q.get(2)?,q.get(3)?,q.get(4)?,q.get(5)?,q.get(6)?,q.get(7)?,q.get(8)?))).optional()?;
        if let Some(old) = old {
            let next = (
                r.kind.clone(),
                r.title.clone(),
                r.platform.clone(),
                r.product_id.clone(),
                profile.clone(),
                r.start_unix,
                r.end_unix,
                r.cumulative_minutes,
                r.revision,
            );
            if old == next {
                result.duplicates += 1;
            } else {
                result.conflicts += 1;
            }
            continue;
        }
        tx.execute(
            "INSERT INTO legacy_records VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12)",
            params![
                r.id,
                preview.source,
                r.kind,
                r.title,
                r.platform,
                r.product_id,
                profile,
                r.start_unix,
                r.end_unix,
                r.cumulative_minutes,
                r.revision,
                now
            ],
        )?;
        result.imported += 1;
    }
    Ok(result)
}
#[derive(Debug, Serialize)]
pub struct ImportedRecord {
    pub linked_game_id: Option<String>,
    pub record: Record,
    pub profile_id: Option<String>,
    pub source: String,
    pub imported_at_unix: i64,
}
pub fn catalog(db: &crate::storage::Database) -> Result<Vec<ImportedRecord>> {
    let conn = db.connection();
    let mut q=conn.prepare("SELECT l.id,l.kind,l.title,l.platform,l.product_id,l.start_unix,l.end_unix,l.cumulative_minutes,l.revision,l.profile_id,l.source,l.imported_at,i.game_id FROM legacy_records l LEFT JOIN identities i ON i.provider=l.platform AND i.product_id=l.product_id AND i.scope='' ORDER BY l.id")?;
    let rows = q
        .query_map([], |r| {
            Ok(ImportedRecord {
                record: Record {
                    id: r.get(0)?,
                    kind: r.get(1)?,
                    title: r.get(2)?,
                    platform: r.get(3)?,
                    product_id: r.get(4)?,
                    start_unix: r.get(5)?,
                    end_unix: r.get(6)?,
                    cumulative_minutes: r.get(7)?,
                    revision: r.get(8)?,
                    scope: None,
                },
                profile_id: r.get(9)?,
                source: r.get(10)?,
                imported_at_unix: r.get(11)?,
                linked_game_id: r.get(12)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}
pub fn apply(
    db: &mut crate::storage::Database,
    preview: &Preview,
    now: i64,
) -> Result<ImportResult> {
    let tx = db
        .connection_mut()
        .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
    let out = import(&tx, preview, now)?;
    tx.commit()?;
    Ok(out)
}
