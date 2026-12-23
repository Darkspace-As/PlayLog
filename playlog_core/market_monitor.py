"""Observed Steam online-player trend, independent of personal playtime."""
from contextlib import closing
import sqlite3
import time
from playlog_core import store_catalog

BUCKET=900
RETENTION=14*86400
LIMIT=300
TARGET=1800
RETRY=300

def init(c):
    c.executescript("""
    CREATE TABLE IF NOT EXISTS market_apps(
      appid INTEGER PRIMARY KEY, checked INTEGER NOT NULL DEFAULT 0,
      players INTEGER, attempted INTEGER NOT NULL DEFAULT 0, failed INTEGER NOT NULL DEFAULT 0);
    CREATE TABLE IF NOT EXISTS market_samples(
      appid INTEGER NOT NULL, bucket INTEGER NOT NULL, stamp INTEGER NOT NULL,
      players INTEGER NOT NULL, PRIMARY KEY(appid,bucket));
    CREATE INDEX IF NOT EXISTS market_samples_time ON market_samples(bucket);
    """)

def connect(db):
    c=sqlite3.connect(db,timeout=10)
    c.row_factory=sqlite3.Row
    return c

def prune(c,now):
    c.execute('delete from market_samples where bucket<?',(now-RETENTION,))
    # Watched titles take precedence; evict only the oldest untracked titles.
    over=c.execute('select max(0,count(*)-?) from market_apps',(LIMIT,)).fetchone()[0]
    if over:
        ids=c.execute('select appid from market_apps where appid not in (select appid from watches) order by max(checked,attempted) limit ?',(over,)).fetchall()
        c.executemany('delete from market_apps where appid=?',ids)
        c.executemany('delete from market_samples where appid=?',ids)

def record(db,ident,result):
    now=int(time.time())
    stamp=result.get('checked')
    players=result.get('players')
    if type(stamp) is not int or not 0<stamp<=now+30 or stamp<now-RETENTION or type(players) is not int or players<0:
        raise store_catalog.Unavailable()
    with closing(connect(db)) as c, c:
        c.execute('begin immediate')
        c.execute("""insert into market_apps(appid,checked,players,attempted,failed) values(?,?,?,?,0)
            on conflict(appid) do update set checked=excluded.checked,players=excluded.players,
            attempted=max(market_apps.attempted,excluded.attempted),failed=0
            where excluded.checked>=market_apps.checked""",(ident,stamp,players,now))
        # Peak among actual observations in this 15-minute bucket. Cache hits
        # retain their original retrieval timestamp and do not fabricate points.
        c.execute("""insert into market_samples values(?,?,?,?)
            on conflict(appid,bucket) do update set stamp=excluded.stamp,players=excluded.players
            where excluded.players>market_samples.players""",(ident,stamp//BUCKET*BUCKET,stamp,players))
        prune(c,now)

def failed(db,ident):
    with closing(connect(db)) as c, c:
        c.execute('begin immediate')
        stamp=int(time.time())
        c.execute("""insert into market_apps(appid,attempted,failed) values(?,?,1)
            on conflict(appid) do update set attempted=excluded.attempted,failed=1""",(ident,stamp))
        prune(c,stamp)

def read(db,ident):
    now=int(time.time())
    with closing(connect(db)) as c, c:
        row=c.execute('select * from market_apps where appid=?',(ident,)).fetchone()
        points=c.execute('select stamp,players from market_samples where appid=? and bucket>=? order by stamp',(ident,now-7*86400)).fetchall()
        daily=c.execute('select max(players) from market_samples where appid=? and stamp>=?',(ident,now-86400)).fetchone()[0]
        # One point per hour for chart display; no interpolation. Retain the
        # timestamp of the actual observation selected for that hour.
        hours={}
        for p in points:
            key=p['stamp']//3600
            if key not in hours or p['players']>hours[key]['players']:hours[key]=dict(p)
    return dict(appid=ident,players=row['players'] if row else None,checked=row['checked'] if row and row['checked'] else None,
                stale=not row or bool(row['failed']) or row['checked']<now-180,peak24=daily,
                peak7=max((p['players'] for p in points),default=None),history=list(hours.values()),source='Steam',tracked=bool(row))

def activity(db,ident):
    ident=store_catalog.appid(ident)
    try:record(db,ident,store_catalog.players(ident))
    except (store_catalog.Throttled,store_catalog.Unavailable):
        failed(db,ident)
    return read(db,ident)

def refresh_one(db):
    now=int(time.time())
    with closing(connect(db)) as c, c:
        c.execute('begin immediate')
        # A single game can be watched in several regions; player counts are global.
        row=c.execute("""select w.appid from (select distinct appid from watches) w
            left join market_apps m on w.appid=m.appid
            where coalesce(m.checked,0)<=? and coalesce(m.attempted,0)<=?
            order by coalesce(m.attempted,0),w.appid limit 1""",(now-TARGET,now-RETRY)).fetchone()
        if not row:return False
        ident=row[0]
        c.execute("""insert into market_apps(appid,attempted) values(?,?)
            on conflict(appid) do update set attempted=excluded.attempted""",(ident,now))
    activity(db,ident)
    return True

def followed(db):
    with closing(connect(db)) as c, c:
        rows=c.execute("""select w.appid,max(w.name) name,max(w.image) image,m.players,m.checked,
            coalesce(m.failed,0) failed from watches w
            left join market_apps m on w.appid=m.appid group by w.appid
            order by m.players desc,w.appid""").fetchall()
    now=int(time.time())
    return [dict(appid=r['appid'],name=r['name'],image=r['image'],players=r['players'],
                 checked=r['checked'] or None,stale=r['players'] is None or bool(r['failed']) or (r['checked'] or 0)<now-3600) for r in rows]
