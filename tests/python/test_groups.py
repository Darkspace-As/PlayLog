from contextlib import closing
import json, sqlite3, tempfile, unittest
from playlog_core import game_groups
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from tests.python.test import url, server

class GroupTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.path=self.temp.name+'/test.db'
        with closing(sqlite3.connect(self.path)) as c, c: game_groups.init(c)
        self.group=dict(id='group-1',title='Demo',members=[dict(platform='Steam',appId='11'),dict(platform='GOG',appId='44')])
    def tearDown(self): self.temp.cleanup()
    def test_revision_and_undo(self):
        self.assertEqual(game_groups.get(self.path),dict(revision=0,groups=[]))
        status, saved=game_groups.replace(self.path,dict(revision=0,groups=[self.group]))
        self.assertEqual(status,200)
        self.assertEqual(saved['revision'],1)
        self.assertEqual(saved['groups'][0]['members'][0]['platform'],'steam')
        self.assertEqual(game_groups.replace(self.path,dict(revision=0,groups=[])),(409,saved))
        self.assertEqual(game_groups.replace(self.path,saved),(200,saved))
        self.assertEqual(game_groups.replace(self.path,dict(revision=1,groups=[])),(200,dict(revision=2,groups=[])))
    def test_duplicate_and_invalid(self):
        for groups in [[self.group,dict(self.group,id='group-2')],[dict(self.group,members=[self.group['members'][0]]*2)],[dict(self.group,members=[dict(platform='GOG',appId='')]*2)]]:
            with self.assertRaises(ValueError):game_groups.replace(self.path,dict(revision=0,groups=groups))
        self.assertEqual(game_groups.get(self.path)['revision'],0)
    def test_authenticated_api(self):
        endpoint=url+'/game-groups'
        headers={'Authorization':'Bearer '+server.KEY}
        def send(body=None,auth=headers):
            return json.load(urlopen(Request(endpoint,None if body is None else json.dumps(body).encode(),auth)))
        with self.assertRaises(HTTPError) as exc:send(auth={})
        self.assertEqual(exc.exception.code,401)
        old=send()
        saved=send(dict(revision=old['revision'],groups=[self.group]))
        self.assertEqual(send(),saved)
        with self.assertRaises(HTTPError) as exc:send(old)
        self.assertEqual(exc.exception.code,409)
        self.assertEqual(json.load(exc.exception),saved)
        send(dict(revision=saved['revision'],groups=old['groups']))

class LoginHTTPTests(unittest.TestCase):
    def test_status_callback(self):
        from unittest.mock import patch
        from urllib.parse import urlsplit,parse_qsl,urlencode
        headers={'Authorization':'Bearer '+server.KEY}
        with patch.dict(server.os.environ,PLAYLOG_ORIGIN='https://play.example',STEAM_WEB_KEY='test'):
            start=json.load(urlopen(Request(url+'/steam/start',b'{}',headers)))
            status=url+'/steam/status?attempt='+start['attempt']
            self.assertEqual(json.load(urlopen(Request(status,headers=headers)))['state'],'pending')
            with self.assertRaises(HTTPError):urlopen(status)
            fields=dict(parse_qsl(urlsplit(start['url']).query))
            uid='76561198000000009'
            fields.update(state=start['attempt'])
            fields.update({'openid.mode':'id_res','openid.identity':'https://steamcommunity.com/openid/id/'+uid,'openid.claimed_id':'https://steamcommunity.com/openid/id/'+uid,'openid.op_endpoint':server.steam_login.OP,'openid.signed':'op_endpoint,identity,claimed_id,response_nonce,return_to,assoc_handle'})
            with patch.object(server.steam_login,'steam_profile',return_value=None),patch.object(server.steam_login,'steam_recent',return_value={}),patch.object(server.steam_login,'urlopen') as verify,patch.object(server.steam_login,'steam_games',return_value=[dict(title='Game',platform='Steam',appId='40',minutes=50)]):
                verify.return_value.__enter__.return_value.read.return_value=b'is_valid:true\n'
                result=urlopen(url+'/steam/return?'+urlencode(fields))
                self.assertIn('Steam 连接成功',result.read().decode())
            self.assertEqual(json.load(urlopen(Request(status,headers=headers)))['state'],'success')
            with closing(sqlite3.connect(server.DB)) as db, db:db.execute('delete from linked_steam where uid=?',(uid,))
