from contextlib import closing
import unittest,json,sqlite3,tempfile,os
from pathlib import Path
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from unittest.mock import patch
from tests.python.test import server,url,post
from library_sync import records
import tracker_store

class ArchiveImport(unittest.TestCase):
    def request(self,path,body=None,credential=None,headers=None):
        req=Request(url+path,data=None if body is None else json.dumps(body).encode(),headers={
            'Authorization':'Bearer '+(credential or server.KEY),'Content-Type':'application/json',**(headers or {})})
        with urlopen(req) as response:return json.load(response)
    def setUp(self):self.ident=self.request('/archive/info')['id']
    def row(self,name,**kwargs):
        return dict(id='archive-'+name,title='Demo',platform='本地',device='iPhone',start=10,end=70,rev=8,**kwargs)
    def copy(self,rows,ident=None):
        return self.request('/archive/import',dict(archiveId=ident or self.ident,rows=rows))
    def latest(self,ident):
        with closing(sqlite3.connect(server.DB)) as c, c:
            row=c.execute('select body from events where id=? order by seq desc limit 1',(ident,)).fetchone()
            return json.loads(row[0]) if row else None
    def test_idempotent_large_archive(self):
        rows=[self.row('large-'+str(i),note='本机') for i in range(205)]
        self.assertEqual(self.copy(rows),dict(added=205,existing=0,retained=0,total=205))
        self.assertEqual(self.latest(rows[0]['id'])['rev'],0)
        self.assertEqual(self.copy(rows),dict(added=0,existing=205,retained=0,total=205))
    def test_conflict_and_tombstone_retained(self):
        first=self.row('modified')
        self.copy([first])
        with closing(sqlite3.connect(server.DB)) as db, db:
            rev=db.execute('select max(seq) from events where id=?',(first['id'],)).fetchone()[0]
        changed=post(dict(first,title='Cloud edit',rev=rev))
        self.assertEqual(self.copy([first])['retained'],1)
        self.assertEqual(self.latest(first['id'])['title'],'Cloud edit')
        post(dict(changed,deleted=True))
        self.assertEqual(self.copy([first])['retained'],1)
        self.assertTrue(self.latest(first['id'])['deleted'])
    def test_invalid_batch_and_identity(self):
        row=self.row('invalid')
        with self.assertRaises(HTTPError) as e:self.copy([row,dict(row,id='other',end=-1)])
        self.assertEqual(e.exception.code,400)
        self.assertIsNone(self.latest(row['id']))
        with self.assertRaises(HTTPError) as e:self.copy([row],'a'*32)
        self.assertEqual(e.exception.code,409)
        self.assertIsNone(self.latest(row['id']))
        with self.assertRaises(HTTPError) as e:self.request('/events',dict(row,rev=0),headers={'X-PlayLog-Archive':'a'*32})
        self.assertEqual(e.exception.code,412)
        with self.assertRaises(HTTPError) as e:self.request('/events?after=0',headers={'X-PlayLog-Archive':'a'*32})
        self.assertEqual(e.exception.code,412)
        with self.assertRaises(HTTPError) as e:self.request('/archive/info',credential='wrong')
        self.assertEqual(e.exception.code,401)
    def test_canonical_library_and_sanitization(self):
        game=records([dict(title='Archive GOG',platform='GOG',appId='archive-777',minutes=18)],'main')[0]
        item=dict(game,id='lib-previous-local-id',password='PRIVATE',path='/private/path',rev=11)
        result=self.copy([item,self.row('strip',token='DO NOT SAVE')])
        self.assertEqual(result['added'],2)
        self.assertEqual(self.latest(game['id'])['minutes'],18)
        self.assertNotIn('path',self.latest(game['id']))
        self.assertNotIn('password',self.latest(game['id']))
        self.assertNotIn('token',self.latest('archive-strip'))
        self.assertEqual(self.copy([item])['existing'],1)
    def test_desktop_reads_only_closed_local_archive_and_preserves(self):
        with tempfile.TemporaryDirectory() as folder:
            previous=Path.cwd()
            try:
                os.chdir(folder)
                with closing(tracker_store.open_db(tracker_store.database())) as db, db:
                    row=self.row('desktop',exe='private')
                    db.execute('insert into queue values(?,?)',(row['id'],json.dumps(row)))
                    active=self.row('desktop-active')
                    db.execute('insert into active values(?,?)',('/private/file',json.dumps(active)))
                Path('local-library.json').write_text(json.dumps(records([dict(title='Desktop game',platform='Epic',appId='archive-desktop')],'main')))
                rows=tracker_store.local_archive()
                self.assertEqual(len(rows),2)
                self.assertNotIn('exe',rows[0])
                self.assertEqual(tracker_store.merge_local_archive(url,server.KEY,rows)['added'],2)
                self.assertEqual(len(tracker_store.local_archive()),2)
                self.assertEqual(tracker_store.merge_local_archive(url,server.KEY,rows)['existing'],2)
                self.assertIsNone(self.latest(active['id']))
            finally:os.chdir(previous)
