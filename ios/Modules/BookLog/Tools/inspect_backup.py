#!/usr/bin/env python3
"""Local ZIP inventory only: no extraction, upload, file names, contents or secrets printed."""
import argparse, collections, json, stat, zipfile
from pathlib import PurePosixPath

def inspect(path):
    types = collections.Counter(); warnings = collections.Counter(); total = 0
    with zipfile.ZipFile(path) as archive:
        entries = archive.infolist()
        if len(entries) > 10000: raise ValueError('too many entries')
        seen = set()
        for e in entries:
            p = PurePosixPath(e.filename.replace('\\', '/'))
            if p.is_absolute() or '..' in p.parts or (p.parts and ':' in p.parts[0]): warnings['unsafe_path'] += 1
            if str(p) in seen: warnings['duplicate_path'] += 1
            seen.add(str(p))
            if stat.S_ISLNK(e.external_attr >> 16): warnings['symlink'] += 1
            if e.flag_bits & 1: warnings['encrypted'] += 1
            if e.is_dir(): continue
            total += e.file_size
            if e.file_size > 100_000_000: warnings['large_entry'] += 1
            if e.file_size > 1_000_000 and e.file_size / max(e.compress_size,1) > 1000: warnings['compression_ratio'] += 1
            ext = p.suffix.lower()
            types[ext if ext in {'.json','.db','.sqlite','.sqlite3','.xml','.csv','.txt','.epub','.pdf','.jpg','.jpeg','.png','.zip','.bin','.wal','.shm'} else 'other'] += 1
        if total > 500_000_000: warnings['large_total'] += 1
    return {'file_types':dict(types),'uncompressed_bytes':total,'entries':len(entries),'warnings':dict(warnings),'note':'Inventory only; format, validity and reading fields not verified.'}
if __name__ == '__main__':
    p = argparse.ArgumentParser(); p.add_argument('zip'); args=p.parse_args(); print(json.dumps(inspect(args.zip),indent=2,sort_keys=True))
