"""Exercise the shipped single file in a disposable LOCALAPPDATA. No real libraries."""
import struct, os, sys, sqlite3, time, shutil, json, zipfile, hashlib, tempfile, subprocess as sp, base64
from pathlib import Path
from contextlib import closing

repo = Path(__file__).resolve().parents[3]
fx = Path(os.environ["WINDIR"])/"Microsoft.NET/Framework64/v4.0.30319"
hidden = sp.CREATE_NO_WINDOW
png = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")

def put(path, value):
    path.parent.mkdir(exist_ok=True, parents=True)
    if isinstance(value, bytes):
        path.write_bytes(value)
    else:
        path.write_text(value, encoding="utf8")
    return path

def fake(path):
    path.parent.mkdir(exist_ok=True, parents=True)
    shutil.copyfile(Path(os.environ["WINDIR"])/"System32/cmd.exe",path)
    return path

def check_core(z):
    with zipfile.ZipFile(z) as bundle:
        manifest=bundle.read("manifest.json").decode()
        records=bundle.read("records.json").decode()
    packet = [manifest, records, hashlib.sha256(z.read_bytes()).hexdigest()]
    js = """
    const [m,r,hash]=JSON.parse(require('fs').readFileSync(0,'utf8'));
    const sha=x=>require("crypto").createHash("sha256").update(x).digest("hex");
    const core=require('./ios/AgentExchangeCore.js'),assert=require('node:assert/strict');
    const a=core.plan("",m,r,hash,sha), b=core.plan(JSON.stringify(a.ledger),m,r,hash,sha);
    assert.equal(b.preview.duplicate,true);
    assert.equal(a.preview.sessions,1);
    const dev=Object.values(a.ledger.devices)[0];
    assert.equal(Object.keys(dev.sessions).length,1);
    assert.equal(Object.keys(dev.save_versions).length,1);
    assert.ok(Object.values(dev.assets).some(x=>x.row.kind==="screenshot"));
    assert.ok(Object.values(dev.assets).some(x=>x.row.kind==="recording"));
    """
    sp.run(["node","-e",js], cwd=repo, input=json.dumps(packet).encode(),check=True)
    return json.loads(records)

def run(t):
    put(t/"synthetic-test","")
    app=t/"PlayLog.exe"
    shutil.copyfile(sys.argv[1],app)
    refs=["WPF/PresentationFramework","WPF/WindowsBase","WPF/PresentationCore","System.Xaml","System.Web.Extensions"]
    harness=t/"Smoke.exe"
    sp.run([fx/"csc.exe","/platform:x64","/nologo","/codepage:65001","/out:"+str(harness),"/r:"+str(app),
            *["/r:"+str(fx/(name+".dll")) for name in refs],Path(__file__).with_name("Smoke.cs")], check=True)
    def check(*args):
        with tempfile.TemporaryFile() as out:
            proc=sp.run([harness,*args],stdout=out,stderr=out,env=dict(os.environ,LOCALAPPDATA=str(t)),timeout=55,creationflags=hidden)
            out.seek(0)
            result=out.read().decode("utf8","replace").strip()
        if proc.returncode:raise RuntimeError(args,result)
        return json.loads(result) if result else {}
    def until(fn):
        end=time.monotonic()+20
        while time.monotonic()<end:
            data=check("read")
            if fn(data):return data
            time.sleep(.55)
        raise RuntimeError("timeout",data)
    assert not check("init")["Library"]
    steam=t/"Steam"
    lib=t/"另一目录 SteamLibrary"
    put(steam/"steamapps/libraryfolders.vdf",'"libraryfolders" { "1" { "path" "'+lib.as_posix()+'" } }')
    put(lib/"steamapps/appmanifest_2358720.acf",'"AppState" { "appid" "2358720" "installdir" "BlackMythWukong" "name" "黑神话：悟空" "buildid" "123456" }')
    root=lib/"steamapps/common/BlackMythWukong"
    # Steam appinfo v41 and v42. The app cache explicitly marks the second entry as software.
    keys=["appinfo","common","type","extended","developer","config","launch","0","executable"]
    pool=b"".join(k.encode()+b"\x00" for k in keys)
    def kv(key,value):
        if type(value)==bytes:return b"\x00"+struct.pack("<I",keys.index(key))+value+b"\x08"
        return b"\x01"+struct.pack("<I",keys.index(key))+value.encode()+b"\x00"
    def entry(kind):
        return kv("appinfo",kv("common",kv("type",kind))+kv("extended",kv("developer","Fixture"))+
                  kv("config",kv("launch",kv("0",kv("executable","b1.exe")))))+b"\x08"
    apps=[(2358720,entry("Game")),(777,entry("Application"))]
    blocks=b"".join(struct.pack("<II",aid,len(blob)+60)+bytes(60)+blob for aid,blob in apps)+bytes(4)
    put(steam/"appcache/appinfo.vdf",struct.pack("<IIQ",0x07564429,1,16+len(blocks))+blocks+struct.pack("<I",len(keys))+pool)
    put(lib/"steamapps/appmanifest_777.acf",'"AppState" { "appid" "777" "installdir" "Utility" "name" "Utility" }')
    fake(lib/"steamapps/common/Utility/Utility.exe")
    fake(root/"b1.exe")
    target=fake(root/"b1/Binaries/Win64/b1-Win64-Shipping.exe")
    put(steam/"userdata/123/config/localconfig.vdf",'"UserLocalConfigStore" { "Software" { "Valve" { "Steam" { "Apps" { "2358720" { "Playtime" "73" } } } } } }')
    put(steam/"userdata/123/760/remote/2358720/screenshots/shot.png",png)
    put(root/"b1/Saved/SaveGames/1/test.sav",b"synthetic save")
    put(root/"Recordings/clip.mp4",b"synthetic recording index")
    put(t/"Captures/黑神话：悟空 2026-12-24 01-02-03.mp4",b"synthetic capture")
    put(t/"Captures/Unrelated 2026-12-24 01-02-04.mp4",b"skip")
    epic=t/"Epic/Manifests"
    fake(t/"EpicStore/Play.exe")
    put(epic/"item.item",json.dumps(dict(InstallLocation=str(t/"EpicStore"),LaunchExecutable="Play.exe",DisplayName="Epic Test",CatalogItemId="xy128",AppVersionString="2.1")))
    put(epic/"broken.item",b"{")
    xbox=t/"XboxGames"
    fake(xbox/"Abc/Content/Abc.exe")
    put(xbox/"Abc/Content/MicrosoftGame.config",'<Game><Identity Name="Game.Abc" Version="1.2.3.0"/><ShellVisuals DefaultDisplayName="Console"/><ExecutableList><Executable Name="Abc.exe"/></ExecutableList></Game>')
    amz=t/"Amazon Games"
    db=amz/"Data/Games/Sql/GameInstallInfo.sqlite"
    db.parent.mkdir(parents=True)
    home=amz/"Library/TestGame"
    fake(home/"TestGame.exe")
    fake(home/"other.exe")
    put(home/"fuel.json",json.dumps({"main":{"command":"TestGame.exe"}}))
    with closing(sqlite3.connect(db)) as c,c:
        c.execute("CREATE TABLE DbSet(Id TEXT,ProductTitle TEXT,InstallDirectory TEXT,Installed INTEGER,Version TEXT)")
        c.execute("INSERT INTO DbSet VALUES('az123','Test Game',?,1,'9.2')",(str(home),))
    loose=t/"自选游戏"
    for name in ["One","Two","setup"]:
        fake(loose/"Unknown"/(name+".exe"))
    roots=[steam.as_uri(),steam/"steamapps",epic,amz,xbox,loose]
    before=check("scan","no",*roots)
    assert not check("read")["Library"]
    assert not before["watches"]
    assert any(x["Note"]=="开发商 Fixture" for x in before["games"])
    ix=buf=b""
    for aid,blob in apps:
        ix+=struct.pack("<IIII",aid,len(buf),20+len(blob),64)+bytes(64)
        buf+=bytes(20)+blob
    header=struct.pack("<11I",0x0756442A,1,0,256,len(apps),len(ix),len(keys),len(pool),len(buf),0,0)
    put(steam/"appcache/appinfo/appinfo_00.vdf",header+ix+pool+buf)
    first=check("scan","yes",*roots)
    print([(g["Name"],g["Title"],g["BuildText"],g["Bound"]) for g in first["games"]],first["issues"],flush=True)
    assert any(x["Note"]=="开发商 Fixture" for x in first["games"])
    assert not any(g["Title"]=="Utility" for g in first["games"])
    assert sorted(g["Provider"] for g in first["games"] if g["Bound"])==["Amazon","Epic","Steam","Xbox"], first
    assert any(g["Provider"]=="Local" and len(g["Choices"])==2 and not g["Reliable"] for g in first["games"])
    again=check("scan","yes",*roots)
    assert len(again["watches"])==len(first["watches"])==4, first["watches"]
    initial=check("read")
    assert len(initial["Library"])==4
    g=next(a for a in initial["Library"] if a["Source"]=="Steam")
    assert g["Build"]=="Build 123456" and g["History"]==[73] and g["Total"]==0,g
    # The runner may expose TEMP via an 8.3 alias. The recorder stores a long path.
    # Require a single rule resolving to the actual Shipping file, not its launcher.
    assert len(g["Paths"])==1 and target.samefile(g["Paths"][0]), (target,g)
    assert not (root/"b1.exe").samefile(g["Paths"][0])
    print("consent, 4 platforms, recursive folder, cross-library, build and separate history PASS",flush=True)
    assert sum(x["archived"] for x in check("capture-scan"))==4
    assert sum(x["archived"] for x in check("capture-scan"))==0
    g=next(a for a in check("read")["Library"] if a["Source"]=="Steam")
    assert (g["Shots"],g["Videos"],g["Saves"])==(1,2,1),g
    check("archive",t/"copy",t/"restored")
    assert (t/"copy.png").read_bytes()==png
    assert [p.read_bytes() for p in (t/"restored").rglob("*.sav")]==[b"synthetic save"]
    child=None
    try:
        check("start")
        check("scan","yes",*roots)
        child=sp.Popen([target,"/q","/d","/c","set /p test="],creationflags=hidden,stdin=sp.PIPE,stdout=sp.DEVNULL,stderr=sp.DEVNULL)
        until(lambda s:len(s["Active"])==1 and s["Active"][0]["Ms"]>=1000)
        child.communicate(b"end\r\n", timeout=5)
        until(lambda s:len(s["Active"])==0 and s["Total"]==1)
    finally:
        if child and child.poll() is None:child.communicate(b"end\r\n",timeout=5)
        result=check("stop")
    assert not result["Running"]
    for mode in ("none","all"):
        z=t/(mode+".zip")
        check("export",z,mode)
        rec=check_core(z)
        assert rec["sessions"][0]["observed_run_ms"]==result["Recent"][0]["Ms"]
        assert rec["steam_history"][0]["cumulative_minutes"]==73
    check("draw",*sys.argv[2:])
    print("Windows independent process, %d ms, verified media, restore copy, ZIP -> iOS JS core and replay, 8 views PASS"%result["Recent"][0]["Ms"])

if __name__=="__main__":
    with tempfile.TemporaryDirectory(prefix="PL-win-") as directory:
        run(Path(directory).resolve(strict=True))
