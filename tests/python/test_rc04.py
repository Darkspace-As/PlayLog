"""Release-candidate safety checks on an isolated HTTP/SQLite archive."""
from contextlib import closing
import concurrent.futures,json,sqlite3,tempfile,threading,unittest
from pathlib import Path
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from unittest.mock import patch

from tests.python.test import server,url
import archive_history, backup, library_sync
from playlog_core import device_access, store_catalog, steam_login
from tests.python.test_watchlist import game

class CandidateTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path=Path(self.temp.name)/'live.db'
        backup.copy_archive(server.DB,self.path)
        override=patch.object(server,'DB',str(self.path))
        override.start();self.addCleanup(override.stop)
        with closing(sqlite3.connect(self.path)) as db, db:
            self.identity=server.archive_id(db)
            self.proof=archive_history.headers(archive_history.get(db))
            db.execute('delete from watches')
            db.execute('delete from player_profiles')
            db.execute("update player_shelves set revision=0,body='[]'")
            db.execute("update game_groups set revision=0,body='[]'")
    def call(self,path,body=None,token=None,proof=None):
        req=Request(url+path,None if body is None else json.dumps(body).encode(),
                   {'Authorization':'Bearer '+(token or server.KEY),'X-PlayLog-Archive':self.identity,**(proof or self.proof)})
        try:
            with urlopen(req,timeout=5) as result:return result.status,json.load(result)
        except HTTPError as error:return error.code,json.load(error)
    def profile(self,note=''):
        return dict(identity=dict(platform='Epic',kind='id',value='rc04-game'),revision='',
                    status='在玩',favorite=True,rating=8,collections=['收藏'],note=note,
                    completedAt=None,challenges=[])
    def shelf(self):
        return dict(id='rc04',name='周末',platform='Epic',progress='在玩',collection='',search='')
    def test_two_devices_conflict_and_retry(self):
        a,b=[device_access.issue(self.path,name)['token'] for name in ('iPhone','PC')]
        barrier=threading.Barrier(2)
        def update(token,note):
            barrier.wait(timeout=3)
            return self.call('/personal/profiles',self.profile(note),token)
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            f1=pool.submit(update,a,'iPhone record');f2=pool.submit(update,b,'PC record')
            results=[f1.result(),f2.result()]
        self.assertEqual(sorted(x[0] for x in results),[200,409])
        saved=next(x[1] for x in results if x[0]==200)
        self.assertEqual(next(x[1] for x in results if x[0]==409),saved)
        self.assertEqual(self.call('/personal/profiles',token=b)[1],[saved])
        self.assertEqual(self.call('/personal/profiles',dict(saved,note='merged'),b)[0],200)
        self.assertEqual(self.call('/personal/profiles',token=a)[1][0]['note'],'merged')
    def test_revoked_during_store_read(self):
        device=device_access.issue(self.path,'PC')
        def fetch(*args):
            device_access.revoke(self.path,device['id'])
            return game()
        with patch.object(store_catalog,'details',side_effect=fetch):
            self.assertEqual(self.call('/watch/add',{'id':10,'region':'cn'},device['token']),
                             (403,{'error':'device_revoked'}))
        with closing(sqlite3.connect(self.path)) as db, db:self.assertEqual(db.execute('select count(*) from watches').fetchone()[0],0)
    def test_archive_changed_during_store_read(self):
        def fetch(*args):
            with closing(sqlite3.connect(self.path)) as db, db:db.execute("update archive_meta set value=? where key='id'",('f'*32,))
            return game()
        with patch.object(store_catalog,'details',side_effect=fetch):
            self.assertEqual(self.call('/watch/add',{'id':10,'region':'cn'}),(412,{'error':'archive_changed'}))
        with closing(sqlite3.connect(self.path)) as db, db:self.assertEqual(db.execute('select count(*) from watches').fetchone()[0],0)
    def test_payload_minimization_and_empty_snapshot(self):
        row=dict(id='rc04-session',title='Demo',platform='Epic',device='PC',start=1,end=2,rev=0,token='do not store',appPath='/private/path')
        code,saved=self.call('/events',row)
        self.assertEqual(code,200);self.assertNotIn('token',saved);self.assertNotIn('appPath',saved)
        record=library_sync.records([dict(title='Demo',platform='Epic',appId='rc04')],'test')[0]
        self.assertEqual(self.call('/library',[dict(record,cookie='do not store')])[0],200)
        with closing(sqlite3.connect(self.path)) as db, db:
            stored=json.loads(db.execute('select body from events where id=?',(record['id'],)).fetchone()[0])
            self.assertNotIn('cookie',stored)
        bundle=dict(format='playlog-personal',version=1,profiles=[],shelves=[self.shelf()])
        self.assertEqual(self.call('/library/snapshot',dict(source='heroic',account='PC',games=[],personal=bundle))[0],400)
    def test_recovery_keeps_personal_and_watch_data_changed_identity(self):
        self.assertEqual(self.call('/personal/profiles',self.profile('private note'))[0],200)
        self.assertEqual(self.call('/personal/shelves',dict(revision=0,items=[self.shelf()]))[0],200)
        self.assertEqual(self.call('/game-groups',dict(revision=0,groups=[dict(id='rc-group',title='Game',members=[dict(platform='Epic',appId='1'),dict(platform='Steam',appId='2')])]))[0],200)
        with patch.object(store_catalog,'details',return_value=game()):
            self.assertEqual(self.call('/watch/add',dict(id=10,region='cn'))[0],200)
        device=device_access.issue(self.path,'old')
        before=backup.inspect_archive(self.path)
        self.assertEqual((before['profiles'],before['shelves'],before['groups'],before['watches']),(1,1,1,1))
        self.assertNotIn('private note',json.dumps(before));self.assertNotIn(device['token'],json.dumps(before))
        restored=self.path.with_name('recovered.db')
        backup.copy_archive(self.path,restored,restore=True)
        self.assertEqual(backup.inspect_archive(restored),before)
        self.assertIsNone(device_access.authenticate(restored,device['token']))
        self.assertIsNotNone(device_access.authenticate(self.path,device['token']))
        with closing(sqlite3.connect(self.path)) as a, a, closing(sqlite3.connect(restored)) as b, b:
            self.assertNotEqual(server.archive_id(a),server.archive_id(b))
            self.assertNotEqual(a.execute('select generation from watches').fetchone(),b.execute('select generation from watches').fetchone())
        with patch.object(server,'DB',str(restored)):
            self.assertEqual(self.call('/personal/profiles',self.profile())[0],412)
        self.assertEqual(backup.inspect_archive(self.path),before)
    @patch.dict(server.os.environ,PLAYLOG_ORIGIN='https://play.example',STEAM_WEB_KEY='test')
    def test_login_receipt_is_archive_scoped(self):
        code,result=self.call('/steam/start',{})
        self.assertEqual(code,200)
        token=result['attempt']
        self.assertEqual(steam_login.outcome(token,'owner'),{'state':'pending'})
        with closing(sqlite3.connect(self.path)) as db, db:
            db.execute("update archive_meta set value=? where key='id'",('f'*32,))
        self.assertEqual(steam_login.outcome(token,'owner'),{'state':'expired'})
    def test_inspector_rejects_invalid_journal(self):
        bad=self.path.with_name('bad.db')
        with closing(sqlite3.connect(bad)) as db, db:
            db.execute('create table events(seq integer primary key,id text,body text)')
            db.execute("insert into events values(1,'wrong','{}')")
        with self.assertRaises(ValueError):backup.inspect_archive(bad)
        target=self.path.with_name('invalid-copy.db')
        with self.assertRaises(ValueError):backup.copy_archive(bad,target)
        self.assertFalse(target.exists())
if __name__=='__main__':unittest.main()
