"""Windows desktop or CI. Python 3.10+, .NET Framework csc, PowerShell, Node.
Use only synthetic EXEs and temporary LOCALAPPDATA. --seconds 86400 or 259200 for soak.
--tray requires interactive Explorer and controls only the test tray by PID.
--external-parent tests a separate launcher process on noninteractive runners.
"""
import argparse
import base64
import ctypes as c
from ctypes import wintypes as w
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess as sp
import sys
import tempfile
import time
import zipfile

SCRIPT = Path(__file__).resolve().parent
HIDDEN = sp.CREATE_NO_WINDOW
kernel = c.WinDLL("kernel32", use_last_error=True)


class Memory(c.Structure):
    _fields_ = [("cb", w.DWORD), ("faults", w.DWORD)] + [
        (name, c.c_size_t) for name in "peak working pp p np n page peakpage".split()
    ]


def measure(pid):
    kernel.OpenProcess.restype = w.HANDLE
    h = w.HANDLE(kernel.OpenProcess(0x410, False, pid))
    if not h:
        raise c.WinError(c.get_last_error())
    try:
        mem = Memory()
        mem.cb = c.sizeof(mem)
        ticks = [c.c_uint64() for _ in range(4)]
        if not kernel.GetProcessTimes(h, *map(c.byref, ticks)):
            raise c.WinError(c.get_last_error())
        if not c.windll.psapi.GetProcessMemoryInfo(h, c.byref(mem), mem.cb):
            raise c.WinError()
        return sum(t.value for t in ticks[2:]) / 1e7, mem.working / 2**20
    finally:
        kernel.CloseHandle(h)


def close_tray(pid):
    user = c.windll.user32
    sent = []

    @c.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
    def match(hwnd, _):
        owner = w.DWORD()
        user.GetWindowThreadProcessId(w.HWND(hwnd), c.byref(owner))
        name = c.create_unicode_buffer(128)
        user.GetClassNameW(w.HWND(hwnd), name, len(name))
        if owner.value == pid and name.value == "PlayLogAgentTrayWindow":
            sent.append(user.PostMessageW(w.HWND(hwnd), 0x10, 0, 0))
        return True

    user.EnumWindows(match, 0)
    assert sent == [1], "test tray not found"


def until(check, timeout=25):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if check():
            return
        time.sleep(0.2)
    raise TimeoutError("expected process state did not arrive")


def check_welcome_close(t, exe):
    """WM_CLOSE can arrive inside the modal welcome dialog's nested message loop."""
    env = dict(os.environ, LOCALAPPDATA=str(t))
    state = t / "PlayLogAgent" / "run.state"
    user = c.windll.user32
    dialog = []

    @c.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
    def match(hwnd, _):
        owner = w.DWORD()
        h = w.HWND(hwnd)
        user.GetWindowThreadProcessId(h, c.byref(owner))
        if owner.value == proc.pid and user.IsWindowVisible(h) and user.GetDlgItem(h, 7):
            name = c.create_unicode_buffer(128)
            user.GetClassNameW(h, name, len(name))
            if name.value == "#32770":
                dialog.append(h)
        return True

    def ready():
        user.EnumWindows(match, 0)
        return bool(dialog)

    proc = sp.Popen([exe], env=env, creationflags=HIDDEN)
    try:
        until(state.exists)
        until(ready)
        time.sleep(.5)
        close_tray(proc.pid)
        time.sleep(.5)
        assert proc.poll() is None and state.exists(), "nested close orphaned recorder"
        assert user.PostMessageW(dialog[0], 0x111, 7, 0)  # WM_COMMAND / IDNO
        assert proc.wait(15) == 0 and not state.exists()
        print("PASS welcome dialog deferred shutdown and recorder drained")
    finally:
        if proc.poll() is None:
            proc.terminate()
            proc.wait(10)
        if state.exists():
            sp.run([exe, "stop"], env=env, creationflags=HIDDEN, timeout=10)
            until(lambda: not state.exists())


def run(t, exe, tray, seconds, ludusavi, external_parent):
    data = t / "PlayLogAgent"
    game = t / "合成 游戏.exe"
    link = t / "external shortcut.lnk"
    stop = t / "finish"
    env = dict(os.environ, LOCALAPPDATA=str(t), GAME=str(game), SHORTCUT=str(link))
    ps = ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command"]

    def cli(*args):
        out = sp.run([exe, "--data-dir", data, *args], env=env, check=True, stdout=sp.PIPE,
                     creationflags=HIDDEN, timeout=60).stdout
        return json.loads(out) if out else None

    source = t / "fixture.cs"
    source.write_text('''class Fixture {
        static void Main() {
            string flag = System.IO.Path.Combine(System.AppDomain.CurrentDomain.BaseDirectory, "finish");
            var watch = System.Diagnostics.Stopwatch.StartNew();
            while (!System.IO.File.Exists(flag) && watch.Elapsed.TotalHours < 74)
                System.Threading.Thread.Sleep(200);
        }
    }''', encoding="ascii")
    compiler = Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
    sp.run([compiler, "/nologo", "/target:winexe", "/out:" + str(game), source], check=True, creationflags=HIDDEN)
    if not external_parent:
        sp.run(ps + ["$ErrorActionPreference='Stop';"
                     "$s=(New-Object -ComObject WScript.Shell).CreateShortcut($env:SHORTCUT);"
                     "$s.TargetPath=$env:GAME; $s.Save()"], env=env, check=True,
               stdout=sp.PIPE, stderr=sp.STDOUT, creationflags=HIDDEN)
        assert link.is_file()
    reg = cli("register", "--title", "合成游戏", "--exe", game)
    assert not cli("autostart-status")["enabled"]
    assert cli("sync-list") == []
    for kind, filename, content in [
        ("recording", "clip.mp4", b"synthetic recording"),
        ("screenshot", "frame.png", base64.b64decode(
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")),
        ("save", "slot.sav", b"save v1"),
    ]:
        folder = t / kind
        folder.mkdir()
        (folder / filename).write_bytes(content)
        binding = ["--game-id", reg["game_id"], "--installation-id", reg["installation_id"], "--root", folder]
        if kind == "save" and ludusavi:
            # Test an explicitly supplied portable Ludusavi in isolation, never its real config.
            tool = t / "ludusavi.exe"
            shutil.copy2(ludusavi, tool)
            (t / "ludusavi.portable").touch()
            (t / "manifest.yaml").write_text("{}\n", encoding="utf8")
            config = dict(roots=[], backup=dict(path=(t/"unused").as_posix()),
                          customGames=[dict(name="Fixture", files=[(folder / filename).as_posix()])])
            (t / "config.yaml").write_text(json.dumps(config), encoding="utf8")
            env["APPDATA"] = str(t)
            sp.run([tool, "--version"], check=True, env=env, creationflags=HIDDEN)
            preview = ["--exe", tool, "--title", "Fixture"]
            assert cli("ludusavi-preview", *preview, "--root", folder)["selected_count"] == 1
            cli("ludusavi-add", *preview, *binding)
            print("Ludusavi single-game preview and explicit whitelist PASS")
        else:
            cli("capture-add", "--kind", kind, *binding)
    cli("capture-scan")
    args = [] if tray else ["--data-dir", data, "run"]
    # The tray detaches from its console. A launcher may also close its
    # stderr pipe before WM_CLOSE. Writing diagnostics must not abort shutdown.
    proc = sp.Popen([exe, *args], env=env, creationflags=HIDDEN, stderr=sp.PIPE)
    proc.stderr.close()
    direct = launcher = None
    try:
        until(lambda: (data / "run.state").exists() or proc.poll() is not None)
        assert proc.poll() is None
        pids = [proc.pid]
        if tray:
            child = sp.check_output(ps + [f'(Get-CimInstance Win32_Process -Filter "ParentProcessId={proc.pid} AND Name=\'playlog-agent.exe\'").ProcessId'],
                                    creationflags=HIDDEN)
            pids.append(int(child))
        if external_parent:
            # Independent launcher, no desktop/Explorer or scripting host required.
            # The Agent must observe its child before the direct instance starts.
            launcher = sp.Popen([sys.executable, "-c",
                "import subprocess,sys;sys.exit(subprocess.call([sys.argv[1]]))", str(game)],
                env=env, creationflags=HIDDEN)
        else:
            os.startfile(link)
        until(lambda: cli("status")["open_sessions"] == 1)
        direct = sp.Popen([game], env=env, creationflags=HIDDEN)
        start = time.monotonic()
        cpu0 = sum(measure(p)[0] for p in pids)
        total = peak = count = 0
        while time.monotonic() - start < seconds:
            samples = [measure(p) for p in pids]
            rss = sum(m[1] for m in samples)
            total += rss
            peak = max(peak, rss)
            count += 1
            if count % 60 == 0:
                assert cli("status")["open_sessions"] == 1
                print(f"elapsed={time.monotonic()-start:.1f}s working={rss:.2f} MiB", flush=True)
            time.sleep(1)
        cpu = sum(measure(p)[0] for p in pids) - cpu0
        elapsed = time.monotonic() - start
        assert direct.poll() is None
        stop.touch()
        direct.wait(10)
        until(lambda: cli("status")["closed_sessions"] == 1)
        if tray:
            close_tray(proc.pid)
        else:
            cli("stop")
        code = proc.wait(30)
        assert code == 0, f"unexpected shutdown exit {code:#x}"
        assert not (data / "run.state").exists()
        assert cli("status")["open_sessions"] == 0
    finally:
        stop.touch(exist_ok=True)
        if direct is not None:
            direct.wait(10)
        if launcher is not None:
            launcher.wait(10)
        if proc.poll() is None:
            try:
                cli("stop")
            finally:
                proc.terminate()
                proc.wait(10)
    out = t / "iphone.zip"
    meta = t / "iphone.json"
    scope = ["--include", "sessions,media,saves,history"]
    report = cli("package-export", "--destination", out, *scope)
    assert cli("package-verify", "--file", out) == report
    cli("package-json", "--destination", meta, *scope)
    with zipfile.ZipFile(out) as z:
        manifest = z.read("manifest.json").decode()
        records = z.read("records.json").decode()
    sessions = json.loads(records)["sessions"]
    assert len(sessions) == 1 and sessions[0]["end_reason"] == "process_exited"
    observed = sessions[0]["observed_run_ms"]
    assert 0 < observed <= (elapsed + 6) * 1000
    packet = dict(manifest=manifest, records=records, digest=hashlib.sha256(out.read_bytes()).hexdigest(),
                  metadata=meta.read_text(encoding="utf8"), device=report["device_id"], observed=observed)
    sp.run(["node", SCRIPT / "verify_receiver.js"], input=json.dumps(packet).encode(), check=True)
    assert cli("archive-doctor")["healthy"]
    backup = t / "verified-copy"
    assert cli("archive-backup", "--destination", backup)["verified"]
    restored = sp.check_output([exe, "--data-dir", backup, "status"], env=env, creationflags=HIDDEN)
    assert json.loads(restored)["observed_run_ms"] == observed
    print(json.dumps(dict(os=platform.platform(), arch=platform.machine(), tray=tray, processes=len(pids),
                          launch="external-parent" if external_parent else "shortcut",
                          logical_cpus=os.cpu_count(), seconds=round(elapsed, 2), cpu_s=round(cpu, 4),
                          one_core_percent=round(100*cpu/elapsed, 3), mean_working_MiB=round(total/count, 2),
                          peak_sampled_MiB=round(peak, 2), observed_ms=observed, sessions=1,
                          exe_sha256=hashlib.sha256(exe.read_bytes()).hexdigest())), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("--tray", action="store_true")
    parser.add_argument("--seconds", type=int, default=10)
    parser.add_argument("--ludusavi", type=Path, help="trusted Windows Ludusavi 0.31.0 binary")
    parser.add_argument("--external-parent", action="store_true")
    parser.add_argument("--check-welcome", action="store_true", help="also test closing during first-run prompt on desktop")
    args = parser.parse_args()
    if not 6 <= args.seconds <= 259200:
        parser.error("choose 6..259200 seconds")
    if args.check_welcome:
        with tempfile.TemporaryDirectory(prefix="PlayLog-welcome-") as temp:
            check_welcome_close(Path(temp), args.exe.resolve(strict=True))
    with tempfile.TemporaryDirectory(prefix="PlayLog-") as temp:
        run(Path(temp), args.exe.resolve(strict=True), args.tray, args.seconds, args.ludusavi, args.external_parent)
