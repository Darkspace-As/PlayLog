"""Create a synthetic version-1 exchange package and its folder-ready marker.

Usage: python examples/make_fixture.py EXISTING_EMPTY_OUTPUT_DIRECTORY
No private data, no network, no overwrite.
"""
import hashlib
import json
from pathlib import Path
import sys
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


def sha(data):
    return hashlib.sha256(data).hexdigest()


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    dest = Path(sys.argv[1]).resolve(strict=True)
    if not dest.is_dir():
        raise SystemExit("Output must be an existing directory")
    fixture = Path(__file__).resolve().parent / "fixture"
    manifest = (fixture / "manifest.json").read_bytes()
    records = (fixture / "records.json").read_bytes()
    m = json.loads(manifest)
    if m["files"] != [{"path": "records.json", "sha256": sha(records), "size": len(records)}]:
        raise SystemExit("Stale fixture")
    filename = m["package_id"] + ".zip"
    package = dest / filename
    marker = dest / (m["package_id"] + ".ready.json")
    if package.exists() or marker.exists():
        raise SystemExit("Output already exists; use a fresh directory")
    with ZipFile(package, "x", allowZip64=False) as z:
        for name, data in [("manifest.json", manifest), ("records.json", records)]:
            entry = ZipInfo(name)
            entry.compress_type = ZIP_DEFLATED
            z.writestr(entry, data)
    raw = package.read_bytes()
    ready = {
        "format": "playlog.agent.ready.v1",
        "device_id": m["device_id"],
        "package_id": m["package_id"],
        "filename": filename,
        "sha256": sha(raw),
        "bytes": len(raw),
        "scope_sha256": m["scope_sha256"],
        "from_cursor": m["from_cursor"],
        "through_cursor": m["through_cursor"],
    }
    with marker.open("x", encoding="utf-8") as f:
        json.dump(ready, f, separators=(",", ":"))
    print(package)
    print(marker)


if __name__ == "__main__":
    main()
