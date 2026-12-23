"""Recorder-local state and bounded network operations. No process paths leave the PC."""
from contextlib import closing
import hashlib, json, re, sqlite3, time, uuid
import archive_history
from journal_schema import event_receipt_matches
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

def database(url=None,archive=None):
    if not url: return Path('local-tracker.db')
    fingerprint=hashlib.sha256(destination(url).encode()).hexdigest()
    if archive is not None and not valid_archive(archive):raise ValueError('invalid archive identity')
    return Path('tracker-'+fingerprint[:32]+('-'+archive if archive else '')+'.db')

class ArchiveChanged(ValueError):
    """The previous connection cannot authorize a new archive."""

def valid_archive(value):
    return isinstance(value,str) and re.fullmatch(r'[0-9a-f]{32}',value) is not None

def archive_identity(url,key,opener=safe_open):
    req=Request(destination(url)+'/archive/info',headers={'Authorization':'Bearer '+key})
    with opener(req,timeout=5) as response:
        value=json.load(response)['id']
    if not valid_archive(value):raise ValueError('invalid archive identity')
    return value

def binding(url):
    path=database(url).with_suffix('.archive')
    try:value=path.read_text(encoding='utf-8').strip()
    except FileNotFoundError:return None
    if not valid_archive(value):raise ValueError('invalid saved archive identity')
    return value

def remember_binding(url,archive):
    if not valid_archive(archive):raise ValueError('invalid archive identity')
    path=database(url).with_suffix('.archive')
    tmp=path.with_name(path.name+'.'+uuid.uuid4().hex+'.tmp')
    try:
        tmp.write_text(archive,encoding='utf-8')
        tmp.replace(path)
    finally:tmp.unlink(missing_ok=True)

def resolve_archive(url,key,opener=safe_open):
    """Never automatically move a recorder from its previously pinned archive."""
    old=binding(url)
    try:remote=archive_identity(url,key,opener)
    except (OSError,ValueError,KeyError,TypeError):
        return old
    if old and remote!=old:raise ArchiveChanged('archive changed')
    if not old:remember_binding(url,remote)
    return remote

def switch_archive(url,key,expected,opener=safe_open):
    """Called only after explicit confirmation; the old scoped DB is untouched."""
    remote=archive_identity(url,key,opener)
    if remote!=expected:raise ArchiveChanged('archive changed again')
    remember_binding(url,remote)
    return remote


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

def import_legacy(url,archive=None):
    """Explicit migration only. Unknown legacy endpoint must not be guessed."""
    target=database(url,archive)
    legacy=database(url) if archive and database(url).is_file() else Path('tracker.db')
    if not legacy.is_file(): raise FileNotFoundError(legacy)
    if target.exists(): raise FileExistsError(target)
    marker=legacy.with_suffix(legacy.suffix+".migrated")
    if marker.exists(): raise FileExistsError(marker)
    target.touch(exist_ok=False)
    try:
        with closing(sqlite3.connect(legacy.resolve().as_uri()+'?mode=ro',uri=True)) as src, src, closing(sqlite3.connect(target)) as dst, dst:
            src.backup(dst)
        marker.write_text(target.name,encoding="utf-8")
    except Exception:
        target.unlink(missing_ok=True)
        raise
    return target

def recover_legacy(url,archive):
    """Explicitly adopt old address-only records into a verified scoped queue."""
    if not valid_archive(archive):raise ValueError('invalid archive')
    source=database(url)
    if not source.is_file():source=Path('tracker.db')
    if not source.is_file():raise FileNotFoundError(source)
    marker=source.with_suffix(source.suffix+".migrated")
    if marker.exists():raise FileExistsError(marker)
    target=database(url,archive)
    with closing(sqlite3.connect(source.resolve().as_uri()+'?mode=ro',uri=True)) as src, src:
        rows=dict(src.execute('SELECT id,body FROM queue'))
        for body, in src.execute('SELECT body FROM active'):
            row=json.loads(body)
            row['note']='旧版记录恢复，按最后心跳结束'
            rows.setdefault(row['id'],json.dumps(row,ensure_ascii=False))
    db=open_db(target)
    try:
        # Reserve once; on failure, rollback and leave source intact.
        marker.touch(exist_ok=False)
        try:
            with db:
                for ident,body in rows.items():
                    previous=db.execute('SELECT body FROM queue WHERE id=?',(ident,)).fetchone()
                    if previous and json.loads(previous[0])!=json.loads(body):
                        raise ValueError('legacy record conflicts with current queue')
                    db.execute('INSERT OR IGNORE INTO queue VALUES(?,?)',(ident,body))
            marker.write_text(target.name,encoding='utf-8')
        except Exception:
            marker.unlink(missing_ok=True)
            raise
    finally:db.close()
    return target

def archived_queues(url):
    stem=database(url).stem
    return sorted(path for path in Path('.').glob(stem+'-*.db')
                  if valid_archive(path.stem[len(stem)+1:]))


ARCHIVE_FIELDS=('id','title','platform','device','start','end','rev','account','note','status','cover','achievement','appId','kind','minutes')

def local_archive():
    """Read closed local records only; never read active process paths or auth files."""
    items=[]
    path=database()
    if path.is_file():
        with closing(sqlite3.connect(path.resolve().as_uri()+'?mode=ro',uri=True)) as db, db:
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
    archive=archive_identity(target,key,opener)
    known=binding(target)
    if known and known!=archive:raise ArchiveChanged('archive changed')
    # Whitelist again in case callers supplied other local fields.
    clean=[{k:item[k] for k in ARCHIVE_FIELDS if k in item} for item in rows]
    return post(target,key,'/archive/import',dict(archiveId=archive,rows=clean),opener,60,archive=archive,history=saved_history(target,archive))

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

def history_guard(db):
    row=db.execute("SELECT value FROM tracker_meta WHERE key='history_guard'").fetchone()
    if row is None:return None
    proof=json.loads(row[0])
    if not archive_history.valid(proof):raise ValueError('invalid history guard')
    return proof

def set_history(db,proof):
    if not archive_history.valid(proof):raise ValueError('invalid history guard')
    old=history_guard(db)
    if old and proof['cursor']==old['cursor'] and proof!=old:raise ValueError('history disagrees')
    if old is None or proof['cursor']>=old['cursor']:
        db.execute("INSERT OR REPLACE INTO tracker_meta VALUES('history_guard',?)",(json.dumps(proof),))

def saved_history(url,archive):
    path=database(url,archive)
    if not path.exists():return None
    with closing(sqlite3.connect(path.resolve().as_uri()+'?mode=ro',uri=True)) as db, db:
        if not db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='tracker_meta'").fetchone():return None
        return history_guard(db)


def verify_history(db,url,key,archive,opener=safe_open,timeout=5):
    headers={'Authorization':'Bearer '+key,'X-PlayLog-Archive':archive}
    prior=history_guard(db)
    if prior:headers.update(archive_history.headers(prior))
    with opener(Request(url+'/archive/info',headers=headers),timeout=timeout) as response:
        data=json.load(response)
    if data.get('id')!=archive:raise ArchiveChanged('archive changed')
    proof={k:data.get(k) for k in ('cursor','checkpoint')}
    if not archive_history.valid(proof) or (prior and proof['cursor']<prior['cursor']):
        raise ValueError('unverified history')
    with db:set_history(db,proof)
    return proof

def rejection(error):
    try:
        return 'history_changed' if json.load(error).get('error')=='history_changed' else 'archive_changed'
    except (ValueError,TypeError,AttributeError):return 'archive_changed'


def post(url,key,route,payload,opener=safe_open,timeout=4,archive=None,history=None,receipt=False):
    body=payload.encode() if isinstance(payload,str) else json.dumps(payload,ensure_ascii=False).encode()
    req=Request(url+route,body,{'Authorization':'Bearer '+key,'Content-Type':'application/json'})
    if archive: req.add_header('X-PlayLog-Archive',archive)
    if history:
        for name,value in archive_history.headers(history).items():req.add_header(name,value)
    with opener(req,timeout=timeout) as res:
        data=json.load(res)
        if not receipt:return data
        proof=dict(cursor=int(res.headers[archive_history.CURSOR]),checkpoint=res.headers[archive_history.TOKEN])
        if not archive_history.valid(proof) or proof['cursor']!=data.get('rev'):raise ValueError('invalid receipt')
        return data,proof

def flush_one(db,url,key,opener=safe_open,archive=None,require_history=False,timeout=4):
    if not valid_archive(archive):raise ValueError("queue requires a verified archive")
    row=db.execute('SELECT id,body FROM queue WHERE id NOT IN (SELECT id FROM sync_errors) ORDER BY rowid LIMIT 1').fetchone()
    if not row: return 'empty'
    ident,body=row
    proof=history_guard(db) if require_history else None
    if require_history and not proof:return 'retry'
    try:
        if require_history:
            data,ack=post(url,key,'/events',body,opener,timeout=timeout,archive=archive,history=proof,receipt=True)
        else:
            data=post(url,key,'/events',body,opener,timeout=timeout,archive=archive)
            ack=None
        if not event_receipt_matches(json.loads(body),data) or data['id']!=ident:return 'retry'
    except HTTPError as err:
        if err.code==412:return rejection(err)
        if err.code in (401,403):return 'unauthorized'
        if err.code in (400,409):
            # Do not discard a conflicting or malformed record, but don't block later records.
            with db: db.execute('INSERT OR REPLACE INTO sync_errors VALUES(?,?)',(ident,err.code))
            return 'blocked'
        return 'retry'
    except (OSError,ValueError,KeyError,TypeError): return 'retry'
    try:
        with db:
            if ack:set_history(db,ack)
            removed=db.execute('DELETE FROM queue WHERE id=? AND body=?',(ident,body)).rowcount
    except ValueError:return 'history_changed'
    return 'sent' if removed else 'retry'

def queue_counts(db):
    remaining=db.execute('SELECT count(*) FROM queue').fetchone()[0]
    blocked=db.execute('SELECT count(*) FROM queue JOIN sync_errors USING(id)').fetchone()[0]
    return remaining,blocked

def drain_queue(db,url,key,archive,opener=safe_open,max_items=100,budget=20):
    """Bounded, receipt-verified drain. Conflicts stay saved; healthy rows continue."""
    deadline=time.monotonic()+budget
    sent=0
    status='pending'
    for _ in range(max_items):
        left=deadline-time.monotonic()
        if left<=0:break
        result=flush_one(db,url,key,opener,archive=archive,require_history=True,timeout=min(4,left))
        if result=='sent':sent+=1
        elif result=='blocked':continue
        elif result=='empty':break
        else:
            status='offline' if result=='retry' else result
            break
    remaining,blocked=queue_counts(db)
    if status=='pending':
        if remaining==0:status='complete'
        elif remaining==blocked:status='blocked'
    return dict(sent=sent,remaining=remaining,blocked=blocked,status=status)

def flush_pending(path,url,key,archive,opener=safe_open,max_items=100,budget=20):
    """Sync existing records without creating a recorder session or rebinding an archive.
    The desktop caller holds the recorder lock throughout this operation.
    """
    url=destination(url)
    if not valid_archive(archive) or path!=database(url,archive) or binding(url)!=archive:
        raise ArchiveChanged('archive no longer bound')
    if not path.is_file():return dict(sent=0,remaining=0,blocked=0,status='complete')
    db=open_db(path)
    try:
        deadline=time.monotonic()+budget
        try:verify_history(db,url,key,archive,opener,timeout=min(5,max(.01,budget)))
        except HTTPError as err:
            status=rejection(err) if err.code==412 else 'unauthorized' if err.code in (401,403) else 'offline'
        except ArchiveChanged:status='archive_changed'
        except (OSError,ValueError,KeyError,TypeError):status='offline'
        else:
            result=drain_queue(db,url,key,archive,opener,max_items,max(0,deadline-time.monotonic()))
            return result
        remaining,blocked=queue_counts(db)
        return dict(sent=0,remaining=remaining,blocked=blocked,status=status)
    finally:db.close()

def worker(path,url,key,device,stop,opener=safe_open,archive=None):
    """Network cannot stall the process observation loop. Failures leave queue intact."""
    if not valid_archive(archive) or path!=database(url,archive):raise ValueError("recorder requires a pinned archive")
    db=open_db(path)
    def status(value):
        with db:db.execute("INSERT OR REPLACE INTO tracker_meta VALUES(?,?)",("sync_status",value))
    try:
        last_presence=-1000.
        delay=0.
        verified=False
        while not stop.is_set():
            if time.monotonic()-last_presence>=15:
                try:
                    proof=verify_history(db,url,key,archive,opener)
                    verified=True
                    snapshot=checkpoint(db,device,int(time.time()))
                    if snapshot is not None:post(url,key,'/presence',snapshot,opener,archive=archive,history=proof)
                    status('connected')
                except HTTPError as err:
                    verified=False
                    status(rejection(err) if err.code==412 else 'unauthorized' if err.code in (401,403) else 'offline')
                    if err.code==412:return
                except ArchiveChanged:status('archive_changed');return
                except (OSError,ValueError,KeyError,TypeError): verified=False;status('offline')
                last_presence=time.monotonic()
            result=flush_one(db,url,key,opener,archive=archive,require_history=True) if verified else 'retry'
            if result in ('archive_changed','history_changed'):status(result);return
            if result in ('retry','unauthorized') and verified:
                status('unauthorized' if result=='unauthorized' else 'offline');verified=False
            elif result in ('sent','blocked'):status('connected')
            delay=0.25 if result in ('sent','blocked') else 3
            if stop.wait(delay):break
        # Do not send anything on stop unless the server has confirmed its history.
        try:
            proof=verify_history(db,url,key,archive,opener)
            post(url,key,'/presence',checkpoint(db,device,int(time.time()),True),opener,archive=archive,history=proof)
        except HTTPError as err:
            status(rejection(err) if err.code==412 else 'unauthorized' if err.code in (401,403) else 'offline');return
        except ArchiveChanged:status('archive_changed');return
        except (OSError,ValueError,KeyError,TypeError):status('offline');return
        result=drain_queue(db,url,key,archive,opener,max_items=25,budget=5)
        status(result['status'])
    finally: db.close()
