"""Run on a Windows interactive desktop: python live_window.py path/to/PlayLog.exe"""
from pathlib import Path
import ctypes as c,uuid
import subprocess as sp
name="PlayLogQATest"+uuid.uuid4().hex
fn=c.windll.user32.CreateDesktopW
fn.restype=c.c_void_p
desktop=fn(name,None,None,0,0x1ff,None)
assert desktop
start=sp.STARTUPINFO()
start.lpDesktop=name

import tempfile,os,shutil,sys
fx=Path(os.environ['WINDIR'])/"Microsoft.NET/Framework64/v4.0.30319"
with tempfile.TemporaryDirectory(prefix="PL-Controls-") as tmp:
    t=Path(tmp)
    env=dict(os.environ,LOCALAPPDATA=tmp)
    app=t/"PlayLog.exe"
    shutil.copyfile(sys.argv[1],app)
    (t/"fixture").touch()
    game=t/"Fixture.exe"
    shutil.copyfile(Path(os.environ["WINDIR"])/"System32/cmd.exe",game)
    exe=t/"ControlTest.exe"
    refs=["WPF/PresentationFramework","WPF/WindowsBase","WPF/PresentationCore","System.Xaml","System.Web.Extensions"]
    sp.run([fx/"csc.exe","/platform:x64","/nologo","/codepage:65001","/out:"+str(exe),"/r:"+str(app),
        *["/r:"+str(fx/(name+".dll")) for name in refs],Path(__file__).with_name("LiveWindow.cs")],check=True)
    child=sp.Popen([game,"/q","/d","/c","set /p name="],env=env,stdin=sp.PIPE,stdout=sp.DEVNULL,stderr=sp.DEVNULL,creationflags=sp.CREATE_NO_WINDOW)
    try:
        with tempfile.TemporaryFile() as out:
            env["PLAYLOG_FIXTURE_PID"]=str(child.pid)
            proc=sp.run([exe,"--background",*sys.argv[2:]],startupinfo=start,env=env,stdout=out,stderr=out,timeout=180,creationflags=sp.CREATE_NO_WINDOW)
            out.seek(0)
            print(out.read().decode("utf-8-sig","replace"))
            proc.check_returncode()
    finally:
        child.communicate(b"done\r\n",timeout=5)
        if (t/"PlayLogAgent/run.state").is_file():
            engine=next((t/"PlayLogRuntime").glob("*/playlog-agent.exe"))
            sp.run([engine,"stop"],env=env,creationflags=sp.CREATE_NO_WINDOW)
            import time
            time.sleep(1.4)
