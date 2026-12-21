"""Run beside your games. Requires psutil."""
import os,json,time,uuid,sqlite3,socket,sys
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
    url=os.environ['PLAYLOG_URL'].rstrip('/')
    key=os.environ['PLAYLOG_KEY']
    games={os.path.normcase(os.path.realpath(g['exe'])):g for g in json.loads(Path('games.json').read_text(encoding='utf-8-sig')) if g.get('exe','').strip()}
    local=os.getenv('PLAYLOG_LOCAL')=='1'
    db=sqlite3.connect('local-tracker.db' if local else 'tracker.db')
    db.executescript('create table if not exists active(path text primary key,body text);create table if not exists queue(id text primary key,body text);')
    while True:
        running={os.path.normcase(os.path.realpath(p.info['exe'])) for p in psutil.process_iter(['exe']) if p.info['exe']}
        stopping=bool(os.getenv('PLAYLOG_STOP')) and Path(os.environ['PLAYLOG_STOP']).exists()
        with db: tick(db,games,set() if stopping else running,int(time.time()),os.getenv('PLAYLOG_DEVICE',socket.gethostname()))
        if local:
            if stopping:break
            time.sleep(5)
            continue
        for uid,body in db.execute('select * from queue limit 20').fetchall():
            try:
                req=Request(url+'/events',body.encode(),{'Authorization':'Bearer '+key,'Content-Type':'application/json'})
                with urlopen(req,timeout=4) as res:
                    if json.load(res)['id']==uid:
                        with db: db.execute('delete from queue where id=?',(uid,))
            except HTTPError as err: print('Sync failed',uid,err.code)
            except (OSError,ValueError,KeyError): break
        if stopping: break
        time.sleep(5)

    db.close()

if __name__=='__main__':
    if '--scan' in sys.argv:
        target=Path('candidates.json')
        with target.open('x',encoding='utf-8') as f:
            json.dump(list(discover()),f,indent=2,ensure_ascii=False)
        print('Review candidates.json and copy selected games to games.json')
    elif '--discover' in sys.argv: print(json.dumps(list(discover()),indent=2))
    else: main()
