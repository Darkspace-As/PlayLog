"""Build offline, path-only Windows index. Developer tool: python save_rules.py manifest.yaml (PyYAML 6)."""
import gzip
import hashlib
from pathlib import Path
import sys
import yaml

# Pinned upstream content. Never download or execute user-supplied manifests in the desktop.
REVISION = "ed36f19525e4ff03435b8daff7cf538cbe1f21b0"
EXPECTED = "105e1305a2df2d1536d84ad7016d64187941c2f293de6aa2b3974988d519fced"
raw = Path(sys.argv[1]).read_bytes()
if hashlib.sha256(raw).hexdigest() != EXPECTED:
    raise SystemExit("Unexpected manifest. Review the upstream revision before updating this index.")
data = yaml.load(raw, Loader=getattr(yaml, "CSafeLoader", yaml.SafeLoader))
rows = set()
for title, entry in data.items():
    for store in ("steam", "gog"):
        product = str(entry.get(store, {}).get("id", ""))
        if not product.isdecimal():
            continue
        key = store.title() + "\t" + product + "\t"
        paths = set()
        for path, props in entry.get("files", {}).items():
            if "save" not in props.get("tags", []):
                continue
            if not any(c.get("os", "windows") == "windows" and c.get("store", store) == store
                       for c in props.get("when", []) or [{}]):
                continue
            if any(ord(c) < 32 for c in path):
                continue
            paths.add(path)
        if entry.get("registry"):
            paths.add("!registry")
        for path in paths or ["!missing"]:
            rows.add(key + path)
out = Path(__file__).resolve().parent.parent / "windows" / "locations.gz"
out.write_bytes(gzip.compress(("\n".join(sorted(rows)) + "\n").encode(), mtime=0))
print(len(rows), "rows", out.stat().st_size, "bytes")
