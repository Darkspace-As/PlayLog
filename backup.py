"""Create a private, consistent backup or an isolated restore candidate (new file only)."""
import argparse,sqlite3,os,secrets,json
from pathlib import Path
from contextlib import closing
import archive_history

def inspect_connection(db):
    if db.execute('PRAGMA integrity_check').fetchall()!=[('ok',)]:
        raise ValueError('archive corrupt')
    tables={t for t, in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    result={'events':0,'sessions':0,'library':0,'deleted':0}
    latest={}
    for seq,uid,body in db.execute('SELECT seq,id,body FROM events ORDER BY seq'):
        row=json.loads(body)
        if not isinstance(row,dict) or row.get('id')!=uid or not isinstance(uid,str):
            raise ValueError('invalid journal row')
        result['events']+=1
        latest[uid]='deleted' if row.get('deleted') else 'library' if row.get('kind')=='library' else 'sessions'
    for kind in latest.values():result[kind]+=1
    for table,key in [('player_profiles','profiles'),('watches','watches'),('price_history','priceObservations'),
                      ('release_alerts','releaseAlerts'),('price_alerts','priceAlerts'),
                      ('library_sources','librarySources'),('linked_steam','steamAccounts'),
                      ('achievement_cache','achievementSnapshots')]:
        result[key]=db.execute('SELECT count(*) FROM '+table).fetchone()[0] if table in tables else None
    for table,key in [('game_groups','groups'),('player_shelves','shelves')]:
        result[key]=None
        if table in tables:
            row=db.execute('SELECT body FROM '+table+' WHERE singleton=1').fetchone()
            values=json.loads(row[0]) if row else None
            if not isinstance(values,list):raise ValueError('invalid collection')
            result[key]=len(values)
    # Do not print tokens, names, notes or the archive ID.
    return result

def inspect_archive(src):
    src=Path(src).resolve(strict=True)
    with closing(sqlite3.connect(src.as_uri()+'?mode=ro',uri=True)) as db:
        db.execute('BEGIN')
        return inspect_connection(db)

def copy_archive(src,target,restore=False):
    src=Path(src).resolve(strict=True)
    target=Path(target)
    with closing(sqlite3.connect(src.as_uri()+'?mode=ro',uri=True)) as db:
        db.execute('select seq,id,body from events limit 1')
        fd=os.open(target,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
        os.close(fd)
        try:
            with closing(sqlite3.connect(target)) as out, out:
                db.backup(out)
                count=inspect_connection(out)['events']
                if restore:
                    # The restored snapshot is a new destination, not a continuation
                    # of clients' newer queues. Do not revive revoked device tokens.
                    out.execute('CREATE TABLE IF NOT EXISTS archive_meta (key TEXT PRIMARY KEY,value TEXT NOT NULL)')
                    out.execute('INSERT OR REPLACE INTO archive_meta VALUES(?,?)',('id',secrets.token_hex(16)))
                    tables={t for t, in out.execute("SELECT name FROM sqlite_master WHERE type='table'")}
                    if 'devices' in tables:out.execute('UPDATE devices SET revoked=1')
                    if 'recorder_presence' in tables:out.execute('DELETE FROM recorder_presence')
                    if 'linked_steam' in tables and 'automatic' in {r[1] for r in out.execute('PRAGMA table_info(linked_steam)')}:
                        # Rekey generations so a refresh started before recovery cannot
                        # commit against the recovered snapshot. Keep matching cached data.
                        for uid,old_generation in out.execute('SELECT uid,generation FROM linked_steam').fetchall():
                            generation=secrets.token_hex(16)
                            out.execute('UPDATE linked_steam SET automatic=0,generation=? WHERE uid=?',(generation,uid))
                            if 'achievement_cache' in tables:
                                out.execute('UPDATE achievement_cache SET generation=? WHERE uid=? AND generation=?',
                                            (generation,uid,old_generation))
                    if 'watches' in tables:
                        out.execute('UPDATE watches SET generation=lower(hex(randomblob(16)))')
                    archive_history.init(out)
            return count
        except Exception:
            target.unlink(missing_ok=True)
            raise

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('target',nargs='?')
    parser.add_argument('--source',default=os.getenv('DB','playlog.db'))
    parser.add_argument('--restore',action='store_true',help='create isolated recovery candidate; reauthorize devices')
    parser.add_argument('--inspect',action='store_true',help='read-only integrity and count report; no private fields')
    args=parser.parse_args()
    if args.inspect:
        if args.target or args.restore:parser.error('--inspect uses --source only')
        print(json.dumps(inspect_archive(args.source),ensure_ascii=False,indent=2))
        raise SystemExit(0)
    if not args.target:parser.error('target is required')
    print(copy_archive(args.source,args.target,restore=args.restore),'events verified')
    if args.restore:print('恢复候选已创建：独立档案身份，设备需重新授权；原文件未修改。停止服务后切换 DB 并重启。')
