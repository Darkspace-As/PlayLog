"""Export a metadata-only Agent v1 JSON file without shell encoding/overwrite issues.

Usage:
  python agent/examples/export_mobile_json.py AGENT_EXE NEW_JSON --data-dir DATA [--include sessions,media,saves,history] [--games UUID,UUID] [--from UNIX] [--to UNIX] [--since CURSOR]

Requires an already-built Agent, never launches games, never reads other game
data directly, and never includes original files. The existing Agent CLI
opens its database with its normal migration/backup rules.
The destination must be outside the Agent data directory. Only an explicitly
chosen, new .json file is written. On Windows os.rename is non-overwriting;
on POSIX a same-directory hard link publishes the fully synced temporary file.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("agent",type=Path)
    parser.add_argument("destination",type=Path)
    parser.add_argument("--data-dir",type=Path)
    parser.add_argument("--include",default="sessions")
    for flag in ("games","from","to","since"):
        parser.add_argument("--"+flag)
    args=parser.parse_args()
    # Require an explicit data dir to prevent accidental writes into managed
    # storage and to make source/target selection transparent.
    if args.data_dir is None:
        parser.error("--data-dir is required (the existing Agent data directory)")
    root=args.data_dir.resolve(strict=True)
    if not (root/"agent.db").is_file():
        parser.error("Agent database missing; select an existing data directory")
    parent=args.destination.parent.resolve(strict=True)
    destination=parent/args.destination.name
    if destination.suffix.lower()!=".json" or parent==root or root in parent.parents or destination.exists() or destination.is_symlink():
        parser.error("choose a new .json outside the Agent data directory")
    command=[str(args.agent.resolve(strict=True)),"--data-dir",str(root),"package-preview","--files","none","--include",args.include]
    for flag in ("games","from","to","since"):
        value=getattr(args,flag)
        if value is not None:
            command+=["--"+flag,value]
    raw=subprocess.check_output(command)
    if len(raw)>64*1024*1024:
        raise SystemExit("JSON preview exceeds the iOS transfer limit; split selection")
    envelope=json.loads(raw)
    m=envelope["manifest"]
    if m["format"]!="playlog.agent.exchange" or m["schema_version"]!=1 or len(m["files"])!=1 or m["files"][0]["path"]!="records.json":
        raise SystemExit("unexpected Agent metadata format")
    tmp=None
    try:
        with tempfile.NamedTemporaryFile(dir=parent,prefix=".playlog-json-",suffix=".partial",delete=False) as f:
            tmp=Path(f.name)
            f.write(raw);f.flush();os.fsync(f.fileno())
        # Read back and compare byte checksum before immutable publication.
        if hashlib.sha256(tmp.read_bytes()).digest()!=hashlib.sha256(raw).digest():
            raise SystemExit("temporary output verification failed")
        if os.name=="nt":
            os.rename(tmp,destination)
        else:
            os.link(tmp,destination)
        print(destination)
    finally:
        if tmp is not None:
            tmp.unlink(missing_ok=True)


if __name__=="__main__":
    main()
