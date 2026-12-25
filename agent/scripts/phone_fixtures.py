"""Make disposable Windows producer samples for future phone interoperability checks.

Requires the Windows Rust executable from the candidate, Node and FFmpeg.
Only the fresh temporary profile and generated files are used. No Steam login.
"""
import argparse
from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess as sp
import sys
import tempfile
import uuid
import zipfile


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write(file, value):
    file.write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding="utf-8")


def uuid4():
    return str(uuid.uuid4())


def run(engine, ffmpeg, dest, tmp):
    data = tmp / "profile"
    data.mkdir()
    env = dict(os.environ, LOCALAPPDATA=str(tmp), APPDATA=str(tmp))
    packets = {}
    scope = ["--include", "sessions,media,saves,history"]

    def cli(*args, reject=False):
        p = sp.run([engine, "--data-dir", data, *map(str, args)], capture_output=True,
                   env=env, timeout=90, creationflags=sp.CREATE_NO_WINDOW)
        if reject:
            assert p.returncode != 0, "unexpected acceptance"
            return
        if p.returncode:
            raise ValueError(p.stderr.decode("utf-8", "replace"))
        return json.loads(p.stdout) if p.stdout else None

    def bind(app, name):
        root = tmp / str(app)
        root.mkdir()
        exe = root / "Example.exe"
        shutil.copyfile(sys.executable, exe)  # Never run the placeholder executable.
        return cli("desktop-bind", "--platform", "Steam", "--product", app,
                   "--title", name, "--root", root, "--exe", exe)

    game = bind(4100042, "合成测试 · 潮汐旅程")
    bind(4100043, "合成测试 · 空白档案")
    gid = game["game_id"]
    app = dict(steam_appid=4100042, name="Synthetic Tide", developers=["Demo Studio"],
               publishers=["Example"], release_date={"date": "2016-01-03"})
    details = tmp / "store.json"
    write(details, {"4100042": {"success": True, "data": app}})
    cli("steam-details-import", "--file", details)

    def add_session(start, duration):
        with closing(sqlite3.connect(data / "agent.db")) as c, c:
            device = c.execute("SELECT value FROM meta WHERE key='device_id'").fetchone()[0]
            c.execute("INSERT INTO sessions VALUES(?,?,?,?,?,?,?,?,?,?)",
                      (uuid4(), gid, game["installation_id"], device, start, start + duration,
                       duration, 1000, 2000, "process_exited"))

    users = [uuid4(), uuid4()]
    sheet = tmp / "scores.json"

    def snapshot(updated):
        when = 1700000600 if updated else 1700000300
        rows = []
        for i, profile in enumerate(users):
            states = ["unlocked", "unlocked" if updated else "locked", "locked", "unknown"]
            if i:
                states = ["locked", "locked", "locked", "locked"]
            entries = []
            for n, (name, status) in enumerate(zip(["启航", "归港", "深海", "山巅"], states)):
                entries.append(dict(id="DEMO_" + str(n), name=name, state=status, hidden=n == 2,
                                    description="合成目录条目 " + str(n), observed_at=when,
                                    progress="2 / 5" if n == 1 and status == "locked" else "",
                                    unlocked_at=when - 10 if status == "unlocked" and n == 1 else None))
            rows.append(dict(game_id=gid, product_id="4100042", profile_id=profile, source="cache",
                             read_at=when, observed_at=when, earned=states.count("unlocked"), total=4,
                             complete="unknown" not in states, entries=entries))
        write(sheet, rows)

    def inspect(path, label):
        cli("package-verify", "--file", path)
        with zipfile.ZipFile(path) as z:
            manifest, records = (z.read(p).decode() for p in ("manifest.json", "records.json"))
            m = json.loads(manifest)
            for f in m["files"]:
                blob = z.read(f["path"])
                assert len(blob) == f["size"] and hashlib.sha256(blob).hexdigest() == f["sha256"]
            assert str(tmp).lower() not in json.dumps(json.loads(records)).replace("\\\\", "\\").lower()
            packets[label] = [manifest, records, sha(path)]
            return m["through_cursor"]

    def export(name, *opts):
        for suffix in (".zip", ".json"):
            out = dest / (name + suffix)
            cli("package-json" if suffix == ".json" else "package-export", "--destination", out,
                *scope, "--files", "none", *opts)
            if suffix == ".zip":
                cursor = inspect(out, name + suffix)
            else:
                packets[name + suffix] = out.read_text(encoding="utf-8")
        return cursor

    for kind in ("screenshot", "recording", "save"):
        folder = tmp / kind
        folder.mkdir()
        if kind == "save":
            slot = folder / "demo.sav"
            slot.write_bytes(b"PlayLog synthetic slot 1")
        else:
            media = ["-frames:v", "1", folder / "demo.png"] if kind == "screenshot" else [
                "-t", "1", "-an", "-pix_fmt", "yuv420p", folder / "demo.mp4"]
            sp.run([ffmpeg, "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i",
                    "testsrc2=size=320x180:rate=12", *media], check=True, timeout=20)
        cli("capture-add", "--kind", kind, "--game-id", gid, "--installation-id",
            game["installation_id"], "--root", folder)
    cli("capture-scan")
    add_session(1700000000000, 60000)
    sync = dest / "ready-v1"
    sync.mkdir()
    target = cli("sync-config", "--kind", "folder", "--destination", sync, *scope,
                 "--files", "all")["id"]
    cli("sync-enable", "--target", target)
    cli("sync-now", "--target", target)
    snapshot(False)
    scores = ["--achievements-json", sheet]
    first = export("v1-full")
    second = export("v2-full", *scores)
    export("v2-one-game", *scores, "--games", gid)
    slot.write_bytes(b"PlayLog synthetic slot 2")
    cli("capture-scan")
    add_session(1700000400000, 31001)
    snapshot(True)
    cli("sync-now", "--target", target)
    export("v1-delta", "--since", first)
    export("v2-delta", *scores, "--since", second)
    export("v2-current", *scores)
    for f in sync.rglob("*.ready.json"):
        marker = json.loads(f.read_bytes())
        cli("sync-verify-ready", "--file", f)
        archive = f.parent / marker["filename"]
        assert sha(archive) == marker["sha256"]
        inspect(archive, "ready-full" if marker["from_cursor"] is None else "ready-delta")
    # Keep invalid cases outside the delivery directory.
    assert "ready-full" in packets and "ready-delta" in packets
    bad = tmp / "bad.zip"
    bad.write_bytes((dest / "v2-full.zip").read_bytes()[:-48])
    cli("package-verify", "--file", bad, reject=True)
    src = dest / "v2-delta.zip"
    with zipfile.ZipFile(src) as original, zipfile.ZipFile(bad, "w") as broken:
        broken.writestr("manifest.json", original.read("manifest.json"))
    cli("package-verify", "--file", bad, reject=True)
    assert cli("archive-doctor")["healthy"]
    check = Path(__file__).with_name("phone_fixtures.js")
    sp.run(["node", check], input=json.dumps(packets).encode(), check=True)
    files = {p.relative_to(dest).as_posix(): sha(p) for p in sorted(dest.rglob("*")) if p.is_file()}
    write(dest / "checksums.json", {"engine": sha(engine), "sha256": files})
    print("PASS all ready pairs, ZIP checksums, missing records, truncated ZIP, isolated profile")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--ffmpeg", default="ffmpeg")
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory(prefix="PlayLog-Integration-") as temp:
        run(args.engine.resolve(), args.ffmpeg, args.destination.resolve(), Path(temp))
