"""Windows desktop only. Sample the hidden EXE and its recorder.
Two overlapping synthetic processes share one work. No real game directories.
Use --seconds 86400 or 259200 for a soak test on an awake test desktop.
"""
import argparse
import ctypes as c
import json
import os
import shutil
import subprocess as sp
import sys
import tempfile
import time
from pathlib import Path
from ctypes import wintypes as w
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'scripts'))
from verify_windows import until,measure


def probe(t,executable,seconds):
    app=t/"PlayLog.exe"
    shutil.copyfile(executable,app)
    env=dict(os.environ,LOCALAPPDATA=str(t))
    root=t/"PlayLogAgent"
    root.mkdir()
    meta=root/"desktop-preferences.json"
    def prefs(resume):
        meta.write_text(json.dumps(dict(Auto=False,Approved=False,Resume=resume,Roots=[],Configured=True)))
    prefs(False)
    user=c.windll.user32
    proc=None
    windows=[]
    @c.WINFUNCTYPE(w.BOOL,w.HWND,w.LPARAM)
    def match(hwnd,_):
        pid=w.DWORD()
        user.GetWindowThreadProcessId(w.HWND(hwnd),c.byref(pid))
        if pid.value==proc.pid:
            title=c.create_unicode_buffer(200)
            user.GetWindowTextW(w.HWND(hwnd),title,200)
            if "Windows Agent" in title.value:windows.append(hwnd)
        return True
    def ready():
        if proc.poll() is not None:raise RuntimeError("exited",proc.returncode)
        windows.clear()
        user.EnumWindows(match,0)
        return len(windows)==1 and not user.IsWindowVisible(w.HWND(windows[0])) and (root/"agent.db").is_file()
    def cli(*args):
        p=sp.run([exe,*args],env=env,creationflags=sp.CREATE_NO_WINDOW,capture_output=True,timeout=20)
        if p.returncode:raise RuntimeError(p.stderr)
        return json.loads(p.stdout or 'null')
    def close():
        assert ready()
        assert user.PostMessageW(w.HWND(windows[0]),0x10,0,0)
        assert proc.wait(timeout=10)==0
    exe=None
    child=child2=None
    try:
        proc=sp.Popen([app,"--background"],env=env,creationflags=sp.CREATE_NO_WINDOW)
        until(ready)
        exe=next((t/"PlayLogRuntime").glob("*/playlog-agent.exe"))
        time.sleep(.5)
        close()
        game=t/"街机 临时.exe"
        shutil.copyfile(Path(os.environ["WINDIR"])/"System32/cmd.exe",game)
        cli('register','--title','临时游戏','--exe',game)
        prefs(True)
        proc=sp.Popen([app,"--background"],env=env,creationflags=sp.CREATE_NO_WINDOW)
        until(ready)
        until(lambda:(root/"run.state").exists())
        script='(Get-CimInstance Win32_Process -Filter "ParentProcessId=%d AND Name=\'playlog-agent.exe\'").ProcessId'%proc.pid
        pid=int(sp.check_output(["powershell.exe","-NoProfile","-NonInteractive","-Command",script],creationflags=sp.CREATE_NO_WINDOW))
        def open_game():return sp.Popen([game,"/q","/d","/c","set /p sample="],env=env,creationflags=sp.CREATE_NO_WINDOW,stdin=sp.PIPE,stdout=sp.DEVNULL,stderr=sp.DEVNULL)
        child=open_game()
        until(lambda:cli('status')['open_sessions']==1)
        child2=open_game()
        start=time.monotonic()
        pids=[pid,proc.pid]
        stats=[measure(p) for p in pids]
        sums=[]
        for index in range(seconds):
            time.sleep(1)
            sums.append(sum(measure(p)[1] for p in pids))
            if (index+1)%3600==0:
                print("Samples",index+1,"elapsed",round(time.monotonic()-start,2),"last MiB",round(sums[-1],2),flush=True)
        elapsed=time.monotonic()-start
        cpu=sum(measure(p)[0]-entry[0] for p,entry in zip(pids,stats))
        print("Real PlayLog.exe, hidden, recorder+WPF, 2 overlapping dummy games, %.2fs, %.4fs CPU (%.3f%% of one CPU) mean/peak %.2f/%.2f MiB"%(elapsed,cpu,100*cpu/elapsed,sum(sums)/len(sums),max(sums)),flush=True)
        assert cli('status')['open_sessions']==1
        child.communicate(b"end\r\n",timeout=5)
        time.sleep(3.1)
        assert cli("status")["open_sessions"]==1 and cli("status")["closed_sessions"]==0
        child2.communicate(b"end\r\n",timeout=5)
        until(lambda:cli('status')['closed_sessions']==1)
        print("after exit",cli("status"),flush=True)
        cli('stop')
        until(lambda:not (root/"run.state").exists())
        close()
        assert cli("archive-doctor")["healthy"]
        assert cli('status')['open_sessions']==0
        print("resume after re-opening desktop, real collector launches, only one session, clean shutdown PASS")
    finally:
        for ch in [child,child2]:
            if ch and ch.poll() is None:ch.communicate(b"end\r\n",timeout=5)
        if exe and (root/"run.state").exists():cli('stop')
        if proc and proc.poll() is None:
            proc.terminate()
            proc.wait()
        time.sleep(.5)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe",type=Path)
    parser.add_argument("--seconds",type=int,default=60)
    options=parser.parse_args()
    if options.seconds<5:
        parser.error("at least 5 seconds")
    with tempfile.TemporaryDirectory(prefix="PlayLog-isolated-") as directory:
        probe(Path(directory),options.exe,options.seconds)
