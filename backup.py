"""Create a consistent backup or restore to a NEW file only."""
import argparse,sqlite3,os
from pathlib import Path

def copy_archive(src,target):
    src=Path(src).resolve(strict=True)
    target=Path(target)
    with sqlite3.connect(src.as_uri()+'?mode=ro',uri=True) as db:
        db.execute('select seq,id,body from events limit 1')
        with target.open('xb'): pass
        try:
            with sqlite3.connect(target) as out:
                db.backup(out)
                if out.execute('pragma integrity_check').fetchone()!=('ok',):
                    raise ValueError('archive corrupt')
                count=out.execute('select count(*) from events').fetchone()[0]
            out.close()
            return count
        except Exception:
            target.unlink(missing_ok=True)
            raise

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('target')
    parser.add_argument('--source',default=os.getenv('DB','playlog.db'))
    args=parser.parse_args()
    print(copy_archive(args.source,args.target),'events verified')
