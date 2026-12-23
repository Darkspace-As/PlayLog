"""Persistent regional price observations, favorites and in-app price alerts."""
from contextlib import closing
import sqlite3
import time
import secrets
from playlog_core import store_catalog

INTERVAL=4*3600
LIMIT=200
RETRY=15*60

def init(c):
    c.executescript("""
    CREATE TABLE IF NOT EXISTS watches(
      appid INTEGER, region TEXT, name TEXT, image TEXT, added INTEGER,
      checked INTEGER DEFAULT 0, attempted INTEGER DEFAULT 0, failed INTEGER DEFAULT 0,
      generation TEXT NOT NULL, PRIMARY KEY(appid,region));
    CREATE TABLE IF NOT EXISTS price_history(
      appid INTEGER, region TEXT, stamp INTEGER, currency TEXT, amount INTEGER, label TEXT,
      PRIMARY KEY(appid,region,stamp));
    CREATE TABLE IF NOT EXISTS price_alerts(
      id INTEGER PRIMARY KEY AUTOINCREMENT, appid INTEGER, region TEXT, name TEXT, stamp INTEGER, currency TEXT,
      old INTEGER, new INTEGER, label TEXT, seen INTEGER DEFAULT 0);
    CREATE TABLE IF NOT EXISTS release_observations(
      appid INTEGER, region TEXT, coming INTEGER, release TEXT, stamp INTEGER,
      PRIMARY KEY(appid,region));
    CREATE TABLE IF NOT EXISTS release_alerts(
      id INTEGER PRIMARY KEY AUTOINCREMENT, appid INTEGER, region TEXT, name TEXT,
      stamp INTEGER, release TEXT, seen INTEGER DEFAULT 0, UNIQUE(appid,region));
    CREATE INDEX IF NOT EXISTS price_alert_seen ON price_alerts(seen,id);
    """)

def connect(db):
    c=sqlite3.connect(db,timeout=10)
    c.row_factory=sqlite3.Row
    return c

def identifier(appid,region):
    return store_catalog.appid(appid),store_catalog.region(region)

def data(c,app,region,history=False):
    watch=c.execute('select * from watches where appid=? and region=?',(app,region)).fetchone()
    if not watch:return None
    latest=c.execute('select stamp,currency,amount,label from price_history where appid=? and region=? order by stamp desc limit 1',(app,region)).fetchone()
    price=dict(latest) if latest else None
    low=c.execute('select amount,label from price_history where appid=? and region=? and currency=? order by amount,stamp limit 1',(app,region,price['currency'])).fetchone() if price else None
    out={k:watch[k] for k in ('appid','region','name','image','added','checked','failed')}
    release=c.execute('select coming,release,stamp from release_observations where appid=? and region=?',(app,region)).fetchone()
    out.update(price=price,lowest=dict(low) if low else None,comingSoon=bool(release['coming']) if release else None,release=release['release'] if release else '',releaseChecked=release['stamp'] if release else None)
    if history:
        # Last 365 days, at most 100 points. All-time observed low is separate.
        rows=c.execute('select stamp,currency,amount,label from price_history where appid=? and region=? and stamp>=? and currency=? order by stamp desc limit 100',
                       (app,region,int(time.time())-365*86400,price['currency'] if price else '')).fetchall()
        out['history']=[dict(r) for r in reversed(rows)]
    return out

def list_items(db):
    with closing(connect(db)) as c, c:
        keys=c.execute('select appid,region from watches order by added desc,appid').fetchall()
        return [data(c,*row) for row in keys]

def get(db,app,region):
    app,region=identifier(app,region)
    with closing(connect(db)) as c, c:return data(c,app,region,True)

def add(db,app,region,guard=None):
    app,region=identifier(app,region)
    current=get(db,app,region)
    game=None if current else store_catalog.details(app,region)
    with closing(connect(db)) as c, c:
        c.execute('begin immediate')
        if guard:guard(c)
        item=data(c,app,region,True)
        if item:return item
        # If an existing watch was removed concurrently, retry rather than fetching under the lock.
        if game is None:raise ValueError('watch changed')
        if c.execute('select count(*) from watches').fetchone()[0]>=LIMIT:raise ValueError('watch limit')
        stamp=int(time.time())
        c.execute('insert into watches(appid,region,name,image,added,generation) values(?,?,?,?,?,?)',
                  (app,region,game['name'],game['image'],stamp,secrets.token_hex(16)))
        observe(c,app,region,game,stamp)
        return data(c,app,region,True)

def remove(db,app,region,guard=None):
    app,region=identifier(app,region)
    with closing(connect(db)) as c, c:
        c.execute('begin immediate')
        if guard:guard(c)
        c.execute('delete from watches where appid=? and region=?',(app,region))
        c.execute('delete from price_history where appid=? and region=?',(app,region))
        c.execute('delete from price_alerts where appid=? and region=?',(app,region))
        c.execute('delete from release_observations where appid=? and region=?',(app,region))
        c.execute('delete from release_alerts where appid=? and region=?',(app,region))

def observe(c,app,region,game,stamp):
    coming=game.get('coming_soon')
    if type(coming) is bool:
        old=c.execute('select coming from release_observations where appid=? and region=?',(app,region)).fetchone()
        release=game.get('release','')
        if not isinstance(release,str):release=''
        release=release[:100]
        c.execute('insert or replace into release_observations values(?,?,?,?,?)',(app,region,int(coming),release,stamp))
        if old and old[0]==1 and not coming:
            c.execute('insert or ignore into release_alerts(appid,region,name,stamp,release) values(?,?,?,?,?)',(app,region,game['name'],stamp,release))
    amount,currency=game.get('amount'),game.get('currency')
    c.execute('update watches set name=?,image=?,checked=?,attempted=?,failed=? where appid=? and region=?',
              (game['name'],game['image'],stamp,stamp,int(amount is None or currency is None),app,region))
    if type(amount) is not int or currency is None:return
    previous=c.execute('select stamp,currency,amount from price_history where appid=? and region=? order by stamp desc limit 1',(app,region)).fetchone()
    # Record changes and at least one observation per UTC day. Different currency
    # observations never create a cross-currency price drop.
    label=game.get('price') or f'{currency} {amount/100:.2f}'
    if not previous or previous['currency']!=currency or previous['amount']!=amount or previous['stamp']//86400!=stamp//86400:
        stamp=max(stamp,previous['stamp']+1) if previous else stamp
        c.execute('insert into price_history values(?,?,?,?,?,?)',(app,region,stamp,currency,amount,label))
        if previous and previous['currency']==currency and amount<previous['amount']:
            c.execute('insert into price_alerts(appid,region,name,stamp,currency,old,new,label) values(?,?,?,?,?,?,?,?)',
                      (app,region,game['name'],stamp,currency,previous['amount'],amount,label))

def refresh_one(db):
    stamp=int(time.time())
    with closing(connect(db)) as c, c:
        c.execute('begin immediate')
        row=c.execute('select * from watches where checked<=? and attempted<=? order by attempted limit 1',(stamp-INTERVAL,stamp-RETRY)).fetchone()
        if not row:return False
        app,region,generation=row['appid'],row['region'],row['generation']
        c.execute('update watches set attempted=? where appid=? and region=?',(stamp,app,region))
    try: game=store_catalog.details(app,region)
    except (store_catalog.Unavailable,store_catalog.Throttled):
        with closing(connect(db)) as c, c:
            c.execute('update watches set failed=1 where appid=? and region=? and generation=?',(app,region,generation))
        return False
    with closing(connect(db)) as c, c:
        c.execute('begin immediate')
        row=c.execute('select generation from watches where appid=? and region=?',(app,region)).fetchone()
        if row and row[0]==generation:observe(c,app,region,game,int(time.time()))
    return True

def alerts(db):
    with closing(connect(db)) as c, c:
        unread=c.execute('select count(*) from price_alerts where seen=0').fetchone()[0]
        rows=c.execute('select * from price_alerts order by id desc limit 100').fetchall()
        releases=c.execute('select * from release_alerts order by id desc limit 100').fetchall()
        release_unread=c.execute('select count(*) from release_alerts where seen=0').fetchone()[0]
        return {'unread':unread,'entries':[dict(r,seen=bool(r['seen'])) for r in rows],
                'releaseUnread':release_unread,'releases':[dict(r,seen=bool(r['seen'])) for r in releases]}

def mark_seen(db,through,guard=None):
    if type(through) is not int or not 0<=through<2**63:raise ValueError('alert id')
    with closing(connect(db)) as c, c:
        c.execute('BEGIN IMMEDIATE')
        if guard:guard(c)
        c.execute('update price_alerts set seen=1 where id<=?',(through,))


def mark_release_seen(db,through,guard=None):
    if type(through) is not int or not 0<=through<2**63:raise ValueError('alert id')
    with closing(connect(db)) as c, c:
        c.execute('BEGIN IMMEDIATE')
        if guard:guard(c)
        c.execute('update release_alerts set seen=1 where id<=?',(through,))
