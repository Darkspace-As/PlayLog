from contextlib import closing
from tests.python.test import server,url,post
from unittest import TestCase
from unittest.mock import patch
from urllib.request import Request,urlopen
from urllib.error import HTTPError
import json,sqlite3

class Accounts(TestCase):
    uid='76561198000000001'

    def request(self,path):
        req=Request(url+'/steam/'+path,headers={'Authorization':'Bearer '+server.KEY},
                    method='GET' if path=='accounts' else 'POST')
        with urlopen(req) as res:return json.load(res)

    def setUp(self):
        recent=patch.object(server.steam_login,"steam_recent",return_value={})
        recent.start();self.addCleanup(recent.stop)
        profile=patch.object(server.steam_login,"steam_profile",return_value=None)
        profile.start();self.addCleanup(profile.stop)
        with closing(sqlite3.connect(server.DB)) as db, db:db.execute('delete from linked_steam')
        self.raw=[dict(title='Game '+str(i),platform='Steam',appId=str(i),minutes=i) for i in range(205)]
        server.link_steam(server.steam_login.records(self.raw,self.uid))

    def test_large_library(self):
        self.assertEqual(self.request('accounts')[0]['games'],205)
        self.assertEqual(server.link_steam(server.steam_login.records(self.raw,self.uid)),0)
        with self.assertRaises(HTTPError):urlopen(url+'/steam/accounts')

    def test_independent(self):
        other='76561198000000002'
        server.link_steam(server.steam_login.records(self.raw[:2],other))
        self.request(self.uid+'/pause')
        self.assertEqual([a['automatic'] for a in self.request('accounts')],[0,1])
        self.request(self.uid+'/resume')
        self.request(self.uid+'/unlink')
        self.assertEqual([a['uid'] for a in self.request('accounts')],[other])

    @patch.dict(server.os.environ,STEAM_WEB_KEY='test')
    def test_retry(self):
        with patch.object(server.steam_login,'steam_games',return_value=[]) as read:
            self.assertEqual(server.refresh_steam(self.uid,True),204)
            read.assert_not_called()
            self.assertEqual(server.refresh_steam(self.uid),502)
            info=self.request('accounts')[0]
            self.assertEqual((info['games'],info['failed']),(205,1))
            read.return_value=self.raw[:3]
            with closing(sqlite3.connect(server.DB)) as c, c:c.execute('update linked_steam set attempted=0')
            self.assertEqual(server.refresh_steam(self.uid,True),200)
            self.assertEqual(self.request('accounts')[0]['failed'],0)

    @patch.dict(server.os.environ,STEAM_WEB_KEY='test')
    def test_unlink_during_network(self):
        def read(*args):
            self.request(self.uid+'/unlink')
            return self.raw
        with patch.object(server.steam_login,'steam_games',side_effect=read):
            self.assertEqual(server.refresh_steam(self.uid),409)
            self.assertEqual(self.request('accounts'),[])
