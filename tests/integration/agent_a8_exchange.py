"""Synthetic end-to-end producer -> the exact iOS JS protocol core.

python tests/integration/agent_a8_exchange.py /path/to/playlog-agent [--fixtures DIRECTORY]
Uses only an isolated temp directory and an existing harmless executable;
no private games, account, network, or actual launch.
"""
import argparse
from contextlib import closing
import base64
import hashlib
import json
from pathlib import Path
import sqlite3
import shutil
import subprocess
import sys
import tempfile
import struct
import zlib
import uuid
import zipfile

ROOT=Path(__file__).resolve().parents[2]
def run():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("agent",type=Path)
    parser.add_argument("--fixtures",type=Path)
    args=parser.parse_args()
    binary=args.agent.resolve()
    with tempfile.TemporaryDirectory() as temp:
        t=Path(temp)
        data=t/"data"
        def cli(*argv):
            return json.loads(subprocess.check_output([str(binary),"--data-dir",str(data),*map(str,argv)]))
        exe=t/"SyntheticGame.exe"
        shutil.copy2(sys.executable,exe)  # never launched; no running process can match
        registered=cli("register","--title","Synthetic A8 Game","--exe",exe)
        game,install=registered["game_id"],registered["installation_id"]
        def add_session(start,run):
            with closing(sqlite3.connect(data/"agent.db")) as c, c:
                device=c.execute("SELECT value FROM meta WHERE key='device_id'").fetchone()[0]
                c.execute("INSERT INTO sessions VALUES(?,?,?,?,?,?,?,?,?,?)",
                    (str(uuid.uuid4()),game,install,device,start,start+60000,run,1000,2000,"process_exited"))
        # 1x1 synthetic PNG (not a real gameplay image).
        def chunk(name,body):
            return struct.pack(">I",len(body))+name+body+struct.pack(">I",zlib.crc32(name+body))
        png=b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",1,1,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(b"\0\x64\xc8\0"))+chunk(b"IEND",b"")
        screens=t/"screens";screens.mkdir();(screens/"synthetic.png").write_bytes(png)
        saves=t/"saves";saves.mkdir();(saves/"synthetic.sav").write_bytes(b"synthetic save version 1")
        # Explicit source and stable double observation by the real producer.
        for kind,folder in [("screenshot",screens),("save",saves)]:
            cli("capture-add","--kind",kind,"--game-id",game,"--installation-id",install,"--root",folder)
        cli("capture-scan")
        add_session(1700000000000,60000)
        folder=t/"sync";folder.mkdir()
        target=cli("sync-config","--kind","folder","--destination",folder,"--include","sessions,media,saves,history","--files","all")
        target_id=target["id"]
        cli("sync-enable","--target",target_id)
        cli("sync-now","--target",target_id)
        add_session(1700000200000,31001)
        cli("sync-now","--target",target_id)
        packets=[]
        for ready in folder.glob("*/*.ready.json"):
            marker=json.loads(ready.read_text())
            cli("sync-verify-ready","--file",ready)
            path=ready.parent/marker["filename"]
            raw=path.read_bytes()
            assert hashlib.sha256(raw).hexdigest()==marker["sha256"]
            with zipfile.ZipFile(path) as z:
                manifest=z.read("manifest.json").decode()
                records=z.read("records.json").decode()
                m=json.loads(manifest)
                for f in m["files"]:
                    payload=z.read(f["path"])
                    assert len(payload)==f["size"] and hashlib.sha256(payload).hexdigest()==f["sha256"]
                packet=dict(manifest=manifest,records=records,sha=marker["sha256"],marker=marker)
            packets.append((marker["through_cursor"],packet,path,ready))
        packets.sort(key=lambda x:x[0])
        assert len(packets)==2,[x[0] for x in packets]
        metadata=t/"mobile.json"
        helper=[sys.executable,str(ROOT/"agent/examples/export_mobile_json.py"),str(binary),str(metadata),"--data-dir",str(data),"--include","sessions,media,saves,history"]
        subprocess.run(helper,check=True)
        original=metadata.read_bytes()
        repeated=subprocess.run(helper,capture_output=True)
        assert repeated.returncode!=0 and metadata.read_bytes()==original
        subprocess.run(["node",str(ROOT/"tests/javascript/agent-exchange-producer.js")],input=json.dumps([x[1] for x in packets]+[metadata.read_text(encoding="utf-8")]),text=True,check=True)
        if args.fixtures:
            args.fixtures.mkdir(parents=True,exist_ok=True)
            (args.fixtures/"agent-metadata.json").write_bytes(original)
            for label,(_,packet,path,ready) in zip(("full","delta"),packets):
                (args.fixtures/f"agent-{label}.zip.json").write_text(json.dumps({"base64":base64.b64encode(path.read_bytes()).decode()})+"\n")
                (args.fixtures/f"agent-{label}.ready.json").write_text(ready.read_text())
        print("Actual Agent full/delta/ready ZIP -> iOS JS core: PASS")

if __name__=="__main__": run()
