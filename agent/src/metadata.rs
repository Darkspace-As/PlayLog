//! Explicit offline import of a user's saved Steam Store AppDetails response.
//! This does not authenticate the file, make network requests or establish ownership.
use crate::storage::Database;
use anyhow::{ensure, Result};
use rusqlite::params;
use serde::Serialize;
use serde_json::Value;
use std::{fs::File, io::Read, path::Path};
#[derive(Debug, Serialize)]
pub struct Details {
    pub app_id: u32,
    pub title: String,
    pub developers: Vec<String>,
    pub publishers: Vec<String>,
    pub genres: Vec<String>,
    pub release_date: Option<String>,
    pub header_image: Option<String>,
    pub store_page: String,
    pub source: &'static str,
}
fn text(v: &Value, max: usize) -> Option<String> {
    v.as_str()
        .filter(|s| !s.trim().is_empty() && s.len() <= max && !s.chars().any(char::is_control))
        .map(str::to_owned)
}
fn list(v: Option<&Value>) -> Vec<String> {
    v.and_then(Value::as_array)
        .into_iter()
        .flatten()
        .take(64)
        .filter_map(|s| text(s, 256))
        .collect()
}
fn parse(id: u32, v: &Value) -> Option<Details> {
    let data = v.get("data")?;
    if v.get("success")?.as_bool() != Some(true)
        || data.get("steam_appid")?.as_u64() != Some(id as u64)
    {
        return None;
    }
    let title = text(data.get("name")?, 512)?;
    let path = format!("/store_item_assets/steam/apps/{id}/");
    let old_path = format!("/steam/apps/{id}/");
    let header_image = data
        .get("header_image")
        .and_then(|v| text(v, 2048))
        .and_then(|url| {
            let clean = url.split_once('?').map_or(url.as_str(), |(path, _)| path);
            let rest = clean.strip_prefix("https://")?;
            let (host, rest) = rest.split_once('/')?;
            let allowed = [
                "shared.akamai.steamstatic.com",
                "shared.fastly.steamstatic.com",
                "cdn.akamai.steamstatic.com",
                "cdn.cloudflare.steamstatic.com",
                "cdn.fastly.steamstatic.com",
                "shared.steamstatic.com",
            ];
            let p = format!("/{rest}");
            // Only a Steam CDN image hint for the same app. Do not fetch it.
            (allowed.contains(&host)
                && (p.starts_with(&path) || p.starts_with(&old_path))
                && !p.contains("..")
                && !p.contains(['\\', '#', '@', '%'])
                && [".jpg", ".jpeg", ".png", ".webp"]
                    .iter()
                    .any(|ext| p.to_ascii_lowercase().ends_with(ext)))
            .then(|| clean.to_owned())
        });
    let genres = data
        .get("genres")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .take(64)
        .filter_map(|x| x.get("description").and_then(|v| text(v, 128)))
        .collect();
    Some(Details {
        app_id: id,
        title,
        developers: list(data.get("developers")),
        publishers: list(data.get("publishers")),
        genres,
        release_date: data
            .get("release_date")
            .and_then(|x| x.get("date"))
            .and_then(|v| text(v, 128)),
        header_image,
        store_page: format!("https://store.steampowered.com/app/{id}/"),
        source: "user_supplied_steam_store_response_unverified",
    })
}
#[derive(Debug, Serialize)]
pub struct Import {
    pub imported: usize,
    pub skipped: usize,
}
pub fn import(db: &mut Database, path: &Path, now: i64) -> Result<Import> {
    let meta = std::fs::metadata(path)?;
    ensure!(
        path.extension()
            .is_some_and(|x| x.eq_ignore_ascii_case("json"))
            && meta.is_file()
            && meta.len() <= 16 * 1024 * 1024,
        "select a saved Steam Store JSON response"
    );
    let mut raw = Vec::new();
    File::open(path)?
        .take(16 * 1024 * 1024 + 1)
        .read_to_end(&mut raw)?;
    ensure!(raw.len() <= 16 * 1024 * 1024, "metadata file exceeds limit");
    let data: Value =
        serde_json::from_slice(raw.strip_prefix(&[0xef, 0xbb, 0xbf]).unwrap_or(&raw))?;
    let object = data
        .as_object()
        .ok_or_else(|| anyhow::anyhow!("invalid Steam Store response"))?;
    ensure!(object.len() <= 10_000 && now >= 0, "invalid metadata batch");
    let tx = db
        .connection_mut()
        .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
    let mut result = Import {
        imported: 0,
        skipped: 0,
    };
    for (key, v) in object {
        if let Some(details) = key
            .parse::<u32>()
            .ok()
            .filter(|x| *x > 0)
            .and_then(|id| parse(id, v))
        {
            result.imported+=tx.execute("INSERT INTO steam_details VALUES(?1,?2,?3) ON CONFLICT(app_id) DO UPDATE SET details_json=excluded.details_json,observed_at=excluded.observed_at WHERE excluded.observed_at>=steam_details.observed_at",params![details.app_id,serde_json::to_string(&details)?,now])?;
        } else {
            result.skipped += 1;
        }
    }
    tx.commit()?;
    Ok(result)
}
#[derive(Debug, Serialize)]
pub struct Stored {
    pub details: Value,
    pub linked_game_id: Option<String>,
    pub observed_at_unix: i64,
}
pub fn catalog(db: &Database) -> Result<Vec<Stored>> {
    let mut q=db.connection().prepare("SELECT s.details_json,i.game_id,s.observed_at FROM steam_details s LEFT JOIN identities i ON i.provider='Steam' AND i.product_id=CAST(s.app_id AS TEXT) AND i.scope='' ORDER BY s.app_id")?;
    let mut out = Vec::new();
    let mut rows = q.query([])?;
    while let Some(row) = rows.next()? {
        let raw: String = row.get(0)?;
        out.push(Stored {
            details: serde_json::from_str(&raw)?,
            linked_game_id: row.get(1)?,
            observed_at_unix: row.get(2)?,
        });
    }
    Ok(out)
}
