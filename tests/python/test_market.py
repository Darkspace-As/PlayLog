"""Steam catalogue / online sample / announcement fixtures (no live upstream calls)."""
from contextlib import closing
import json,sqlite3,time,unittest
from unittest.mock import patch
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from tests.python.test import server,url
from playlog_core import market_monitor as market, store_catalog as store

class MarketTest(unittest.TestCase):
    def setUp(self):
        with closing(sqlite3.connect(server.DB)) as c, c:
            for table in ('market_apps','market_samples','watches','price_history','price_alerts'):
                c.execute('delete from '+table)
    def get(self,path,auth=True):
        with urlopen(Request(url+path,headers={'Authorization':'Bearer '+server.KEY} if auth else {})) as response:return json.load(response)
    def test_capabilities_metadata(self):
        data={'steam_appid':77,'name':'Title','type':'game','release_date':{'date':'2024','coming_soon':False},
              'categories':[{'id':2,'description':'Single-player'},{'id':38,'description':'Online Co-op'},{'id':23,'description':'Steam Cloud'}],
              'genres':[{'description':'RPG'}],'about_the_game':'<p>Long introduction</p><script>alert(1)</script>',
              'metacritic':{'score':90},'achievements':{'total':42},'dlc':[8,False,'oops'],
              'developers':['Dev'],'publishers':['Publisher'],'platforms':{'windows':True},'short_description':'Short'}
        item=store.item(data)
        for expected in ('单人','多人','在线多人','合作','Steam 云存档'):self.assertIn(expected,item['capabilities'])
        self.assertNotIn('本地分屏',item['capabilities'])
        self.assertEqual(item['achievement_total'],42);self.assertEqual(item['metacritic'],90);self.assertEqual(item['dlc'],[8])
        self.assertEqual(item['coming_soon'],False);self.assertEqual(item['genres'],['RPG']);self.assertEqual(item['developers'],'Dev')
        self.assertNotIn('<script>',item['full_description'])
        self.assertEqual(store.item({'id':1,'name':'unknown'})['capabilities'],[])
    def test_observed_values_and_stale(self):
        now=int(time.time())
        first=now//market.BUCKET*market.BUCKET-3600
        market.record(server.DB,9,{'players':120,'checked':first})
        market.record(server.DB,9,{'players':100,'checked':first+30})
        market.record(server.DB,9,{'players':80,'checked':first}) # late cached observation
        with patch.object(store,'players',return_value={'players':90,'checked':now}):
            result=self.get('/store/activity?id=9')
            self.assertEqual(result['players'],90);self.assertEqual(result['peak24'],120);self.assertEqual(result['peak7'],120)
            self.assertEqual(len(result['history']),2);self.assertFalse(result['stale'])
            self.get('/store/activity?id=9')
        self.assertEqual(len(market.read(server.DB,9)['history']),2)
        with patch.object(store,'players',side_effect=store.Unavailable):
            result=self.get('/store/activity?id=9')
            self.assertTrue(result['stale']);self.assertEqual(result['players'],90);self.assertEqual(result['checked'],now)
            missing=self.get('/store/activity?id=10')
            self.assertIsNone(missing['players']);self.assertEqual(missing['history'],[])
    def test_scheduler_and_rank_distinct_regions(self):
        now=int(time.time())
        with closing(sqlite3.connect(server.DB)) as c, c:
            c.executemany('insert into watches(appid,region,name,image,added,generation) values(?,?,?,?,?,?)',[
                (12,'cn','A','',now,'aa'),(12,'jp','A','',now,'bb'),(13,'cn','B','',now,'cc')])
        with patch.object(store,'players',side_effect=[{'players':900,'checked':now},{'players':1000,'checked':now}]) as call:
            self.assertTrue(market.refresh_one(server.DB));self.assertTrue(market.refresh_one(server.DB))
            self.assertFalse(market.refresh_one(server.DB));self.assertEqual(call.call_count,2)
        rows=self.get('/store/followed')
        self.assertEqual([g['appid'] for g in rows],[13,12]);self.assertEqual(rows[0]['players'],1000)
    def test_retention_and_cap(self):
        now=int(time.time())
        with patch.object(market,'LIMIT',2):
            for ident in (11,12,13):
                market.record(server.DB,ident,{'players':30,'checked':now-100+ident})
            with closing(sqlite3.connect(server.DB)) as c, c:
                self.assertEqual(c.execute('select count(*) from market_apps').fetchone()[0],2)
                self.assertEqual(c.execute('select count(*) from market_samples').fetchone()[0],2)
    def test_news_auth_and_sanitization(self):
        sample={'_playlog_received':12,'appnews':{'newsitems':[
            {'gid':'42','title':'New update','contents':'<b>Hello</b> [b]World[/b]','url':'javascript:alert(1)','date':42,'feedlabel':'Steam'},
            {'gid':'43','title':'Wrong date','date':'42'}]}}
        with patch.object(store,'fetch',return_value=sample):
            page=self.get('/store/news?id=10')
            self.assertEqual(len(page['entries']),1)
            self.assertEqual(page['entries'][0]['url'],'https://store.steampowered.com/news/app/10')
            self.assertEqual(page['entries'][0]['excerpt'],'Hello World')
        for path in ('/store/activity?id=10','/store/followed','/store/news?id=10'):
            with self.assertRaises(HTTPError) as caught:self.get(path,False)
            self.assertEqual(caught.exception.code,401)
        for path in ('/store/activity?id=0','/store/news?id=abc'):
            with self.assertRaises(HTTPError) as caught:self.get(path)
            self.assertEqual(caught.exception.code,400)
