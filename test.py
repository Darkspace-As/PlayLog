import os,tempfile,threading,sqlite3,json,unittest
from urllib.request import Request,urlopen
from urllib.error import HTTPError
import tracker
tmp=tempfile.TemporaryDirectory()
os.environ.update(DB=tmp.name+'/test.db',PLAYLOG_KEY='x'*32)
import server
http=server.ThreadingHTTPServer(('127.0.0.1',0),server.API)
threading.Thread(target=http.serve_forever,daemon=True).start()
url='http://127.0.0.1:'+str(http.server_port)
def post(x):
    return json.load(urlopen(Request(url+'/events',json.dumps(x).encode(),{'Authorization':'Bearer '+server.KEY})))
class Tests(unittest.TestCase):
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
