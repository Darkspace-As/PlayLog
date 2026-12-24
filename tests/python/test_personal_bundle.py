from contextlib import closing
import json,sqlite3,unittest
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from tests.python.test import server,url

class PersonalBundleTests(unittest.TestCase):
    def setUp(self):
        # sqlite3's context manager commits/rolls back without closing the file.
        with closing(sqlite3.connect(server.DB)) as c, c:
            c.execute('DELETE FROM player_profiles')
            c.execute("UPDATE player_shelves SET revision=0,body='[]' WHERE singleton=1")
    def call(self,path,body=None,headers=None):
        with urlopen(Request(url+path,None if body is None else json.dumps(body).encode(),{'Authorization':'Bearer '+server.KEY,**(headers or {})})) as r:return json.load(r)
    def profile(self,id='id-03',note='original'):
        return dict(identity=dict(platform='Epic',kind='id',value=id),revision='',status='通关',favorite=True,rating=9,collections=['收藏'],note=note,completedAt=100,challenges=[dict(id='a',title='Challenge',doneAt=100)])
    def shelf(self,id='shelf-03',name='周末游戏'):
        return dict(id=id,name=name,platform='Epic',progress='通关',collection='收藏',search='')
    def bundle(self,profiles=None,shelves=None):
        return dict(format='playlog-personal',version=1,profiles=profiles or [],shelves=shelves or [])
    def test_shelves_conflict_and_delete(self):
        shelf=self.shelf()
        saved=self.call('/personal/shelves',dict(revision=0,items=[shelf]))
        self.assertEqual(saved,dict(revision=1,items=[shelf]))
        with self.assertRaises(HTTPError) as error:self.call('/personal/shelves',dict(revision=0,items=[]))
        self.assertEqual(error.exception.code,409)
        self.assertEqual(json.load(error.exception),saved)
        self.assertEqual(self.call('/personal/shelves',dict(revision=1,items=[])),dict(revision=2,items=[]))
    def test_import_idempotent_conflict_preserve(self):
        saved=self.call('/personal/profiles',self.profile(note='cloud edit'))
        self.call('/personal/shelves',dict(revision=0,items=[self.shelf()]))
        other=self.shelf('other','周末游戏')
        bundle=self.bundle([self.profile(),self.profile('new')],[other,self.shelf('new','待玩')])
        receipt=self.call('/personal/import',bundle)
        self.assertEqual(receipt,dict(profilesAdded=1,profilesRetained=1,shelvesAdded=1,shelvesRetained=1))
        self.assertEqual(self.call('/personal/import',bundle),dict(profilesAdded=0,profilesRetained=2,shelvesAdded=0,shelvesRetained=2))
        result=self.call('/personal/bundle')
        self.assertIn(saved,result['profiles'])
        self.assertEqual([x['name'] for x in result['shelves']],['周末游戏','待玩'])
        self.assertEqual(result['format'],'playlog-personal')
    def test_invalid_import_is_atomic(self):
        invalid=dict(self.profile('invalid'),rating=888)
        with self.assertRaises(HTTPError) as error:self.call('/personal/import',self.bundle([self.profile(),invalid],[self.shelf()]))
        self.assertEqual(error.exception.code,400)
        self.assertEqual(self.call('/personal/bundle'),self.bundle())
    def test_duplicate_canonical_identity_and_name(self):
        first=self.profile()
        duplicate=dict(first,identity=dict(first['identity'],platform='ｅｐｉｃ'))
        for b in [self.bundle([first,duplicate]),self.bundle([],[self.shelf('a','Games'),self.shelf('b','Ｇａｍｅｓ')])]:
            with self.assertRaises(HTTPError) as error:self.call('/personal/import',b)
            self.assertEqual(error.exception.code,400)
        self.assertEqual(self.call('/personal/bundle')['profiles'],[])
    def test_local_archive_with_personal_and_no_sessions(self):
        archive=self.call('/archive/info')['id']
        data=dict(archiveId=archive,rows=[],personal=self.bundle([self.profile()],[self.shelf()]))
        receipt=self.call('/archive/import',data)
        self.assertEqual(receipt['added'],0)
        self.assertEqual(receipt['personal']['profilesAdded'],1)
        self.assertEqual(self.call('/archive/import',data)['personal']['profilesRetained'],1)
        # If any session is malformed, neither new profiles nor sessions are written.
        data=dict(archiveId=archive,rows=[dict(id='bad',title='bad',platform='本地',device='test',start=10,end=0)],personal=self.bundle([self.profile('second')]))
        with self.assertRaises(HTTPError) as error:self.call('/archive/import',data)
        self.assertEqual(error.exception.code,400)
        self.assertEqual(len(self.call('/personal/bundle')['profiles']),1)
    def test_archive_guard_and_auth(self):
        data=self.bundle([self.profile()])
        for path,body in [('/personal/bundle',None),('/personal/import',data),('/personal/shelves',dict(revision=0,items=[self.shelf()]))]:
            with self.assertRaises(HTTPError) as error:self.call(path,body,{'X-PlayLog-Archive':'0'*32})
            self.assertEqual(error.exception.code,412)
            with self.assertRaises(HTTPError) as error:self.call(path,body,{'Authorization':'Bearer wrong'})
            self.assertEqual(error.exception.code,401)
        self.assertEqual(self.call('/personal/bundle'),self.bundle())

class MetadataThrottleTests(unittest.TestCase):
    def test_cooldown_and_token_reset(self):
        from unittest.mock import patch
        from playlog_core import game_metadata as m, store_catalog
        from urllib.error import HTTPError
        with patch.object(m,'TOKEN',('id',123,'secret')),patch.object(m,'LAST_REQUEST',0),patch.object(m,'BLOCKED_UNTIL',0),patch.object(m,'token',return_value=('id','secret')),patch.object(m,'fetch_json',side_effect=HTTPError('https://api.igdb.com',429,'rate limited',{'Retry-After':'45'},None)) as fetch:
            with self.assertRaises(store_catalog.Throttled):m.api('games','fields id;')
            with self.assertRaises(store_catalog.Throttled):m.api('games','fields id;')
            self.assertEqual(fetch.call_count,1)
