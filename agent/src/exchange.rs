//! A6: portable, versioned, privacy-filtered local exchange. No database or
//! source path ever enters an export. Package validation does not import data.
use crate::{archive, storage::Database};
use anyhow::{ensure, Context, Result};
use rusqlite::{params, Connection, OptionalExtension};
use serde::{de::DeserializeOwned, Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File, OpenOptions},
    io::{Read, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
};
use uuid::Uuid;
use zip::{write::SimpleFileOptions, CompressionMethod, ZipArchive, ZipWriter};

pub const FORMAT: &str = "playlog.agent.exchange";
pub const VERSION: u32 = 1;
pub const MAX_PACKAGE: u64 = 2 * 1024 * 1024 * 1024;
const MAX_JSON: u64 = 32 * 1024 * 1024;
const MAX_ENTRIES: usize = 20_000;
const MAX_ROWS: usize = 100_000;
const MAX_FILE: u64 = 1024 * 1024 * 1024;
fn uuid(s: &str) -> bool {
    Uuid::parse_str(s).is_ok_and(|x| x.to_string() == s)
}
fn hash(s: &str) -> bool {
    s.len() == 64
        && s.bytes()
            .all(|x| x.is_ascii_digit() || (b'a'..=b'f').contains(&x))
}
pub fn digest(b: &[u8]) -> String {
    format!("{:x}", Sha256::digest(b))
}
fn deterministic_id(bytes: &[u8]) -> String {
    let sha = Sha256::digest(bytes);
    let mut out = [0u8; 16];
    out.copy_from_slice(&sha[..16]);
    out[6] = (out[6] & 15) | 0x80;
    out[8] = (out[8] & 63) | 0x80;
    Uuid::from_bytes(out).to_string()
}
fn json<T: Serialize>(value: &T) -> Result<Vec<u8>> {
    let b = serde_json::to_vec(value)?;
    ensure!(b.len() as u64 <= MAX_JSON, "JSON exceeds package limit");
    Ok(b)
}
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Selection {
    pub game_ids: Vec<String>,
    pub from_unix: Option<i64>,
    pub to_unix: Option<i64>,
    pub sessions: bool,
    pub media: bool,
    pub saves: bool,
    pub history: bool,
    pub thumbnails: bool,
    pub media_files: bool,
    pub save_files: bool,
}
impl Default for Selection {
    fn default() -> Self {
        Self {
            game_ids: vec![],
            from_unix: None,
            to_unix: None,
            sessions: true,
            media: false,
            saves: false,
            history: false,
            thumbnails: false,
            media_files: false,
            save_files: false,
        }
    }
}
impl Selection {
    pub fn normalize(&mut self) -> Result<()> {
        self.game_ids.sort();
        self.game_ids.dedup();
        ensure!(
            self.game_ids.len() <= 1024 && self.game_ids.iter().all(|s| uuid(s)),
            "invalid game selection"
        );
        ensure!(
            self.from_unix
                .is_none_or(|x| (0..=i64::MAX / 1000).contains(&x))
                && self
                    .to_unix
                    .is_none_or(|x| (0..=i64::MAX / 1000).contains(&x))
                && self.from_unix.zip(self.to_unix).is_none_or(|(a, b)| a < b),
            "invalid date range"
        );
        ensure!(
            (!self.thumbnails && !self.media_files || self.media)
                && (!self.save_files || self.saves),
            "file selection requires its category"
        );
        Ok(())
    }
    pub fn scope(&self) -> Result<String> {
        let mut s = self.clone();
        s.normalize()?;
        Ok(digest(&json(&s)?))
    }
    fn game(&self, g: &str) -> bool {
        self.game_ids.is_empty()
            || self
                .game_ids
                .binary_search_by(|x| x.as_str().cmp(g))
                .is_ok()
    }
    fn date(&self, t: i64) -> bool {
        self.from_unix.is_none_or(|v| t >= v) && self.to_unix.is_none_or(|v| t < v)
    }
}
macro_rules! portable {
    ($name:ident {$($f:ident:$t:ty),* $(,)?})=>{
        #[derive(Debug,Clone,Serialize,Deserialize,PartialEq)]
        #[serde(deny_unknown_fields)]
        pub struct $name{$(pub $f:$t),*}
    }
}
portable!(Game {
    id: String,
    title: String,
    platform: String,
    enabled: bool
});
portable!(Installation{id:String,game_id:String,profile_id:Option<String>});
portable!(Profile {
    id: String,
    provider: String
});
portable!(Product{provider:String,product_id:String,profile_id:Option<String>,game_id:String});
portable!(Session {
    id: String,
    game_id: String,
    installation_id: String,
    start_ms: i64,
    end_ms: i64,
    observed_run_ms: u64,
    foreground_observed_ms: u64,
    foreground_known_ms: u64,
    end_reason: String
});
portable!(Asset{id:String,game_id:String,kind:String,sha256:String,bytes:u64,created_at:i64,file_ext:String,installation_id:Option<String>,profile_id:Option<String>,session_id:Option<String>,object:Option<String>,thumbnail:Option<String>});
portable!(MediaEvent{id:String,game_id:String,asset_id:String,captured_at:Option<i64>,time_source:String,observed_at:i64});
portable!(SaveFile {
    id: String,
    asset_id: String
});
portable!(SaveVersion{id:String,game_id:String,source_id:String,profile_id:Option<String>,installation_id:Option<String>,created_at:i64,file_count:usize,total_bytes:u64,files:Vec<SaveFile>});
portable!(SteamHistory{game_id:Option<String>,profile_id:String,app_id:u32,cumulative_minutes:Option<u64>,last_played_unix:Option<i64>,observed_at:i64});
portable!(SteamBuild{game_id:Option<String>,app_id:u32,build_id:Option<u64>,last_updated_unix:Option<i64>,observed_at:i64});
portable!(SteamShortcut{game_id:Option<String>,profile_id:String,shortcut_id:u32,shortcut_game_id:String,title:String,last_played_unix:Option<i64>,observed_at:i64});
portable!(SteamDetails{game_id:Option<String>,app_id:u32,title:String,developers:Vec<String>,publishers:Vec<String>,genres:Vec<String>,release_date:Option<String>,header_image:Option<String>,store_page:String,source:String,observed_at:i64});
portable!(Legacy{id:String,game_id:Option<String>,kind:String,title:String,platform:String,product_id:Option<String>,profile_id:Option<String>,start_unix:Option<i64>,end_unix:Option<i64>,cumulative_minutes:Option<u64>,revision:i64,imported_at:i64});
portable!(Medal{id:String,name:String,description:String,hidden:bool,state:String,unlocked_at:Option<i64>,progress:String,observed_at:i64});
portable!(Sheet{game_id:String,product_id:String,profile_id:String,source:String,observed_at:i64,read_at:i64,earned:u32,total:u32,complete:bool,entries:Vec<Medal>});
fn present_sheets<'de, D: serde::Deserializer<'de>>(
    d: D,
) -> std::result::Result<Option<Vec<Sheet>>, D::Error> {
    Vec::<Sheet>::deserialize(d).map(Some)
}
#[derive(Debug, Default, Clone, Serialize, Deserialize, PartialEq)]
#[serde(deny_unknown_fields)]
pub struct Records {
    pub games: Vec<Game>,
    pub installations: Vec<Installation>,
    pub profiles: Vec<Profile>,
    pub products: Vec<Product>,
    pub sessions: Vec<Session>,
    pub assets: Vec<Asset>,
    pub media_events: Vec<MediaEvent>,
    pub save_versions: Vec<SaveVersion>,
    pub steam_history: Vec<SteamHistory>,
    pub steam_builds: Vec<SteamBuild>,
    pub steam_shortcuts: Vec<SteamShortcut>,
    pub steam_details: Vec<SteamDetails>,
    pub legacy: Vec<Legacy>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "present_sheets"
    )]
    pub achievements: Option<Vec<Sheet>>,
}
portable!(Entry {
    path: String,
    sha256: String,
    size: u64
});
portable!(Manifest{format:String,schema_version:u32,package_id:String,device_id:String,snapshot_at_unix:i64,kind:String,scope_sha256:String,selection:Selection,from_cursor:Option<i64>,through_cursor:i64,files:Vec<Entry>});
#[derive(Debug, Serialize)]
pub struct PackageReport {
    pub package_id: String,
    pub device_id: String,
    pub sha256: String,
    pub bytes: u64,
    pub from_cursor: Option<i64>,
    pub through_cursor: i64,
    pub scope_sha256: String,
    pub games: usize,
    pub sessions: usize,
    pub media: usize,
    pub save_versions: usize,
    pub history: usize,
    pub payload_files: usize,
    pub verified: bool,
}
struct Prepared {
    manifest: Manifest,
    records: Records,
    content: BTreeMap<String, Payload>,
}
enum Payload {
    Bytes(Vec<u8>),
    Object(PathBuf),
}
fn rows<T: DeserializeOwned>(conn: &Connection, sql: &str) -> Result<Vec<T>> {
    let mut q = conn.prepare(sql)?;
    let mut r = q.query([])?;
    let mut out = Vec::new();
    while let Some(row) = r.next()? {
        ensure!(out.len() < MAX_ROWS, "too many records; filter games/dates");
        let raw: String = row.get(0)?;
        ensure!(raw.len() <= MAX_JSON as usize, "row too large");
        out.push(serde_json::from_str(&raw)?)
    }
    Ok(out)
}
fn changed(map: &BTreeMap<(String, String), i64>, k: &str, id: &str, since: Option<i64>) -> bool {
    since.is_none_or(|n| map.get(&(k.into(), id.into())).is_some_and(|x| *x > n))
}
fn filter_game(s: &Selection, g: Option<&str>) -> bool {
    g.map_or(s.game_ids.is_empty(), |g| s.game(g))
}
fn collect(db: &Database, root: &Path, sel: Selection, since: Option<i64>) -> Result<Prepared> {
    collect_with(db, root, sel, since, None)
}
fn scope_for(selection: &Selection, version: u32) -> Result<String> {
    let scope = selection.scope()?;
    Ok(if version == 2 {
        digest(format!("v2:{scope}").as_bytes())
    } else {
        scope
    })
}
fn collect_with(
    db: &Database,
    root: &Path,
    mut sel: Selection,
    since: Option<i64>,
    source: Option<&Path>,
) -> Result<Prepared> {
    sel.normalize()?;
    let conn = db.connection().unchecked_transaction()?;
    let (cursor,at):(i64,i64)=conn.query_row("SELECT COALESCE(MAX(seq),0),COALESCE(MAX(changed_at),0) FROM change_log WHERE entity!='transfer_receipt'",[],|r|Ok((r.get(0)?,r.get(1)?)))?;
    ensure!(
        since.is_none_or(|v| v >= 0 && v <= cursor),
        "cursor outside device history"
    );
    let mut changes = BTreeMap::new();
    if let Some(s) = since {
        let mut q=conn.prepare("SELECT entity,entity_id,MAX(seq) FROM change_log WHERE seq>?1 AND seq<=?2 AND entity!='transfer_receipt' GROUP BY entity,entity_id LIMIT 100001")?;
        for row in q.query_map(params![s, cursor], |r| {
            Ok((
                (r.get::<_, String>(0)?, r.get::<_, String>(1)?),
                r.get::<_, i64>(2)?,
            ))
        })? {
            let (key, v) = row?;
            changes.insert(key, v);
        }
        ensure!(
            changes.len() <= MAX_ROWS,
            "too many changes; use full export"
        );
    }
    let mut data=Records{games:rows::<Game>(&conn,"SELECT json_object('id',id,'title',title,'platform',platform,'enabled',json(CASE enabled WHEN 1 THEN 'true' ELSE 'false' END)) FROM games ORDER BY id")?.into_iter().filter(|x|sel.game(&x.id)).collect(),..Default::default()};
    ensure!(
        sel.game_ids
            .iter()
            .all(|id| data.games.iter().any(|g| &g.id == id)),
        "unknown game in selection"
    );
    data.installations=rows::<Installation>(&conn,"SELECT json_object('id',i.id,'game_id',i.game_id,'profile_id',NULLIF(d.profile_scope,'')) FROM installations i LEFT JOIN install_details d ON i.id=d.installation_id ORDER BY i.id")?.into_iter().filter(|x|sel.game(&x.game_id)).collect();
    data.products=rows::<Product>(&conn,"SELECT json_object('provider',provider,'product_id',product_id,'profile_id',NULLIF(scope,''),'game_id',game_id) FROM identities ORDER BY provider,product_id,scope")?.into_iter().filter(|x|sel.game(&x.game_id)).collect();
    if sel.sessions {
        data.sessions=rows::<Session>(&conn,"SELECT json_object('id',id,'game_id',game_id,'installation_id',installation_id,'start_ms',start_ms,'end_ms',end_ms,'observed_run_ms',run_ms,'foreground_observed_ms',foreground_ms,'foreground_known_ms',foreground_known_ms,'end_reason',end_reason) FROM sessions WHERE end_reason IS NOT NULL ORDER BY id")?.into_iter().filter(|x|sel.game(&x.game_id)&&sel.date(x.start_ms/1000)&&changed(&changes,"session",&x.id,since)).collect();
    }
    let mut content = BTreeMap::new();
    let root = root.canonicalize()?;
    let mut wanted = BTreeSet::new();
    if sel.media {
        let events=rows::<MediaEvent>(&conn,"SELECT json_object('id',id,'game_id',game_id,'asset_id',asset_id,'captured_at',captured_at,'time_source',time_source,'observed_at',observed_at) FROM capture_entries ORDER BY id")?;
        for event in events {
            if sel.game(&event.game_id)
                && sel.date(event.observed_at)
                && (changed(&changes, "media_event", &event.id, since)
                    || changed(&changes, "media", &event.asset_id, since))
            {
                wanted.insert(event.asset_id.clone());
                data.media_events.push(event);
            }
        }
    }
    if sel.saves {
        let mut versions=rows::<SaveVersion>(&conn,"SELECT json_object('id',id,'game_id',game_id,'source_id',source_id,'profile_id',profile_id,'installation_id',installation_id,'created_at',created_at,'file_count',file_count,'total_bytes',total_bytes,'files',json('[]')) FROM capture_versions ORDER BY id")?;
        for v in &mut versions {
            if !sel.game(&v.game_id)
                || !sel.date(v.created_at)
                || !changed(&changes, "save_version", &v.id, since)
            {
                continue;
            }
            let mut q=conn.prepare("SELECT relative_name,asset_id FROM capture_version_files WHERE version_id=?1 ORDER BY relative_name")?;
            for (index, f) in q.query_map([&v.id], |r| r.get::<_, String>(1))?.enumerate() {
                let asset_id = f?;
                wanted.insert(asset_id.clone());
                // Ordinal is stable within this immutable version, but the
                // original filename is never hashed into a public identifier.
                v.files.push(SaveFile {
                    id: deterministic_id(format!("{}:{}", v.id, index).as_bytes()),
                    asset_id,
                });
            }
            data.save_versions.push(v.clone());
        }
    }
    if sel.media || sel.saves {
        let assets=rows::<Asset>(&conn,"SELECT json_object('id',a.id,'game_id',a.game_id,'kind',a.kind,'sha256',a.sha256,'bytes',o.bytes,'created_at',a.created_at,'file_ext',a.file_ext,'installation_id',a.installation_id,'profile_id',a.profile_id,'session_id',a.session_id,'object',NULL,'thumbnail',NULL) FROM (SELECT * FROM media UNION ALL SELECT * FROM save_snapshots) a JOIN objects o ON a.game_id=o.game_id AND a.sha256=o.sha256 ORDER BY a.id")?;
        for mut a in assets {
            let is_media = matches!(a.kind.as_str(), "screenshot" | "recording" | "artwork");
            if !sel.game(&a.game_id)
                || !(wanted.contains(&a.id)
                    || (is_media
                        && sel.media
                        && sel.date(a.created_at)
                        && changed(&changes, "media", &a.id, since)))
            {
                continue;
            }
            if is_media && sel.media_files || !is_media && sel.save_files {
                ensure!(
                    a.bytes <= MAX_FILE,
                    "object exceeds 1 GiB per-entry limit; export indices instead"
                );
                let p = object_name(&a.game_id, &a.sha256);
                let path = archive::object_path(&root, &a.game_id, &a.sha256, false)?;
                content.insert(p.clone(), Payload::Object(path));
                a.object = Some(p);
            }
            if sel.thumbnails && a.kind == "screenshot" {
                let bytes: Option<Vec<u8>> = conn
                    .query_row(
                        "SELECT jpeg FROM capture_thumbnails WHERE game_id=?1 AND sha256=?2",
                        params![a.game_id, a.sha256],
                        |r| r.get(0),
                    )
                    .optional()?;
                if let Some(bytes) = bytes {
                    ensure!(
                        !bytes.is_empty() && bytes.len() <= 512 * 1024,
                        "invalid thumbnail"
                    );
                    let p = thumb_name(&a.game_id, &a.sha256);
                    content.insert(p.clone(), Payload::Bytes(bytes));
                    a.thumbnail = Some(p)
                }
            }
            data.assets.push(a)
        }
    }
    if sel.history {
        data.steam_history=rows::<SteamHistory>(&conn,"SELECT json_object('game_id',i.game_id,'profile_id',h.profile_id,'app_id',h.app_id,'cumulative_minutes',h.cumulative_minutes,'last_played_unix',h.last_played_unix,'observed_at',MAX(COALESCE(h.minutes_observed_at_unix,0),COALESCE(h.last_played_observed_at_unix,0))) FROM steam_history h LEFT JOIN identities i ON i.provider='Steam' AND i.scope='' AND i.product_id=CAST(h.app_id AS TEXT) ORDER BY h.profile_id,h.app_id")?.into_iter().filter(|x|filter_game(&sel,x.game_id.as_deref())&&sel.date(x.last_played_unix.unwrap_or(x.observed_at))&&(changed(&changes,"steam_history",&format!("{}:{}",x.profile_id,x.app_id),since)||x.game_id.as_deref().is_some_and(|g|changed(&changes,"game",g,since)))).collect();
        data.steam_builds=rows::<SteamBuild>(&conn,"SELECT DISTINCT json_object('game_id',i.game_id,'app_id',s.app_id,'build_id',s.build_id,'last_updated_unix',s.last_updated_unix,'observed_at',s.observed_at_unix) FROM steam_installations s LEFT JOIN identities i ON i.provider='Steam' AND i.scope='' AND i.product_id=CAST(s.app_id AS TEXT) ORDER BY 1")?.into_iter().filter(|x|filter_game(&sel,x.game_id.as_deref())&&sel.date(x.last_updated_unix.unwrap_or(x.observed_at))&&(changed(&changes,"steam_app",&x.app_id.to_string(),since)||x.game_id.as_deref().is_some_and(|g|changed(&changes,"game",g,since)))).collect();
        data.steam_shortcuts=rows::<SteamShortcut>(&conn,"SELECT json_object('game_id',i.game_id,'profile_id',s.profile_id,'shortcut_id',s.shortcut_id,'shortcut_game_id',s.shortcut_game_id,'title',s.title,'last_played_unix',s.last_played_unix,'observed_at',s.observed_at_unix) FROM steam_shortcuts s LEFT JOIN identities i ON i.provider='SteamShortcut' AND i.scope=s.profile_id AND i.product_id=s.shortcut_game_id ORDER BY s.profile_id,s.shortcut_id")?.into_iter().filter(|x|filter_game(&sel,x.game_id.as_deref())&&sel.date(x.last_played_unix.unwrap_or(x.observed_at))&&(changed(&changes,"steam_shortcut",&format!("{}:{}",x.profile_id,x.shortcut_id),since)||x.game_id.as_deref().is_some_and(|g|changed(&changes,"game",g,since)))).collect();
        data.steam_details=rows::<SteamDetails>(&conn,"SELECT json_object('game_id',i.game_id,'app_id',s.app_id,'title',json_extract(s.details_json,'$.title'),'developers',json(COALESCE(json_extract(s.details_json,'$.developers'),'[]')),'publishers',json(COALESCE(json_extract(s.details_json,'$.publishers'),'[]')),'genres',json(COALESCE(json_extract(s.details_json,'$.genres'),'[]')),'release_date',json_extract(s.details_json,'$.release_date'),'header_image',json_extract(s.details_json,'$.header_image'),'store_page',json_extract(s.details_json,'$.store_page'),'source',json_extract(s.details_json,'$.source'),'observed_at',s.observed_at) FROM steam_details s LEFT JOIN identities i ON i.provider='Steam' AND i.scope='' AND i.product_id=CAST(s.app_id AS TEXT) ORDER BY s.app_id")?.into_iter().filter(|x|filter_game(&sel,x.game_id.as_deref())&&sel.date(x.observed_at)&&(changed(&changes,"steam_details",&x.app_id.to_string(),since)||x.game_id.as_deref().is_some_and(|g|changed(&changes,"game",g,since)))).collect();
        data.legacy=rows::<Legacy>(&conn,"SELECT json_object('id',l.id,'game_id',i.game_id,'kind',l.kind,'title',l.title,'platform',l.platform,'product_id',l.product_id,'profile_id',l.profile_id,'start_unix',l.start_unix,'end_unix',l.end_unix,'cumulative_minutes',l.cumulative_minutes,'revision',l.revision,'imported_at',l.imported_at) FROM legacy_records l LEFT JOIN identities i ON i.provider=l.platform AND i.product_id=l.product_id AND i.scope='' ORDER BY l.id")?.into_iter().filter(|x|filter_game(&sel,x.game_id.as_deref())&&sel.date(x.start_unix.unwrap_or(x.imported_at))&&(changed(&changes,"legacy",&x.id,since)||x.game_id.as_deref().is_some_and(|g|changed(&changes,"game",g,since)))).collect();
    }
    let profiles = data
        .installations
        .iter()
        .filter_map(|x| x.profile_id.as_ref())
        .chain(data.products.iter().filter_map(|x| x.profile_id.as_ref()))
        .chain(data.assets.iter().filter_map(|x| x.profile_id.as_ref()))
        .chain(
            data.save_versions
                .iter()
                .filter_map(|x| x.profile_id.as_ref()),
        )
        .chain(data.steam_history.iter().map(|x| &x.profile_id))
        .chain(data.steam_shortcuts.iter().map(|x| &x.profile_id))
        .chain(data.legacy.iter().filter_map(|x| x.profile_id.as_ref()))
        .cloned()
        .collect::<BTreeSet<_>>();
    data.profiles = rows::<Profile>(
        &conn,
        "SELECT json_object('id',id,'provider',provider) FROM profiles ORDER BY id",
    )?
    .into_iter()
    .filter(|x| profiles.contains(&x.id))
    .collect();
    conn.commit()?;
    // The optional file contains only export-safe snapshots prepared by the desktop.
    // Achievements use source revisions, independent from the SQLite event cursor.
    let mut version = VERSION;
    let mut stamp = at;
    if let Some(path) = source {
        let mut rows: Vec<Sheet> =
            serde_json::from_slice(&read_limit(File::open(path)?, MAX_JSON)?)?;
        rows.retain(|sheet| sel.game(&sheet.game_id) && sel.date(sheet.read_at));
        rows.sort_by(|a, b| {
            (&a.game_id, &a.product_id, &a.profile_id).cmp(&(
                &b.game_id,
                &b.product_id,
                &b.profile_id,
            ))
        });
        for sheet in &mut rows {
            sheet.entries.sort_by(|a, b| a.id.cmp(&b.id));
            stamp = stamp.max(sheet.read_at);
        }
        data.achievements = Some(rows);
        version = 2;
    }
    content.insert("records.json".into(), Payload::Bytes(json(&data)?));
    let mut files = Vec::new();
    let mut total = 0u64;
    for (path, p) in &content {
        let (sha256, size) = match p {
            Payload::Bytes(b) => (digest(b), b.len() as u64),
            Payload::Object(path) => archive::hash_file(path)?,
        };
        ensure!(size <= MAX_FILE, "entry exceeds size limit");
        total = total.checked_add(size).context("package size overflow")?;
        files.push(Entry {
            path: path.clone(),
            sha256,
            size,
        });
    }
    ensure!(
        files.len() < MAX_ENTRIES && total <= MAX_PACKAGE - 2 * MAX_JSON,
        "package exceeds limits; filter games, dates or files"
    );
    let mut manifest = Manifest {
        format: FORMAT.into(),
        schema_version: version,
        package_id: String::new(),
        device_id: db.device_id().into(),
        snapshot_at_unix: stamp,
        kind: if since.is_some() {
            "delta".into()
        } else {
            "full".into()
        },
        scope_sha256: scope_for(&sel, version)?,
        selection: sel,
        from_cursor: since,
        through_cursor: cursor,
        files,
    };
    manifest.package_id = manifest_id(&manifest)?;
    validate_records(&manifest, &data)?;
    Ok(Prepared {
        manifest,
        records: data,
        content,
    })
}
fn manifest_id(m: &Manifest) -> Result<String> {
    let mut m = m.clone();
    m.package_id.clear();
    Ok(deterministic_id(&json(&m)?))
}
fn object_name(game: &str, sha: &str) -> String {
    format!("objects/{game}/{sha}")
}
fn thumb_name(game: &str, sha: &str) -> String {
    format!("thumbnails/{game}/{sha}.jpg")
}
fn label(s: &str, max: usize) -> bool {
    !s.trim().is_empty() && s.len() <= max && !s.chars().any(char::is_control)
}
fn allowed_entry(s: &str) -> bool {
    if s == "records.json" {
        return true;
    }
    let p = s.split('/').collect::<Vec<_>>();
    p.len() == 3
        && uuid(p[1])
        && ((p[0] == "objects" && hash(p[2]))
            || (p[0] == "thumbnails" && p[2].strip_suffix(".jpg").is_some_and(hash)))
}
fn validate_manifest(m: &Manifest) -> Result<()> {
    ensure!(
        m.format == FORMAT && matches!(m.schema_version, VERSION | 2),
        "unsupported exchange format/version"
    );
    let mut sel = m.selection.clone();
    sel.normalize()?;
    ensure!(
        m.selection == sel
            && m.scope_sha256 == scope_for(&sel, m.schema_version)?
            && uuid(&m.device_id)
            && uuid(&m.package_id)
            && m.package_id == manifest_id(m)?,
        "invalid package identity or scope"
    );
    ensure!(
        m.snapshot_at_unix >= 0
            && m.through_cursor >= 0
            && m.from_cursor
                .is_none_or(|x| x >= 0 && x <= m.through_cursor)
            && m.kind
                == if m.from_cursor.is_some() {
                    "delta"
                } else {
                    "full"
                },
        "invalid cursor"
    );
    ensure!(
        !m.files.is_empty() && m.files.len() < MAX_ENTRIES,
        "invalid file count"
    );
    let mut prior = "";
    let mut total = 0u64;
    for e in &m.files {
        ensure!(
            allowed_entry(&e.path)
                && prior < e.path.as_str()
                && hash(&e.sha256)
                && e.size > 0
                && e.size <= MAX_FILE,
            "invalid manifest entry"
        );
        prior = &e.path;
        total = total.checked_add(e.size).context("size overflow")?;
    }
    ensure!(
        total <= MAX_PACKAGE - 2 * MAX_JSON
            && m.files
                .iter()
                .any(|x| x.path == "records.json" && x.size <= MAX_JSON),
        "invalid package size or records"
    );
    Ok(())
}
fn validate_records(m: &Manifest, d: &Records) -> Result<()> {
    validate_manifest(m)?;
    ensure!(
        (m.schema_version == 2) == d.achievements.is_some(),
        "achievement version mismatch"
    );
    let count = d
        .achievements
        .iter()
        .flatten()
        .map(|r| 1 + r.entries.len())
        .sum::<usize>()
        + d.games.len()
        + d.installations.len()
        + d.profiles.len()
        + d.products.len()
        + d.sessions.len()
        + d.assets.len()
        + d.media_events.len()
        + d.save_versions.len()
        + d.steam_history.len()
        + d.steam_builds.len()
        + d.steam_shortcuts.len()
        + d.steam_details.len()
        + d.legacy.len()
        + d.save_versions.iter().map(|v| v.files.len()).sum::<usize>();
    ensure!(count <= MAX_ROWS, "too many records");
    let mut games = BTreeSet::new();
    let mut installations = BTreeMap::new();
    let mut profiles = BTreeSet::new();
    let mut products = BTreeSet::new();
    let mut sessions = BTreeMap::new();
    let mut assets = BTreeMap::new();
    let mut events = BTreeSet::new();
    let mut versions = BTreeSet::new();
    let mut used = BTreeSet::from(["records.json".to_owned()]);
    let manifest = m
        .files
        .iter()
        .map(|x| (&x.path, x))
        .collect::<BTreeMap<_, _>>();
    for g in &d.games {
        ensure!(
            uuid(&g.id)
                && games.insert(g.id.as_str())
                && m.selection.game(&g.id)
                && label(&g.title, 2000)
                && label(&g.platform, 2000),
            "invalid game record"
        )
    }
    ensure!(
        m.selection
            .game_ids
            .iter()
            .all(|x| games.contains(x.as_str())),
        "selected game missing"
    );
    for p in &d.profiles {
        ensure!(
            uuid(&p.id) && profiles.insert(p.id.as_str()) && label(&p.provider, 2000),
            "invalid profile"
        )
    }
    for i in &d.installations {
        ensure!(
            uuid(&i.id)
                && games.contains(i.game_id.as_str())
                && i.profile_id
                    .as_ref()
                    .is_none_or(|p| profiles.contains(p.as_str()))
                && installations.insert(i.id.as_str(), i).is_none(),
            "invalid installation"
        )
    }
    for p in &d.products {
        ensure!(
            label(&p.provider, 2000)
                && label(&p.product_id, 256)
                && games.contains(p.game_id.as_str())
                && p.profile_id
                    .as_ref()
                    .is_none_or(|p| profiles.contains(p.as_str()))
                && products.insert((&p.provider, &p.product_id, &p.profile_id)),
            "invalid product"
        )
    }
    let mut sheets = BTreeSet::new();
    let official: BTreeSet<_> = d
        .products
        .iter()
        .filter(|p| p.provider == "Steam")
        .map(|p| (&p.game_id, &p.product_id))
        .collect();
    for row in d.achievements.iter().flatten() {
        ensure!(
            official.contains(&(&row.game_id, &row.product_id))
                && row
                    .product_id
                    .parse::<u32>()
                    .is_ok_and(|x| x > 0 && x.to_string() == row.product_id)
                && uuid(&row.profile_id)
                && sheets.insert((&row.game_id, &row.product_id, &row.profile_id))
                && matches!(row.source.as_str(), "cache" | "server")
                && (1..=253402300799).contains(&row.read_at)
                && row.read_at <= m.snapshot_at_unix
                && m.selection.date(row.read_at)
                && (0..=row.read_at + 86400).contains(&row.observed_at)
                && row.earned <= row.total
                && row.total <= 100000
                && row.entries.len() <= 20000,
            "invalid achievement sheet"
        );
        let mut ids = BTreeSet::new();
        for e in &row.entries {
            let safe = |text: &str, limit| {
                label(text, limit) && !text.contains('\\') && !text.contains("://")
            };
            ensure!(
                safe(&e.id, 160)
                    && !e.id.contains(['/', ';', ':', '<', '>', '"'])
                    && !(e.id.len() >= 15 && e.id.bytes().all(|v| v.is_ascii_digit()))
                    && ids.insert(&e.id)
                    && safe(&e.name, 640)
                    && (e.description.is_empty() || safe(&e.description, 4096))
                    && matches!(e.state.as_str(), "unknown" | "locked" | "unlocked")
                    && (0..=row.read_at + 86400).contains(&e.observed_at)
                    && e.unlocked_at
                        .is_none_or(|v| e.state == "unlocked" && v > 0 && v <= row.read_at + 86400)
                    && (e.progress.is_empty()
                        || e.state == "locked"
                            && e.progress.len() <= 64
                            && e.progress
                                .bytes()
                                .all(|v| v.is_ascii_digit() || b"., /".contains(&v))),
                "invalid achievement"
            );
        }
        ensure!(
            !row.complete
                || (row.entries.len() == row.total as usize
                    && row.entries.iter().all(|x| x.state != "unknown")
                    && row.entries.iter().filter(|x| x.state == "unlocked").count()
                        == row.earned as usize),
            "unsupported completeness claim"
        );
    }
    for s in &d.sessions {
        ensure!(
            m.selection.sessions
                && uuid(&s.id)
                && games.contains(s.game_id.as_str())
                && installations
                    .get(s.installation_id.as_str())
                    .is_some_and(|i| i.game_id == s.game_id)
                && s.start_ms >= 0
                && s.end_ms >= s.start_ms
                && s.foreground_known_ms <= s.observed_run_ms
                && s.foreground_observed_ms <= s.foreground_known_ms
                && label(&s.end_reason, 128)
                && m.selection.date(s.start_ms / 1000)
                && sessions.insert(s.id.as_str(), s).is_none(),
            "invalid session"
        );
    }
    for a in &d.assets {
        let is_media = matches!(a.kind.as_str(), "screenshot" | "recording" | "artwork");
        ensure!(
            uuid(&a.id)
                && games.contains(a.game_id.as_str())
                && hash(&a.sha256)
                && a.bytes > 0
                && a.created_at >= 0
                && a.file_ext.len() <= 16
                && a.file_ext.bytes().all(|b| b.is_ascii_alphanumeric())
                && a.installation_id.as_ref().is_none_or(|id| installations
                    .get(id.as_str())
                    .is_some_and(|i| i.game_id == a.game_id
                        && i.profile_id
                            .as_ref()
                            .is_none_or(|p| a.profile_id.as_ref() == Some(p))))
                && a.profile_id
                    .as_ref()
                    .is_none_or(|p| profiles.contains(p.as_str()))
                && a.session_id.as_ref().is_none_or(|id| uuid(id)
                    && sessions
                        .get(id.as_str())
                        .is_none_or(|s| s.game_id == a.game_id
                            && a.installation_id.as_ref() == Some(&s.installation_id)))
                && assets.insert(a.id.as_str(), a).is_none()
                && (is_media && m.selection.media
                    || !is_media
                        && matches!(a.kind.as_str(), "save" | "config")
                        && m.selection.saves),
            "invalid asset"
        );
        if let Some(p) = &a.object {
            ensure!(
                (is_media && m.selection.media_files || !is_media && m.selection.save_files)
                    && p == &object_name(&a.game_id, &a.sha256)
                    && manifest
                        .get(p)
                        .is_some_and(|e| e.sha256 == a.sha256 && e.size == a.bytes),
                "invalid object reference"
            );
            used.insert(p.clone());
        }
        if let Some(p) = &a.thumbnail {
            ensure!(
                m.selection.thumbnails
                    && a.kind == "screenshot"
                    && p == &thumb_name(&a.game_id, &a.sha256)
                    && manifest.get(p).is_some_and(|e| e.size <= 512 * 1024),
                "invalid thumbnail reference"
            );
            used.insert(p.clone());
        }
    }
    for e in &d.media_events {
        ensure!(
            m.selection.media
                && uuid(&e.id)
                && events.insert(e.id.as_str())
                && assets
                    .get(e.asset_id.as_str())
                    .is_some_and(|a| a.game_id == e.game_id
                        && matches!(a.kind.as_str(), "screenshot" | "recording" | "artwork"))
                && e.captured_at.is_none_or(|x| x >= 0)
                && matches!(e.time_source.as_str(), "file_modified" | "steam_index")
                && e.observed_at >= 0
                && m.selection.date(e.observed_at),
            "invalid media event"
        )
    }
    let mut save_assets = BTreeSet::new();
    for v in &d.save_versions {
        ensure!(
            m.selection.saves
                && uuid(&v.id)
                && uuid(&v.source_id)
                && versions.insert(v.id.as_str())
                && games.contains(v.game_id.as_str())
                && v.profile_id
                    .as_ref()
                    .is_none_or(|p| profiles.contains(p.as_str()))
                && v.installation_id.as_ref().is_none_or(|id| installations
                    .get(id.as_str())
                    .is_some_and(|i| i.game_id == v.game_id))
                && v.created_at >= 0
                && m.selection.date(v.created_at)
                && v.file_count == v.files.len()
                && v.file_count > 0,
            "invalid save version"
        );
        let mut names = BTreeSet::new();
        let mut bytes = 0u64;
        for f in &v.files {
            let a = assets
                .get(f.asset_id.as_str())
                .context("missing save file asset")?;
            ensure!(
                uuid(&f.id)
                    && names.insert(&f.id)
                    && a.game_id == v.game_id
                    && a.profile_id == v.profile_id
                    && a.installation_id == v.installation_id
                    && matches!(a.kind.as_str(), "save" | "config"),
                "invalid save file"
            );
            bytes = bytes.checked_add(a.bytes).context("save bytes overflow")?;
            save_assets.insert(f.asset_id.as_str());
        }
        ensure!(bytes == v.total_bytes, "save size mismatch");
    }
    ensure!(
        d.assets
            .iter()
            .filter(|a| matches!(a.kind.as_str(), "save" | "config"))
            .all(|a| save_assets.contains(a.id.as_str())),
        "incomplete save asset export"
    );
    ensure!(
        m.selection.history
            || d.steam_history.is_empty()
                && d.steam_builds.is_empty()
                && d.steam_shortcuts.is_empty()
                && d.steam_details.is_empty()
                && d.legacy.is_empty(),
        "unexpected history"
    );
    let valid_game = |g: Option<&String>| {
        g.is_none_or(|g| games.contains(g.as_str()))
            && filter_game(&m.selection, g.map(String::as_str))
    };
    let mut hkeys = BTreeSet::new();
    for h in &d.steam_history {
        ensure!(
            h.app_id > 0
                && profiles.contains(h.profile_id.as_str())
                && valid_game(h.game_id.as_ref())
                && h.last_played_unix.is_none_or(|t| t >= 0)
                && h.observed_at >= 0
                && hkeys.insert((&h.profile_id, h.app_id))
                && m.selection
                    .date(h.last_played_unix.unwrap_or(h.observed_at)),
            "invalid history"
        )
    }
    for b in &d.steam_builds {
        ensure!(
            b.app_id > 0
                && valid_game(b.game_id.as_ref())
                && b.last_updated_unix.is_none_or(|t| t >= 0)
                && b.observed_at >= 0
                && m.selection
                    .date(b.last_updated_unix.unwrap_or(b.observed_at)),
            "invalid build history"
        )
    }
    let mut shortcut_keys = BTreeSet::new();
    for h in &d.steam_shortcuts {
        ensure!(
            profiles.contains(h.profile_id.as_str())
                && valid_game(h.game_id.as_ref())
                && h.shortcut_game_id == (((h.shortcut_id as u64) << 32) | 0x0200_0000).to_string()
                && label(&h.title, 2000)
                && h.last_played_unix.is_none_or(|x| x >= 0)
                && h.observed_at >= 0
                && shortcut_keys.insert((&h.profile_id, h.shortcut_id))
                && m.selection
                    .date(h.last_played_unix.unwrap_or(h.observed_at)),
            "invalid shortcut history"
        );
    }
    let mut detail_keys = BTreeSet::new();
    for x in &d.steam_details {
        let valid_header = x.header_image.as_deref().is_none_or(|raw| {
            let Ok(u) = url::Url::parse(raw) else {
                return false;
            };
            u.scheme() == "https"
                && u.username().is_empty()
                && u.password().is_none()
                && u.port().is_none()
                && u.query().is_none()
                && u.fragment().is_none()
                && u.host_str().is_some_and(|h| {
                    matches!(
                        h,
                        "shared.akamai.steamstatic.com"
                            | "shared.fastly.steamstatic.com"
                            | "cdn.akamai.steamstatic.com"
                            | "cdn.cloudflare.steamstatic.com"
                            | "cdn.fastly.steamstatic.com"
                            | "shared.steamstatic.com"
                    )
                })
                && (u
                    .path()
                    .starts_with(&format!("/store_item_assets/steam/apps/{}/", x.app_id))
                    || u.path().starts_with(&format!("/steam/apps/{}/", x.app_id)))
                && !raw.contains(['%', '\\', '@'])
                && [".jpg", ".jpeg", ".png", ".webp"]
                    .iter()
                    .any(|ext| u.path().to_ascii_lowercase().ends_with(ext))
        });
        ensure!(
            x.app_id > 0
                && valid_game(x.game_id.as_ref())
                && detail_keys.insert(x.app_id)
                && label(&x.title, 512)
                && [&x.developers, &x.publishers, &x.genres]
                    .into_iter()
                    .all(|v| v.len() <= 64 && v.iter().all(|s| label(s, 256)))
                && x.release_date.as_ref().is_none_or(|v| label(v, 128))
                && x.store_page == format!("https://store.steampowered.com/app/{}/", x.app_id)
                && x.source == "user_supplied_steam_store_response_unverified"
                && valid_header
                && x.observed_at >= 0
                && m.selection.date(x.observed_at),
            "invalid Steam store details"
        );
    }
    let mut lkeys = BTreeSet::new();
    for l in &d.legacy {
        ensure!(
            label(&l.id, 80)
                && l.id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
                && matches!(l.kind.as_str(), "session" | "library")
                && (l.kind == "session"
                    && l.start_unix.is_some()
                    && l.end_unix.is_some()
                    && l.cumulative_minutes.is_none()
                    || l.kind == "library" && l.start_unix.is_none() && l.end_unix.is_none())
                && lkeys.insert(&l.id)
                && valid_game(l.game_id.as_ref())
                && label(&l.title, 2000)
                && label(&l.platform, 2000)
                && l.product_id.as_ref().is_none_or(|x| label(x, 256))
                && l.profile_id
                    .as_ref()
                    .is_none_or(|p| profiles.contains(p.as_str()))
                && l.revision >= 0
                && l.imported_at >= 0
                && l.start_unix.is_none_or(|x| x >= 0)
                && l.end_unix.is_none_or(|x| x >= 0)
                && l.start_unix.zip(l.end_unix).is_none_or(|(a, b)| a <= b)
                && m.selection.date(l.start_unix.unwrap_or(l.imported_at)),
            "invalid legacy history"
        )
    }
    ensure!(
        used.len() == m.files.len() && m.files.iter().all(|x| used.contains(&x.path)),
        "unreferenced package entry"
    );
    Ok(())
}

fn report(m: &Manifest, d: &Records, sha256: String, bytes: u64) -> PackageReport {
    PackageReport {
        package_id: m.package_id.clone(),
        device_id: m.device_id.clone(),
        sha256,
        bytes,
        from_cursor: m.from_cursor,
        through_cursor: m.through_cursor,
        scope_sha256: m.scope_sha256.clone(),
        games: d.games.len(),
        sessions: d.sessions.len(),
        media: d
            .assets
            .iter()
            .filter(|x| matches!(x.kind.as_str(), "screenshot" | "recording" | "artwork"))
            .count(),
        save_versions: d.save_versions.len(),
        history: d.steam_history.len()
            + d.steam_builds.len()
            + d.steam_shortcuts.len()
            + d.steam_details.len()
            + d.legacy.len(),
        payload_files: m.files.len() - 1,
        verified: true,
    }
}
pub fn preview(
    db: &Database,
    root: &Path,
    selection: Selection,
    since: Option<i64>,
) -> Result<serde_json::Value> {
    let p = collect(db, root, selection, since)?;
    Ok(serde_json::json!({"manifest":p.manifest,"records":p.records}))
}
fn file_meta(file: &Path) -> Result<u64> {
    let m = fs::symlink_metadata(file)?;
    ensure!(
        m.is_file() && !m.file_type().is_symlink() && m.len() > 0 && m.len() <= MAX_PACKAGE,
        "invalid or oversized package file"
    );
    Ok(m.len())
}
fn read_limit<R: Read>(mut r: R, max: u64) -> Result<Vec<u8>> {
    let mut b = Vec::new();
    r.by_ref().take(max + 1).read_to_end(&mut b)?;
    ensure!(b.len() as u64 <= max, "entry exceeds limit");
    Ok(b)
}
fn hash_reader<R: Read>(mut r: R, limit: u64) -> Result<(String, u64)> {
    let mut h = Sha256::new();
    let mut n = 0u64;
    let mut b = [0u8; 65536];
    loop {
        let l = r.read(&mut b)?;
        if l == 0 {
            break;
        }
        n += l as u64;
        ensure!(n <= limit, "entry exceeds declared size");
        h.update(&b[..l]);
    }
    Ok((format!("{:x}", h.finalize()), n))
}
// Bound the central-directory allocation before the ZIP library parses it.
// Our v1 format deliberately forbids ZIP64, multi-disk, SFX and trailing data.
fn preflight_zip<R: Read + Seek>(r: &mut R) -> Result<()> {
    let bytes = r.seek(SeekFrom::End(0))?;
    ensure!((22..=MAX_PACKAGE).contains(&bytes), "invalid ZIP length");
    let tail_len = bytes.min(65557) as usize;
    r.seek(SeekFrom::End(-(tail_len as i64)))?;
    let mut tail = vec![0u8; tail_len];
    r.read_exact(&mut tail)?;
    let word = |b: &[u8]| u16::from_le_bytes([b[0], b[1]]);
    let dword = |b: &[u8]| u32::from_le_bytes([b[0], b[1], b[2], b[3]]);
    let i = (0..=tail_len - 22)
        .rev()
        .find(|&i| {
            tail.get(i..i + 4) == Some(b"PK\x05\x06")
                && i + 22 + word(&tail[i + 20..i + 22]) as usize == tail_len
        })
        .context("ZIP end record missing")?;
    let e = &tail[i..i + 22];
    let count = word(&e[10..12]) as usize;
    let size = dword(&e[12..16]) as u64;
    let start = dword(&e[16..20]) as u64;
    ensure!(
        word(&e[4..6]) == 0
            && word(&e[6..8]) == 0
            && word(&e[8..10]) as usize == count
            && (2..=MAX_ENTRIES).contains(&count)
            && size <= 16 * 1024 * 1024
            && start.checked_add(size) == Some(bytes - tail_len as u64 + i as u64),
        "unsupported or oversized ZIP directory"
    );
    r.seek(SeekFrom::Start(0))?;
    let mut magic = [0u8; 4];
    r.read_exact(&mut magic)?;
    ensure!(&magic == b"PK\x03\x04", "invalid ZIP start");
    r.seek(SeekFrom::Start(0))?;
    Ok(())
}
fn inspect_zip<R: Read + Seek>(mut r: R) -> Result<(Manifest, Records)> {
    preflight_zip(&mut r)?;
    let mut z = ZipArchive::new(r).context("invalid ZIP")?;
    ensure!(
        z.len() > 1 && z.len() <= MAX_ENTRIES,
        "invalid ZIP entry count"
    );
    let mut names = BTreeMap::new();
    let mut total = 0u64;
    for i in 0..z.len() {
        let f = z.by_index(i)?;
        let name = f.name().to_owned();
        ensure!(
            (name == "manifest.json" || allowed_entry(&name))
                && f.is_file()
                && !f.is_symlink()
                && f.enclosed_name().is_some()
                && matches!(
                    f.compression(),
                    CompressionMethod::Stored | CompressionMethod::Deflated
                )
                && f.size() > 0
                && f.size() <= MAX_FILE,
            "unsafe ZIP entry"
        );
        ensure!(
            names.insert(name, (i, f.size())).is_none(),
            "duplicate ZIP name"
        );
        total = total.checked_add(f.size()).context("ZIP size overflow")?;
        ensure!(total <= MAX_PACKAGE, "ZIP expanded size exceeds limit");
    }
    let (i, n) = *names.get("manifest.json").context("manifest missing")?;
    ensure!(n <= MAX_JSON, "manifest too large");
    let manifest: Manifest = serde_json::from_slice(&read_limit(z.by_index(i)?, MAX_JSON)?)?;
    validate_manifest(&manifest)?;
    ensure!(
        names.len() == manifest.files.len() + 1,
        "unexpected ZIP entries"
    );
    let mut records = None;
    for e in &manifest.files {
        let (i, n) = *names.get(&e.path).context("entry missing")?;
        ensure!(n == e.size, "entry size mismatch");
        let f = z.by_index(i)?;
        if e.path == "records.json" {
            let b = read_limit(f, MAX_JSON)?;
            ensure!(
                b.len() as u64 == e.size && digest(&b) == e.sha256,
                "records checksum mismatch"
            );
            records = Some(serde_json::from_slice(&b)?);
        } else {
            ensure!(
                hash_reader(f, e.size)? == (e.sha256.clone(), e.size),
                "entry checksum mismatch"
            )
        }
    }
    let records = records.context("missing records")?;
    validate_records(&manifest, &records)?;
    Ok((manifest, records))
}
pub fn inspect(path: &Path) -> Result<PackageReport> {
    let bytes = file_meta(path)?;
    let (before, n) = archive::hash_file(path)?;
    ensure!(n == bytes, "package changed");
    let (m, r) = inspect_zip(File::open(path)?)?;
    ensure!(
        archive::hash_file(path)? == (before.clone(), bytes),
        "package changed during validation"
    );
    Ok(report(&m, &r, before, bytes))
}
/// Publish newly written file without replacing an existing destination.
pub(crate) fn publish_new(tmp: &Path, dest: &Path) -> Result<()> {
    #[cfg(windows)]
    {
        use std::os::windows::ffi::OsStrExt;
        use windows_sys::Win32::Storage::FileSystem::MoveFileExW;
        let a = tmp
            .as_os_str()
            .encode_wide()
            .chain(Some(0))
            .collect::<Vec<_>>();
        let b = dest
            .as_os_str()
            .encode_wide()
            .chain(Some(0))
            .collect::<Vec<_>>();
        ensure!(
            unsafe { MoveFileExW(a.as_ptr(), b.as_ptr(), 0) } != 0,
            "atomic non-overwriting publish failed"
        );
    }
    #[cfg(not(windows))]
    {
        fs::hard_link(tmp, dest)
            .context("atomic non-overwriting publish requires filesystem hard link support")?;
        let _ = fs::remove_file(tmp);
    }
    Ok(())
}
fn write_zip(p: &Prepared, tmp: &Path) -> Result<()> {
    let mut z = ZipWriter::new(OpenOptions::new().write(true).create_new(true).open(tmp)?);
    let json_opt = SimpleFileOptions::default()
        .compression_method(CompressionMethod::Deflated)
        .unix_permissions(0o600);
    let data_opt = SimpleFileOptions::default()
        .compression_method(CompressionMethod::Stored)
        .unix_permissions(0o600);
    z.start_file("manifest.json", json_opt)?;
    z.write_all(&json(&p.manifest)?)?;
    for e in &p.manifest.files {
        let payload = p.content.get(&e.path).context("missing prepared content")?;
        match payload {
            Payload::Bytes(b) => {
                z.start_file(
                    &e.path,
                    if e.path == "records.json" {
                        json_opt
                    } else {
                        data_opt
                    },
                )?;
                z.write_all(b)?;
            }
            Payload::Object(path) => {
                archive::verify(path, &e.sha256, e.size)?;
                z.start_file(&e.path, data_opt)?;
                ensure!(
                    std::io::copy(&mut File::open(path)?.take(e.size + 1), &mut z)? == e.size,
                    "object changed during ZIP write"
                );
            }
        }
    }
    let f = z.finish()?;
    f.sync_all()?;
    Ok(())
}
/// Native UTF-8 envelope, no shell encoding or external runtime required.
pub fn export_json(
    db: &Database,
    root: &Path,
    destination: &Path,
    selection: Selection,
    since: Option<i64>,
) -> Result<PackageReport> {
    export_json_with(db, root, destination, selection, since, None)
}
pub fn export_json_with(
    db: &Database,
    root: &Path,
    destination: &Path,
    selection: Selection,
    since: Option<i64>,
    scores: Option<&Path>,
) -> Result<PackageReport> {
    ensure!(
        !selection.thumbnails && !selection.media_files && !selection.save_files,
        "JSON supports indexes only; omit --files or use ZIP"
    );
    let p = collect_with(db, root, selection, since, scores)?;
    let bytes = json(&serde_json::json!({"manifest": &p.manifest, "records": &p.records}))?;
    let parent = destination
        .parent()
        .filter(|x| !x.as_os_str().is_empty())
        .unwrap_or(Path::new("."))
        .canonicalize()?;
    ensure!(
        !parent.starts_with(root.canonicalize()?),
        "choose a folder outside managed storage"
    );
    let dest = parent.join(destination.file_name().context("invalid destination")?);
    let temp = parent.join(format!(".playlog-{}.partial", Uuid::new_v4()));
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&temp)?;
    let result = (|| -> Result<()> {
        file.write_all(&bytes)?;
        file.sync_all()?;
        drop(file);
        ensure!(
            read_limit(File::open(&temp)?, MAX_JSON)? == bytes,
            "JSON verification failed"
        );
        publish_new(&temp, &dest)
    })();
    if let Err(e) = result {
        let _ = fs::remove_file(temp);
        return Err(e);
    }
    Ok(report(
        &p.manifest,
        &p.records,
        digest(&bytes),
        bytes.len() as u64,
    ))
}

pub fn export(
    db: &Database,
    root: &Path,
    destination: &Path,
    selection: Selection,
    since: Option<i64>,
) -> Result<PackageReport> {
    export_with(db, root, destination, selection, since, None)
}
pub fn export_with(
    db: &Database,
    root: &Path,
    destination: &Path,
    selection: Selection,
    since: Option<i64>,
    scores: Option<&Path>,
) -> Result<PackageReport> {
    let prepared = collect_with(db, root, selection, since, scores)?;
    export_prepared(&prepared, root, destination, false)
}
fn export_prepared(p: &Prepared, root: &Path, dest: &Path, spool: bool) -> Result<PackageReport> {
    ensure!(
        fs::symlink_metadata(dest).is_err_and(|e| e.kind() == std::io::ErrorKind::NotFound),
        "destination already exists"
    );
    let parent = dest
        .parent()
        .filter(|x| !x.as_os_str().is_empty())
        .unwrap_or(Path::new("."))
        .canonicalize()?;
    let root = root.canonicalize()?;
    ensure!(
        !parent.starts_with(&root) || (spool && parent == root.join("outbox")),
        "portable export destination must be outside managed storage"
    );
    let dest = parent.join(dest.file_name().context("invalid destination")?);
    let temp = parent.join(format!(".playlog-{}.partial", Uuid::new_v4()));
    archive::check_space(
        &parent,
        p.manifest
            .files
            .iter()
            .map(|x| x.size)
            .sum::<u64>()
            .saturating_add(MAX_JSON),
    )?;
    let result = (|| -> Result<PackageReport> {
        write_zip(p, &temp)?;
        let checked = inspect(&temp)?;
        ensure!(
            checked.package_id == p.manifest.package_id,
            "ZIP verification failed"
        );
        publish_new(&temp, &dest)?;
        Ok(checked)
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temp);
    }
    result
}
/// Export named immutable package into an existing scoped sync folder.
pub fn export_named(
    db: &Database,
    root: &Path,
    folder: &Path,
    selection: Selection,
    since: Option<i64>,
) -> Result<PackageReport> {
    let p = collect(db, root, selection, since)?;
    let path = folder.join(format!("{}.zip", p.manifest.package_id));
    if fs::symlink_metadata(&path).is_ok() {
        let checked = inspect(&path)?;
        ensure!(
            checked.package_id == p.manifest.package_id,
            "existing package conflicts"
        );
        return Ok(checked);
    }
    export_prepared(&p, root, &path, false)
}
pub fn high_cursor(db: &Database) -> Result<i64> {
    Ok(db.connection().query_row(
        "SELECT COALESCE(MAX(seq),0) FROM change_log WHERE entity!='transfer_receipt'",
        [],
        |r| r.get(0),
    )?)
}
pub fn acknowledge(db: &mut Database, file: &Path, now: i64) -> Result<serde_json::Value> {
    let r = inspect(file)?;
    let newly = archive::record_receipt(db, &r.package_id, &r.sha256, "validated_package", now)?;
    Ok(
        serde_json::json!({"package_id":r.package_id,"new_receipt":newly,"verified":true,"imported":false}),
    )
}
pub fn receipts(db: &Database) -> Result<Vec<serde_json::Value>> {
    rows(db.connection(),"SELECT json_object('package_id',package_id,'sha256',sha256,'received_at_unix',received_at,'source',source) FROM transfer_receipts ORDER BY package_id")
}
/// Old journal records infer elapsed time as end-start. Map ONLY closed,
/// contiguous and whole-second observations, with no cumulative history.
pub fn legacy_events(
    db: &Database,
    root: &Path,
    mut selection: Selection,
    now: i64,
) -> Result<serde_json::Value> {
    selection.sessions = true;
    selection.media = false;
    selection.saves = false;
    selection.history = false;
    selection.thumbnails = false;
    selection.media_files = false;
    selection.save_files = false;
    let p = collect(db, root, selection, None)?;
    let mut events = Vec::new();
    let mut skipped = 0;
    for s in p.records.sessions {
        if s.start_ms % 1000 != 0
            || s.end_ms % 1000 != 0
            || s.observed_run_ms != (s.end_ms - s.start_ms) as u64
            || s.end_ms / 1000 > now.saturating_add(300)
        {
            skipped += 1;
            continue;
        }
        let g = p
            .records
            .games
            .iter()
            .find(|g| g.id == s.game_id)
            .context("missing game")?;
        let ids = p
            .records
            .products
            .iter()
            .filter(|p| p.game_id == s.game_id && p.provider == "Steam")
            .map(|p| p.product_id.as_str())
            .collect::<BTreeSet<_>>();
        events.push(serde_json::json!({"id":s.id,"title":g.title,"platform":g.platform,"device":p.manifest.device_id,"start":s.start_ms/1000,"end":s.end_ms/1000,"rev":0,"appId":if ids.len()==1{ids.iter().next().copied().unwrap_or("")}else{""},"deleted":false}));
    }
    Ok(
        serde_json::json!({"format":"legacy-event-preview","events":events,"skipped":skipped,"imported":false}),
    )
}

pub(crate) fn export_spool(
    db: &Database,
    root: &Path,
    selection: Selection,
    since: Option<i64>,
) -> Result<(PathBuf, PackageReport)> {
    let root = root.canonicalize()?;
    let folder = root.join("outbox");
    match fs::create_dir(&folder) {
        Ok(()) => {}
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {}
        Err(e) => return Err(e.into()),
    }
    ensure!(
        folder.canonicalize()? == folder
            && fs::symlink_metadata(&folder)?.is_dir()
            && !fs::symlink_metadata(&folder)?.file_type().is_symlink(),
        "outbox redirected"
    );
    let p = collect(db, &root, selection, since)?;
    let path = folder.join(format!("{}.zip", p.manifest.package_id));
    let report = if fs::symlink_metadata(&path).is_ok() {
        let r = inspect(&path)?;
        ensure!(r.package_id == p.manifest.package_id, "outbox conflict");
        r
    } else {
        export_prepared(&p, &root, &path, true)?
    };
    Ok((path, report))
}
