from contextlib import closing
from tests.python.test import server,url
import unittest,json,sqlite3,time
from unittest.mock import patch
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from playlog_core import store_catalog as catalog
from playlog_core import watchlist

def game(amount=3500,currency='CNY'):
    return dict(id=10,name='Fixture',image='https://example.com/a.jpg',amount=amount,currency=currency,price=f'{currency} {amount/100:.2f}')

class WatchTests(unittest.TestCase):
    def setUp(self):
        with closing(sqlite3.connect(server.DB)) as c, c:
            for table in ('watches','price_history','price_alerts'):c.execute('delete from '+table)
    def call(self,path,body=None,auth=True):
        req=Request(url+path, None if body is None else json.dumps(body).encode(),
                    {'Authorization':'Bearer '+server.KEY} if auth else {})
        with urlopen(req) as r:return json.load(r)
    def due(self):
        with closing(sqlite3.connect(server.DB)) as c, c:c.execute('update watches set checked=0,attempted=0')
    @patch.object(catalog,'details',return_value=game())
    def test_add_drop_currency_and_seen(self,fetch):
        item=self.call('/watch/add',dict(id=10,region='cn'))
        self.assertEqual(item['price']['amount'],3500)
        self.assertEqual(self.call('/watch/add',dict(id=10,region='cn')),item)
        fetch.assert_called_once()
        self.due();fetch.return_value=game(2500)
        self.assertTrue(watchlist.refresh_one(server.DB))
        row=self.call('/watch/item?id=10&region=cn')
        self.assertEqual(row['lowest']['amount'],2500)
        self.assertEqual(len(row['history']),2)
        alerts=self.call('/watch/alerts')
        self.assertEqual(alerts['unread'],1)
        self.call('/watch/seen',dict(through=alerts['entries'][0]['id']))
        self.assertEqual(self.call('/watch/alerts')['unread'],0)
        self.due();fetch.return_value=game(2000,'JPY')
        watchlist.refresh_one(server.DB)
        self.assertEqual(self.call('/watch/alerts')['unread'],0)
        self.assertEqual(self.call('/watch/item?id=10&region=cn')['lowest']['amount'],2000)
        self.call('/watch/remove',dict(id=10,region='cn'))
        self.assertIsNone(self.call('/watch/item?id=10&region=cn'))
        self.assertEqual(self.call('/watch/list'),[])
    @patch.object(catalog,'details',return_value=game())
    def test_failure_and_unfollow_race(self,fetch):
        watchlist.add(server.DB,10,'cn')
        self.due();fetch.side_effect=catalog.Unavailable()
        self.assertFalse(watchlist.refresh_one(server.DB))
        row=watchlist.get(server.DB,10,'cn')
        self.assertEqual(row['price']['amount'],3500);self.assertTrue(row['failed'])
        self.due()
        def removed(*args):
            watchlist.remove(server.DB,10,'cn')
            return game(1000)
        fetch.side_effect=removed
        watchlist.refresh_one(server.DB)
        self.assertIsNone(watchlist.get(server.DB,10,'cn'))
    def test_route_auth_and_validation(self):
        for path in ('/watch/list','/store/browse'):
            with self.assertRaises(HTTPError) as error:self.call(path,auth=False)
            self.assertEqual(error.exception.code,401)
        for path in ('/store/details?id=abc','/store/browse?region=zz','/store/reviews?id=12&language=bad','/watch/item?id=0&region=cn','/store/browse?q=a&q=b'):
            with self.assertRaises(HTTPError) as error:self.call(path)
            self.assertEqual(error.exception.code,400)
    def test_catalog_parser(self):
        raw=dict(steam_appid=10,name='Fixture',type='game',short_description='<b>Hello</b>&amp; World',price_overview=dict(currency='CNY',final=2500,initial=5000,final_formatted='¥25'))
        parsed=catalog.item(raw)
        self.assertEqual((parsed['amount'],parsed['discount'],parsed['description']),(2500,50,'Hello& World'))
        self.assertIsNone(catalog.item(dict(raw,type='dlc')))
        self.assertIsNone(catalog.item(dict(raw,id=-1,steam_appid=-1)))
        missing=catalog.item(dict(raw,price_overview={}))
        self.assertIsNone(missing['amount'])
        free=catalog.item(dict(raw,is_free=True))
        self.assertEqual(free['price'],'免费');self.assertIsNone(free['amount'])
    @patch.object(catalog,'fetch',return_value={'response':{'query_summary':{'total_reviews':100,'total_positive':95},'total_matching':20,'reviews':[]}})
    def test_recent_inconsistent_summary(self,_):
        self.assertIsNone(catalog.reviews(10,'all','1','*','0',30)['count'])
        self.assertEqual(catalog.reviews(10,'all','0','*','0')['count'],100)
