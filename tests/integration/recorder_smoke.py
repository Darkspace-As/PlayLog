"""Opt-in Linux process observation smoke; no commercial game or account needed.
Run: python -m tests.integration.recorder_smoke (requires psutil; roughly 15 seconds).
Never touches a real recorder's local queue or sync credentials.
"""
import json,os,shutil,sqlite3,subprocess,sys,tempfile,time
from pathlib import Path

def main():
    if not sys.platform.startswith('linux'):raise SystemExit('This isolated smoke requires Linux.')
    source=shutil.which('sleep')
    if not source:raise SystemExit('sleep executable missing')
    tracker=(Path(__file__).resolve().parents[2] / 'tracker.py')
    with tempfile.TemporaryDirectory() as raw:
        root=Path(raw)
        exe=root/'playlog-fixture'
        shutil.copy2(source,exe)
        (root/'games.json').write_text(json.dumps([dict(title='Process fixture',platform='Local',appId='fixture',exe=str(exe))]),encoding='utf-8')
        flag=root/'stop.flag'
        env=dict(os.environ,PLAYLOG_LOCAL='1',PLAYLOG_AUTO_DISCOVER='0',PLAYLOG_STOP=str(flag),PLAYLOG_DEVICE='Smoke PC',PLAYLOG_URL='',PLAYLOG_KEY='')
        game=subprocess.Popen([str(exe),'60'])
        recorder=None
        def find(table,condition,timeout=20):
            end=time.monotonic()+timeout
            while time.monotonic()<end:
                if recorder.poll() is not None:raise RuntimeError('recorder terminated early')
                try:
                    with sqlite3.connect(root/'local-tracker.db',timeout=.1) as db:
                        rows=[json.loads(body) for body, in db.execute('select body from '+table)]
                    for row in rows:
                        if condition(row):return row
                except sqlite3.OperationalError:pass
                time.sleep(.2)
            raise RuntimeError('timed out waiting for '+table)
        try:
            recorder=subprocess.Popen([sys.executable,str(tracker)],cwd=root,env=env)
            active=find('active',lambda r:r['end']-r['start']>=5)
            game.terminate();game.wait(timeout=5)
            saved=find('queue',lambda r:r['id']==active['id'])
            assert saved['end']-saved['start']>=5
            assert saved['title']=='Process fixture'
            assert not {'path','exe','folder','matchRules','installations'}&saved.keys()
            flag.touch()
            assert recorder.wait(timeout=15)==0
            with sqlite3.connect(root/'local-tracker.db') as db:
                assert db.execute('select count(*) from active').fetchone()[0]==0
                assert db.execute('select count(*) from queue').fetchone()[0]==1
            print('PASS: real Linux executable detected; one finished local session; observed duration',saved['end']-saved['start'],'seconds; no process path in queued payload.')
        finally:
            if game.poll() is None:game.kill();game.wait()
            if recorder and recorder.poll() is None:recorder.kill();recorder.wait()

if __name__=='__main__':main()
