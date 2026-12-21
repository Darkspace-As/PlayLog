"""Run beside your games. Requires psutil."""
import os,json,time,uuid,sqlite3,socket,sys,threading
import tracker_store
from pathlib import Path
from urllib.request import Request,urlopen
from urllib.error import HTTPError

def discover():
    from steam import catalog
    yield from catalog()
    root=Path(os.getenv('PROGRAMDATA','C:/ProgramData'))/'Epic/EpicGamesLauncher/Data/Manifests'
    for f in root.glob('*.item'):
        try:
            x=json.loads(f.read_text(encoding='utf-8-sig'))
            if x.get('LaunchExecutable'):
                yield dict(title=x['DisplayName'],platform='Epic',appId=str(x.get('CatalogItemId') or ''),exe=str(Path(x['InstallLocation'])/x['LaunchExecutable']))
        except (KeyError,OSError,ValueError): continue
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

def mapping(entries):
    """Prefer user-selected executables, else precise Steam install folder.
    Keys are stable game identifiers, not individual helper processes.
    """
    result={}
    for g in entries:
        if g.get('enabled',True) is False:continue
        exe=g.get('exe','').strip()
        folder=g.get('folder','').strip() if g.get('platform')=='Steam' else ''
        if not exe and not folder:continue
        if not g.get('title') or not g.get('platform'):continue
        stable=(g['platform']+':'+str(g['appId'])) if g.get('appId') else normalized(exe or folder)
        result[stable]=dict(g,exe=normalized(exe) if exe else '',folder=normalized(folder) if folder else '')
    return result

def match_processes(games,executables):
    """Directory observations are conservative and local. Do not read process
    environment variables, process arguments or unrelated activity.
    """
    exact={g['exe']:key for key,g in games.items() if g.get('exe')}
    candidates=[(g['folder'],key) for key,g in games.items() if not g.get('exe') and g.get('folder') and g['platform']=='Steam']
    candidates.sort(key=lambda x:len(x[0]),reverse=True)
    result=set()
    for path in executables:
        if not path:continue
        path=normalized(path)
        if path in exact:
            result.add(exact[path]);continue
        name=Path(path).name.lower()
        # Don't count common crash handlers, setup/install tools or launchers.
        if any(word in name for word in ('crashreport','crashpad','unins','setup','redist','launcher','cefsubprocess','webhelper','unitycrashhandler','anticheat')):continue
        for folder,key in candidates:
            try:
                if path!=folder and os.path.commonpath([path,folder])==folder:
                    result.add(key);break
            except ValueError:continue
    return result

def merge_discovered(config,detected):
    """Installed games are auto-added; explicit mappings remain authoritative."""
    result=[dict(g) for g in config]
    ids={(g.get('platform'),str(g.get('appId') or g.get('title'))):g for g in result}
    for g in detected:
        ident=(g.get('platform'),str(g.get('appId') or g.get('title')))
        if ident not in ids:
            row=dict(g);result.append(row);ids[ident]=row
        else:
            prior=ids[ident]
            if not prior.get('exe') and g.get('exe'):prior['exe']=g['exe']
            if g.get('folder'):prior['folder']=g['folder']
    return result

def tick(db,games,running,now,device):
    for path,body in db.execute('select path,body from active').fetchall():
        x=json.loads(body)
        if path not in running or not 0<=now-x['end']<=45:
            if now-x['end']>45: x['note']='休眠或中断，按最后心跳结束'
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
    device=os.getenv('PLAYLOG_DEVICE',socket.gethostname()).strip()[:120] or '电脑'
    stop_worker=threading.Event()
    network=None
    try:
        while True:
            if auto and (scanned==0 or time.monotonic()-scanned>=300):
                games=mapping(merge_discovered(config,discover()))
                scanned=time.monotonic()
            running=match_processes(games,(p.info['exe'] for p in psutil.process_iter(['exe']) if p.info['exe']))
            stopping=bool(os.getenv('PLAYLOG_STOP')) and Path(os.environ['PLAYLOG_STOP']).exists()
            with db:
                stamp=int(time.time())
                tick(db,games,set() if stopping else running,stamp,device)
                db.execute('INSERT OR REPLACE INTO tracker_meta VALUES(?,?)',('last_scan',str(stamp)))
            if not local and network is None:
                network=threading.Thread(target=tracker_store.worker,args=(path,url,key,device,stop_worker),kwargs={'archive':archive},daemon=True)
                network.start()
            if stopping: break
            time.sleep(5)
    finally:
        # Normal or exceptional shutdown: close at last observation, never wall-clock now.
        with db: tick(db,games,set(),int(time.time()),device)
        stop_worker.set()
        if network:network.join(timeout=10)
        db.close()

if __name__=='__main__':
    if '--scan' in sys.argv:
        target=Path('candidates.json')
        with target.open('x',encoding='utf-8') as f:
            json.dump(list(discover()),f,indent=2,ensure_ascii=False)
        print('Review candidates.json and copy selected games to games.json')
    elif '--discover' in sys.argv: print(json.dumps(list(discover()),indent=2))
    else: main()
