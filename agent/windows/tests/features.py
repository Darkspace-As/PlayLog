"""Real Windows exporter to iOS shared receiver, synthetic data only."""
import sqlite3, json, hashlib, uuid, zipfile
from contextlib import closing
import os, sys, tempfile, shutil, subprocess as sp
from pathlib import Path

fx=Path(os.environ["WINDIR"])/"Microsoft.NET/Framework64/v4.0.30319"
with tempfile.TemporaryDirectory(prefix="PL-Medals-") as base:
    d=Path(base)
    app=d/'PlayLog.exe'
    shutil.copyfile(sys.argv[1],app)
    (d/'synthetic-test').touch()
    refs=['WPF/PresentationFramework','WPF/PresentationCore','WPF/WindowsBase','System.Xaml','System.Web.Extensions']
    sp.run([fx/'csc.exe','/platform:x64','/nologo','/codepage:65001','/out:'+str(d/'Features.exe'),'/r:'+str(app),*['/r:'+str(fx/(name+'.dll')) for name in refs],Path(__file__).with_name('Features.cs')],check=True)
    sp.run([d/'Features.exe'],env=dict(os.environ,LOCALAPPDATA=base),check=True,timeout=240)

    packets={}
    for path in d.glob("*.zip"):
        with zipfile.ZipFile(path) as z:
            packets[path.name]=[z.read("manifest.json").decode(),z.read("records.json").decode(),hashlib.sha256(path.read_bytes()).hexdigest()]
    for name in ["delta.json","older.json"]:
        packets[name]=(d/name).read_text(encoding="utf8")
    sp.run(["node",Path(__file__).with_name("medals.js")],input=json.dumps(packets).encode(),check=True)
    with closing(sqlite3.connect(d/"PlayLogAgent"/"agent.db")) as db:
        for game, in db.execute("SELECT id FROM games").fetchall():
            many=not db.execute("SELECT 1 FROM media").fetchone()
            for i in range(22 if many else 1):
                key=str(uuid.uuid4())
                if i==0:db.execute("INSERT INTO objects(game_id,sha256,bytes,created_at) VALUES(?,?,1,1700000000)",(game,'a'*64))
                db.execute("INSERT INTO media(id,game_id,sha256,kind,created_at,association_key,file_ext) VALUES(?,?,?,?,?,?,?)",
                       (key,game,'a'*64,'recording' if i==21 else 'screenshot',1700000000+i,key,'jpg'))
                if many and i==0:
                    src=str(uuid.uuid4())
                    db.execute("PRAGMA foreign_keys=OFF")
                    for j in range(2):
                        db.execute("INSERT INTO capture_entries VALUES(?,?,?,?,?,?,?,?,?)",
                            (str(uuid.uuid4()),src,str(j),game,key,'file',1700000000+j,'file_modified',1700000000+j))
        # Close two distinct sessions in commit order, with the wall clock moving backwards.
        for game,install in db.execute("SELECT game_id,id FROM installations").fetchall():
            for stamp in [200000,100000]:
                db.execute("INSERT INTO sessions SELECT ?,?,?,id,?,?,1000,0,0,'process_exited' FROM devices LIMIT 1",
                           (str(uuid.uuid4()),game,install,stamp,stamp+1000))
        db.commit()
    sp.run([d/"Features.exe","albums"],env=dict(os.environ,LOCALAPPDATA=base),check=True,timeout=60)
