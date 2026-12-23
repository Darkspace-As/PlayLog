"""Isolated actual HTTP / SQLite / Web VM / recorder-queue recovery rehearsal.

Run as a standalone script. No real accounts, production databases or external
requests. Backup and restore use the public CLI and separate temporary files.
"""
from contextlib import closing, contextmanager
import hashlib
import json
import os
from pathlib import Path
import secrets
import sqlite3
import subprocess
import sys
import tempfile
import threading
from urllib.error import HTTPError
from urllib.request import Request, urlopen

ROOT=Path(__file__).resolve().parents[2]

@contextmanager
def service(server,port=0):
    class QuietAPI(server.API):
        def log_message(self,*args):pass
    http=server.ThreadingHTTPServer(('127.0.0.1',port),QuietAPI)
    worker=threading.Thread(target=http.serve_forever,daemon=True)
    worker.start()
    try:yield http.server_port
    finally:http.shutdown();http.server_close();worker.join()

def call(url,key,path,body=None):
    request=Request(url+path,None if body is None else json.dumps(body).encode(),
                    {'Authorization':'Bearer '+key,'Content-Type':'application/json'})
    with urlopen(request,timeout=5) as response:return json.load(response)

def enqueue(store,path,ident,title):
    row=dict(id=ident,title=title,platform='Steam',device='Fixture PC',start=100,end=200,rev=0)
    with closing(store.open_db(path)) as db,db:
        db.execute('INSERT INTO queue VALUES(?,?)',(ident,json.dumps(row)))
    return row

def signature(path):return hashlib.sha256(path.read_bytes()).hexdigest()

def rehearsal(root):
    source=root/'source.db';snapshot=root/'snapshot.db';restored=root/'restored.db'
    os.environ['DB']=str(source)
    os.environ['PLAYLOG_KEY']=secrets.token_hex(32)
    import server
    import tracker_store as store
    owner=server.KEY
    config_path=root/'fixture.json'
    def node(phase,config,url):
        config_path.write_text(json.dumps(config))
        config_path.chmod(0o600)
        subprocess.run(['node',str(ROOT/'tests/javascript/web-r5-integration.js'),phase],cwd=ROOT,check=True,timeout=60,
                       env={**os.environ,'PLAYLOG_TEST_URL':url,'PLAYLOG_FIXTURE_CONFIG':str(config_path)})
    def cli(*args):
        return subprocess.run([sys.executable,str(ROOT/'backup.py'),*map(str,args)],cwd=root,check=True,timeout=30,
                              capture_output=True,text=True).stdout
    with service(server) as port:
        url=f'http://127.0.0.1:{port}'
        archive=store.archive_identity(url,owner)
        device=call(url,owner,'/devices/issue',dict(name='Fixture Web device'))['token']
        pc=call(url,owner,'/devices/issue',dict(name='Fixture PC device'))['token']
        store.remember_binding(url,archive);path=store.database(url,archive)
        enqueue(store,path,'r5-pc','Fixture Desktop')
        assert store.flush_pending(path,url,pc,archive)==dict(sent=1,remaining=0,blocked=0,status='complete')
        config=dict(owner=owner,device=device,archive=archive,storage=str(root/'web-storage.json'))
        node('sync',config,url)
        events=call(url,owner,'/events?after=0')
        assert len(events)==3, 'one desktop event, one web event, one winning edit'
        assert [e['title'] for e in events if e['id']=='r5-web']==['Fixture Offline','Fixture A edit']
        pending=enqueue(store,path,'r5-pc-pending','Fixture Desktop pending')
        # Snapshot an active HTTP service; CLI only writes a new file.
        cli(snapshot,'--source',source)
        report=cli('--inspect','--source',snapshot)
        counts=json.loads(report)
        assert counts['events']==3 and counts['sessions']==2 and 'fixture-private-note' not in report
    before=signature(source);snap_before=signature(snapshot)
    cli(restored,'--source',snapshot,'--restore')
    assert signature(source)==before and signature(snapshot)==snap_before
    assert json.loads(cli('--inspect','--source',restored))==counts
    refused=subprocess.run([sys.executable,str(ROOT/'backup.py'),str(snapshot),'--source',str(source)],
                           cwd=root,capture_output=True,timeout=30)
    assert refused.returncode!=0 and signature(snapshot)==snap_before
    # Deliberately replace ONLY the isolated server, on the same address.
    server.DB=str(restored)
    with service(server,port) as rebound:
        assert rebound==port
        new_archive=store.archive_identity(url,owner)
        assert new_archive!=archive
        for token in (device,pc):
            try:call(url,token,'/archive/info')
            except HTTPError as e:assert e.code==401
            else:raise AssertionError('old token still authorized')
        config['restored']=new_archive
        node('restore',config,url)
        assert store.flush_pending(path,url,owner,archive)==dict(sent=0,remaining=1,blocked=0,status='archive_changed')
        assert store.flush_pending(path,url,pc,archive)==dict(sent=0,remaining=1,blocked=0,status='unauthorized')
        with closing(store.open_db(path)) as db:
            assert json.loads(db.execute('SELECT body FROM queue').fetchone()[0])==pending
        assert store.binding(url)==archive
        assert call(url,owner,'/events?after=0')==events
    assert signature(source)==before and signature(snapshot)==snap_before
    print('PASS: actual recorder HTTP queue, 3 events / 2 sessions, consistent online snapshot, new restore ID, revoked tokens, unchanged source/snapshot and preserved PC queue',flush=True)

def main():
    previous=Path.cwd()
    with tempfile.TemporaryDirectory(prefix='playlog-r5-') as directory:
        root=Path(directory)
        os.chdir(root)
        try:rehearsal(root)
        finally:os.chdir(previous)

if __name__=='__main__':main()
