"""Local interactive desktop only. Launch the actual EXE hidden with a new, isolated empty profile."""
import ctypes as c
from ctypes import wintypes as w
import json, os, shutil, sys, tempfile, time, subprocess as sp
from pathlib import Path

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"scripts"))
from verify_windows import measure, until

def main(t):
    app=t/"PlayLog.exe"
    shutil.copyfile(sys.argv[1],app)
    root=t/"PlayLogAgent"
    root.mkdir()
    (root/"desktop-preferences.json").write_text(json.dumps({"Auto":False,"Approved":False,"Roots":[]}))
    # No HKCU login, hotkey, library or personal media discovery during the smoke test.
    env=dict(os.environ,LOCALAPPDATA=str(t))
    proc=sp.Popen([app,"--background"],env=env,creationflags=sp.CREATE_NO_WINDOW)
    windows=[]
    user=c.windll.user32
    @c.WINFUNCTYPE(w.BOOL,w.HWND,w.LPARAM)
    def match(hwnd,_):
        pid=w.DWORD()
        user.GetWindowThreadProcessId(w.HWND(hwnd),c.byref(pid))
        if pid.value==proc.pid:
            title=c.create_unicode_buffer(200)
            user.GetWindowTextW(w.HWND(hwnd),title,200)
            if "Windows Agent" in title.value:
                windows.append(hwnd)
        return True
    def ready():
        if proc.poll() is not None: raise RuntimeError("desktop exited before startup",proc.returncode)
        windows.clear()
        user.EnumWindows(match,0)
        return len(windows)==1 and not user.IsWindowVisible(w.HWND(windows[0])) and (root/"agent.db").is_file()
    try:
        until(ready,20)
        assert not (root/"run.state").exists()
        assert len(list((t/"PlayLogRuntime").glob("*/playlog-agent.exe")))==1
        start=time.monotonic()
        cpu0,_=measure(proc.pid)
        mem=[]
        for _ in range(int(sys.argv[2]) if len(sys.argv)>2 else 15):
            time.sleep(1)
            cpu,ws=measure(proc.pid)
            mem.append(ws)
        elapsed=time.monotonic()-start
        assert ready()
        assert user.PostMessageW(w.HWND(windows[0]),0x10,0,0)
        assert proc.wait(timeout=12)==0
        print("WPF startup, isolated runtime, tray mode, clean exit PASS")
        print("Empty hidden dashboard only, %.2fs CPU %.4fs (%.3f%% of one logical CPU), working set mean/peak %.2f/%.2f MiB" %
              (elapsed,cpu-cpu0,100*(cpu-cpu0)/elapsed,sum(mem)/len(mem),max(mem)))
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()

if __name__=="__main__":
    with tempfile.TemporaryDirectory(prefix="PlayLogGUI-") as t:
        main(Path(t))
