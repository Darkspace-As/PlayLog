"""Run deterministic source checks; real process/browser checks are explicit opt-ins."""
import argparse
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from pathlib import Path
import os
import shutil
import subprocess
import sys
import threading

ROOT=Path(__file__).resolve().parent

def check(args,env=None,timeout=120):
    print('>>>',' '.join(str(v) for v in args),flush=True)
    subprocess.run(args,cwd=ROOT,env=env,check=True,timeout=timeout)

def browser():
    # Serve only static fixture assets, not a production server or private API.
    check(['node','account-browser.smoke.js'],timeout=60)
    import web_shell
    # Advance only in this throwaway fixture, once, to a synthetic following
    # generation. The production registry is never mutated.
    current=web_shell.SHELL_VERSION
    following='v'+str(int(current[1:])+1)
    class FixtureShell(BaseHTTPRequestHandler):
        generation=current
        def do_POST(self):
            if self.path!='/__playlog_fixture_advance' or type(self).generation!=current:
                return self.send_error(404)
            type(self).generation=following
            self.send_response(200)
            self.send_header('Content-Length','0')
            self.end_headers()
        def do_GET(self):
            path=self.path
            if type(self).generation==following:
                if path.endswith('?shell='+current):return self.send_error(404)
                path=path.removesuffix('?shell='+following)+'?shell='+current if path.endswith('?shell='+following) else path
            result=web_shell.asset(path)
            if result is None:return self.send_error(404)
            data,mime=result
            if type(self).generation==following and path.split('?')[0] in ('/','/sw.js','/app.js','/manifest.webmanifest'):
                data=data.replace(current.encode(),following.encode())
            self.send_response(200)
            self.send_header('Content-Type',mime)
            self.send_header('Cache-Control','no-store')
            self.send_header('Content-Length',str(len(data)))
            self.end_headers()
            self.wfile.write(data)
    # A cold page requests the whole shell at once. Keep a small system
    # default backlog from dropping concurrent script and stylesheet requests.
    class FixtureServer(ThreadingHTTPServer):
        request_queue_size=max(ThreadingHTTPServer.request_queue_size,64)
    host=FixtureServer(('127.0.0.1',0),FixtureShell)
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
    options.add_argument('--performance',action='store_true',help='synthetic 10,000-event CPU benchmark (no timing pass threshold)')
    options.add_argument('--swift-contract',action='store_true',help='Foundation-only receipt and tool contracts, requires swift CLI; no app build')
    options.add_argument('--browser',action='store_true',help='isolated Playwright/Chromium smoke; requires installed browser')
    opts=options.parse_args()
    check([sys.executable,'-m','unittest','discover','-p','test*.py'])
    scripts=sorted((ROOT/'tests/javascript').glob('*.test.js'))
    for script in scripts:check(['node',str(script.relative_to(ROOT))])
    check(['node','tests/javascript/stats.test.js'],env={**os.environ,'TZ':'America/New_York'})
    for script in sorted((ROOT/'web').glob('*.js')):check(['node','--check',str(script.relative_to(ROOT))])
    check(['node','--check','account-browser.smoke.js'])
    check(['node','--check','web-theme-browser.smoke.js'])
    check(['node','--check','tests/javascript/web-r5-integration.js'])
    check(['node','--check','tests/javascript/web-stats-benchmark.js'])
    print(f'PASS: Python, {len(scripts)} Node scripts, DST, JavaScript syntax',flush=True)
    if opts.recorder:check([sys.executable,'-m','tests.integration.recorder_smoke'],timeout=60)
    else:print('SKIP: real process smoke (opt in with --recorder)')
    if opts.integration:check([sys.executable,'-m','tests.integration.r5_integration'],timeout=150)
    else:print('SKIP: loopback HTTP recovery rehearsal (opt in with --integration)')
    if opts.performance:
        check(['node','tests/javascript/web-stats-benchmark.js'],env={**os.environ,'TZ':'UTC'})
        check(['node','tests/javascript/web-recaps.test.js','--performance'],env={**os.environ,'TZ':'UTC'})
    else:print('SKIP: synthetic CPU benchmark (--performance)')
    if opts.swift_contract:
        swift=shutil.which('swift')
        if not swift:raise OSError('swift CLI is unavailable; cannot execute Session or tool contracts')
        files=('ios/Session.swift','ios/PlayDays.swift','ios/ToolManifest.swift',
               'ios-session-contract.swift','ios-tool-contract.swift')
        source='\n'.join((ROOT/path).read_text() for path in files)
        print('>>> swift - (Foundation-only contract; no application build)',flush=True)
        subprocess.run([swift,'-'],input=source,text=True,cwd=ROOT,check=True,timeout=120)
    else:print('SKIP: Swift Foundation-only contract (--swift-contract)')
    if opts.browser:browser()
    else:print('SKIP: real browser smoke (opt in with --browser)')
    print('Not a release or real-account / multi-device / iOS acceptance.',flush=True)

if __name__=='__main__':
    try:main()
    except (OSError,subprocess.SubprocessError) as exc:
        print('Verification failed:',exc,file=sys.stderr)
        raise SystemExit(1)
