"""Reproducible PlayLog portable packages. No Git metadata, working data or credentials."""
from hashlib import sha256
from pathlib import Path
import os
import re
import secrets
import subprocess
import sys
import tempfile
import time
import urllib.request
import zipfile
import web_shell

ROOT = Path(__file__).resolve().parent
VERSION = "0.4.0-rc.2"
DIST = ROOT / "dist"
START = b"""import runpy, sys, web_shell, zipfile
web_shell.ROOT = zipfile.Path(sys.argv[0], 'web/')
runpy.run_module('server', run_name='__main__')
"""
DESKTOP = """desktop.pyw tracker.py tracker_store.py steam.py heroic_library.py library_sync.py
archive_history.py journal_schema.py requirements.txt games.example.json library.example.csv""".split()
SERVER = """playlog_core/__init__.py server.py web_shell.py archive_history.py backup.py playlog_core/device_access.py playlog_core/game_groups.py
playlog_core/game_metadata.py journal_schema.py library_sync.py playlog_core/market_monitor.py playlog_core/player_journal.py playlog_core/presence.py
playlog_core/steam_achievements.py playlog_core/steam_login.py playlog_core/store_catalog.py tracker_store.py playlog_core/watchlist.py""".split()


def collect(names):
    files = {}
    for name in names:
        path = ROOT / name
        if path.is_symlink() or not path.resolve().is_relative_to(ROOT):
            raise ValueError(name)
        files[name] = path.read_bytes()
        if name.endswith(('.py', '.pyw')):
            compile(files[name], name, 'exec')
    return files


def package(path, files):
    with zipfile.ZipFile(path, 'w') as archive:
        for name, body in sorted(files.items()):
            entry = zipfile.ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, body, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    with zipfile.ZipFile(path) as archive:
        if archive.testzip() or set(archive.namelist()) != set(files):
            raise ValueError('archive verification failed')


def check(pyzip, desktop):
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        with zipfile.ZipFile(desktop) as archive:
            archive.extractall(work / 'desktop')
        subprocess.run([sys.executable, '-B', '-c',
                        'import tracker,tracker_store,steam,heroic_library,library_sync,psutil'],
                       cwd=work / 'desktop', check=True)
        env = dict(os.environ, DB=str(work/'smoke.db'), HOST='127.0.0.1',
                   PLAYLOG_KEY=secrets.token_hex(24))
        proc = subprocess.Popen([sys.executable, '-I', str(pyzip)], cwd=work, env=env)
        try:
            for _ in range(100):
                if proc.poll() is not None:
                    raise RuntimeError('packaged server exited early')
                if (work/'smoke.db').exists():
                    try:
                        with urllib.request.urlopen('http://127.0.0.1:8787/', timeout=1) as res:
                            assert res.read() == web_shell.asset('/')[0]
                        break
                    except OSError:
                        pass
                time.sleep(.1)
            else:
                raise TimeoutError('packaged server did not start')
            for url in ['/sw.js', *web_shell.VERSIONED]:
                with urllib.request.urlopen('http://127.0.0.1:8787'+url, timeout=3) as res:
                    if res.read() != web_shell.asset(url)[0]:
                        raise ValueError(url)
            if proc.poll() is not None:
                raise RuntimeError('unexpected server exit')
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=10)


def build():
    DIST.mkdir(exist_ok=True)
    name = 'PlayLog-'+VERSION
    web = collect(SERVER + sorted({'web/'+path for path, _ in web_shell.ASSETS.values()}))
    mounted = re.findall(r' - \./([^:]+):/app/', (ROOT/'compose.yaml').read_text())
    if not set(mounted) <= set(web) | {'web'}:
        raise ValueError('missing Compose dependency')
    desktop = collect(DESKTOP)
    with tempfile.TemporaryDirectory(dir=DIST) as temp:
        out = Path(temp)
        pyzip = out / (name+'-web.pyz')
        pc = out / (name+'-desktop.zip')
        bundle = out / (name+'-portable.zip')
        package(pyzip, dict(web, **{'__main__.py': START}))
        package(pc, {**desktop, **collect(['RELEASE_NOTES.md'])})
        package(bundle, {**web, **desktop, **collect(['compose.yaml','RELEASE_NOTES.md','RELEASE_CHECKLIST.md',
            'miniapps/examples/footprint.json','miniapps/examples/week.json','miniapps/examples/backlog.json',
            'miniapps/examples/dashboard.json'])})
        check(pyzip, pc)
        sums = out / 'SHA256SUMS'
        sums.write_text(''.join(sha256(f.read_bytes()).hexdigest()+'  '+f.name+'\n'
                                for f in sorted([pyzip,pc,bundle])), encoding='ascii')
        print(sums.read_text(), end='')
        for item in (pyzip, pc, bundle, sums):
            item.replace(DIST / item.name)


if __name__ == '__main__':
    build()
