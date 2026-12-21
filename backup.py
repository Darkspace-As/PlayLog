"""Create a private, consistent backup or an isolated restore candidate (new file only)."""
import argparse,sqlite3,os,secrets
from pathlib import Path
from contextlib import closing
import archive_history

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
                if out.execute('pragma integrity_check').fetchone()!=('ok',):
                    raise ValueError('archive corrupt')
                count=out.execute('select count(*) from events').fetchone()[0]
                if restore:
                    # The restored snapshot is a new destination, not a continuation
                    # of clients' newer queues. Do not revive revoked device tokens.
                    out.execute('CREATE TABLE IF NOT EXISTS archive_meta (key TEXT PRIMARY KEY,value TEXT NOT NULL)')
                    out.execute('INSERT OR REPLACE INTO archive_meta VALUES(?,?)',('id',secrets.token_hex(16)))
                    tables={t for t, in out.execute("SELECT name FROM sqlite_master WHERE type='table'")}
                    if 'devices' in tables:out.execute('UPDATE devices SET revoked=1')
                    if 'recorder_presence' in tables:out.execute('DELETE FROM recorder_presence')
                    if 'linked_steam' in tables and 'automatic' in {r[1] for r in out.execute('PRAGMA table_info(linked_steam)')}:
                        out.execute('UPDATE linked_steam SET automatic=0')
                    archive_history.init(out)
            return count
        except Exception:
            target.unlink(missing_ok=True)
            raise

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('target')
    parser.add_argument('--source',default=os.getenv('DB','playlog.db'))
    parser.add_argument('--restore',action='store_true',help='create isolated recovery candidate; reauthorize devices')
    args=parser.parse_args()
    print(copy_archive(args.source,args.target,restore=args.restore),'events verified')
    if args.restore:print('恢复候选已创建：独立档案身份，设备需重新授权；原文件未修改。停止服务后切换 DB 并重启。')
