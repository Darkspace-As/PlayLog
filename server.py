"""Single-owner sync service. Run behind a TLS reverse proxy."""
from contextlib import closing
import archive_history, threading
from playlog_core import presence, game_groups, steam_login, steam_achievements, store_catalog, watchlist, device_access, market_monitor, player_journal, game_metadata
import os, sqlite3, json, secrets, time, re
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer as _ThreadingHTTPServer
import web_shell
from journal_schema import validate, clean_event, EVENT_FIELDS, LIBRARY_FIELDS
from urllib.parse import urlsplit, parse_qs

class ThreadingHTTPServer(_ThreadingHTTPServer):
    # Browsers request the shell's scripts and styles in bursts. Set the
    # backlog before server_activate() calls listen(), preserving larger defaults.
    request_queue_size = max(_ThreadingHTTPServer.request_queue_size, 64)


DB = os.getenv("DB", "playlog.db")
KEY = os.environ["PLAYLOG_KEY"]
if len(KEY)<24 or not KEY.isascii():
    raise ValueError("Set a random ASCII PLAYLOG_KEY (24+ characters)")
with closing(sqlite3.connect(DB)) as db, db:
    db.execute("CREATE TABLE IF NOT EXISTS mobile_snapshots(id TEXT PRIMARY KEY,revision INTEGER NOT NULL,saved INTEGER NOT NULL,body BLOB NOT NULL)")
    game_groups.init(db)
    watchlist.init(db)
    market_monitor.init(db)
    device_access.init(db)
    presence.init(db)
    player_journal.init(db)
    db.execute("CREATE TABLE IF NOT EXISTS events(seq INTEGER PRIMARY KEY, id TEXT, body TEXT)")
    archive_history.init(db)
    db.execute("""CREATE TABLE IF NOT EXISTS linked_steam(
        uid TEXT PRIMARY KEY, generation TEXT, synced INTEGER, attempted INTEGER,
        games INTEGER, failed INTEGER, automatic INTEGER DEFAULT 1)""")
    db.execute("""CREATE TABLE IF NOT EXISTS steam_profiles(
        uid TEXT PRIMARY KEY, name TEXT NOT NULL, avatar TEXT NOT NULL, checked INTEGER NOT NULL)""")
    db.execute("CREATE INDEX IF NOT EXISTS history ON events(id,seq)")
    db.execute("CREATE TABLE IF NOT EXISTS archive_meta (key TEXT PRIMARY KEY,value TEXT NOT NULL)")
    db.execute("INSERT OR IGNORE INTO archive_meta VALUES('id',?)",(secrets.token_hex(16),))
    db.execute("""CREATE TABLE IF NOT EXISTS library_sources(
        platform TEXT, account TEXT, source TEXT, synced INTEGER, games INTEGER,
        PRIMARY KEY(platform,account,source))""")
    db.execute("CREATE TABLE IF NOT EXISTS gog_public_players(account TEXT PRIMARY KEY,username TEXT NOT NULL,player TEXT)")
    db.execute("""CREATE TABLE IF NOT EXISTS steam_activity(
        uid TEXT NOT NULL, appid TEXT NOT NULL, minutes INTEGER,
        recent INTEGER, last_played INTEGER, PRIMARY KEY(uid,appid))""")
    db.execute("""CREATE TABLE IF NOT EXISTS achievement_cache(
        uid TEXT, appid TEXT, generation TEXT, stamp INTEGER, body TEXT,
        PRIMARY KEY(uid,appid))""")

class WriteRejected(Exception):
    def __init__(self,status,error):
        self.status,self.error=status,error

def import_library(items,guard=None):
    if not isinstance(items,list) or len(items)>100: raise ValueError()
    changed=0
    with closing(sqlite3.connect(DB,timeout=10)) as c, c:
        c.execute('BEGIN IMMEDIATE')
        if guard:guard(c)
        return write_games(c,items)

def write_games(c,items):
    changed=0
    for raw in items:
        # Activity is written only from verified account refreshes, never generic imports.
        item=clean_event(raw,library=True)
        if item.get('kind')!='library' or not item['id'].startswith('lib-') or item['start'] or item['end']: raise ValueError()
        if not isinstance(item.get('appId',''),str): raise ValueError()
        if 'minutes' in item and (type(item['minutes'])!=int or not 0<=item['minutes']<=100000000): raise ValueError()
        if item.get('platform') in ('Epic','GOG') and item.get('appId'):
            from library_sync import records
            item['id']=records([item],item.get('account',''))[0]['id']
        row=c.execute('select body from events where id=? order by seq desc limit 1',(item['id'],)).fetchone()
        if row:
            prior=json.loads(row[0])
            if prior.get('kind')!='library': raise ValueError()
            if prior.get('deleted'): continue
            # A metadata-only source must not erase an existing cover or playtime.
            if not item.get('cover') and prior.get('cover'):
                item['cover']=prior['cover']
            item={**prior,**item}
            if item==prior: continue
        c.execute('insert into events(id,body) values(?,?)',(item['id'],json.dumps(item)))
        changed+=1
    return changed

def library_snapshot(payload,guard=None):
    """Commit a confirmed, non-empty metadata snapshot and its receipt together.
    Neither a browser read nor Heroic's cache proves account identity or ownership.
    The alias is user-selected; missing games do not remove previous records.
    """
    from library_sync import records
    if not isinstance(payload,dict): raise ValueError()
    source=payload['source']
    account=payload['account']
    raw=payload['games']
    if source not in ('web-login','heroic'): raise ValueError()
    if not isinstance(account,str) or not account.strip() or len(account)>120: raise ValueError()
    account=account.strip()
    if not isinstance(raw,list) or not 0<len(raw)<=10000: raise ValueError()
    allowed={'Epic','GOG'} if source=='web-login' else {'Epic','GOG','Amazon Games'}
    clean=[]
    for g in raw:
        if not isinstance(g,dict): raise ValueError()
        platform,title,app=g['platform'],g['title'],g['appId']
        cover=g.get('cover','')
        if platform not in allowed or not isinstance(title,str) or not title.strip() or len(title)>300: raise ValueError()
        if not isinstance(app,str) or not app.strip() or len(app)>256: raise ValueError()
        if not isinstance(cover,str) or len(cover)>2000 or (cover and not cover.startswith('https://')): raise ValueError()
        # Only publish metadata; ignore tokens, paths, minutes and per-row account overrides.
        clean.append(dict(platform=platform,title=title,appId=app,cover=cover))
    batch=records(clean,account)
    counts={}
    for item in batch: counts[item['platform']]=counts.get(item['platform'],0)+1
    if source=='web-login' and len(counts)!=1: raise ValueError()
    stamp=int(time.time())
    with closing(sqlite3.connect(DB,timeout=15)) as c, c:
        c.execute('BEGIN IMMEDIATE')
        if guard:guard(c)
        changed=write_games(c,batch)
        for platform,count in counts.items():
            c.execute("""insert into library_sources values(?,?,?,?,?)
                         on conflict(platform,account,source) do update set
                         synced=excluded.synced,games=excluded.games""",
                      (platform,account,source,stamp,count))
    return dict(changed=changed,games=len(batch),synced=stamp)

_gog_read_lock=threading.Lock()
def gog_public_import(value,guard=None):
    """Read provider data on the server, not client-supplied playtime.
    A single complete response is committed with its source and identity.
    """
    from library_sync import gog_username,public_gog_games,records
    if not isinstance(value,dict) or set(value)!={'profile'}:raise ValueError()
    owner=gog_username(value['profile'])
    account='GOG:'+owner.casefold()
    if len(account)>120:raise ValueError()
    if not _gog_read_lock.acquire(blocking=False):raise WriteRejected(429,'gog_busy')
    try:
        # No network while holding a database write transaction.
        rows,player=public_gog_games(owner)
        batch=records(rows,account)
        stamp=int(time.time())
        with closing(sqlite3.connect(DB,timeout=15)) as c, c:
            c.execute('BEGIN IMMEDIATE')
            if guard:guard(c)
            previous=c.execute('SELECT player FROM gog_public_players WHERE account=?',(account,)).fetchone()
            if previous and previous[0] and previous[0]!=player:
                raise WriteRejected(409,'gog_player_changed')
            if not previous:
                # Keep legacy/manual account identities separate; do not claim
                # someone else's existing records under a colliding alias.
                existing=c.execute("SELECT 1 FROM library_sources WHERE platform='GOG' AND account=? AND source!='gog-public'",(account,)).fetchone()
                if existing or c.execute("SELECT 1 FROM events WHERE json_extract(body,'$.platform')='GOG' AND json_extract(body,'$.account')=? LIMIT 1",(account,)).fetchone():
                    raise WriteRejected(409,'gog_account_conflict')
            c.execute('INSERT INTO gog_public_players VALUES(?,?,?) ON CONFLICT(account) DO UPDATE SET username=excluded.username,player=coalesce(excluded.player,gog_public_players.player)',(account,owner,player))
            for item in batch:
                prior=c.execute('SELECT body FROM events WHERE id=? ORDER BY seq DESC LIMIT 1',(item['id'],)).fetchone()
                if prior:
                    old=json.loads(prior[0])
                    # Do not undo a corrected display title or chosen cover.
                    item['title']=old.get('title') or item['title']
                    if old.get('cover'):item['cover']=old['cover']
            changed=write_games(c,batch)
            c.execute("""INSERT INTO library_sources VALUES('GOG',?,'gog-public',?,?)
                ON CONFLICT(platform,account,source) DO UPDATE SET synced=excluded.synced,games=excluded.games""",(account,stamp,len(batch)))
        return dict(account=account,games=len(batch),changed=changed,synced=stamp,withMinutes=sum('minutes' in r for r in rows))
    finally:_gog_read_lock.release()

def library_sources():
    with closing(sqlite3.connect(DB)) as c, c:
        c.row_factory=sqlite3.Row
        rows=[]
        for r in c.execute("select s.platform,s.account,s.source,s.synced,s.games,p.username as profile from library_sources s left join gog_public_players p on s.platform='GOG' and s.source='gog-public' and s.account=p.account order by s.platform,s.account,s.synced desc,s.source"):
            values=dict(r)
            if values['profile'] is None:values.pop('profile')
            rows.append(values)
        return rows

def archive_id(c):
    return c.execute("select value from archive_meta where key='id'").fetchone()[0]

# A local archive is an additive copy, not a newer revision of server data.
# Keep server edits and tombstones, and make retries safe after a lost response.
def import_archive(payload,headers=None,guard=None):
    from library_sync import records
    raw=payload['rows']
    target=payload['archiveId']
    personal=payload.get('personal')
    if personal is not None:player_journal.validate_bundle(personal)
    if not isinstance(raw,list) or len(raw)>10000 or not raw and (personal is None or not (personal['profiles'] or personal['shelves'])): raise ValueError()
    if not isinstance(target,str) or not re.fullmatch('[a-f0-9]{32}',target):raise ValueError()
    fields=('id','title','platform','device','start','end','account','note','status','cover','achievement','appId','kind','minutes')
    def normalized(item):
        return {k:v for k,v in item.items() if k not in ('rev','deleted') and v not in (None,'')}
    batch={}
    for source in raw:
        if not isinstance(source,dict) or source.get('deleted',False) is not False:raise ValueError()
        item={key:source[key] for key in fields if key in source and source[key] is not None}
        item['rev']=0
        validate(item)
        kind=item.get('kind')
        if kind=='library':
            if not item['id'].startswith('lib-') or item['start'] or item['end']:raise ValueError()
            account=item.get('account','')
            item['id']=records([item],account)[0]['id']
            if 'minutes' in item and (type(item['minutes'])!=int or not 0<=item['minutes']<=100000000):raise ValueError()
        elif kind is not None or item['id'].startswith('lib-') or 'minutes' in item:raise ValueError()
        if item.get('cover','') and not item['cover'].startswith('https://'):raise ValueError()
        if item['id'] in batch and normalized(batch[item['id']])!=normalized(item):raise ValueError()
        batch[item['id']]=item
    counts=dict(added=0,existing=0,retained=0,total=len(batch))
    with closing(sqlite3.connect(DB,timeout=15)) as c, c:
        c.execute('begin immediate')
        if guard:guard(c)
        if archive_id(c)!=target:return 409,{}
        if headers is not None and not archive_history.matches(c,headers):return 412,dict(error='history_changed')
        if personal is not None:counts['personal']=player_journal.import_bundle(c,personal)
        for uid,item in batch.items():
            prior=c.execute('select body from events where id=? order by seq desc limit 1',(uid,)).fetchone()
            if prior:
                old=json.loads(prior[0])
                counts['existing' if not old.get('deleted') and normalized(old)==normalized(item) else 'retained']+=1
            else:
                c.execute('insert into events(id,body) values(?,?)',(uid,json.dumps(item)))
                counts['added']+=1
    return 200,counts

def replace_steam_activity(c,uid,batch):
    # Replace only the latest successful snapshot. Missing fields remain NULL;
    # a game absent from this snapshot keeps its library/history but no current activity.
    c.execute('delete from steam_activity where uid=?',(uid,))
    for row in batch:
        appid=row.get('appId','')
        if row.get('platform')!='Steam' or row.get('account')!=uid:raise ValueError()
        if not isinstance(appid,str) or not re.fullmatch('[1-9][0-9]{0,9}',appid) or int(appid)>4294967295:continue
        def number(name,lo,hi):
            value=row.get(name)
            if value is not None and (type(value) is not int or not lo<=value<=hi):raise ValueError()
            return value
        c.execute('insert into steam_activity values(?,?,?,?,?)',
                  (uid,appid,number('minutes',0,100000000),number('steamRecentMinutes',0,20160),number('steamLastPlayed',1,4102444800)))

def steam_activity(appid=None):
    with closing(sqlite3.connect(DB)) as c, c:
        c.row_factory=sqlite3.Row
        c.execute('begin')
        accounts=c.execute('select uid,synced,failed,automatic from linked_steam order by uid').fetchall()
        query='select appid as appId,minutes,recent as recentMinutes,last_played as lastPlayed from steam_activity where uid=?'
        return [dict(a,entries=[dict(x) for x in c.execute(query+(' and appid=?' if appid is not None else '')+' order by appid',
                                                          (a['uid'],appid) if appid is not None else (a['uid'],))]) for a in accounts]

refresh_lock = threading.Lock()

def save_steam_profile(c,uid,profile,stamp):
    if profile:
        c.execute("""insert into steam_profiles values(?,?,?,?)
                     on conflict(uid) do update set name=excluded.name,avatar=excluded.avatar,checked=excluded.checked""",
                  (uid,profile['name'],profile['avatar'],stamp))

def link_steam(batch,uid=None,profile=None,check=None,expiry=None):
    uid=uid or (batch[0]['account'] if batch else '')
    if not re.fullmatch('[0-9]{17}',uid) or (batch and any(x['account']!=uid or x['platform']!='Steam' for x in batch)): raise ValueError()
    stamp=int(time.time())
    with closing(sqlite3.connect(DB,timeout=15)) as c, c:
        c.execute('BEGIN IMMEDIATE')
        if (expiry is not None and expiry<time.monotonic()) or (check is not None and not check()):
            raise ValueError('login no longer valid')
        if batch:
            changed=write_games(c,batch)
            replace_steam_activity(c,uid,batch)
            c.execute("""insert into linked_steam(uid,generation,synced,attempted,games,failed)
                         values(?,?,?,?,?,0) on conflict(uid) do update set
                         generation=excluded.generation,synced=excluded.synced,
                         attempted=excluded.attempted,games=excluded.games,failed=0""",
                      (uid,secrets.token_hex(16),stamp,stamp,len(batch)))
        else:
            changed=0
            # A verified identity is connected even when Steam hides the library.
            # A failed re-login must not overwrite a successful snapshot.
            c.execute("""insert into linked_steam(uid,generation,synced,attempted,games,failed)
                         values(?,?,0,?,0,1) on conflict(uid) do update set
                         generation=excluded.generation,attempted=excluded.attempted,failed=1""",
                      (uid,secrets.token_hex(16),stamp))
        save_steam_profile(c,uid,profile,stamp)
        return changed

def accounts():
    with closing(sqlite3.connect(DB)) as c, c:
        c.row_factory=sqlite3.Row
        return [dict(row) for row in c.execute(
            """select a.uid,a.synced,a.attempted,a.games,a.failed,a.automatic,
                      p.name,p.avatar,p.checked as profileChecked
               from linked_steam a left join steam_profiles p on p.uid=a.uid order by a.uid""")]

def refresh_steam(uid,scheduled=False,guard=None):
    with refresh_lock:
        with closing(sqlite3.connect(DB,timeout=15)) as c, c:
            old=c.execute('select generation,automatic,attempted from linked_steam where uid=?',(uid,)).fetchone()
            if not old: return 404
            if scheduled and (not old[1] or old[2]+21600>time.time()): return 204
            try:
                result=steam_login.read_account(uid)
                batch=result['games']
                c.execute('BEGIN IMMEDIATE')
                if guard:guard(c)
                current=c.execute('select generation,automatic from linked_steam where uid=?',(uid,)).fetchone()
                if not current or current[0]!=old[0] or (scheduled and not current[1]): return 409
                stamp=int(time.time())
                save_steam_profile(c,uid,result['profile'],stamp)
                if not batch:
                    c.execute('update linked_steam set attempted=?,failed=1 where uid=?',(stamp,uid))
                    return 502
                write_games(c,batch)
                replace_steam_activity(c,uid,batch)
                c.execute('update linked_steam set attempted=?,synced=?,failed=0,games=? where uid=?',
                          (stamp,stamp,len(batch),uid))
                return 200
            except WriteRejected:
                raise
            except Exception:
                c.rollback()
                c.execute('BEGIN IMMEDIATE')
                if guard:guard(c)
                c.execute('update linked_steam set attempted=?,failed=1 where uid=? and generation=?',
                          (int(time.time()),uid,old[0]))
                return 502

# Cache is separate from journal events: achievement snapshots must never add playtime.
achievement_lock = threading.Lock()

def achievement_snapshot(uid,appid):
    if not os.getenv('STEAM_WEB_KEY'):
        return 503,{}
    from library_sync import records
    identity=records([dict(title='Steam',platform='Steam',appId=appid)],uid)[0]['id']
    with achievement_lock:
        with closing(sqlite3.connect(DB)) as c, c:
            link=c.execute('select generation from linked_steam where uid=?',(uid,)).fetchone()
            game=c.execute('select body from events where id=? order by seq desc limit 1',(identity,)).fetchone()
            if not link or not game or json.loads(game[0]).get('deleted'):
                return 404,{}
            generation=link[0]
            cached=c.execute('select stamp,body from achievement_cache where uid=? and appid=? and generation=?',
                             (uid,appid,generation)).fetchone()
        if cached and cached[0]+300>time.time():
            return 200,dict(entries=json.loads(cached[1]),updated=cached[0],stale=False)
        try:
            result=steam_achievements.fetch(uid,appid,os.environ['STEAM_WEB_KEY'])
        except Exception:
            # Keep a previously confirmed snapshot, explicitly labelled stale.
            with closing(sqlite3.connect(DB)) as c, c:
                current=c.execute('select generation from linked_steam where uid=?',(uid,)).fetchone()
            if current != link: return 409,{}
            return (200,dict(entries=json.loads(cached[1]),updated=cached[0],stale=True)) if cached else (502,{})
        stamp=int(time.time())
        with closing(sqlite3.connect(DB)) as c, c:
            c.execute('begin immediate')
            current=c.execute('select generation from linked_steam where uid=?',(uid,)).fetchone()
            if current != link: return 409,{}
            c.execute('insert or replace into achievement_cache values(?,?,?,?,?)',
                      (uid,appid,generation,stamp,json.dumps(result,ensure_ascii=False)))
        return 200,dict(entries=result,updated=stamp,stale=False)


def price_scheduler():
    while True:
        try: watchlist.refresh_one(DB)
        except Exception: print('Price scheduler: temporarily unavailable',flush=True)
        time.sleep(30)

def market_scheduler():
    while True:
        try: market_monitor.refresh_one(DB)
        except Exception: print("Market scheduler: temporarily unavailable",flush=True)
        time.sleep(15)

def scheduler():
    while True:
        try:
            for account in accounts():
                if account['automatic'] and account['attempted']+21600<=time.time():
                    refresh_steam(account['uid'],True)
        except sqlite3.Error:
            print('Account scheduler: database unavailable',flush=True)
        time.sleep(60)

class API(BaseHTTPRequestHandler):
    def reply(self,status,obj,mime='application/json',headers=None):
        data=obj if isinstance(obj,bytes) else json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type",mime)
        self.send_header("Content-Length",str(len(data)))
        self.send_header("Cache-Control","no-store")
        self.send_header("Referrer-Policy","no-referrer")
        self.send_header("Content-Security-Policy","default-src 'self'; connect-src 'self' https://raw.githubusercontent.com; img-src https: data:; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'")
        for name,value in (headers or {}).items(): self.send_header(name,value)
        self.end_headers()
        self.wfile.write(data)

    def authorized(self):
        self.principal=None
        header=self.headers.get('Authorization','')
        if secrets.compare_digest(header.encode(),('Bearer '+KEY).encode()):
            self.principal='owner'
        elif header.startswith('Bearer '):
            self.principal=device_access.authenticate(DB,header[7:])
        return self.principal is not None

    def guard_archive(self,c):
        expected=self.headers.get('X-PlayLog-Archive')
        if expected is not None and archive_id(c)!=expected:
            self.reply(412,dict(error='archive_changed'));return False
        if not archive_history.matches(c,self.headers):
            self.reply(412,dict(error='history_changed'));return False
        return True

    def write_guard(self,c):
        # Must be invoked only after BEGIN IMMEDIATE, on the writer's connection.
        if self.principal!='owner' and not c.execute(
            'select 1 from devices where id=? and revoked=0',(self.principal,)).fetchone():
            raise WriteRejected(403,'device_revoked')
        expected=self.headers.get('X-PlayLog-Archive')
        if expected is not None and archive_id(c)!=expected:
            raise WriteRejected(412,'archive_changed')
        if not archive_history.matches(c,self.headers):
            raise WriteRejected(412,'history_changed')

    def mobile_snapshot(self):
        # Private copies of the owner's local data, separate from server events.
        if self.principal!='owner':return self.reply(403,{})
        if not all(self.headers.get(k) for k in ('X-PlayLog-Archive','X-PlayLog-Cursor','X-PlayLog-Checkpoint')):
            return self.reply(412,dict(error='missing_archive_proof'))
        match=re.fullmatch(r'/mobile/snapshots/([0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12})',self.path)
        uid=match[1] if match else None
        if self.command=='GET':
            with closing(sqlite3.connect(DB,timeout=15)) as c, c:
                c.execute('BEGIN')
                if not self.guard_archive(c):return
                if self.path=='/mobile/snapshots':
                    rows=c.execute('select id,revision,saved from mobile_snapshots order by saved desc,id')
                    return self.reply(200,[dict(id=i,revision=r,saved=t) for i,r,t in rows])
                row=c.execute('select body from mobile_snapshots where id=?',(uid,)).fetchone()
            return self.reply(200,row[0]) if row else self.reply(404,{})
        if not uid:return self.reply(404,{})
        try:
            length=int(self.headers['Content-Length'])
            revision=int(self.headers['X-PlayLog-Revision'])
            if not 0<length<=24_000_000 or not 0<=revision<2**63-1:raise ValueError()
            raw=self.rfile.read(length)
            def object_fields(pairs):
                item=dict(pairs)
                if len(item)!=len(pairs) or any(name.lower() in {
                    'authorization','password','secret','cookie','cookies','token','key','access_token','refresh_token'
                } for name in item):raise ValueError()
                return item
            packet=json.loads(raw,object_pairs_hook=object_fields)
            if (set(packet)!={'format','version','device','accounts','rows','personal'} or
                packet['format']!='playlog-mobile' or type(packet['version']) is not int or packet['version']!=1 or
                packet['device']!=uid or not isinstance(packet['accounts'],list) or len(packet['accounts'])>200 or
                not isinstance(packet['rows'],list) or len(packet['rows'])>100000 or
                not isinstance(packet['personal'],dict) or packet['personal'].get('format')!='playlog-personal' or
                not all(isinstance(packet['personal'].get(field),list) for field in ('profiles','shelves'))):
                raise ValueError()
            for account in packet['accounts']:
                if (not isinstance(account,dict) or
                    set(account)-{'uid','site','alias','nickname','remoteName','externalID','portrait','games','selected','lastRead','lastImport'} or
                    not re.fullmatch('[0-9a-f]{64}',account['uid']) or not isinstance(account['games'],list) or
                    not isinstance(account['selected'],list) or not account['alias'] or not account['site']):raise ValueError()
            if len({a['uid'] for a in packet['accounts']})!=len(packet['accounts']):raise ValueError()
            if len({r['id'] for r in packet['rows']})!=len(packet['rows']):raise ValueError()
        except (ValueError,TypeError,KeyError,UnicodeError,RecursionError):
            return self.reply(400,dict(error='invalid_snapshot'))
        with closing(sqlite3.connect(DB,timeout=15)) as c, c:
            c.execute('BEGIN IMMEDIATE')
            self.write_guard(c)
            previous=c.execute('select revision from mobile_snapshots where id=?',(uid,)).fetchone()
            if revision!=(previous[0] if previous else 0):return self.reply(409,dict(error='snapshot_changed'))
            if not previous and c.execute('select count(*) from mobile_snapshots').fetchone()[0]>=24:
                return self.reply(409,dict(error='device_limit'))
            c.execute('insert or replace into mobile_snapshots(id,revision,saved,body) values(?,?,?,?)',
                      (uid,revision+1,int(time.time()),raw))
        return self.reply(200,dict(id=uid,revision=revision+1))

    def device_routes(self):
        if self.path=='/devices/me':
            return self.reply(200,{'owner':self.principal=='owner','id':self.principal})
        if self.principal!='owner':return self.reply(403,{})
        if self.command=='GET' and self.path=='/devices':
            return self.reply(200,device_access.listing(DB))
        if self.command=='POST' and self.path in ('/devices/issue','/devices/revoke'):
            try:
                n=int(self.headers['Content-Length'])
                if not 0<n<=1024:raise ValueError()
                x=json.loads(self.rfile.read(n))
                if self.path=='/devices/issue':return self.reply(200,device_access.issue(DB,x['name'],guard=self.write_guard))
                return self.reply(200 if device_access.revoke(DB,x['id'],guard=self.write_guard) else 404,{})
            except (KeyError,ValueError,TypeError):return self.reply(400,{})
        return self.reply(404,{})

    def log_request(self,code="-",size="-"):
        self.log_message("%s %s %s",self.command,self.path.split("?")[0],code)

    def login_result(self,ok,games=None):
        heading='Steam 连接成功' if ok else 'Steam 登录未完成'
        description=(f'已读取 {games} 款游戏，可以返回 PlayLog。' if games is not None else '账号已连接。游戏库暂不可读取，返回 PlayLog 后可直接重试，无需重新登录。') if ok else '请返回 PlayLog 后重新登录。原有档案已保留。'
        body=f'<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>{heading}</title><style>body{{font:16px system-ui;margin:10vh auto;padding:24px;max-width:420px;color:#17272e;background:#eef5f5}}a{{display:inline-block;background:#137779;color:white;padding:13px 20px;border-radius:13px;text-decoration:none}}</style><h1>{heading}</h1><p>{description}</p><a href="/">返回 PlayLog 网页</a><p>手机 App 用户可关闭此网页。</p></html>'
        return self.reply(200 if ok else 400,body.encode(),'text/html; charset=utf-8')

    def do_GET(self):
        if self.path.startswith('/steam/return?'):
            query=self.path.split('?',1)[1]
            try:
                result=steam_login.finish(query)
            except Exception:
                return self.login_result(False)
            token=parse_qs(query)['state'][0]
            try:
                batch=result["games"]
                count=link_steam(batch,uid=result["uid"],profile=result["profile"],check=result["check"],expiry=result["expiry"])
            except Exception:
                steam_login.complete(token,'failed')
                return self.login_result(False)
            games=len(batch) if batch is not None else None
            steam_login.complete(token,'success',games=games,libraryAvailable=batch is not None,changed=count)
            return self.login_result(True,games)

        shell=web_shell.asset(self.path)
        if shell is not None:
            data,mime=shell
            return self.reply(200,data,mime)
        if not self.authorized(): return self.reply(401,{})
        with closing(sqlite3.connect(DB)) as c, c:
            if not self.guard_archive(c):return
        if self.path=='/mobile/snapshots' or self.path.startswith('/mobile/snapshots/'):return self.mobile_snapshot()
        if self.path=='/devices' or self.path.startswith('/devices/'):return self.device_routes()
        if self.path.startswith('/store/') or self.path.startswith('/watch/'):
            try:
                parsed=urlsplit(self.path)
                values=parse_qs(parsed.query,keep_blank_values=True,max_num_fields=12)
                if any(len(v)!=1 for v in values.values()):raise ValueError()
                q={k:v[0] for k,v in values.items()}
                route=parsed.path
                if route=='/store/browse':return self.reply(200,store_catalog.browse(q.get('region','cn'),q.get('q','')))
                if route=='/store/details':return self.reply(200,store_catalog.details(q['id'],q.get('region','cn')))
                if route=='/store/deck':return self.reply(200,store_catalog.deck(q['id'],q.get('region','cn')))
                if route=='/store/activity':return self.reply(200,market_monitor.activity(DB,q['id']))
                if route=='/store/followed':return self.reply(200,market_monitor.followed(DB))
                if route=='/store/news':return self.reply(200,store_catalog.news(q['id']))
                if route=='/store/players':return self.reply(200,store_catalog.players(q['id']))
                if route=='/store/reviews':return self.reply(200,store_catalog.reviews(q['id'],q.get('language','all'),q.get('order','0'),q.get('cursor','*'),q.get('kind','0'),int(q.get('days','0'))))
                if route=='/watch/list':return self.reply(200,watchlist.list_items(DB))
                if route=='/watch/item':return self.reply(200,watchlist.get(DB,q['id'],q['region']))
                if route=='/watch/alerts':return self.reply(200,watchlist.alerts(DB))
                return self.reply(404,{})
            except (ValueError,KeyError,TypeError): return self.reply(400,{})
            except store_catalog.Throttled:return self.reply(429,{})
            except store_catalog.Unavailable:return self.reply(502,{})
        status_match=re.fullmatch(r'/steam/status\?attempt=([a-zA-Z0-9_-]{20,80})',self.path)
        if status_match:
            result=steam_login.outcome(status_match[1],self.principal)
            return self.reply(200,result) if result else self.reply(404,{})
        if self.path in ('/personal/profiles','/personal/achievements','/personal/shelves','/personal/bundle'):
            with closing(sqlite3.connect(DB)) as c, c:
                c.execute('BEGIN')
                if not self.guard_archive(c):return
                reader={'profiles':player_journal.listing,'achievements':player_journal.achievements,'shelves':player_journal.shelves,'bundle':player_journal.bundle}[self.path.rsplit('/',1)[1]]
                return self.reply(200,reader(c))
        if self.path.startswith('/personal/metadata?'):
            try:
                q=parse_qs(urlsplit(self.path).query,max_num_fields=4,strict_parsing=True)
                if set(q)!= {'platform','appId'} or any(len(v)!=1 for v in q.values()):raise ValueError()
                platform,app=q['platform'][0],q['appId'][0]
                if len(platform)>120 or len(app)>256:raise ValueError()
                return self.reply(200,game_metadata.metadata(platform,app))
            except game_metadata.Missing:return self.reply(404,dict(error='no_confirmed_metadata'))
            except store_catalog.Throttled:return self.reply(429,{})
            except store_catalog.Unavailable:return self.reply(502,{})
            except (ValueError,TypeError,KeyError):return self.reply(400,{})
        if self.path=='/presence': return self.reply(200,presence.listing(DB))
        if self.path=='/game-groups': return self.reply(200,game_groups.get(DB))
        if self.path=='/steam/accounts': return self.reply(200,accounts())
        if self.path=='/steam/activity': return self.reply(200,steam_activity())
        if self.path.startswith('/steam/activity?'):
            match=re.fullmatch(r'/steam/activity\?appId=([1-9][0-9]{0,9})',self.path)
            if not match or int(match[1])>4294967295:return self.reply(400,{})
            return self.reply(200,steam_activity(match[1]))
        if self.path=='/library/sources': return self.reply(200,library_sources())
        if self.path=='/archive/info':
            with closing(sqlite3.connect(DB)) as c, c:
                c.execute('BEGIN')
                if not self.guard_archive(c):return
                return self.reply(200,dict(id=archive_id(c),**archive_history.get(c)))
        achievement=re.fullmatch(r'/steam/([0-9]{17})/achievements/([1-9][0-9]{0,9})',self.path)
        if achievement and int(achievement[2])<=4294967295:
            status,result=achievement_snapshot(*achievement.groups())
            return self.reply(status,result)
        match=re.fullmatch(r'/events\?after=([0-9]{1,18})',self.path)
        if not match: return self.reply(404,{})
        with closing(sqlite3.connect(DB)) as c, c:
            c.execute('BEGIN')
            if not self.guard_archive(c):return
            after=int(match[1])
            proof=archive_history.get(c,after)
            if proof is None:return self.reply(412,dict(error='history_changed'))
            rows=list(c.execute('SELECT seq,body FROM events WHERE seq>? ORDER BY seq LIMIT 500',(after,)))
            checkpoint=archive_history.get(c,rows[-1][0]) if rows else proof
            self.reply(200,[dict(json.loads(b),rev=s) for s,b in rows],headers=archive_history.headers(checkpoint))

    def do_POST(self):
        try:self.post_routes()
        except WriteRejected as error:self.reply(error.status,dict(error=error.error))

    def post_routes(self):
        if not self.authorized(): return self.reply(401,{})
        with closing(sqlite3.connect(DB)) as c, c:
            if not self.guard_archive(c):return
        if self.path=='/mobile/snapshots' or self.path.startswith('/mobile/snapshots/'):return self.mobile_snapshot()
        if self.path=='/devices' or self.path.startswith('/devices/'):return self.device_routes()
        if self.path in ('/personal/profiles','/personal/shelves','/personal/import'):
            try:
                n=int(self.headers['Content-Length'])
                if not 0<n<=(8000000 if self.path=='/personal/import' else 131072):raise ValueError()
                value=json.loads(self.rfile.read(n))
                with closing(sqlite3.connect(DB,timeout=15)) as c, c:
                    c.execute('BEGIN IMMEDIATE')
                    self.write_guard(c)
                    if self.path.endswith('profiles'):status,result=player_journal.put(c,value)
                    elif self.path.endswith('shelves'):status,result=player_journal.replace_shelves(c,value)
                    else:status,result=200,player_journal.import_bundle(c,value)
                return self.reply(status,result)
            except (ValueError,TypeError,KeyError,UnicodeError):return self.reply(400,{})
        if self.path=='/presence':
            try:
                n=int(self.headers['Content-Length'])
                if not 0<n<=262144: raise ValueError()
                status=presence.update(DB,self.principal,json.loads(self.rfile.read(n)),guard=self.write_guard)
                return self.reply(status,{})
            except (ValueError,TypeError,KeyError,UnicodeError):
                return self.reply(400,{})
        if self.path=='/game-groups':
            try:
                n=int(self.headers['Content-Length'])
                if not 0<n<=2000000: raise ValueError()
                status,result=game_groups.replace(DB,json.loads(self.rfile.read(n)),guard=self.write_guard)
                return self.reply(status,result)
            except (ValueError,TypeError,KeyError,UnicodeError):
                return self.reply(400,{})
        if self.path in ('/watch/add','/watch/remove','/watch/seen','/watch/release-seen'):
            try:
                n=int(self.headers['Content-Length'])
                if not 0<n<=2048:raise ValueError()
                x=json.loads(self.rfile.read(n))
                if self.path=='/watch/add':return self.reply(200,watchlist.add(DB,x['id'],x['region'],guard=self.write_guard))
                if self.path=='/watch/remove':watchlist.remove(DB,x['id'],x['region'],guard=self.write_guard)
                elif self.path=='/watch/release-seen':watchlist.mark_release_seen(DB,x['through'],guard=self.write_guard)
                else:watchlist.mark_seen(DB,x['through'],guard=self.write_guard)
                return self.reply(200,{})
            except (ValueError,KeyError,TypeError):return self.reply(400,{})
            except store_catalog.Throttled:return self.reply(429,{})
            except store_catalog.Unavailable:return self.reply(502,{})
        action=re.fullmatch(r'/steam/([0-9]{17})/(refresh|unlink|pause|resume)',self.path)
        if action:
            uid,verb=action.groups()
            if verb=='refresh': return self.reply(refresh_steam(uid,guard=self.write_guard),{})
            with closing(sqlite3.connect(DB,timeout=15)) as c, c:
                c.execute('BEGIN IMMEDIATE')
                self.write_guard(c)
                if verb=='unlink':
                    result=c.execute('delete from linked_steam where uid=?',(uid,))
                    c.execute('delete from achievement_cache where uid=?',(uid,))
                    c.execute('delete from steam_profiles where uid=?',(uid,))
                    c.execute('delete from steam_activity where uid=?',(uid,))
                else:
                    result=c.execute('update linked_steam set automatic=? where uid=?',(int(verb=='resume'),uid))
            return self.reply(200 if result.rowcount else 404,{})
        if self.path=='/steam/start':
            try:
                principal=self.principal
                with closing(sqlite3.connect(DB,timeout=15)) as c, c:
                    c.execute('BEGIN IMMEDIATE')
                    self.write_guard(c)
                    pinned=archive_id(c)
                # HTTPMessage lookup is case-insensitive; preserve canonical keys.
                proof={name:self.headers.get(name) for name in (archive_history.CURSOR,archive_history.TOKEN)}
                def check():
                    with closing(sqlite3.connect(DB)) as c, c:
                        if archive_id(c)!=pinned or not archive_history.matches(c,proof):return False
                    return principal=='owner' or device_access.active(DB,principal)
                url=steam_login.begin(check,principal)
                return self.reply(200,dict(url=url,attempt=steam_login.token_from_url(url)))
            except ValueError: return self.reply(503,dict(error='Steam configuration required'))
        if self.path=='/archive/import':
            try:
                n=int(self.headers['Content-Length'])
                if not 0<n<=8000000:raise ValueError()
                status,result=import_archive(json.loads(self.rfile.read(n)),self.headers,guard=self.write_guard)
                return self.reply(status,result)
            except (ValueError,TypeError,KeyError,UnicodeError,AttributeError):
                return self.reply(400,{})
        if self.path=='/gog/public/import':
            from library_sync import GOGUnavailable
            try:
                n=int(self.headers['Content-Length'])
                if not 0<n<=4096:raise ValueError()
                # Unlike legacy imports, this new endpoint requires a pinned
                # archive and history proof before starting a provider request.
                if not all(self.headers.get(k) for k in ('X-PlayLog-Archive','X-PlayLog-Cursor','X-PlayLog-Checkpoint')):
                    return self.reply(412,dict(error='missing_archive_proof'))
                return self.reply(200,gog_public_import(json.loads(self.rfile.read(n)),guard=self.write_guard))
            except GOGUnavailable:return self.reply(502,dict(error='gog_unavailable'))
            except (ValueError,TypeError,KeyError,UnicodeError,AttributeError):return self.reply(400,{})
        if self.path=='/library/snapshot':
            try:
                n=int(self.headers['Content-Length'])
                if not 0<n<=8000000: raise ValueError()
                return self.reply(200,library_snapshot(json.loads(self.rfile.read(n)),guard=self.write_guard))
            except (ValueError,TypeError,KeyError,UnicodeError,AttributeError):
                return self.reply(400,{})
        if self.path not in ('/events','/library'): return self.reply(404,{})
        try:
            n=int(self.headers['Content-Length'])
            if not 0<n<=(2000000 if self.path=="/library" else 65536): raise ValueError()
            x=json.loads(self.rfile.read(n))
            if self.path=='/library': return self.reply(200,dict(changed=import_library(x,guard=self.write_guard)))
            if x.get('kind') is not None or x['id'].startswith('lib-'): raise ValueError()
            x=clean_event(x)
        except (ValueError,TypeError,KeyError,AttributeError):
            return self.reply(400,{})
        with closing(sqlite3.connect(DB,timeout=10)) as c, c:
            c.execute('BEGIN IMMEDIATE')
            self.write_guard(c)
            old=c.execute('SELECT seq,body FROM events WHERE id=? ORDER BY seq DESC LIMIT 1',(x['id'],)).fetchone()
            if old and json.loads(old[1])==x:
                rev=old[0]
            elif x['rev']!=(old[0] if old else 0):
                return self.reply(409,dict(json.loads(old[1]),rev=old[0]) if old else {})
            else:
                rev=c.execute('INSERT INTO events(id,body) VALUES(?,?)',(x['id'],json.dumps(x))).lastrowid
            received=archive_history.get(c,rev)
        self.reply(200,dict(x,rev=rev),headers=archive_history.headers(received))

if __name__=='__main__':
    threading.Thread(target=scheduler,daemon=True).start()
    threading.Thread(target=price_scheduler,daemon=True).start()
    threading.Thread(target=market_scheduler,daemon=True).start()
    ThreadingHTTPServer((os.getenv('HOST','127.0.0.1'),8787),API).serve_forever()
