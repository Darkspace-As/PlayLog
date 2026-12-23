//! Local Steam catalog; platform-reported history is separate from observed sessions.
//! Missing or corrupt data never deletes previously imported observations.
use crate::discovery::steam::Inventory;
use anyhow::{ensure, Result};
use rusqlite::{params, Connection, Transaction};
use serde::Serialize;
use uuid::Uuid;

pub(crate) const SCHEMA: &str = "
CREATE TABLE steam_installations (
    app_id INTEGER NOT NULL, install_key TEXT NOT NULL, title TEXT NOT NULL,
    build_id INTEGER, last_updated_unix INTEGER, directory_present INTEGER NOT NULL,
    observed_at_unix INTEGER NOT NULL, PRIMARY KEY(app_id,install_key)
);
CREATE TABLE steam_profiles (
    local_account_id INTEGER PRIMARY KEY, profile_id TEXT NOT NULL UNIQUE
);
CREATE TABLE steam_history (
    profile_id TEXT NOT NULL REFERENCES steam_profiles(profile_id),
    app_id INTEGER NOT NULL, cumulative_minutes INTEGER, last_played_unix INTEGER,
    minutes_observed_at_unix INTEGER, last_played_observed_at_unix INTEGER,
    PRIMARY KEY(profile_id,app_id)
);
CREATE TABLE steam_shortcuts (
    profile_id TEXT NOT NULL REFERENCES steam_profiles(profile_id),
    shortcut_id INTEGER NOT NULL, shortcut_game_id TEXT NOT NULL, title TEXT NOT NULL,
    target_has_absolute_exe_path INTEGER NOT NULL, last_played_unix INTEGER,
    observed_at_unix INTEGER NOT NULL,
    PRIMARY KEY(profile_id,shortcut_id)
);
PRAGMA user_version=2;
";

#[derive(Debug, Serialize)]
pub struct InstallRecord {
    pub linked_game_id: Option<String>,
    pub app_id: u32,
    pub title: String,
    pub build_id: Option<u64>,
    pub last_updated_unix: Option<u64>,
    pub directory_present_when_scanned: bool,
    pub observed_at_unix: i64,
}
#[derive(Debug, Serialize)]
pub struct HistoryRecord {
    pub linked_game_id: Option<String>,
    pub profile_id: String,
    pub app_id: u32,
    pub cumulative_minutes: Option<u64>,
    pub last_played_unix: Option<u64>,
    pub minutes_observed_at_unix: Option<i64>,
    pub last_played_observed_at_unix: Option<i64>,
}
#[derive(Debug, Serialize)]
pub struct ShortcutRecord {
    pub linked_game_id: Option<String>,
    pub profile_id: String,
    pub shortcut_id: u32,
    pub shortcut_game_id: String,
    pub title: String,
    pub target_has_absolute_exe_path: bool,
    pub last_played_unix: Option<u64>,
    pub observed_at_unix: i64,
}
#[derive(Debug, Serialize)]
pub struct Catalog {
    pub source: &'static str,
    pub installations: Vec<InstallRecord>,
    pub history: Vec<HistoryRecord>,
    pub shortcuts: Vec<ShortcutRecord>,
    pub note: &'static str,
}
pub(crate) fn import(tx: &Transaction<'_>, snapshot: &Inventory, now: i64) -> Result<()> {
    ensure!(now >= 0, "invalid observation time");
    for app in &snapshot.installed {
        tx.execute("INSERT INTO steam_installations VALUES (?1,?2,?3,?4,?5,?6,?7)
            ON CONFLICT(app_id,install_key) DO UPDATE SET title=excluded.title,build_id=excluded.build_id,
            last_updated_unix=excluded.last_updated_unix,directory_present=excluded.directory_present,observed_at_unix=excluded.observed_at_unix
            WHERE excluded.observed_at_unix>=steam_installations.observed_at_unix",
            params![app.app_id,app.install_key,app.title,app.build_id,app.last_updated_unix,app.directory_present,now])?;
    }
    for account in &snapshot.accounts {
        tx.execute(
            "INSERT OR IGNORE INTO steam_profiles VALUES(?1,?2)",
            params![account.account_id, Uuid::new_v4().to_string()],
        )?;
        let profile: String = tx.query_row(
            "SELECT profile_id FROM steam_profiles WHERE local_account_id=?1",
            [account.account_id],
            |r| r.get(0),
        )?;
        for h in &account.history {
            tx.execute("INSERT INTO steam_history VALUES(?1,?2,?3,?4,?5,?6)
                ON CONFLICT(profile_id,app_id) DO UPDATE SET
                cumulative_minutes=CASE WHEN excluded.minutes_observed_at_unix>=COALESCE(steam_history.minutes_observed_at_unix,-1) THEN excluded.cumulative_minutes ELSE steam_history.cumulative_minutes END,
                minutes_observed_at_unix=CASE WHEN excluded.minutes_observed_at_unix>=COALESCE(steam_history.minutes_observed_at_unix,-1) THEN excluded.minutes_observed_at_unix ELSE steam_history.minutes_observed_at_unix END,
                last_played_unix=CASE WHEN excluded.last_played_observed_at_unix>=COALESCE(steam_history.last_played_observed_at_unix,-1) THEN excluded.last_played_unix ELSE steam_history.last_played_unix END,
                last_played_observed_at_unix=CASE WHEN excluded.last_played_observed_at_unix>=COALESCE(steam_history.last_played_observed_at_unix,-1) THEN excluded.last_played_observed_at_unix ELSE steam_history.last_played_observed_at_unix END",
                params![profile,h.app_id,h.cumulative_minutes,h.last_played_unix,h.cumulative_minutes.map(|_|now),h.last_played_unix.map(|_|now)])?;
        }
        for s in &account.shortcuts {
            tx.execute("INSERT INTO steam_shortcuts VALUES(?1,?2,?3,?4,?5,?6,?7)
                ON CONFLICT(profile_id,shortcut_id) DO UPDATE SET shortcut_game_id=excluded.shortcut_game_id,title=excluded.title,
                target_has_absolute_exe_path=excluded.target_has_absolute_exe_path,last_played_unix=excluded.last_played_unix,
                observed_at_unix=excluded.observed_at_unix WHERE excluded.observed_at_unix>=steam_shortcuts.observed_at_unix",
                params![profile,s.shortcut_id,s.shortcut_game_id,s.title,s.target_has_absolute_exe_path,s.last_played_unix,now])?;
        }
    }
    Ok(())
}
pub(crate) fn catalog(db: &Connection) -> Result<Catalog> {
    let mut q=db.prepare("SELECT s.app_id,s.title,s.build_id,s.last_updated_unix,s.directory_present,s.observed_at_unix,i.game_id FROM steam_installations s LEFT JOIN identities i ON i.provider='Steam' AND i.product_id=CAST(s.app_id AS TEXT) AND i.scope='' ORDER BY s.app_id,s.install_key")?;
    let installations = q
        .query_map([], |r| {
            Ok(InstallRecord {
                app_id: r.get(0)?,
                title: r.get(1)?,
                build_id: r.get(2)?,
                last_updated_unix: r.get(3)?,
                directory_present_when_scanned: r.get(4)?,
                observed_at_unix: r.get(5)?,
                linked_game_id: r.get(6)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    let mut q=db.prepare("SELECT s.profile_id,s.app_id,s.cumulative_minutes,s.last_played_unix,s.minutes_observed_at_unix,s.last_played_observed_at_unix,i.game_id FROM steam_history s LEFT JOIN identities i ON i.provider='Steam' AND i.product_id=CAST(s.app_id AS TEXT) AND i.scope='' ORDER BY s.profile_id,s.app_id")?;
    let history = q
        .query_map([], |r| {
            Ok(HistoryRecord {
                profile_id: r.get(0)?,
                app_id: r.get(1)?,
                cumulative_minutes: r.get(2)?,
                last_played_unix: r.get(3)?,
                minutes_observed_at_unix: r.get(4)?,
                last_played_observed_at_unix: r.get(5)?,
                linked_game_id: r.get(6)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    let mut q=db.prepare("SELECT s.profile_id,s.shortcut_id,s.shortcut_game_id,s.title,s.target_has_absolute_exe_path,s.last_played_unix,s.observed_at_unix,i.game_id FROM steam_shortcuts s LEFT JOIN identities i ON i.provider='SteamShortcut' AND i.product_id=s.shortcut_game_id AND i.scope=s.profile_id ORDER BY s.profile_id,s.shortcut_id")?;
    let shortcuts = q
        .query_map([], |r| {
            Ok(ShortcutRecord {
                profile_id: r.get(0)?,
                shortcut_id: r.get(1)?,
                shortcut_game_id: r.get(2)?,
                title: r.get(3)?,
                target_has_absolute_exe_path: r.get(4)?,
                last_played_unix: r.get(5)?,
                observed_at_unix: r.get(6)?,
                linked_game_id: r.get(7)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(Catalog{source:"steam_local_inventory",installations,history,shortcuts,note:"Last observed local metadata, not ownership or individual sessions. Missing sources do not erase previous observations."})
}
