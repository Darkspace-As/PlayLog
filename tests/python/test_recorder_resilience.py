"""Multiple installs, archive-safe queue drain, and partial failures."""
from contextlib import closing
import json,os,sqlite3,tempfile,unittest,uuid
from pathlib import Path
from unittest.mock import patch
from tests.python.test import url,server,post
import steam,tracker,tracker_store as store

class InstallationTests(unittest.TestCase):
    def test_multiple_libraries_and_refresh(self):
        with tempfile.TemporaryDirectory() as t:
            roots=[Path(t)/x for x in ('one','two')]
            for root in roots:
                (root/'steamapps/common/Game').mkdir(parents=True)
                (root/'steamapps/appmanifest_42.acf').write_text('"appid" "42" "name" "Game" "installdir" "Game"')
            found=list(steam.catalog(roots))
            self.assertEqual(len(found),2)
            merged=tracker.merge_discovered([],found)
            self.assertEqual(len(merged),1)
            self.assertEqual(len(merged[0]['installations']),2)
            paths=[str(r/'steamapps/common/Game/game.exe') for r in roots]
            games=tracker.mapping(merged)
            for path in paths:self.assertEqual(tracker.match_processes(games,[path]),{'Steam:42'})
            self.assertEqual(tracker.match_processes(games,paths),{'Steam:42'})
            new=tracker.merge_discovered(merged,found[:1])
            self.assertFalse(tracker.match_processes(tracker.mapping(new),[paths[1]]))
            self.assertFalse(tracker.mapping(tracker.merge_discovered(new,[])))
            merged[0]['enabled']=False
            self.assertFalse(tracker.mapping(tracker.merge_discovered(merged,found)))
    def test_epic_manifest_ignores_missing_or_outside_executable(self):
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as t:
            root=Path(t);manifest=root/'Epic/EpicGamesLauncher/Data/Manifests'
            manifest.mkdir(parents=True);folder=root/'installed';folder.mkdir()
            (folder/'run.exe').touch();(root/'outside.exe').touch()
            for i,exe in enumerate(('run.exe','../outside.exe','missing.exe')):
                (manifest/f'{i}.item').write_text(json.dumps(dict(DisplayName='Fixture',CatalogItemId=str(i),InstallLocation=str(folder),LaunchExecutable=exe)))
            with patch.dict(os.environ,{'PROGRAMDATA':str(root)}),patch('steam.catalog',return_value=[]),patch('heroic_library.installed',return_value=[]):
                entries=[x for x in tracker.discover() if x['platform']=='Epic']
            self.assertEqual([x['appId'] for x in entries],['0'])
    def test_explicit_accounts_distinct_and_ambiguity(self):
        a=dict(title='Game',platform='Steam',appId='42',account='A',exe='/games/a/run')
        b=dict(a,account='B',exe='/games/b/run')
        games=tracker.mapping([a,b])
        self.assertEqual(len(games),2)
        self.assertEqual(len(tracker.match_processes(games,[a['exe'],b['exe']])),2)
        self.assertFalse(tracker.match_processes(tracker.mapping([a,dict(b,exe=a['exe'])]),[a['exe']]))
        self.assertEqual(tracker.merge_discovered([a],[dict(a,exe=b['exe'])])[0]['exe'],a['exe'])
    def test_changed_account_closes_session(self):
        db=sqlite3.connect(':memory:')
        db.executescript('create table active(path text primary key,body text);create table queue(id text primary key,body text);')
        a={'k':dict(title='Game',platform='Steam',appId='42',account='A')}
        b={'k':dict(a['k'],account='B')}
        tracker.tick(db,a,{'k'},100,'PC')
        tracker.tick(db,a,{'k'},105,'PC')
        tracker.tick(db,b,{'k'},110,'PC')
        saved=json.loads(db.execute('select body from queue').fetchone()[0])
        current=json.loads(db.execute('select body from active').fetchone()[0])
        self.assertEqual((saved['account'],saved['end'],current['account'],current['start']),('A',105,'B',110))
        db.close()

class PendingTests(unittest.TestCase):
    def setUp(self):
        self.cwd=os.getcwd()
        self.tmp=tempfile.TemporaryDirectory()
        os.chdir(self.tmp.name)
        self.archive=store.archive_identity(url,server.KEY)
        store.remember_binding(url,self.archive)
        self.path=store.database(url,self.archive)
    def tearDown(self):
        os.chdir(self.cwd)
        self.tmp.cleanup()
    def enqueue(self,count):
        rows=[dict(id='drain-'+uuid.uuid4().hex,title='Fixture',platform='Steam',device='PC',start=100+i,end=101+i,rev=0) for i in range(count)]
        with closing(store.open_db(self.path)) as db, db:
            db.executemany('insert into queue values(?,?)',[(x['id'],json.dumps(x)) for x in rows])
        return rows
    def flush(self,key=server.KEY,**kwargs):
        return store.flush_pending(self.path,url,key,self.archive,**kwargs)
    def test_budget_bounded_and_repeat_safe(self):
        rows=self.enqueue(3)
        self.assertEqual(self.flush(max_items=1),dict(sent=1,remaining=2,blocked=0,status='pending'))
        self.assertEqual(self.flush(),dict(sent=2,remaining=0,blocked=0,status='complete'))
        self.assertEqual(self.flush()['sent'],0)
        with closing(sqlite3.connect(server.DB)) as db, db:
            for x in rows:
                raw=json.loads(db.execute('select body from events where id=? order by seq desc limit 1',(x['id'],)).fetchone()[0])
                self.assertEqual(raw['title'],x['title'])
                self.assertNotIn('exe',raw)
    def test_conflict_does_not_block_healthy_row(self):
        first,second=self.enqueue(2)
        post(dict(first,title='Divergent server copy'))
        result=self.flush()
        self.assertEqual(result,dict(sent=1,remaining=1,blocked=1,status='blocked'))
        with closing(sqlite3.connect(self.path)) as db, db:
            self.assertEqual(db.execute('select id from queue').fetchall(),[(first['id'],)])
    def test_wrong_auth_and_wrong_binding_preserve_queue(self):
        self.enqueue(1)
        self.assertEqual(self.flush('wrong')['status'],'unauthorized')
        store.remember_binding(url,'a'*32 if self.archive!='a'*32 else 'b'*32)
        with self.assertRaises(store.ArchiveChanged):self.flush()
        with closing(sqlite3.connect(self.path)) as db, db:self.assertEqual(store.queue_counts(db),(1,0))


class ReceiptTests(unittest.TestCase):
    def test_wrong_receipt_and_changed_row_never_delete_queue(self):
        row=dict(id='fixture',title='Original',platform='Steam',device='PC',start=100,end=200,rev=0)
        with tempfile.TemporaryDirectory() as root:
            db=store.open_db(Path(root)/'queue.db')
            try:
                with db:db.execute('INSERT INTO queue VALUES(?,?)',(row['id'],json.dumps(row)))
                archive='a'*32
                for wrong in (dict(row,title='Other',rev=1),dict(row,rev=0),{'id':row['id'],'rev':1}):
                    with patch.object(store,'post',return_value=wrong):
                        self.assertEqual(store.flush_one(db,'https://example.com','fixture',archive=archive),'retry')
                    self.assertEqual(store.queue_counts(db),(1,0))
                def changed(*args,**kwargs):
                    with db:db.execute('UPDATE queue SET body=? WHERE id=?',(json.dumps(dict(row,title='Later')),row['id']))
                    return dict(row,rev=1)
                with patch.object(store,'post',side_effect=changed):
                    self.assertEqual(store.flush_one(db,'https://example.com','fixture',archive=archive),'retry')
                self.assertEqual(json.loads(db.execute('SELECT body FROM queue').fetchone()[0])['title'],'Later')
                with patch.object(store,'post',return_value=dict(row,title='Later',rev=1)):
                    self.assertEqual(store.flush_one(db,'https://example.com','fixture',archive=archive),'sent')
                self.assertEqual(store.queue_counts(db),(0,0))
            finally:db.close()
