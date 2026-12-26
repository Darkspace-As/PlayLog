from contextlib import closing
import io,json,sqlite3,time,unittest
from urllib.parse import urlsplit,parse_qs
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from unittest.mock import patch
from tests.python.test import server,url
from library_sync import steam_games,records
import library_sync
from playlog_core import store_catalog

class SteamActivity(unittest.TestCase):
    uid='76561198000000881'
    other='76561198000000882'
    raw=[dict(title='Played',platform='Steam',appId='441001',minutes=600,steamRecentMinutes=90,steamLastPlayed=1700000000),
         dict(title='Unreported',platform='Steam',appId='441002',minutes=0,steamRecentMinutes=None,steamLastPlayed=None)]
    def setUp(self):
        recent=patch.object(server.steam_login,"steam_recent",return_value={})
        recent.start();self.addCleanup(recent.stop)
        profile=patch.object(server.steam_login,"steam_profile",return_value=None)
        profile.start();self.addCleanup(profile.stop)
        with closing(sqlite3.connect(server.DB)) as c, c:
            c.execute('delete from linked_steam')
            c.execute('delete from steam_activity')
    def get(self,path='/steam/activity',credential=None):
        with urlopen(Request(url+path,headers={'Authorization':'Bearer '+(credential or server.KEY)})) as response:return json.load(response)
    def action(self,uid,name):
        req=Request(url+'/steam/'+uid+'/'+name,headers={'Authorization':'Bearer '+server.KEY},method='POST')
        with urlopen(req) as response:return response.status
    def link(self,rows=None,uid=None):
        return server.link_steam(records(rows or self.raw,uid or self.uid))
    def test_upstream_fields_and_public_host(self):
        source={'response':{'game_count':3,'games':[
            {'appid':441001,'name':'Played','playtime_forever':600,'playtime_2weeks':90,'rtime_last_played':1700000000},
            {'appid':441002,'name':'No report','playtime_forever':0,'rtime_last_played':0},
            {'appid':441003,'playtime_forever':False,'playtime_2weeks':0,'rtime_last_played':int(time.time())+900}]}}
        with patch.object(library_sync,'urlopen',return_value=io.BytesIO(json.dumps(source).encode())) as read:
            rows=steam_games(self.uid,'test-Key')
            self.assertEqual(rows[0]['steamRecentMinutes'],90)
            self.assertEqual(rows[0]['steamLastPlayed'],1700000000)
            self.assertIsNone(rows[1]['steamRecentMinutes'])
            self.assertIsNone(rows[1]['steamLastPlayed'])
            self.assertEqual(rows[2]['steamRecentMinutes'],0)
            self.assertIsNone(rows[2]['steamLastPlayed'])
            self.assertIsNone(rows[2]['minutes'])
            req=urlsplit(read.call_args.args[0]);query=parse_qs(req.query)
            self.assertEqual(req.hostname,'api.steampowered.com')
            self.assertEqual(json.loads(query['input_json'][0])['steamid'],int(self.uid))
        source['response']['game_count']=4
        with patch.object(library_sync,'urlopen',return_value=io.BytesIO(json.dumps(source).encode())):
            with self.assertRaises(ValueError):steam_games(self.uid,'test-Key')
    def test_account_isolation_and_auth(self):
        self.link()
        self.link([dict(self.raw[0],steamRecentMinutes=0)],self.other)
        rows=self.get()
        self.assertEqual([r['uid'] for r in rows],[self.uid,self.other])
        self.assertEqual(rows[0]['entries'][0]['recentMinutes'],90)
        self.assertEqual(rows[1]['entries'][0]['recentMinutes'],0)
        self.assertIsNone(rows[0]['entries'][1]['recentMinutes'])
        self.assertEqual(len(self.get('/steam/activity?appId=441001')[0]['entries']),1)
        with self.assertRaises(HTTPError) as e:self.get(credential='invalid')
        self.assertEqual(e.exception.code,401)
        with self.assertRaises(HTTPError) as e:self.get('/steam/activity?appId=bad')
        self.assertEqual(e.exception.code,400)
    @patch.dict(server.os.environ,STEAM_WEB_KEY='test')
    def test_no_event_churn_missing_and_failure(self):
        self.link()
        def event_count():
            with closing(sqlite3.connect(server.DB)) as c, c:return c.execute('select count(*) from events').fetchone()[0]
        before=event_count()
        with patch.object(server.steam_login,'steam_games',return_value=[dict(self.raw[0],steamRecentMinutes=None)]):
            self.assertEqual(server.refresh_steam(self.uid),200)
        self.assertEqual(event_count(),before)
        current=self.get()[0]
        self.assertEqual(len(current['entries']),1)
        self.assertIsNone(current['entries'][0]['recentMinutes'])
        self.assertEqual(current['entries'][0]['lastPlayed'],1700000000)
        with patch.object(server.steam_login,'steam_games',side_effect=ValueError):
            self.assertEqual(server.refresh_steam(self.uid),502)
        failed=self.get()[0]
        self.assertEqual(failed['entries'],current['entries'])
        self.assertEqual(failed['synced'],current['synced'])
        self.assertEqual(failed['failed'],1)
        self.assertEqual(self.action(self.uid,'unlink'),200)
        self.assertEqual(self.get(),[])
        # Library journal remains available after unlink (only activity snapshot removed).
        with closing(sqlite3.connect(server.DB)) as c, c:
            self.assertIsNotNone(c.execute('select body from events where id=?',(records(self.raw,self.uid)[0]['id'],)).fetchone())
    def test_generic_import_cannot_fabricate_activity(self):
        self.link()
        server.import_library(records([dict(self.raw[0],steamRecentMinutes=1000)],self.uid))
        self.assertEqual(self.get()[0]['entries'][0]['recentMinutes'],90)
        with closing(sqlite3.connect(server.DB)) as c, c:
            data=json.loads(c.execute('select body from events where id=? order by seq desc limit 1',(records(self.raw,self.uid)[0]['id'],)).fetchone()[0])
        self.assertNotIn('steamRecentMinutes',data)
    def test_review_zero_and_malformed_vote(self):
        sample={'response':{'query_summary':{'total_reviews':0,'total_positive':0},'reviews':[{'recommendationid':1,'review':'missing vote'}],'cursor':'*'}}
        with patch.object(store_catalog,'fetch',return_value=sample):
            page=store_catalog.reviews('441001','all','0','*','0')
            self.assertEqual(page['count'],0)
            self.assertEqual(page['positive'],0)
            self.assertEqual(page['entries'],[])
            self.assertIsNone(store_catalog.reviews('441001','all','0','next','0')['count'])
