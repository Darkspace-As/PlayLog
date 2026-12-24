from contextlib import closing
from tests.python.test import server, url
from unittest import TestCase
from unittest.mock import patch
from urllib.request import Request, urlopen
from urllib.error import HTTPError
import json
import sqlite3
from playlog_core import steam_achievements as adapter

PLAYER = {'playerstats': {'success': True, 'achievements': [
    {'apiname': 'A', 'achieved': 1, 'unlocktime': 100, 'name': '完成'},
    {'apiname': 'B', 'achieved': 0, 'name': '秘密', 'description': 'secret'},
    {'apiname': 'C', 'achieved': 0},
    {'apiname': 'A', 'achieved': 1}
]}}
SCHEMA = {'game': {'availableGameStats': {'achievements': [
    {'name': 'A', 'icon': 'https://example.org/a.jpg'},
    {'name': 'B', 'hidden': 1, 'icongray': 'https://example.org/b.jpg'},
    {'name': 'C', 'displayName': '第三个', 'icongray': 'http://example.org/c.jpg'}
]}}}
RARITY = {'achievementpercentages': {'achievements': [
    {'name':'A','percent': 7.5}, {'name':'B','percent': 1.2}, {'name':'C','percent': 101}
]}}

class Achievements(TestCase):
    uid = '76561198000000003'
    app = '1337'

    def setUp(self):
        with closing(sqlite3.connect(server.DB)) as db, db:
            db.execute('delete from linked_steam')
            db.execute('delete from achievement_cache')
        server.link_steam(server.steam_login.records([dict(title='Fixture',platform='Steam',appId=self.app)],self.uid))

    def test_merge(self):
        rows = adapter.merge(PLAYER,SCHEMA,RARITY)
        self.assertEqual(len(rows),3)
        self.assertEqual(rows[0]['unlockTime'],100)
        self.assertEqual(rows[0]['rarity'],7.5)
        self.assertEqual(rows[0]['icon'],'https://example.org/a.jpg')
        self.assertEqual((rows[1]['name'],rows[1]['description'],rows[1]['rarity']),('隐藏成就','',None))
        self.assertEqual((rows[2]['name'],rows[2]['icon'],rows[2]['rarity']),('第三个','',None))

    def test_denied_is_not_empty_success(self):
        for response in ({},{'playerstats':{'success':False}},{'playerstats':{'success':True}}):
            with self.assertRaises(ValueError): adapter.merge(response,{},{})

    @patch.dict(server.os.environ,STEAM_WEB_KEY='test')
    def test_endpoint_cache_and_unlink(self):
        base=url+'/steam/'+self.uid
        path=base+'/achievements/'+self.app
        headers={'Authorization':'Bearer '+server.KEY}
        with self.assertRaises(HTTPError) as err: urlopen(path)
        self.assertEqual(err.exception.code,401)
        with patch.object(adapter,'fetch',return_value=adapter.merge(PLAYER,SCHEMA,RARITY)) as fetch:
            with self.assertRaises(HTTPError) as err: urlopen(Request(base+'/achievements/1338',headers=headers))
            self.assertEqual(err.exception.code,404)
            with urlopen(Request(path,headers=headers)) as response: first=json.load(response)
            with urlopen(Request(path,headers=headers)) as response: second=json.load(response)
            self.assertEqual(first,second)
            self.assertFalse(first['stale'])
            fetch.assert_called_once_with(self.uid,self.app,'test')
            with closing(sqlite3.connect(server.DB)) as db, db: db.execute('update achievement_cache set stamp=0')
            fetch.side_effect=OSError()
            with urlopen(Request(path,headers=headers)) as response: stale=json.load(response)
            self.assertTrue(stale['stale'])
            self.assertEqual(stale['entries'],first['entries'])
            with urlopen(Request(base+'/unlink',headers=headers,method='POST')) as response: self.assertEqual(response.status,200)
            with self.assertRaises(HTTPError) as err: urlopen(Request(path,headers=headers))
            self.assertEqual(err.exception.code,404)

    @patch.dict(server.os.environ,STEAM_WEB_KEY='test')
    def test_unlink_during_fetch(self):
        def fetch(*args):
            with closing(sqlite3.connect(server.DB)) as db, db: db.execute('delete from linked_steam')
            return []
        with patch.object(adapter,'fetch',side_effect=fetch):
            self.assertEqual(server.achievement_snapshot(self.uid,self.app)[0],409)
