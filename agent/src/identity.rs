//! Stable work/product/install/profile identities. User confirmation is the
//! only way a discovered executable becomes an active recording rule.
use crate::{
    core::GameKey,
    discovery::catalog::{self, Discovery},
};
use anyhow::{ensure, Context, Result};
use rusqlite::{params, Connection, OptionalExtension, Transaction};
use serde::Serialize;
use uuid::Uuid;

pub(crate) const SCHEMA:&str="
CREATE TABLE devices(id TEXT PRIMARY KEY);
INSERT INTO devices SELECT value FROM meta WHERE key='device_id';
CREATE TABLE profiles(id TEXT PRIMARY KEY,provider TEXT NOT NULL,label TEXT NOT NULL,local_scope TEXT NOT NULL,UNIQUE(provider,local_scope));
INSERT INTO profiles SELECT profile_id,'Steam','Steam local profile',CAST(local_account_id AS TEXT) FROM steam_profiles;
CREATE TABLE identities(provider TEXT NOT NULL,product_id TEXT NOT NULL,scope TEXT NOT NULL DEFAULT '',game_id TEXT NOT NULL REFERENCES games(id),PRIMARY KEY(provider,product_id,scope));
CREATE TABLE install_details(installation_id TEXT PRIMARY KEY,game_id TEXT NOT NULL,root_key TEXT NOT NULL,profile_scope TEXT NOT NULL DEFAULT '',source TEXT NOT NULL,UNIQUE(game_id,root_key,profile_scope),FOREIGN KEY(installation_id,game_id) REFERENCES installations(id,game_id));
CREATE TABLE candidates(id TEXT PRIMARY KEY,provider TEXT NOT NULL,product_id TEXT NOT NULL DEFAULT '',scope TEXT NOT NULL DEFAULT '',title TEXT NOT NULL,source TEXT NOT NULL,root_key TEXT NOT NULL,exe_key TEXT NOT NULL,exe_name TEXT NOT NULL,match_kind TEXT NOT NULL,last_seen INTEGER NOT NULL,confirmed_installation TEXT REFERENCES installations(id),UNIQUE(provider,product_id,scope,root_key,exe_key));
CREATE INDEX candidate_exes ON candidates(exe_key);
CREATE TRIGGER install_profile_guard BEFORE INSERT ON install_details WHEN new.profile_scope!='' AND NOT EXISTS(SELECT 1 FROM profiles WHERE id=new.profile_scope) BEGIN SELECT RAISE(ABORT,'unknown profile'); END;
CREATE TRIGGER identity_profile_guard BEFORE INSERT ON identities WHEN new.scope!='' AND NOT EXISTS(SELECT 1 FROM profiles WHERE id=new.scope) BEGIN SELECT RAISE(ABORT,'unknown profile'); END;
CREATE TABLE observations(session_id TEXT PRIMARY KEY REFERENCES sessions(id),end_ms INTEGER NOT NULL,run_ms INTEGER NOT NULL,foreground_ms INTEGER NOT NULL,foreground_known_ms INTEGER NOT NULL);
INSERT INTO observations SELECT id,end_ms,run_ms,foreground_ms,foreground_known_ms FROM sessions;
CREATE TABLE change_log(seq INTEGER PRIMARY KEY AUTOINCREMENT,entity TEXT NOT NULL,entity_id TEXT NOT NULL,operation TEXT NOT NULL,changed_at INTEGER NOT NULL DEFAULT(unixepoch()));
INSERT INTO change_log(entity,entity_id,operation) SELECT 'game',id,'baseline' FROM games;
INSERT INTO change_log(entity,entity_id,operation) SELECT 'installation',id,'baseline' FROM installations;
INSERT INTO change_log(entity,entity_id,operation) SELECT 'session',id,'baseline' FROM sessions;
CREATE TRIGGER session_insert AFTER INSERT ON sessions BEGIN
 INSERT INTO observations VALUES(new.id,new.end_ms,new.run_ms,new.foreground_ms,new.foreground_known_ms);
 INSERT INTO change_log(entity,entity_id,operation) VALUES('session',new.id,CASE WHEN new.end_reason IS NULL THEN 'opened' ELSE 'closed' END);
END;
CREATE TRIGGER session_update AFTER UPDATE ON sessions BEGIN
 UPDATE observations SET end_ms=new.end_ms,run_ms=new.run_ms,foreground_ms=new.foreground_ms,foreground_known_ms=new.foreground_known_ms WHERE session_id=new.id;
 INSERT INTO change_log(entity,entity_id,operation) SELECT 'session',new.id,'closed' WHERE old.end_reason IS NULL AND new.end_reason IS NOT NULL;
END;
CREATE TRIGGER game_insert AFTER INSERT ON games BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('game',new.id,'created'); END;
CREATE TRIGGER game_update AFTER UPDATE ON games BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('game',new.id,'updated'); END;
CREATE TRIGGER installation_insert AFTER INSERT ON installations BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('installation',new.id,'created'); END;
CREATE TRIGGER profile_insert AFTER INSERT ON profiles BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('profile',new.id,'created'); END;
CREATE TRIGGER identity_insert AFTER INSERT ON identities BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('game',new.game_id,'identity_linked'); END;
CREATE TABLE objects(game_id TEXT NOT NULL REFERENCES games(id),sha256 TEXT NOT NULL,bytes INTEGER NOT NULL CHECK(bytes>0),created_at INTEGER NOT NULL,PRIMARY KEY(game_id,sha256));
CREATE TABLE media(id TEXT PRIMARY KEY,game_id TEXT NOT NULL,sha256 TEXT NOT NULL,kind TEXT NOT NULL CHECK(kind IN ('screenshot','recording','artwork')),created_at INTEGER NOT NULL,installation_id TEXT,profile_id TEXT REFERENCES profiles(id),session_id TEXT REFERENCES sessions(id),association_key TEXT NOT NULL,file_ext TEXT NOT NULL,FOREIGN KEY(game_id,sha256) REFERENCES objects(game_id,sha256),FOREIGN KEY(installation_id,game_id) REFERENCES installations(id,game_id),UNIQUE(game_id,sha256,kind,association_key));
CREATE TABLE save_snapshots(id TEXT PRIMARY KEY,game_id TEXT NOT NULL,sha256 TEXT NOT NULL,kind TEXT NOT NULL CHECK(kind IN ('save','config')),created_at INTEGER NOT NULL,installation_id TEXT,profile_id TEXT REFERENCES profiles(id),session_id TEXT REFERENCES sessions(id),association_key TEXT NOT NULL,file_ext TEXT NOT NULL,FOREIGN KEY(game_id,sha256) REFERENCES objects(game_id,sha256),FOREIGN KEY(installation_id,game_id) REFERENCES installations(id,game_id),UNIQUE(game_id,sha256,kind,association_key));
CREATE TABLE steam_details(app_id INTEGER PRIMARY KEY,details_json TEXT NOT NULL,observed_at INTEGER NOT NULL);
CREATE TABLE retention_policy(id INTEGER PRIMARY KEY CHECK(id=1),max_bytes INTEGER CHECK(max_bytes>0),keep_days INTEGER CHECK(keep_days>0));
INSERT INTO retention_policy VALUES(1,NULL,NULL);
CREATE TABLE transfer_receipts(package_id TEXT PRIMARY KEY,sha256 TEXT NOT NULL,received_at INTEGER NOT NULL,source TEXT NOT NULL);
CREATE TABLE legacy_records(id TEXT PRIMARY KEY,source TEXT NOT NULL,kind TEXT NOT NULL,title TEXT NOT NULL,platform TEXT NOT NULL,product_id TEXT,profile_id TEXT REFERENCES profiles(id),start_unix INTEGER,end_unix INTEGER,cumulative_minutes INTEGER,revision INTEGER NOT NULL,imported_at INTEGER NOT NULL);
CREATE INDEX legacy_by_platform ON legacy_records(platform,product_id);
CREATE TRIGGER media_insert AFTER INSERT ON media BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('media',new.id,'created'); END;
CREATE TRIGGER save_insert AFTER INSERT ON save_snapshots BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('save_snapshot',new.id,'created'); END;
CREATE TRIGGER legacy_insert AFTER INSERT ON legacy_records BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('legacy',new.id,'created'); END;
INSERT INTO change_log(entity,entity_id,operation) SELECT 'steam_app',CAST(app_id AS TEXT),'baseline' FROM steam_installations;
INSERT INTO change_log(entity,entity_id,operation) SELECT 'steam_history',profile_id||':'||app_id,'baseline' FROM steam_history;
INSERT INTO change_log(entity,entity_id,operation) SELECT 'steam_shortcut',profile_id||':'||shortcut_id,'baseline' FROM steam_shortcuts;
CREATE TRIGGER steam_app_insert AFTER INSERT ON steam_installations BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('steam_app',CAST(new.app_id AS TEXT),'created'); END;
CREATE TRIGGER steam_app_update AFTER UPDATE ON steam_installations BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('steam_app',CAST(new.app_id AS TEXT),'updated'); END;
CREATE TRIGGER steam_history_insert AFTER INSERT ON steam_history BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('steam_history',new.profile_id||':'||new.app_id,'created'); END;
CREATE TRIGGER steam_history_update AFTER UPDATE ON steam_history BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('steam_history',new.profile_id||':'||new.app_id,'updated'); END;
CREATE TRIGGER steam_shortcut_insert AFTER INSERT ON steam_shortcuts BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('steam_shortcut',new.profile_id||':'||new.shortcut_id,'created'); END;
CREATE TRIGGER steam_shortcut_update AFTER UPDATE ON steam_shortcuts BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('steam_shortcut',new.profile_id||':'||new.shortcut_id,'updated'); END;
CREATE TRIGGER steam_details_insert AFTER INSERT ON steam_details BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('steam_details',CAST(new.app_id AS TEXT),'created'); END;
CREATE TRIGGER steam_details_update AFTER UPDATE ON steam_details BEGIN INSERT INTO change_log(entity,entity_id,operation) VALUES('steam_details',CAST(new.app_id AS TEXT),'updated'); END;
PRAGMA user_version=3;
";
#[derive(Debug, Serialize)]
pub struct CandidateInfo {
    pub id: String,
    pub provider: String,
    pub product_id: Option<String>,
    pub title: String,
    pub source: String,
    pub executable_name: String,
    pub match_kind: String,
    pub last_seen_unix: i64,
    pub confirmed_installation: Option<String>,
    pub ambiguous: bool,
}
#[derive(Debug, Serialize)]
pub struct ProfileInfo {
    pub id: String,
    pub provider: String,
    pub label: String,
}
#[derive(Debug, Serialize)]
pub struct ProductInfo {
    pub provider: String,
    pub product_id: String,
    pub profile_id: Option<String>,
    pub game_id: String,
}
#[derive(Debug, Serialize)]
pub struct InstallInfo {
    pub installation_id: String,
    pub game_id: String,
    pub profile_id: Option<String>,
    pub source: String,
}
#[derive(Debug, Serialize)]
pub struct IdentityCatalog {
    pub products: Vec<ProductInfo>,
    pub installations: Vec<InstallInfo>,
    pub profiles: Vec<ProfileInfo>,
}
pub(crate) fn ingest(tx: &Transaction<'_>, scan: &Discovery, now: i64) -> Result<()> {
    ensure!(now >= 0, "invalid scan time");
    for c in &scan.candidates {
        let product = c.product_id.as_deref().unwrap_or("");
        tx.execute("INSERT INTO candidates(id,provider,product_id,scope,title,source,root_key,exe_key,exe_name,match_kind,last_seen)
          VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11)
          ON CONFLICT(provider,product_id,scope,root_key,exe_key) DO UPDATE SET title=excluded.title,source=excluded.source,
          exe_name=excluded.exe_name,match_kind=excluded.match_kind,last_seen=excluded.last_seen WHERE excluded.last_seen>=candidates.last_seen",
          params![Uuid::new_v4().to_string(),c.provider,product,c.scope,c.title,c.source,c.root,c.exe,c.executable_name,c.match_kind,now])?;
    }
    Ok(())
}
pub(crate) fn candidates(db: &Connection) -> Result<Vec<CandidateInfo>> {
    let mut q=db.prepare("SELECT c.id,c.provider,NULLIF(c.product_id,''),c.title,c.source,c.exe_name,c.match_kind,c.last_seen,c.confirmed_installation,
      EXISTS(SELECT 1 FROM candidates d WHERE d.exe_key=c.exe_key AND d.id!=c.id AND (d.provider!=c.provider OR d.product_id!=c.product_id OR d.scope!=c.scope))
      FROM candidates c ORDER BY c.title,c.provider,c.exe_name,c.id")?;
    let rows = q
        .query_map([], |r| {
            Ok(CandidateInfo {
                id: r.get(0)?,
                provider: r.get(1)?,
                product_id: r.get(2)?,
                title: r.get(3)?,
                source: r.get(4)?,
                executable_name: r.get(5)?,
                match_kind: r.get(6)?,
                last_seen_unix: r.get(7)?,
                confirmed_installation: r.get(8)?,
                ambiguous: r.get(9)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}
pub(crate) fn profile(
    tx: &Transaction<'_>,
    provider: &str,
    label: &str,
    scope: &str,
) -> Result<String> {
    tx.execute(
        "INSERT OR IGNORE INTO profiles VALUES(?1,?2,?3,?4)",
        params![Uuid::new_v4().to_string(), provider, label, scope],
    )?;
    Ok(tx.query_row(
        "SELECT id FROM profiles WHERE provider=?1 AND local_scope=?2",
        params![provider, scope],
        |r| r.get(0),
    )?)
}
fn steam_profile(tx: &Transaction<'_>, scope: &str) -> Result<String> {
    let id = scope.parse::<u32>()?;
    ensure!(id > 0, "invalid shortcut profile");
    tx.execute(
        "INSERT OR IGNORE INTO steam_profiles VALUES(?1,?2)",
        params![id, Uuid::new_v4().to_string()],
    )?;
    let profile: String = tx.query_row(
        "SELECT profile_id FROM steam_profiles WHERE local_account_id=?1",
        [id],
        |r| r.get(0),
    )?;
    tx.execute(
        "INSERT OR IGNORE INTO profiles VALUES(?1,'Steam','Steam local profile',?2)",
        params![profile, scope],
    )?;
    Ok(profile)
}
pub(crate) fn sync_steam_profiles(tx: &Transaction<'_>) -> Result<()> {
    tx.execute("INSERT OR IGNORE INTO profiles SELECT profile_id,'Steam','Steam local profile',CAST(local_account_id AS TEXT) FROM steam_profiles",[])?;
    Ok(())
}
pub(crate) fn new_profile(
    tx: &Transaction<'_>,
    provider: &str,
    label: &str,
) -> Result<ProfileInfo> {
    ensure!(
        !provider.trim().is_empty()
            && provider.len() <= 64
            && !provider.chars().any(char::is_control),
        "invalid provider"
    );
    ensure!(
        !label.trim().is_empty() && label.len() <= 128 && !label.chars().any(char::is_control),
        "invalid profile label"
    );
    let id = profile(tx, provider, label, &format!("user:{}", Uuid::new_v4()))?;
    Ok(ProfileInfo {
        id,
        provider: provider.to_owned(),
        label: label.to_owned(),
    })
}
struct Choice {
    provider: String,
    product: String,
    scope: String,
    title: String,
    source: String,
    root: String,
    exe: String,
    confirmed: Option<String>,
}
pub(crate) fn confirm(
    tx: &Transaction<'_>,
    candidate: &str,
    requested_game: Option<&str>,
    requested_profile: Option<&str>,
    switch_profile: bool,
) -> Result<GameKey> {
    Uuid::parse_str(candidate).context("invalid candidate UUID")?;
    ensure!(
        !switch_profile || requested_game.is_some(),
        "profile switch requires explicit existing game UUID"
    );
    let c=tx.query_row("SELECT provider,product_id,scope,title,source,root_key,exe_key,confirmed_installation FROM candidates WHERE id=?1",[candidate],
      |r|Ok(Choice{provider:r.get(0)?,product:r.get(1)?,scope:r.get(2)?,title:r.get(3)?,source:r.get(4)?,root:r.get(5)?,exe:r.get(6)?,confirmed:r.get(7)?})).context("candidate not found")?;
    let exe = catalog::recheck(&c.root, &c.exe)?;
    let provider = if c.provider == "SteamShortcut" {
        "Steam"
    } else {
        &c.provider
    };
    let account = if c.provider == "SteamShortcut" {
        let id = steam_profile(tx, &c.scope)?;
        ensure!(
            requested_profile.is_none_or(|p| p == id),
            "shortcut profile mismatch"
        );
        id
    } else if let Some(id) = requested_profile {
        let stored: String = tx
            .query_row("SELECT provider FROM profiles WHERE id=?1", [id], |r| {
                r.get(0)
            })
            .context("profile not found")?;
        ensure!(stored == provider, "profile provider mismatch");
        id.to_owned()
    } else {
        String::new()
    };
    let identity_scope = if c.provider == "SteamShortcut" {
        account.as_str()
    } else {
        ""
    };
    let product_game: Option<String> = if c.product.is_empty() {
        None
    } else {
        tx.query_row(
            "SELECT game_id FROM identities WHERE provider=?1 AND product_id=?2 AND scope=?3",
            params![c.provider, c.product, identity_scope],
            |r| r.get(0),
        )
        .optional()?
    };
    if let (Some(given), Some(existing)) = (requested_game, product_game.as_deref()) {
        ensure!(
            given == existing,
            "product already linked to different game"
        );
    }
    let rule:Option<GameKey>=tx.query_row("SELECT i.game_id,i.id FROM rules r JOIN installations i ON i.id=r.installation_id WHERE r.executable_key=?1",[&exe],|r|Ok(GameKey{game_id:r.get(0)?,installation_id:r.get(1)?})).optional()?;
    let residual: Option<String> =
        if c.provider == "Steam" && product_game.is_none() && requested_game.is_none() {
            tx.query_row(
                "SELECT g.id FROM meta m JOIN games g ON g.id=m.value WHERE m.key=?1",
                [format!("desktop.trace.{}", c.product)],
                |r| r.get(0),
            )
            .optional()?
        } else {
            None
        };
    let package: Option<String> = if c.provider == "Xbox"
        && requested_game.is_none()
        && product_game.is_none()
    {
        tx.query_row("SELECT CASE WHEN COUNT(DISTINCT game_id)=1 THEN MIN(game_id) END FROM identities WHERE provider='MicrosoftStore' AND substr(product_id,1,instr(product_id,'_')-1)=?1",[&c.product],|r|r.get(0))?
    } else {
        None
    };
    let wanted = requested_game
        .or(package.as_deref())
        .or(product_game.as_deref())
        .or(residual.as_deref());
    if let Some(existing) = c.confirmed.as_deref() {
        let current = rule
            .as_ref()
            .context("confirmed rule missing; inspect database")?;
        let (previous_game, old_scope): (String, String) = tx.query_row(
            "SELECT game_id,profile_scope FROM install_details WHERE installation_id=?1",
            [existing],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        ensure!(
            previous_game == current.game_id && wanted.is_none_or(|g| g == current.game_id),
            "candidate already confirmed to a different game"
        );
        if existing == current.installation_id && old_scope == account {
            return Ok(current.clone());
        }
        ensure!(
            switch_profile,
            "candidate already confirmed to another profile; explicit switch required"
        );
    }
    let game = if let Some(id) = wanted {
        let n: i64 = tx.query_row("SELECT COUNT(*) FROM games WHERE id=?1", [id], |r| r.get(0))?;
        ensure!(n == 1, "requested game not found");
        id.to_owned()
    } else {
        ensure!(
            rule.is_none(),
            "executable already registered; explicitly select its existing game UUID"
        );
        let id = Uuid::new_v4().to_string();
        tx.execute(
            "INSERT INTO games(id,title,platform) VALUES(?1,?2,?3)",
            params![id, c.title, provider],
        )?;
        id
    };
    let choose_install = || -> Result<String> {
        let old:Option<String>=tx.query_row("SELECT installation_id FROM install_details WHERE game_id=?1 AND root_key=?2 AND profile_scope=?3",params![game,c.root,account],|r|r.get(0)).optional()?;
        if let Some(id) = old {
            return Ok(id);
        }
        let id = Uuid::new_v4().to_string();
        tx.execute("INSERT INTO installations VALUES(?1,?2)", params![id, game])?;
        tx.execute(
            "INSERT INTO install_details VALUES(?1,?2,?3,?4,?5)",
            params![id, game, c.root, account, c.source],
        )?;
        Ok(id)
    };
    let installation = if let Some(rule) = rule {
        ensure!(
            rule.game_id == game,
            "executable already belongs to another game"
        );
        let detail: Option<(String, String)> = tx
            .query_row(
                "SELECT root_key,profile_scope FROM install_details WHERE installation_id=?1",
                [&rule.installation_id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        match detail {
            Some((root, old_account)) => {
                ensure!(root == c.root, "executable has different install root");
                if old_account == account {
                    rule.installation_id
                } else {
                    ensure!(
                        switch_profile,
                        "executable has a different profile; explicit switch required"
                    );
                    let id = choose_install()?;
                    tx.execute(
                        "UPDATE rules SET installation_id=?1 WHERE executable_key=?2",
                        params![id, exe],
                    )?;
                    id
                }
            }
            None => {
                tx.execute(
                    "INSERT INTO install_details VALUES(?1,?2,?3,?4,?5)",
                    params![rule.installation_id, game, c.root, account, c.source],
                )?;
                rule.installation_id
            }
        }
    } else {
        ensure!(
            !switch_profile,
            "cannot switch a profile for an unconfirmed executable"
        );
        let id = choose_install()?;
        tx.execute("INSERT INTO rules VALUES(?1,?2)", params![exe, id])?;
        id
    };
    if !c.product.is_empty() {
        tx.execute(
            "INSERT OR IGNORE INTO identities VALUES(?1,?2,?3,?4)",
            params![c.provider, c.product, identity_scope, game],
        )?;
    }
    tx.execute(
        "UPDATE candidates SET confirmed_installation=?1 WHERE id=?2",
        params![installation, candidate],
    )?;
    tx.execute(
        "INSERT INTO change_log(entity,entity_id,operation) VALUES('installation',?1,'confirmed')",
        [&installation],
    )?;
    Ok(GameKey {
        game_id: game,
        installation_id: installation,
    })
}
pub(crate) fn catalog(db: &Connection) -> Result<IdentityCatalog> {
    let mut q=db.prepare("SELECT provider,product_id,NULLIF(scope,''),game_id FROM identities ORDER BY provider,product_id,scope")?;
    let products = q
        .query_map([], |r| {
            Ok(ProductInfo {
                provider: r.get(0)?,
                product_id: r.get(1)?,
                profile_id: r.get(2)?,
                game_id: r.get(3)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    let mut q=db.prepare("SELECT i.id,i.game_id,NULLIF(d.profile_scope,''),COALESCE(d.source,'manual') FROM installations i LEFT JOIN install_details d ON d.installation_id=i.id ORDER BY i.game_id,i.id")?;
    let installations = q
        .query_map([], |r| {
            Ok(InstallInfo {
                installation_id: r.get(0)?,
                game_id: r.get(1)?,
                profile_id: r.get(2)?,
                source: r.get(3)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    let mut q = db.prepare("SELECT id,provider,label FROM profiles ORDER BY provider,id")?;
    let profiles = q
        .query_map([], |r| {
            Ok(ProfileInfo {
                id: r.get(0)?,
                provider: r.get(1)?,
                label: r.get(2)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(IdentityCatalog {
        products,
        installations,
        profiles,
    })
}
