//! SQLite is the authority. No live database is exported or synced.
use crate::core::{GameKey, Rules, Session};
use anyhow::{bail, ensure, Context, Result};
use rusqlite::{params, Connection, OptionalExtension, Transaction};
use serde::Serialize;
use std::{path::Path, time::Duration};
use uuid::Uuid;

pub const DB_SCHEMA: i64 = 5;

#[derive(Debug, Serialize)]
pub struct GameInfo {
    pub game_id: String,
    pub installation_id: String,
    pub title: String,
    pub platform: String,
    pub enabled: bool,
    pub executable_count: i64,
}

#[derive(Debug, Serialize)]
pub struct Status {
    pub device_id: String,
    pub enabled_games: i64,
    pub open_sessions: i64,
    pub closed_sessions: i64,
    pub observed_run_ms: i64,
}

#[derive(Debug, Serialize)]
pub struct Preview {
    pub format: &'static str,
    pub schema_version: u32,
    pub device_id: String,
    pub games: Vec<GameInfo>,
    pub sessions: Vec<Session>,
    pub note: &'static str,
}

pub struct Database {
    conn: Connection,
    device_id: String,
}

fn validate_label(s: &str, field: &str, max: usize) -> Result<()> {
    ensure!(
        !s.trim().is_empty() && s.len() <= max && !s.chars().any(char::is_control),
        "invalid {field}"
    );
    Ok(())
}

impl Database {
    pub fn open(path: &Path) -> Result<Self> {
        match std::fs::symlink_metadata(path) {
            Ok(m) => ensure!(
                m.is_file() && !m.file_type().is_symlink() && m.len() > 0,
                "database is not a nonempty normal file"
            ),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                // Do not let SQLite create a fresh device over a partially
                // copied archive or attach an orphaned WAL to an empty DB.
                if path.file_name().is_some_and(|n| n == "agent.db") {
                    let parent = path.parent().context("invalid archive location")?;
                    for item in [
                        "agent.db-wal",
                        "agent.db-shm",
                        "agent.db-journal",
                        "games",
                        "backups",
                        "logs/events.log",
                    ] {
                        ensure!(std::fs::symlink_metadata(parent.join(item))
                            .is_err_and(|err| err.kind() == std::io::ErrorKind::NotFound),
                            "agent.db missing from an existing archive; restore a complete backup in a separate directory");
                    }
                }
            }
            Err(e) => return Err(e).context("inspect local database"),
        }
        let mut conn = Connection::open(path).context("open local database")?;
        conn.busy_timeout(Duration::from_secs(4))?;
        conn.pragma_update(None, "foreign_keys", true)?;
        let version: i64 = conn.pragma_query_value(None, "user_version", |r| r.get(0))?;
        match version {
            0 => {
                let tx =
                    conn.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
                // Another instance could initialize between the first read and lock.
                let current: i64 = tx.pragma_query_value(None, "user_version", |r| r.get(0))?;
                if current == 0 {
                    let existing: i64 = tx.query_row(
                        "SELECT COUNT(*) FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'",
                        [],
                        |r| r.get(0),
                    )?;
                    ensure!(
                        existing == 0,
                        "unrecognized database; refusing to overwrite"
                    );
                    tx.execute_batch(
                        "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
                         CREATE TABLE games (
                             id TEXT PRIMARY KEY, title TEXT NOT NULL,
                             platform TEXT NOT NULL, enabled INTEGER NOT NULL DEFAULT 1 CHECK(enabled IN (0,1))
                         );
                         CREATE TABLE installations (
                             id TEXT PRIMARY KEY, game_id TEXT NOT NULL REFERENCES games(id),
                             UNIQUE(id,game_id)
                         );
                         CREATE TABLE rules (
                             executable_key TEXT PRIMARY KEY, installation_id TEXT NOT NULL REFERENCES installations(id)
                         );
                         CREATE TABLE sessions (
                             id TEXT PRIMARY KEY, game_id TEXT NOT NULL REFERENCES games(id),
                             installation_id TEXT NOT NULL,
                             device_id TEXT NOT NULL,
                             start_ms INTEGER NOT NULL CHECK(start_ms>=0),
                             end_ms INTEGER NOT NULL CHECK(end_ms>=start_ms),
                             run_ms INTEGER NOT NULL CHECK(run_ms>=0),
                             foreground_ms INTEGER NOT NULL CHECK(foreground_ms>=0 AND foreground_ms<=run_ms),
                             foreground_known_ms INTEGER NOT NULL CHECK(foreground_known_ms>=foreground_ms AND foreground_known_ms<=run_ms),
                             end_reason TEXT,
                             FOREIGN KEY(installation_id,game_id) REFERENCES installations(id,game_id)
                         );
                         CREATE INDEX sessions_by_game ON sessions(game_id,start_ms);
                         CREATE INDEX sessions_by_end ON sessions(end_reason);
                         PRAGMA user_version=1;"
                    )?;
                    tx.execute(
                        "INSERT INTO meta(key,value) VALUES('device_id',?1)",
                        [Uuid::new_v4().to_string()],
                    )?;
                } else {
                    ensure!(
                        matches!(current, 1 | 2 | 3 | 4 | DB_SCHEMA),
                        "unsupported database schema"
                    );
                }
                tx.commit()?;
            }
            1 | 2 | 3 | 4 | DB_SCHEMA => {}
            _ => bail!("unsupported database schema {version}; keeping original database"),
        }
        let device_id: String = conn
            .query_row("SELECT value FROM meta WHERE key='device_id'", [], |r| {
                r.get(0)
            })
            .context("missing device identity; refusing to rebuild")?;
        Uuid::parse_str(&device_id).context("invalid database device identity")?;
        // Preserve schema-1 user data and upgrade only after identifying the
        // existing PlayLog database. Recheck the version under the write lock.
        if version != DB_SCHEMA {
            // A live SQLite online backup includes committed WAL data. Never
            // copy just agent.db or overwrite a previous recovery copy.
            if matches!(version, 1..=4) {
                crate::archive::migration_backup(&conn, path, version)?;
            }
            let tx = conn.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
            let version: i64 = tx.pragma_query_value(None, "user_version", |r| r.get(0))?;
            if version == 1 {
                for table in ["games", "installations", "rules", "sessions"] {
                    let n: i64 = tx.query_row(
                        "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name=?1",
                        [table],
                        |r| r.get(0),
                    )?;
                    ensure!(n == 1, "unrecognized schema-1 database");
                }
                tx.execute_batch(crate::steam_store::SCHEMA)?;
            } else {
                ensure!(
                    matches!(version, 2 | 3 | 4 | DB_SCHEMA),
                    "unsupported database schema"
                );
            }
            let next: i64 = tx.pragma_query_value(None, "user_version", |r| r.get(0))?;
            if next == 2 {
                tx.execute_batch(crate::identity::SCHEMA)?;
            }
            let next: i64 = tx.pragma_query_value(None, "user_version", |r| r.get(0))?;
            if next == 3 {
                tx.execute_batch(crate::capture::SCHEMA)?;
            }
            let next: i64 = tx.pragma_query_value(None, "user_version", |r| r.get(0))?;
            if next == 4 {
                tx.execute_batch(crate::sync::SCHEMA)?;
            }
            tx.commit()?;
        }
        let core_count:i64=conn.query_row("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name IN ('meta','devices','games','installations','rules','sessions','observations','profiles','identities','install_details','candidates','objects','media','save_snapshots','transfer_receipts','change_log','retention_policy','legacy_records','steam_installations','steam_profiles','steam_history','steam_shortcuts','steam_details','capture_sources','capture_entries','capture_pending','capture_thumbnails','capture_versions','capture_version_files','sync_targets')",[],|r|r.get(0))?;
        ensure!(
            core_count == 30,
            "recognized version but incomplete database schema; original preserved"
        );
        // Configure durability only after recognizing the schema.
        conn.pragma_update(None, "journal_mode", "WAL")?;
        conn.pragma_update(None, "synchronous", "FULL")?;
        Ok(Self { conn, device_id })
    }

    pub fn import_steam(
        &mut self,
        snapshot: &crate::discovery::steam::Inventory,
        observed_at_unix: i64,
    ) -> Result<()> {
        let tx = self
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        crate::steam_store::import(&tx, snapshot, observed_at_unix)?;
        crate::identity::sync_steam_profiles(&tx)?;
        tx.commit()?;
        Ok(())
    }

    pub fn steam_catalog(&self) -> Result<crate::steam_store::Catalog> {
        crate::steam_store::catalog(&self.conn)
    }

    /// Ingest and bind one desktop selection atomically. Existing identities,
    /// profile choices, user edits and disabled rules remain authoritative.
    pub fn bind_desktop(
        &mut self,
        scan: &crate::discovery::catalog::Discovery,
        now: i64,
        existing: Option<&str>,
    ) -> Result<GameKey> {
        self.edit_desktop_binding(scan, now, existing, None)
    }

    /// Only an explicit desktop correction may retire one rule. Preserve both
    /// installation rows and historical facts. No path enters the exchange log.
    pub fn edit_desktop_binding(
        &mut self,
        scan: &crate::discovery::catalog::Discovery,
        now: i64,
        existing: Option<&str>,
        replace: Option<(&str, &str)>,
    ) -> Result<GameKey> {
        ensure!(scan.candidates.len() == 1, "select exactly one executable");
        let c = &scan.candidates[0];
        let tx = self
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        if let Some((owner, path)) = replace {
            ensure!(
                c.provider == "Local" && existing.is_some(),
                "choose a destination work for this rule"
            );
            let key =
                crate::process::executable_key(Path::new(path)).context("invalid old path")?;
            let install:String=tx.query_row("SELECT i.id FROM installations i JOIN rules r ON r.installation_id=i.id WHERE i.game_id=?1 AND r.executable_key=?2",params![owner,key],|r|r.get(0)).context("previous binding changed")?;
            ensure!(
                existing == Some(owner) || key == c.exe,
                "move a path or correct ownership separately"
            );
            ensure!(
                existing != Some(owner) || key != c.exe,
                "same executable path"
            );
            ensure!(
                tx.execute(
                    "DELETE FROM rules WHERE executable_key=?1 AND installation_id=?2",
                    params![key, install]
                )? == 1,
                "rule missing"
            );
            tx.execute("UPDATE candidates SET confirmed_installation=NULL WHERE confirmed_installation=?1 AND exe_key=?2",params![install,key])?;
            let correction = serde_json::json!({"date":now,"game":owner,"installation":install,"old":key,"new":c.exe,"target":existing});
            tx.execute(
                "INSERT INTO meta(key,value) VALUES(?1,?2)",
                params![
                    format!("desktop.edit.{}", Uuid::new_v4()),
                    correction.to_string()
                ],
            )?;
        }
        crate::identity::ingest(&tx, scan, now)?;
        let id:String=tx.query_row("SELECT id FROM candidates WHERE provider=?1 AND product_id=?2 AND scope=?3 AND root_key=?4 AND exe_key=?5",params![c.provider,c.product_id.as_deref().unwrap_or(""),c.scope,c.root,c.exe],|r|r.get(0))?;
        let result = crate::identity::confirm(&tx, &id, existing, None, false)?;
        tx.commit()?;
        Ok(result)
    }

    /// A user-confirmed package entry is not an executable rule.
    pub fn desktop_package(&mut self, product: &str, title: &str) -> Result<String> {
        validate_label(title, "title", 512)?;
        validate_label(product, "package", 240)?;
        let (family, app) = product.split_once('!').context("missing entry")?;
        let (name, publisher) = family.rsplit_once('_').context("missing publisher")?;
        ensure!(
            !name.is_empty()
                && !app.is_empty()
                && publisher.len() == 13
                && family
                    .bytes()
                    .chain(app.bytes())
                    .all(|c| c.is_ascii_alphanumeric() || b".-_".contains(&c)),
            "invalid AUMID"
        );
        let tx = self
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let existing: Option<String>=tx.query_row("SELECT game_id FROM identities WHERE scope='' AND provider='MicrosoftStore' AND product_id=?1",[product],|r|r.get(0)).optional()?;
        if let Some(id) = existing {
            return Ok(id);
        }
        let xbox: Option<String>=tx.query_row("SELECT game_id FROM identities WHERE scope='' AND provider='Xbox' AND product_id=?1",[name],|r|r.get(0)).optional()?;
        let game = if let Some(id) = xbox {
            id
        } else {
            let id = Uuid::new_v4().to_string();
            tx.execute(
                "INSERT INTO games(id,title,platform) VALUES(?1,?2,'MicrosoftStore')",
                params![id, title],
            )?;
            id
        };
        tx.execute(
            "INSERT INTO identities VALUES('MicrosoftStore',?1,'',?2)",
            params![product, game],
        )?;
        tx.commit()?;
        Ok(game)
    }

    /// Confirmed local traces can create a work without granting it a process rule,
    /// session, entitlement or play time. Save signatures are not Steam identities.
    pub fn desktop_traces(
        &mut self,
        source: &str,
        ids: &str,
        titles: &std::collections::BTreeMap<String, String>,
    ) -> Result<std::collections::BTreeMap<String, String>> {
        ensure!(
            matches!(source, "Steam" | "SaveRule") && ids.len() <= 8192,
            "invalid source"
        );
        let tx = self
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let mut found = std::collections::BTreeMap::new();
        for id in ids.split(',') {
            let n = id.parse::<i32>()?;
            ensure!(n > 0 && n.to_string() == id, "bad product number");
            let known = match n {
                1245620 => "ELDEN RING",
                489830 => "Skyrim Special Edition",
                377160 => "Fallout 4",
                1086940 => "Baldur's Gate 3",
                413150 => "Stardew Valley",
                504230 => "Celeste",
                2358720 => "Black Myth: Wukong",
                _ => "",
            };
            ensure!(source == "Steam" || !known.is_empty(), "unknown save rule");
            let existing:Option<String>=tx.query_row("SELECT game_id FROM identities WHERE provider='Steam' AND product_id=?1 AND scope=''",[id],|r|r.get(0)).optional()?;
            let alias = format!("desktop.trace.{id}");
            let local: Option<String> = tx
                .query_row(
                    "SELECT g.id FROM meta m JOIN games g ON g.id=m.value WHERE m.key=?1",
                    [&alias],
                    |r| r.get(0),
                )
                .optional()?;
            let game = if let Some(game) = existing.or(local) {
                game
            } else {
                let game = Uuid::new_v4().to_string();
                let title:Option<String>=tx.query_row("SELECT title FROM steam_installations WHERE app_id=?1 AND title!='' ORDER BY observed_at_unix DESC LIMIT 1",[n],|r|r.get(0)).optional()?;
                let title = title
                    .or_else(|| {
                        titles
                            .get(id)
                            .filter(|s| validate_label(s, "title", 512).is_ok())
                            .cloned()
                    })
                    .unwrap_or_else(|| {
                        if known.is_empty() {
                            format!("Steam #{id}")
                        } else {
                            known.to_owned()
                        }
                    });
                validate_label(&title, "title", 512)?;
                tx.execute(
                    "INSERT INTO games(id,title,platform) VALUES(?1,?2,?3)",
                    params![
                        game,
                        title,
                        if source == "Steam" { "Steam" } else { "Local" }
                    ],
                )?;
                tx.execute(
                    "INSERT INTO meta(key,value) VALUES(?1,?2)",
                    params![alias, game],
                )?;
                game
            };
            if source == "Steam" {
                tx.execute(
                    "INSERT OR IGNORE INTO identities VALUES('Steam',?1,'',?2)",
                    params![id, game],
                )?;
            }
            found.insert(id.to_string(), game);
        }
        tx.commit()?;
        Ok(found)
    }

    pub fn import_candidates(
        &mut self,
        scan: &crate::discovery::catalog::Discovery,
        now: i64,
    ) -> Result<()> {
        let tx = self
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        crate::identity::ingest(&tx, scan, now)?;
        tx.commit()?;
        Ok(())
    }
    pub fn candidates(&self) -> Result<Vec<crate::identity::CandidateInfo>> {
        crate::identity::candidates(&self.conn)
    }
    pub fn confirm_candidate(
        &mut self,
        id: &str,
        game: Option<&str>,
        profile: Option<&str>,
    ) -> Result<GameKey> {
        let tx = self
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let result = crate::identity::confirm(&tx, id, game, profile, false)?;
        tx.commit()?;
        Ok(result)
    }
    /// Explicit profile change: historical sessions keep their old installation.
    /// CLI requires the recorder to be stopped before invoking this method.
    pub fn switch_candidate_profile(
        &mut self,
        id: &str,
        game: &str,
        profile: Option<&str>,
    ) -> Result<GameKey> {
        let tx = self
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let result = crate::identity::confirm(&tx, id, Some(game), profile, true)?;
        tx.commit()?;
        Ok(result)
    }
    pub fn rename_game(&mut self, id: &str, title: &str) -> Result<()> {
        validate_label(title, "title", 512)?;
        ensure!(
            self.conn
                .execute("UPDATE games SET title=?1 WHERE id=?2", params![title, id])?
                == 1,
            "game not found"
        );
        Ok(())
    }
    pub fn create_profile(
        &mut self,
        provider: &str,
        label: &str,
    ) -> Result<crate::identity::ProfileInfo> {
        let tx = self
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let result = crate::identity::new_profile(&tx, provider, label)?;
        tx.commit()?;
        Ok(result)
    }
    pub fn identity_catalog(&self) -> Result<crate::identity::IdentityCatalog> {
        crate::identity::catalog(&self.conn)
    }
    pub fn attach_installation(
        &mut self,
        game: &str,
        installation: &str,
        exe: &str,
    ) -> Result<GameKey> {
        let tx = self
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let actual: String = tx.query_row(
            "SELECT game_id FROM installations WHERE id=?1",
            [installation],
            |r| r.get(0),
        )?;
        ensure!(
            actual == game,
            "installation does not belong to specified game"
        );
        let root: Option<String> = tx
            .query_row(
                "SELECT root_key FROM install_details WHERE installation_id=?1",
                [installation],
                |r| r.get(0),
            )
            .optional()?;
        if let Some(root) = root {
            crate::discovery::catalog::recheck(&root, exe)?;
        }
        let prior: Option<String> = tx
            .query_row(
                "SELECT installation_id FROM rules WHERE executable_key=?1",
                [exe],
                |r| r.get(0),
            )
            .optional()?;
        ensure!(
            prior.as_deref().is_none_or(|i| i == installation),
            "executable assigned elsewhere"
        );
        tx.execute(
            "INSERT OR IGNORE INTO rules VALUES(?1,?2)",
            params![exe, installation],
        )?;
        tx.commit()?;
        Ok(GameKey {
            game_id: game.to_owned(),
            installation_id: installation.to_owned(),
        })
    }
    pub(crate) fn connection(&self) -> &Connection {
        &self.conn
    }
    pub(crate) fn connection_mut(&mut self) -> &mut Connection {
        &mut self.conn
    }
    pub fn device_id(&self) -> &str {
        &self.device_id
    }

    /// One installation per newly registered game in A1. Additional verified
    /// executable paths may be attached to that existing installation.
    pub fn register(
        &mut self,
        title: Option<&str>,
        platform: Option<&str>,
        game_id: Option<&str>,
        executable_key: &str,
    ) -> Result<GameKey> {
        ensure!(
            !executable_key.is_empty() && executable_key.len() <= 131_072,
            "invalid executable identity"
        );
        let tx = self
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let existing: Option<GameKey> = tx
            .query_row(
                "SELECT i.game_id,i.id FROM rules r JOIN installations i ON r.installation_id=i.id
             WHERE r.executable_key=?1",
                [executable_key],
                |r| {
                    Ok(GameKey {
                        game_id: r.get(0)?,
                        installation_id: r.get(1)?,
                    })
                },
            )
            .optional()?;
        if let Some(key) = existing {
            if let Some(id) = game_id {
                ensure!(
                    id == key.game_id,
                    "executable already belongs to another game"
                );
            } else {
                let (old_title, old_platform): (String, String) = tx.query_row(
                    "SELECT title,platform FROM games WHERE id=?1",
                    [&key.game_id],
                    |r| Ok((r.get(0)?, r.get(1)?)),
                )?;
                ensure!(
                    title == Some(old_title.as_str())
                        && platform.unwrap_or("Local") == old_platform,
                    "executable already registered; use its game id"
                );
            }
            tx.commit()?;
            return Ok(key);
        }
        let key = if let Some(id) = game_id {
            ensure!(
                title.is_none() && platform.is_none(),
                "existing game registration must not change metadata"
            );
            let mut q = tx.prepare("SELECT id FROM installations WHERE game_id=?1 ORDER BY id")?;
            let rows = q
                .query_map([id], |r| r.get::<_, String>(0))?
                .collect::<rusqlite::Result<Vec<_>>>()?;
            ensure!(rows.len() == 1, "game not found or installation ambiguous");
            GameKey {
                game_id: id.to_owned(),
                installation_id: rows[0].clone(),
            }
        } else {
            let title = title.context("new game requires a title")?;
            let platform = platform.unwrap_or("Local");
            validate_label(title, "title", 512)?;
            validate_label(platform, "platform", 64)?;
            let key = GameKey {
                game_id: Uuid::new_v4().to_string(),
                installation_id: Uuid::new_v4().to_string(),
            };
            tx.execute(
                "INSERT INTO games(id,title,platform) VALUES(?1,?2,?3)",
                params![key.game_id, title, platform],
            )?;
            tx.execute(
                "INSERT INTO installations(id,game_id) VALUES(?1,?2)",
                params![key.installation_id, key.game_id],
            )?;
            key
        };
        let root: Option<String> = tx
            .query_row(
                "SELECT root_key FROM install_details WHERE installation_id=?1",
                [&key.installation_id],
                |r| r.get(0),
            )
            .optional()?;
        if let Some(root) = root {
            crate::discovery::catalog::recheck(&root, executable_key)?;
        }
        tx.execute(
            "INSERT INTO rules(executable_key,installation_id) VALUES(?1,?2)",
            params![executable_key, key.installation_id],
        )?;
        tx.commit()?;
        Ok(key)
    }

    pub fn set_enabled(&mut self, game_id: &str, enabled: bool) -> Result<()> {
        let changes = self.conn.execute(
            "UPDATE games SET enabled=?1 WHERE id=?2",
            params![enabled, game_id],
        )?;
        ensure!(changes == 1, "game not found");
        Ok(())
    }

    pub fn rules(&self) -> Result<Rules> {
        let mut stmt = self.conn.prepare(
            "SELECT r.executable_key,i.game_id,i.id FROM rules r
             JOIN installations i ON r.installation_id=i.id
             JOIN games g ON i.game_id=g.id WHERE g.enabled=1",
        )?;
        let rows = stmt.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                GameKey {
                    game_id: r.get(1)?,
                    installation_id: r.get(2)?,
                },
            ))
        })?;
        Ok(rows.collect::<rusqlite::Result<Rules>>()?)
    }

    pub fn games(&self) -> Result<Vec<GameInfo>> {
        let mut stmt = self.conn.prepare(
            "SELECT g.id,i.id,g.title,g.platform,g.enabled,COUNT(r.executable_key)
             FROM games g JOIN installations i ON i.game_id=g.id
             LEFT JOIN rules r ON r.installation_id=i.id
             GROUP BY g.id,i.id ORDER BY g.title,g.id,i.id",
        )?;
        let rows = stmt.query_map([], |r| {
            Ok(GameInfo {
                game_id: r.get(0)?,
                installation_id: r.get(1)?,
                title: r.get(2)?,
                platform: r.get(3)?,
                enabled: r.get(4)?,
                executable_count: r.get(5)?,
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<Vec<_>>>()?)
    }

    /// Startup under the single-instance recorder lock. Preserve last committed
    /// observation, and never infer a play interval while the collector was absent.
    pub fn recover_open_sessions(&mut self) -> Result<usize> {
        let tx = self.conn.transaction()?;
        let closed = tx.execute(
            "UPDATE sessions SET end_reason='agent_restarted' WHERE end_reason IS NULL",
            [],
        )?;
        tx.commit()?;
        Ok(closed)
    }

    fn write_one(tx: &Transaction<'_>, item: &Session, device: &str) -> Result<()> {
        ensure!(item.device_id == device, "session device mismatch");
        Uuid::parse_str(&item.id)?;
        ensure!(
            item.start_ms >= 0 && item.end_ms >= item.start_ms,
            "invalid session times"
        );
        ensure!(
            item.foreground_observed_ms <= item.foreground_known_ms
                && item.foreground_known_ms <= item.observed_run_ms,
            "invalid counters"
        );
        let first: bool = tx.query_row(
            "SELECT NOT EXISTS(SELECT 1 FROM sessions WHERE id=?1)",
            [&item.id],
            |r| r.get(0),
        )?;
        let changed = tx.execute(
            "INSERT INTO sessions(id,game_id,installation_id,device_id,start_ms,end_ms,run_ms,foreground_ms,foreground_known_ms,end_reason)
             VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10)
             ON CONFLICT(id) DO UPDATE SET end_ms=excluded.end_ms,run_ms=excluded.run_ms,
                foreground_ms=excluded.foreground_ms,foreground_known_ms=excluded.foreground_known_ms,end_reason=excluded.end_reason
             WHERE sessions.end_reason IS NULL AND sessions.game_id=excluded.game_id
               AND sessions.installation_id=excluded.installation_id AND sessions.device_id=excluded.device_id
               AND sessions.start_ms=excluded.start_ms AND sessions.end_ms<=excluded.end_ms
               AND sessions.run_ms<=excluded.run_ms AND sessions.foreground_ms<=excluded.foreground_ms
               AND sessions.foreground_known_ms<=excluded.foreground_known_ms",
            params![item.id, item.game.game_id, item.game.installation_id, item.device_id,
                item.start_ms, item.end_ms, i64::try_from(item.observed_run_ms)?,
                i64::try_from(item.foreground_observed_ms)?, i64::try_from(item.foreground_known_ms)?,
                item.end_reason]
        )?;
        ensure!(
            changed == 1,
            "conflicting or already finalized session; transaction rolled back"
        );
        if first {
            // A cached Steam build is only evidence for this exact installation.
            // Do not substitute the current game-level value when reading old sessions.
            let mut q=tx.prepare("SELECT d.root_key,s.install_key,s.build_id,s.observed_at_unix FROM install_details d JOIN identities i ON i.game_id=d.game_id AND i.provider='Steam' AND i.scope='' JOIN steam_installations s ON CAST(s.app_id AS TEXT)=i.product_id WHERE d.installation_id=?1 AND s.directory_present=1 AND s.build_id IS NOT NULL ORDER BY s.observed_at_unix DESC")?;
            let mut rows = q.query([&item.game.installation_id])?;
            while let Some(row) = rows.next()? {
                let path: String = row.get(1)?;
                if crate::process::executable_key(Path::new(&path)).as_deref()
                    == Some(row.get::<_, String>(0)?.as_str())
                {
                    let value = format!("{}@{}", row.get::<_, i64>(2)?, row.get::<_, i64>(3)?);
                    tx.execute(
                        "INSERT OR IGNORE INTO meta VALUES(?1,?2)",
                        params![format!("desktop.build.{}", item.id), value],
                    )?;
                    break;
                }
            }
        }
        Ok(())
    }

    /// Atomic observation batch. An errored write never silently mutates a closed
    /// session or discards its prior committed heartbeat.
    pub fn persist(&mut self, updates: &[Session]) -> Result<()> {
        if updates.is_empty() {
            return Ok(());
        }
        let tx = self
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        for s in updates {
            Self::write_one(&tx, s, &self.device_id)?;
        }
        tx.commit()?;
        Ok(())
    }

    pub fn status(&self) -> Result<Status> {
        let enabled_games =
            self.conn
                .query_row("SELECT COUNT(*) FROM games WHERE enabled=1", [], |r| {
                    r.get(0)
                })?;
        let (open_sessions, closed_sessions, observed_run_ms) = self.conn.query_row(
            "SELECT COUNT(CASE WHEN end_reason IS NULL THEN 1 END),
                    COUNT(CASE WHEN end_reason IS NOT NULL THEN 1 END),
                    COALESCE(SUM(run_ms),0) FROM sessions",
            [],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )?;
        Ok(Status {
            device_id: self.device_id.clone(),
            enabled_games,
            open_sessions,
            closed_sessions,
            observed_run_ms,
        })
    }

    /// Experimental preview, deliberately not the mobile exchange contract.
    /// Explicit allowlist: no file paths, process identifiers, credentials, raw DB.
    pub fn preview(&self) -> Result<Preview> {
        // A consistent SQLite read snapshot for game metadata and completed rows.
        let tx = self.conn.unchecked_transaction()?;
        let games = self.games()?;
        let mut stmt = tx.prepare(
            "SELECT id,game_id,installation_id,device_id,start_ms,end_ms,run_ms,foreground_ms,foreground_known_ms,end_reason
             FROM sessions WHERE end_reason IS NOT NULL ORDER BY start_ms,id")?;
        let rows = stmt
            .query_map([], |r| {
                Ok(Session {
                    id: r.get(0)?,
                    game: GameKey {
                        game_id: r.get(1)?,
                        installation_id: r.get(2)?,
                    },
                    device_id: r.get(3)?,
                    start_ms: r.get(4)?,
                    end_ms: r.get(5)?,
                    observed_run_ms: r.get(6)?,
                    foreground_observed_ms: r.get(7)?,
                    foreground_known_ms: r.get(8)?,
                    end_reason: r.get(9)?,
                })
            })?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        drop(stmt);
        tx.commit()?;
        Ok(Preview {
            format: "playlog-agent-observation-preview", schema_version: 0,
            device_id: self.device_id.clone(), games, sessions: rows,
            note: "Observed runtime only; not an importable PlayLog mobile package. No active/idle estimate.",
        })
    }
}
