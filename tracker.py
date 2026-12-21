"""Run beside your games. Requires psutil."""
import os,json,time,uuid,sqlite3,socket,sys,threading,hashlib
import tracker_store
from contextlib import contextmanager
from pathlib import Path
from urllib.request import Request,urlopen
from urllib.error import HTTPError

def discover():
    from steam import catalog
    yield from catalog()
    from heroic_library import installed
    yield from installed()
    root=Path(os.getenv('PROGRAMDATA','C:/ProgramData'))/'Epic/EpicGamesLauncher/Data/Manifests'
    for f in root.glob('*.item'):
        try:
            x=json.loads(f.read_text(encoding='utf-8-sig'))
            if x.get('LaunchExecutable'):
                folder=Path(x['InstallLocation'])
                if not folder.is_absolute():continue
                folder=folder.resolve()
                exe=(folder/x['LaunchExecutable']).resolve()
                if folder not in exe.parents or not exe.is_file():continue
                yield dict(title=x['DisplayName'],platform='Epic',appId=str(x.get('CatalogItemId') or ''),exe=str(exe))
        except (KeyError,OSError,ValueError,TypeError,RuntimeError): continue
    if sys.platform=='win32':
        import winreg
        try:
            with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE,r'SOFTWARE\WOW6432Node\GOG.com\Games') as root:
                for i in range(winreg.QueryInfoKey(root)[0]):
                    try:
                        with winreg.OpenKey(root,winreg.EnumKey(root,i)) as k:
                            yield dict(title=winreg.QueryValueEx(k,'gameName')[0],platform='GOG',appId=winreg.EnumKey(root,i),exe=winreg.QueryValueEx(k,'exe')[0])
                    except OSError: continue
        except OSError: pass

def normalized(path):
    return os.path.normcase(os.path.realpath(path))

def identity(g):
    return (str(g.get('platform') or ''),str(g.get('appId') or g.get('title') or ''))

def rule(row):
    """Only path strings are read. A configured exact executable wins over
    directory inference for that installation."""
    if not isinstance(row,dict):return None
    exe=row.get('exe',''); folder=row.get('folder','')
    if not isinstance(exe,str) or not isinstance(folder,str):return None
    exe=exe.strip();folder=folder.strip() if row.get('platform')=='Steam' or row.get('source')=='heroic' else ''
    if not exe and not folder:return None
    try:
        return (normalized(exe) if exe else '',normalized(folder) if folder else '')
    except (OSError,ValueError,RuntimeError):return None

def mapping(entries):
    """A game/account can have several independently verified installation
    paths. Match all of them, but create only one record for that identity."""
    result={}
    for g in entries:
        if not isinstance(g,dict) or g.get('enabled',True) is False:continue
        if not isinstance(g.get('title'),str) or not g['title'].strip() or not isinstance(g.get('platform'),str) or not g['platform'].strip():continue
        paths=g.get('installations') if g.get('autoDetected') else None
        if not isinstance(paths,list):paths=[g]
        rules=set()
        for entry in paths:
            if not isinstance(entry,dict):continue
            value=rule(dict(entry,platform=g['platform'],source=entry.get('source',g.get('source'))))
            if value:rules.add(value)
        if not rules:continue
        account=g.get('account','')
        if not isinstance(account,str):continue
        if g.get('appId'):
            stable=g['platform']+':'+str(g['appId'])
        else:
            # Manual games without product IDs are distinguished by path.
            stable=sorted(rules)[0][0] or sorted(rules)[0][1]
        if account.strip():
            stable+=':account:'+hashlib.sha256(account.strip().encode()).hexdigest()[:24]
        if stable not in result:
            result[stable]=dict(g,account=account.strip(),matchRules=set())
        result[stable]['matchRules'].update(rules)
    return result

def match_processes(games,executables):
    """Match exact executables first, otherwise the most specific game
    installation folder. Ambiguous installations are never attributed."""
    exact={}
    folders={}
    for key,g in games.items():
        rules=g.get('matchRules')
        if rules is None:
            value=rule(g)
            rules=[value] if value else []
        for exe,folder in rules:
            if exe:exact.setdefault(exe,set()).add(key)
            elif folder:folders.setdefault(folder,set()).add(key)
    candidates=sorted(folders.items(),key=lambda x:len(x[0]),reverse=True)
    result=set()
    for path in executables:
        if not isinstance(path,str) or not path:continue
        try:path=normalized(path)
        except (OSError,ValueError,RuntimeError):continue
        if path in exact:
            if len(exact[path])==1:result.update(exact[path])
            continue
        name=Path(path).name.lower()
        if any(word in name for word in ('crashreport','crashpad','unins','setup','redist','launcher','cefsubprocess','webhelper','unitycrashhandler','anticheat')):continue
        for folder,keys in candidates:
            try:
                if path!=folder and os.path.commonpath([path,folder])==folder:
                    if len(keys)==1:result.update(keys)
                    break
            except ValueError:continue
    return result

def merge_discovered(config,detected):
    """Keep user-defined executables and pause preferences. Newly discovered
    rows retain all installation paths and replace stale automatic paths on
    later scans, including when a game has been uninstalled."""
    result=[dict(g) for g in config if isinstance(g,dict)]
    by_id={}
    for g in result:by_id.setdefault(identity(g),[]).append(g)
    fresh={}
    for g in detected:
        if isinstance(g,dict) and g.get('platform') and g.get('title') and rule(g):
            fresh.setdefault(identity(g),[]).append(g)
    for ident,rows in by_id.items():
        for row in rows:
            if row.get('autoDetected'):
                row.update(exe='',folder='',installations=[])
    for ident,found in fresh.items():
        rows=by_id.get(ident,[])
        # Explicit paths are authoritative; a scan must not add an unknown
        # automatic account alongside an explicitly mapped installation.
        manual=[r for r in rows if not r.get('autoDetected') and rule(r)]
        if manual:continue
        paths=[];seen=set()
        for g in found:
            key=rule(g)
            if key in seen:continue
            seen.add(key);paths.append({k:g[k] for k in ('exe','folder','source') if k in g})
        if not rows:
            row={**found[0],'autoDetected':True}
            result.append(row);rows=[row]
        for row in rows:
            row.update(autoDetected=True,installations=paths,exe=found[0].get('exe',''),folder=found[0].get('folder',''))
            if found[0].get('source'):row['source']=found[0]['source']
    return result

class RecorderBusy(RuntimeError):
    pass

@contextmanager
def recorder_lock(path=None):
    """One recorder per installation, including multiple archive destinations.
    OS releases the lock if the recorder crashes; never delete a locked file.
    """
    path=Path(path) if path is not None else Path('recorder.lock')
    with path.open('a+b') as f:
        f.seek(0,os.SEEK_END)
        if f.tell()==0:
            f.write(b'0')
            f.flush()
        f.seek(0)
        try:
            if os.name=='nt':
                import msvcrt
                msvcrt.locking(f.fileno(),msvcrt.LK_NBLCK,1)
            else:
                import fcntl
                fcntl.flock(f.fileno(),fcntl.LOCK_EX|fcntl.LOCK_NB)
        except OSError as e:
            raise RecorderBusy('记录器已运行，请先停止原记录器。') from e
        try:yield
        finally:
            f.seek(0)
            if os.name=='nt':msvcrt.locking(f.fileno(),msvcrt.LK_UNLCK,1)
            else:fcntl.flock(f.fileno(),fcntl.LOCK_UN)

def recover_active(db):
    """A restart is a new observation, even if it occurs within 45 seconds."""
    for path,body in db.execute('select path,body from active').fetchall():
        item=json.loads(body)
        item['note']='记录器重新启动，按最后心跳结束'
        encoded=json.dumps(item)
        existing=db.execute('select body from queue where id=?',(item['id'],)).fetchone()
        if existing and json.loads(existing[0])!=item:raise ValueError('conflicting unfinished session')
        db.execute('insert or ignore into queue values(?,?)',(item['id'],encoded))
        db.execute('delete from active where path=?',(path,))

def interrupted_sample(previous,current):
    """Detect suspension or a wall clock adjustment independent of network activity."""
    if previous is None:return False
    wall,mono=current[0]-previous[0],current[1]-previous[1]
    return not 0<=wall<=45 or not 0<=mono<=45 or abs(wall-mono)>5

def tick(db,games,running,now,device,interrupted=False):
    for path,body in db.execute('select path,body from active').fetchall():
        x=json.loads(body)
        g=games.get(path)
        changed=bool(g and (x.get('appId','')!=str(g.get('appId') or '') or
                            x.get('account','')!=(g.get('account') or '') or x['platform']!=g['platform']))
        if interrupted or path not in running or g is None or changed or not 0<=now-x['end']<=45:
            if interrupted or not 0<=now-x['end']<=45: x['note']='休眠、时钟变化或中断，按最后心跳结束'
            elif changed:x['note']='游戏归属已变化，按最后心跳结束'
            db.execute('insert into queue values(?,?)',(x['id'],json.dumps(x)))
            db.execute('delete from active where path=?',(path,))
    for path in games.keys() & running:
        row=db.execute('select body from active where path=?',(path,)).fetchone()
        g=games[path]
        x=json.loads(row[0]) if row else dict(id=str(uuid.uuid4()),rev=0,start=now,device=device,title=g['title'],platform=g['platform'],account=g.get('account',''))
        if g.get('appId'): x['appId']=str(g['appId'])
        if g['platform']=='Steam' and g.get('appId'):
            from library_sync import steam_cover
            x['cover']=steam_cover(g['appId'])
        x['end']=now
        db.execute('insert or replace into active values(?,?)',(path,json.dumps(x)))

def main():
    with recorder_lock():
        run_recorder()

def run_recorder():
    import psutil
    url=os.getenv('PLAYLOG_URL','').rstrip('/')
    key=os.getenv('PLAYLOG_KEY','')
    config=json.loads(Path('games.json').read_text(encoding='utf-8-sig')) if Path('games.json').exists() else []
    auto=os.getenv('PLAYLOG_AUTO_DISCOVER','1')=='1'
    scanned=0
    games=mapping(config)
    local=os.getenv('PLAYLOG_LOCAL')=='1'
    url=tracker_store.destination(url) if not local else ''
    archive=None
    if not local:
        archive=os.getenv('PLAYLOG_ARCHIVE_ID') or None
        if archive is None:
            try:archive=tracker_store.resolve_archive(url,key)
            except tracker_store.ArchiveChanged:archive=tracker_store.binding(url)
        if not archive:
            print('尚未验证同步档案，先保存本机记录。',flush=True)
            local=True
    path=tracker_store.database(None if local else url,archive if not local else None)
    if not local and not path.exists() and Path('tracker.db').exists():
        print('旧 tracker.db 未指定原服务器；请在高级设置确认迁移后再同步。',flush=True)
    db=tracker_store.open_db(path)
    with db:recover_active(db)
    device=os.getenv('PLAYLOG_DEVICE',socket.gethostname()).strip()[:120] or '电脑'
    stop_worker=threading.Event()
    network=None
    previous_sample=None
    try:
        while True:
            if auto and (scanned==0 or time.monotonic()-scanned>=300):
                try:games=mapping(merge_discovered(config,discover()))
                except (OSError,ValueError,KeyError,TypeError,RuntimeError):
                    # Keep the already known configuration when scanning fails.
                    pass
                scanned=time.monotonic()
            missed=False
            try:running=match_processes(games,(p.info.get('exe') for p in psutil.process_iter(['exe'])))
            except (OSError,RuntimeError,getattr(psutil,'Error',OSError)):
                running=set();missed=True
            stopping=bool(os.getenv('PLAYLOG_STOP')) and Path(os.environ['PLAYLOG_STOP']).exists()
            with db:
                sample=(time.time(),time.monotonic())
                stamp=int(sample[0])
                tick(db,games,set() if stopping else running,stamp,device,missed or interrupted_sample(previous_sample,sample))
                previous_sample=sample
                if missed:db.execute("DELETE FROM tracker_meta WHERE key='last_scan'")
                else:db.execute('INSERT OR REPLACE INTO tracker_meta VALUES(?,?)',('last_scan',str(stamp)))
                db.execute('INSERT OR REPLACE INTO tracker_meta VALUES(?,?)',('scan_status','unavailable' if missed else 'observed'))
            if not local and network is None:
                network=threading.Thread(target=tracker_store.worker,args=(path,url,key,device,stop_worker),kwargs={'archive':archive},daemon=True)
                network.start()
            if stopping: break
            time.sleep(5)
    finally:
        # Normal or exceptional shutdown: close at last observation, never wall-clock now.
        with db: tick(db,games,set(),int(time.time()),device)
        stop_worker.set()
        if network:network.join(timeout=20)
        db.close()

if __name__=='__main__':
    if '--scan' in sys.argv:
        target=Path('candidates.json')
        with target.open('x',encoding='utf-8') as f:
            json.dump(list(discover()),f,indent=2,ensure_ascii=False)
        print('Review candidates.json and copy selected games to games.json')
    elif '--discover' in sys.argv: print(json.dumps(list(discover()),indent=2))
    else:
        try:main()
        except RecorderBusy as e:
            print(str(e),file=sys.stderr)
            sys.exit(2)
