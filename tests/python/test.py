from contextlib import closing
import atexit,os,tempfile,threading,sqlite3,json,unittest
from urllib.request import Request,urlopen
from urllib.error import HTTPError
import tracker
tmp=tempfile.TemporaryDirectory()
os.environ.update(DB=tmp.name+'/test.db',PLAYLOG_KEY='x'*32)
import server
http=server.ThreadingHTTPServer(('127.0.0.1',0),server.API)
# Many suites import this server. A module teardown would race the remaining
# modules in unittest discovery. Stop accepting requests, drain handlers, then
# release this process's temporary database before the tempfile finalizer runs.
http.daemon_threads=False
http_thread=threading.Thread(target=http.serve_forever,kwargs={'poll_interval':0.05},daemon=True)
http_thread.start()

@atexit.register
def close_test_server():
    http.shutdown()
    http_thread.join()
    http.server_close()
    tmp.cleanup()

url='http://127.0.0.1:'+str(http.server_port)
def post(x):
    return json.load(urlopen(Request(url+'/events',json.dumps(x).encode(),{'Authorization':'Bearer '+server.KEY})))
class Tests(unittest.TestCase):
    def test_web_shell_listen_backlog(self):
        from http.server import ThreadingHTTPServer as StandardServer
        import web_shell
        # Include the document and service worker as well as all first-load assets.
        self.assertIs(type(http), server.ThreadingHTTPServer)
        self.assertIsNot(type(http), StandardServer)
        self.assertGreaterEqual(http.request_queue_size, len(web_shell.ASSETS))
        self.assertGreaterEqual(http.request_queue_size, max(64, StandardServer.request_queue_size))

    def test_library(self):
        from library_sync import records,upload
        raw=[dict(title='Demo',platform='Steam',appId='123',minutes=60,exe='secret')]
        batch=records(raw,'A')
        self.assertNotIn('exe',batch[0])
        self.assertIn('/123/',batch[0]['cover'])
        self.assertEqual(upload(batch,url,server.KEY),1)
        self.assertEqual(upload(batch,url,server.KEY),0)
        self.assertEqual(upload(records(raw,'B'),url,server.KEY),1)
        raw[0]['minutes']=90
        self.assertEqual(upload(records(raw,'A'),url,server.KEY),1)
        del raw[0]['minutes']
        self.assertEqual(upload(records(raw,'A'),url,server.KEY),0)
        with self.assertRaises(HTTPError):
            upload(batch,url,'wrong')
        with self.assertRaises(HTTPError):
            upload([dict(batch[0],minutes=120),dict(batch[0],end=1)],url,server.KEY)
        with closing(sqlite3.connect(server.DB)) as c, c:
            data=json.loads(c.execute('select body from events where id=? order by seq desc limit 1',(batch[0]['id'],)).fetchone()[0])
            self.assertEqual(data['minutes'],90)
            self.assertEqual(data['start'],0)
    def test_restore(self):
        from backup import copy_archive
        path=tmp.name+'/snapshot.backup'
        restored=tmp.name+'/restored.db'
        post(dict(id='backup-test',title='Demo',platform='Epic',device='PC',start=1,end=2,rev=0))
        n=copy_archive(server.DB,path)
        self.assertGreater(n,0)
        self.assertEqual(copy_archive(path,restored),n)
        with self.assertRaises(FileExistsError): copy_archive(path,restored)
        with closing(sqlite3.connect(restored)) as out, out, closing(sqlite3.connect(server.DB)) as original, original:
            self.assertEqual(out.execute('select * from events order by seq').fetchall(),original.execute('select * from events order by seq').fetchall())

    def test_steam(self):
        from steam import catalog
        from pathlib import Path
        root=Path(tmp.name)
        folder=root/'second/steamapps'
        (root/'steamapps').mkdir(exist_ok=True)
        (folder/'common/Game').mkdir(parents=True,exist_ok=True)
        (root/'steamapps/libraryfolders.vdf').write_text(f'"path" "{root}/second"')
        (folder/'appmanifest_1.acf').write_text('"appid" "1" "name" "Demo" "installdir" "Game"')
        games=list(catalog([root,root]))
        self.assertEqual(len(games),1)
        self.assertEqual(games[0]['exe'],'')
    def test_queue(self):
        c=sqlite3.connect(':memory:')
        self.addCleanup(c.close)
        c.executescript('create table active(path text primary key,body text);create table queue(id text primary key,body text);')
        for t in [100,105,110,500,505]:
            tracker.tick(c,{'a':dict(title='test',platform='GOG')},{'a'},t,'PC')
        tracker.tick(c,{},set(),510,'PC')
        a,b=[json.loads(r[0]) for r in c.execute('select body from queue')]
        self.assertEqual([a['end'],b['start']],[110,500])
        versions={post(a)['rev'] for _ in range(100)}
        self.assertEqual(len(versions),1)
        post(dict(a,rev=versions.pop(),deleted=True))
        with self.assertRaises(HTTPError) as err: post(a)
        self.assertEqual(err.exception.code,409)
if __name__=='__main__':unittest.main()
