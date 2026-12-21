"""Run deterministic source checks; real process/browser checks are explicit opt-ins."""
import argparse
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from pathlib import Path
import os
import subprocess
import sys
import threading

ROOT=Path(__file__).resolve().parent

def check(args,env=None,timeout=120):
    print('>>>',' '.join(str(v) for v in args),flush=True)
    subprocess.run(args,cwd=ROOT,env=env,check=True,timeout=timeout)

def browser():
    # Serve only static fixture assets, not a production server or private API.
    import web_shell
    class FixtureShell(BaseHTTPRequestHandler):
        def do_GET(self):
            result=web_shell.asset(self.path)
            if result is None:return self.send_error(404)
            data,mime=result
            self.send_response(200)
            self.send_header('Content-Type',mime)
            self.send_header('Cache-Control','no-store')
            self.send_header('Content-Length',str(len(data)))
            self.end_headers()
            self.wfile.write(data)
    host=ThreadingHTTPServer(('127.0.0.1',0),FixtureShell)
    worker=threading.Thread(target=host.serve_forever,daemon=True)
    worker.start()
    try:
        check(['node','web-theme-browser.smoke.js'],env={**os.environ,'PLAYLOG_TEST_URL':f'http://127.0.0.1:{host.server_port}'},timeout=300)
    finally:
        host.shutdown();host.server_close();worker.join()

def main():
    options=argparse.ArgumentParser(description=__doc__)
    options.add_argument('--recorder',action='store_true',help='Linux isolated real process smoke (requires psutil)')
    options.add_argument('--integration',action='store_true',help='actual HTTP, independent Web VM clients, recorder queue and isolated backup restore')
    options.add_argument('--browser',action='store_true',help='isolated Playwright/Chromium smoke; requires installed browser')
    opts=options.parse_args()
    check([sys.executable,'-m','unittest','discover','-p','test*.py'])
    scripts=sorted(ROOT.glob('*.test.js'))
    for script in scripts:check(['node',script.name])
    check(['node','stats.test.js'],env={**os.environ,'TZ':'America/New_York'})
    for script in sorted((ROOT/'web').glob('*.js')):check(['node','--check',str(script.relative_to(ROOT))])
    check(['node','--check','web-theme-browser.smoke.js'])
    check(['node','--check','web-r5-integration.js'])
    print(f'PASS: Python, {len(scripts)} Node scripts, DST, JavaScript syntax',flush=True)
    if opts.recorder:check([sys.executable,'recorder_smoke.py'],timeout=60)
    else:print('SKIP: real process smoke (opt in with --recorder)')
    if opts.integration:check([sys.executable,'r5_integration.py'],timeout=150)
    else:print('SKIP: loopback HTTP recovery rehearsal (opt in with --integration)')
    if opts.browser:browser()
    else:print('SKIP: real browser smoke (opt in with --browser)')
    print('Not a release or real-account / multi-device / iOS acceptance.',flush=True)

if __name__=='__main__':
    try:main()
    except (OSError,subprocess.SubprocessError) as exc:
        print('Verification failed:',exc,file=sys.stderr)
        raise SystemExit(1)
