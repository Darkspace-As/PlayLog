"""GOG public profile protocol and atomic library updates; no real accounts."""
from contextlib import closing
import json,sqlite3,unittest
from urllib.parse import urlsplit,parse_qs
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from unittest.mock import patch
from tests.python.test import server,url
from library_sync import gog_username,public_gog_games,GOGUnavailable,records
import archive_history

def item(id,minutes=None,player='918'):
    game={'id':id,'title':'Fixture '+str(id),'image':'//images.gog-statics.com/art.jpg?private=discard'}
    return {'game':game,'stats':{} if minutes is None else {player:{'playtime':minutes}}}

def page(number,pages,total,items):
    return {'page':number,'pages':pages,'total':total,'_embedded':{'items':items}}

class PublicGOG(unittest.TestCase):
    def test_normalize_fixed_destination(self):
        self.assertEqual(gog_username('  test-player '),'test-player')
        self.assertEqual(gog_username('https://www.gog.com/u/one/games'),'one')
        for value in ('https://gog.com.invalid/u/one','https://gog.com@invalid/u/one','https://gog.com/u/%2F','https://gog.com/u/..','https://gog.com:8080/u/one','https://gog.com/u/one?x=1','../one','a\\b'):
            with self.subTest(value=value),self.assertRaises(ValueError):gog_username(value)
    def test_full_pages_unknown_and_zero(self):
        pages=[page(1,2,3,[item(1,123),item('2',0)]),page(2,2,3,[item(3)])]
        def fetch(address):
            u=urlsplit(address)
            self.assertEqual(u.netloc,'www.gog.com')
            self.assertEqual(u.path,'/u/test-player/games/stats')
            return pages[int(parse_qs(u.query)['page'][0])-1]
        rows,player=public_gog_games('test-player',fetch)
        self.assertEqual(player,'918')
        self.assertEqual([r['appId'] for r in rows],['1','2','3'])
        self.assertEqual([r.get('minutes') for r in rows],[123,0,None])
        self.assertEqual(rows[0]['cover'],'https://images.gog-statics.com/art.jpg')
    def test_600_entries(self):
        pages=[page(i+1,30,600,[item(x,2) for x in range(i*20+1,i*20+21)]) for i in range(30)]
        rows,_=public_gog_games('fixture',lambda u:pages.pop(0))
        self.assertEqual(len(rows),600)
        self.assertFalse(pages)
    def test_reject_partial_duplicates_private_and_players(self):
        for responses in [
            [page(1,0,0,[])],
            [page(1,2,2,[item(1)]),page(2,2,3,[item(2)])],
            [page(1,2,2,[item(1)]),page(2,2,2,[item(1)])],
            [page(1,2,2,[item(1,12)]),page(2,2,2,[item(2,14,'919')])],
            [page(1,1,2,[item(1)])],
            [page(1,201,1,[item(1)])],
            [page(1,1,1,[{'game':{'id':True,'title':'invalid'}}])],
        ]:
            with self.subTest(responses=responses),self.assertRaises(GOGUnavailable):
                public_gog_games('fixture',lambda u:responses.pop(0))
    def test_host_and_explicit_product_type(self):
        a=item(1,False)
        a['game']['image']='https://images.gog-statics.com.invalid/a'
        b=item(2);b['game']['productType']='dlc'
        rows,_=public_gog_games('fixture',lambda u:page(1,1,2,[a,b]))
        self.assertEqual(len(rows),1);self.assertEqual(rows[0]['cover'],'');self.assertNotIn('minutes',rows[0])

class ServerGOG(unittest.TestCase):
    def latest(self,account,app):
        key=records([{'platform':'GOG','title':'x','appId':app}],account)[0]['id']
        with closing(sqlite3.connect(server.DB)) as c, c:
            raw=c.execute('SELECT body FROM events WHERE id=? ORDER BY seq DESC LIMIT 1',(key,)).fetchone()
            return json.loads(raw[0]) if raw else None
    def payload(self,name):
        with closing(sqlite3.connect(server.DB)) as c, c:
            identity=server.archive_id(c)
            proof=archive_history.get(c)
        return Request(url+'/gog/public/import',json.dumps({'profile':name}).encode(),
            {'Authorization':'Bearer '+server.KEY,'Content-Type':'application/json','X-PlayLog-Archive':identity,**archive_history.headers(proof)})
    def test_import_receipt_replay_missing_fields_and_identity(self):
        name='public-fixture-one';account='GOG:'+name
        rows=[dict(platform='GOG',title='Example',appId='911',cover='https://images.gog-statics.com/a.jpg',minutes=45)]
        with patch('library_sync.public_gog_games',return_value=(rows,'918')):
            with urlopen(self.payload(name)) as response:result=json.load(response)
            self.assertEqual(result['withMinutes'],1);self.assertEqual(result['changed'],1)
            with urlopen(self.payload(name)) as response:self.assertEqual(json.load(response)['changed'],0)
        with patch('library_sync.public_gog_games',return_value=([dict(platform='GOG',title='Changed',appId='911')],'918')):
            with urlopen(self.payload(name)) as response:self.assertEqual(json.load(response)['changed'],0)
        self.assertEqual(self.latest(account,'911')['title'],'Example')
        self.assertEqual(self.latest(account,'911')['minutes'],45)
        self.assertEqual(self.latest(account,'911')['cover'],rows[0]['cover'])
        for player in ('999',None):
            with patch('library_sync.public_gog_games',return_value=(rows,player)),self.assertRaises(HTTPError) as e:
                urlopen(self.payload(name))
            self.assertEqual(e.exception.code,409)
        self.assertTrue(any(x['source']=='gog-public' and x['profile']==name for x in server.library_sources()))
    def test_late_page_failure_preserves_previous_snapshot_and_retry(self):
        name='p4-large-refresh-fixture';account='GOG:'+name
        first=page(1,1,1,[item(971,45)])
        with patch('library_sync.public_gog_games',side_effect=lambda owner:public_gog_games(owner,lambda _:first)):
            with urlopen(self.payload(name)) as response:
                self.assertEqual(json.load(response)['games'],1)
        before=self.latest(account,'971')
        source=next(x for x in server.library_sources() if x.get('profile')==name)
        pages=[page(1,2,2,[item(971,99)]),page(2,2,2,[item(972,0)])]
        calls=[]
        def partial(address):
            index=int(parse_qs(urlsplit(address).query)['page'][0])
            calls.append(index)
            if index==2:raise GOGUnavailable('simulated interruption on second page')
            return pages[index-1]
        with patch('library_sync.public_gog_games',side_effect=lambda owner:public_gog_games(owner,partial)),self.assertRaises(HTTPError) as failure:
            urlopen(self.payload(name))
        self.assertEqual(failure.exception.code,502)
        self.assertEqual(calls,[1,2])
        self.assertEqual(self.latest(account,'971'),before)
        self.assertIsNone(self.latest(account,'972'))
        self.assertEqual(next(x for x in server.library_sources() if x.get('profile')==name),source)
        def complete(address):
            index=int(parse_qs(urlsplit(address).query)['page'][0])
            return pages[index-1]
        with patch('library_sync.public_gog_games',side_effect=lambda owner:public_gog_games(owner,complete)):
            with urlopen(self.payload(name)) as response:
                self.assertEqual(json.load(response)['games'],2)
        self.assertEqual(self.latest(account,'971')['minutes'],99)
        self.assertEqual(self.latest(account,'972')['minutes'],0)
        self.assertEqual(next(x for x in server.library_sources() if x.get('profile')==name)['games'],2)

    def test_failed_read_no_write_and_requires_proof(self):
        name='public-fixture-two'
        with patch('library_sync.public_gog_games',side_effect=GOGUnavailable('test')),self.assertRaises(HTTPError) as e:
            urlopen(self.payload(name))
        self.assertEqual(e.exception.code,502)
        self.assertFalse(any(x.get('profile')==name for x in server.library_sources()))
        with patch('library_sync.public_gog_games') as read,self.assertRaises(HTTPError) as e:
            urlopen(Request(url+'/gog/public/import',json.dumps({'profile':name}).encode(),{'Authorization':'Bearer '+server.KEY}))
        self.assertEqual(e.exception.code,412);read.assert_not_called()
