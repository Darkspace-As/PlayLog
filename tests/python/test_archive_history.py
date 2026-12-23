"""HTTP lineage protection and safe recovery, using isolated SQLite archive copies."""
from contextlib import closing
import json
import os
import sqlite3
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from tests.python.test import server,url
import archive_history as history
from backup import copy_archive
import tracker_store as recorder
from playlog_core import device_access

class RecoveryTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.path=Path(self.tmp.name)
        self.live=self.path/'live.db'
        copy_archive(server.DB,self.live)
        self.patch=patch.object(server,'DB',str(self.live))
        self.patch.start()
        self.id=self.call('/archive/info')[0]['id']
    def tearDown(self):
        self.patch.stop();self.tmp.cleanup()
    def call(self,route,body=None,guard=None,key=None):
        headers={'Authorization':'Bearer '+(key or server.KEY)}
        if guard:
            headers.update(history.headers(guard))
            headers['X-PlayLog-Archive']=self.id if hasattr(self,'id') else ''
        req=Request(url+route,data=None if body is None else json.dumps(body).encode(),headers=headers)
        with urlopen(req) as response:
            value=json.load(response)
            proof=None
            if response.headers.get(history.CURSOR) is not None:
                proof=dict(cursor=int(response.headers[history.CURSOR]),checkpoint=response.headers[history.TOKEN])
            return value,proof
    def row(self,id,**more):
        return dict(id='recovery-'+id,title='Test',platform='Steam',device='PC',start=12,end=73,rev=0,**more)
    def reject(self,route,body,proof):
        with self.assertRaises(HTTPError) as ctx:self.call(route,body,proof)
        self.assertEqual(ctx.exception.code,412)
        self.assertEqual(json.load(ctx.exception)['error'],'history_changed')
    def test_ack_proof_survives_replay_and_append(self):
        x,p=self.call('/events',self.row('first'))
        again,second=self.call('/events',self.row('first'),p)
        self.assertEqual(x,again);self.assertEqual(p,second)
        y,q=self.call('/events',self.row('next'),p)
        self.assertGreater(q['cursor'],p['cursor'])
        page,last=self.call('/events?after='+str(p['cursor']),guard=p)
        self.assertEqual(page,[y]);self.assertEqual(last,q)
    def test_rollback_and_reused_sequence(self):
        first,p=self.call('/events',self.row('before'))
        old=self.path/'older.db';copy_archive(self.live,old)
        later,q=self.call('/events',self.row('after'),p)
        server.DB=str(old)
        self.reject('/events?after='+str(q['cursor']),None,q)
        self.reject('/events',self.row('blocked'),q)
        divergent,new=self.call('/events',self.row('divergent'),p)
        self.assertEqual(new['cursor'],q['cursor'])
        self.assertNotEqual(new['checkpoint'],q['checkpoint'])
        self.reject('/events',self.row('still-blocked'),q)
        self.reject('/archive/info',None,q)
        with closing(sqlite3.connect(old)) as db, db:
            self.assertIsNone(db.execute("SELECT 1 FROM events WHERE id='recovery-still-blocked'").fetchone())
        server.DB=str(self.live)
        self.call('/events',self.row('recovered'),q)
    def test_pending_login_rejects_rolled_back_history(self):
        from playlog_core import steam_login
        old=self.path/'before-login.db';copy_archive(self.live,old)
        _,proof=self.call('/events',self.row('login-guard'))
        checks=[]
        def begin(check,principal):
            checks.append(check)
            return 'https://steamcommunity.com/openid/login'
        with patch.object(steam_login,'begin',side_effect=begin),patch.object(steam_login,'token_from_url',return_value='test'):
            self.call('/steam/start',{},proof)
        self.assertTrue(checks[0]())
        server.DB=str(old)
        self.assertFalse(checks[0]())

    def test_safe_restore_rekeys_and_revokes_without_mutating_source(self):
        token=device_access.issue(self.live,'old device')['token']
        self.call('/events',self.row('retained'))
        with closing(sqlite3.connect(self.live)) as db, db:
            db.execute("INSERT OR REPLACE INTO linked_steam(uid,generation,synced,attempted,games,failed,automatic) VALUES('11111111111111111','x',0,0,1,0,1)")
            db.execute("INSERT OR REPLACE INTO recorder_presence VALUES('owner','demo','PC',1,1,0,'[]')")
        target=self.path/'recovered.db';copy_archive(self.live,target,restore=True)
        self.assertIsNotNone(device_access.authenticate(self.live,token))
        self.assertIsNone(device_access.authenticate(target,token))
        with closing(sqlite3.connect(self.live)) as old, old, closing(sqlite3.connect(target)) as new, new:
            self.assertNotEqual(server.archive_id(old),server.archive_id(new))
            self.assertEqual(old.execute('SELECT * FROM events').fetchall(),new.execute('SELECT * FROM events').fetchall())
            self.assertEqual(history.get(old),history.get(new))
            self.assertEqual(new.execute('SELECT count(*) FROM recorder_presence').fetchone()[0],0)
            self.assertEqual(new.execute("SELECT automatic FROM linked_steam WHERE uid='11111111111111111'").fetchone()[0],0)
        with self.assertRaises(FileExistsError):copy_archive(self.live,target,restore=True)
    def test_recorder_acknowledgement_retained_guard_blocks_rollback(self):
        old=self.path/'older.db';copy_archive(self.live,old)
        before=Path.cwd()
        try:
            os.chdir(self.path)
            file=recorder.database(url,self.id)
            with closing(recorder.open_db(file)) as db, db:
                recorder.verify_history(db,url,server.KEY,self.id)
                row=self.row('pc-ack')
                db.execute('INSERT INTO queue VALUES(?,?)',(row['id'],json.dumps(row)))
            with closing(recorder.open_db(file)) as db, db:
                self.assertEqual(recorder.flush_one(db,url,server.KEY,archive=self.id,require_history=True),'sent')
                guard=recorder.history_guard(db)
                self.assertGreater(guard['cursor'],0)
                pending=self.row('pc-pending')
                db.execute('INSERT INTO queue VALUES(?,?)',(pending['id'],json.dumps(pending)))
            server.DB=str(old)
            recorder.worker(file,url,server.KEY,'PC',threading.Event(),archive=self.id)
            with closing(recorder.open_db(file)) as db, db:
                self.assertEqual(recorder.history_guard(db),guard)
                self.assertEqual(db.execute("SELECT value FROM tracker_meta WHERE key='sync_status'").fetchone()[0],'history_changed')
                self.assertEqual(db.execute('SELECT id FROM queue').fetchone()[0],pending['id'])
        finally:os.chdir(before)
    def test_legacy_checkpoint_backfill_and_manual_mutation(self):
        with closing(sqlite3.connect(':memory:')) as db, db:
            db.execute('CREATE TABLE events(seq INTEGER PRIMARY KEY,id TEXT,body TEXT)')
            db.execute("INSERT INTO events VALUES(1,'a','{}')")
            history.init(db);p=history.get(db)
            history.init(db);self.assertEqual(p,history.get(db))
            db.execute("INSERT INTO events VALUES(2,'b','{}')")
            q=history.get(db)
            self.assertEqual(history.get(db,1),p)
            db.execute("UPDATE events SET body='changed' WHERE seq=1")
            self.assertNotEqual(history.get(db),q)
            self.assertNotEqual(history.get(db,1),p)

if __name__=='__main__':unittest.main()
