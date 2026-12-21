"""Recorder-local state and bounded network operations. No process paths leave the PC."""
import hashlib, json, sqlite3, time, uuid
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import Request, build_opener, HTTPRedirectHandler
from urllib.error import HTTPError

class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self,req,fp,code,msg,headers,newurl):
        return None

def safe_open(req,timeout=4):
    return build_opener(NoRedirect()).open(req,timeout=timeout)

def destination(url):
    raw=urlsplit(url.strip())
    if (not raw.hostname or raw.username is not None or raw.password is not None or raw.query or raw.fragment
        or raw.scheme not in ('https','http') or (raw.scheme=='http' and raw.hostname not in ('localhost','127.0.0.1','::1'))):
        raise ValueError('invalid sync destination')
    port=raw.port
    host=raw.hostname.lower()
    if ':' in host: host='['+host+']'
    if port is not None and port != (443 if raw.scheme=='https' else 80): host+=':'+str(port)
    return raw.scheme+'://'+host+raw.path.rstrip('/')

def database(url=None):
    if not url: return Path('local-tracker.db')
    fingerprint=hashlib.sha256(destination(url).encode()).hexdigest()
    return Path('tracker-'+fingerprint[:32]+'.db')

def open_db(path):
    db=sqlite3.connect(path,timeout=3)
    db.execute('PRAGMA journal_mode=WAL')
    db.executescript("""CREATE TABLE IF NOT EXISTS active(path TEXT PRIMARY KEY,body TEXT);
      CREATE TABLE IF NOT EXISTS queue(id TEXT PRIMARY KEY,body TEXT);
      CREATE TABLE IF NOT EXISTS sync_errors(id TEXT PRIMARY KEY,code INTEGER);
      CREATE TABLE IF NOT EXISTS tracker_meta(key TEXT PRIMARY KEY,value TEXT);""")
    with db:
        db.execute('INSERT OR IGNORE INTO tracker_meta VALUES(?,?)',('instance',uuid.uuid4().hex))
    return db

def import_legacy(url):
    """Explicit migration only. Unknown legacy endpoint must not be guessed."""
    target=database(url)
    legacy=Path('tracker.db')
    if not legacy.is_file(): raise FileNotFoundError(legacy)
    if target.exists(): raise FileExistsError(target)
    marker=Path("tracker.db.migrated")
    if marker.exists(): raise FileExistsError(marker)
    target.touch(exist_ok=False)
    try:
        with sqlite3.connect(legacy.resolve().as_uri()+'?mode=ro',uri=True) as src,sqlite3.connect(target) as dst:
            src.backup(dst)
        marker.write_text(target.name,encoding="utf-8")
    except Exception:
        target.unlink(missing_ok=True)
        raise
    return target

ARCHIVE_FIELDS=('id','title','platform','device','start','end','rev','account','note','status','cover','achievement','appId','kind','minutes')

def local_archive():
    """Read closed local records only; never read active process paths or auth files."""
    items=[]
    path=database()
    if path.is_file():
        with sqlite3.connect(path.resolve().as_uri()+'?mode=ro',uri=True) as db:
            if db.execute("select 1 from sqlite_master where name='queue'").fetchone():
                items.extend(json.loads(body) for body, in db.execute('select body from queue order by rowid'))
    path=Path('local-library.json')
    if path.is_file():
        raw=json.loads(path.read_text(encoding='utf-8'))
        if not isinstance(raw,list):raise ValueError('invalid local library')
        items.extend(raw)
    return [{k:item[k] for k in ARCHIVE_FIELDS if k in item}
            for item in items if not item.get('deleted',False)]

def merge_local_archive(url,key,rows,opener=safe_open):
    target=destination(url)
    request=Request(target+'/archive/info',headers={'Authorization':'Bearer '+key})
    with opener(request,timeout=15) as response:
        archive=json.load(response)['id']
    # Whitelist again in case callers supplied other local fields.
    clean=[{k:item[k] for k in ARCHIVE_FIELDS if k in item} for item in rows]
    return post(target,key,'/archive/import',dict(archiveId=archive,rows=clean),opener,60)

def checkpoint(db,device,now,stopped=False):
    instance=db.execute("SELECT value FROM tracker_meta WHERE key='instance'").fetchone()[0]
    sessions=[]
    if not stopped:
        stamp=db.execute("SELECT value FROM tracker_meta WHERE key='last_scan'").fetchone()
        if not stamp or not 0<=now-int(stamp[0])<=30: return None
        for body, in db.execute('SELECT body FROM active LIMIT 64'):
            row=json.loads(body)
            if not 0<=now-row['end']<=30: continue
            data={k:row[k] for k in ('id','title','platform','start','end')}
            if row.get('cover'):data['cover']=row['cover']
            sessions.append(data)
    return dict(instance=instance,device=device,sampled=now,stopped=stopped,sessions=sessions)

def post(url,key,route,payload,opener=safe_open,timeout=4):
    body=payload.encode() if isinstance(payload,str) else json.dumps(payload,ensure_ascii=False).encode()
    req=Request(url+route,body,{'Authorization':'Bearer '+key,'Content-Type':'application/json'})
    with opener(req,timeout=timeout) as res:
        return json.load(res)

def flush_one(db,url,key,opener=safe_open):
    row=db.execute('SELECT id,body FROM queue WHERE id NOT IN (SELECT id FROM sync_errors) ORDER BY rowid LIMIT 1').fetchone()
    if not row: return 'empty'
    ident,body=row
    try:
        if post(url,key,'/events',body,opener)['id']!=ident: return 'retry'
    except HTTPError as err:
        if err.code in (400,409):
            # Do not discard a conflicting or malformed record, but don't block later records.
            with db: db.execute('INSERT OR REPLACE INTO sync_errors VALUES(?,?)',(ident,err.code))
            return 'blocked'
        return 'retry'
    except (OSError,ValueError,KeyError,TypeError): return 'retry'
    with db: db.execute('DELETE FROM queue WHERE id=?',(ident,))
    return 'sent'

def worker(path,url,key,device,stop,opener=safe_open):
    """Network cannot stall the process observation loop. Failures leave queue intact."""
    db=open_db(path)
    try:
        last_presence=-1000.
        delay=0.
        while not stop.is_set():
            if time.monotonic()-last_presence>=15:
                try:
                    snapshot=checkpoint(db,device,int(time.time()))
                    if snapshot is not None:post(url,key,'/presence',snapshot,opener)
                except (OSError,ValueError,KeyError,TypeError): pass
                last_presence=time.monotonic()
            result=flush_one(db,url,key,opener)
            delay=0.25 if result in ('sent','blocked') else 3
            if stop.wait(delay):break
        # Explicit stop, then one bounded final upload. Remaining rows persist for next launch.
        try: post(url,key,'/presence',checkpoint(db,device,int(time.time()),True),opener)
        except (OSError,ValueError,KeyError,TypeError):pass
        flush_one(db,url,key,opener)
    finally: db.close()
