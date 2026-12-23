"""Live state and durable journal are intentionally independent."""
from contextlib import closing
import json, sqlite3, tempfile, time, unittest, os, io
from pathlib import Path
from unittest.mock import patch
from urllib.request import Request,urlopen
from urllib.error import HTTPError
import tracker_store, tracker
from playlog_core import presence, device_access
from tests.python.test import server,url,post

class PresenceTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.path=self.temp.name+'/test.db'
        with closing(sqlite3.connect(self.path)) as c, c:
            presence.init(c);device_access.init(c)
            c.execute('CREATE TABLE events(seq INTEGER PRIMARY KEY,id TEXT,body TEXT)')
        self.now=1000
        self.row=dict(id='session1',title='Demo',platform='Steam',start=500,end=998,exe='private',cover='https://example.com/cover')
        self.payload=dict(instance='pc1',device='PC',sampled=self.now,stopped=False,sessions=[self.row])
    def tearDown(self):self.temp.cleanup()
    def test_fresh_stale_and_stop(self):
        self.assertEqual(presence.update(self.path,'owner',self.payload,self.now),200)
        data=presence.listing(self.path,self.now+30)['devices'][0]
        self.assertEqual(data['state'],'playing')
        self.assertEqual(data['sessions'][0]['end'],998)
        self.assertNotIn('exe',data['sessions'][0])
        data=presence.listing(self.path,self.now+76)['devices'][0]
        self.assertEqual((data['state'],data['sessions']),('unknown',[]))
        with closing(sqlite3.connect(self.path)) as c, c:self.assertEqual(c.execute('SELECT COUNT(*) FROM events').fetchone()[0],0)
        self.assertEqual(presence.update(self.path,'owner',dict(self.payload,stopped=True,sessions=[],sampled=1080),1080),200)
        self.assertEqual(presence.listing(self.path,1200)['devices'][0]['state'],'stopped')
    def test_finalized_and_revoked(self):
        device=device_access.issue(self.path,'PC')['id']
        self.assertEqual(presence.update(self.path,device,self.payload,self.now),200)
        with closing(sqlite3.connect(self.path)) as db, db:db.execute("INSERT INTO events(id,body) VALUES('session1','{}')")
        self.assertEqual(presence.listing(self.path,self.now)['devices'][0]['sessions'],[])
        device_access.revoke(self.path,device)
        self.assertEqual(presence.listing(self.path,self.now)['devices'],[])
        self.assertEqual(presence.update(self.path,device,self.payload,self.now),403)
    def test_invalid(self):
        for bad in [dict(self.payload,stopped=True),dict(self.payload,sampled=0),dict(self.payload,sessions=[self.row,self.row]),dict(self.payload,sessions=[dict(self.row,end=9900)])]:
            with self.assertRaises(ValueError):presence.update(self.path,'owner',bad,self.now)
    def test_auth_http(self):
        stamp=int(time.time())
        payload=dict(self.payload,instance='http-test',sampled=stamp,sessions=[dict(self.row,id='http-presence-session',start=stamp-120,end=stamp-2)])
        path=url+'/presence'
        with self.assertRaises(HTTPError) as err:urlopen(path)
        self.assertEqual(err.exception.code,401)
        headers={'Authorization':'Bearer '+server.KEY}
        self.assertEqual(json.load(urlopen(Request(path,json.dumps(payload).encode(),headers))),{})
        data=json.load(urlopen(Request(path,headers=headers)))
        device=next(d for d in data['devices'] if d['id']=='owner:http-test')
        self.assertEqual(device['state'],'playing')
        post(dict(id='http-presence-session',title='Test',platform='Steam',device='PC',start=stamp-120,end=stamp-2,rev=0))
        data=json.load(urlopen(Request(path,headers=headers)))
        self.assertEqual(next(d for d in data['devices'] if d['id']=='owner:http-test')['sessions'],[])

class RecorderQueue(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.before=Path.cwd();os.chdir(self.tmp.name)
    def tearDown(self):
        os.chdir(self.before);self.tmp.cleanup()
    def test_scope_and_migration(self):
        a=tracker_store.database('https://example.com/')
        self.assertEqual(a,tracker_store.database('https://EXAMPLE.com:443'))
        self.assertNotEqual(a,tracker_store.database('https://other.example'))
        self.assertNotEqual(a,tracker_store.database())
        with self.assertRaises(ValueError):tracker_store.database('http://example.com')
        with self.assertRaises(ValueError):tracker_store.database('https://secret@example.com')
        db=tracker_store.open_db('tracker.db')
        with db:db.execute("INSERT INTO queue VALUES('legacy','{}')")
        db.close()
        self.assertFalse(a.exists())
        target=tracker_store.import_legacy('https://example.com')
        self.assertEqual(a,target);self.assertTrue(Path('tracker.db').exists())
        with closing(tracker_store.open_db(a)) as db, db:self.assertEqual(db.execute('SELECT count(*) FROM queue').fetchone()[0],1)
        with self.assertRaises(FileExistsError):tracker_store.import_legacy('https://other.example')
    def test_checkpoint_and_offline(self):
        db=tracker_store.open_db(tracker_store.database('https://example.com'))
        with db:
            tracker.tick(db,{'game':dict(title='Game',platform='Epic')},{'game'},100,'PC')
            db.execute("INSERT INTO tracker_meta VALUES('last_scan','100')")
        snapshot=tracker_store.checkpoint(db,'PC',100)
        self.assertEqual(snapshot['sessions'][0]['title'],'Game')
        self.assertIsNone(tracker_store.checkpoint(db,'PC',150))
        self.assertTrue(tracker_store.checkpoint(db,'PC',160,True)['stopped'])
        with db:tracker.tick(db,{},set(),160,'PC')
        with patch.object(tracker_store,'post',side_effect=OSError):
            self.assertEqual(tracker_store.flush_one(db,'https://example.com','key',archive='a'*32),'retry')
        self.assertEqual(db.execute('SELECT count(*) FROM queue').fetchone()[0],1)
        body=json.loads(db.execute('SELECT body FROM queue').fetchone()[0]);self.assertEqual(body['end'],100)
        db.close()
    def test_conflict_does_not_block(self):
        db=tracker_store.open_db('test.db')
        rows=[dict(id=ident,title='Fixture',platform='Local',device='PC',start=10,end=20,rev=0) for ident in ('bad','good')]
        with db:db.executemany('INSERT INTO queue VALUES(?,?)',[(r['id'],json.dumps(r)) for r in rows])
        with patch.object(tracker_store,'post',side_effect=[HTTPError('https://example.com',409,'conflict',{},io.BytesIO()),dict(rows[1],rev=1)]):
            self.assertEqual(tracker_store.flush_one(db,'https://example.com','secret',archive='a'*32),'blocked')
            self.assertEqual(tracker_store.flush_one(db,'https://example.com','secret',archive='a'*32),'sent')
        self.assertEqual(db.execute('SELECT id FROM queue').fetchall(),[('bad',)])
        db.close()
