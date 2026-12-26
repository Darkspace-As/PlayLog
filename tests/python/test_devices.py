from contextlib import closing
from tests.python.test import server,url
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from unittest import TestCase
from unittest.mock import patch
import json,sqlite3
from playlog_core import steam_login

class DeviceTests(TestCase):
    def setUp(self):
        with closing(sqlite3.connect(server.DB)) as c, c:c.execute('delete from devices')
    def call(self,path,body=None,key=None):
        req=Request(url+path,None if body is None else json.dumps(body).encode(),{'Authorization':'Bearer '+(key or server.KEY)})
        with urlopen(req) as r:return json.load(r)
    def test_issue_scope_revoke(self):
        self.assertTrue(self.call('/devices/me')['owner'])
        result=self.call('/devices/issue',dict(name='iPhone'))
        token=result['token']
        self.assertFalse(self.call('/devices/me',key=token)['owner'])
        self.assertEqual(self.call('/watch/list',key=token),self.call('/watch/list'))
        with self.assertRaises(HTTPError) as e:self.call('/devices/issue',dict(name='other'),key=token)
        self.assertEqual(e.exception.code,403)
        self.assertNotIn(token,json.dumps(self.call('/devices')))
        with closing(sqlite3.connect(server.DB)) as c, c:
            self.assertNotEqual(c.execute('select digest from devices').fetchone()[0],token)
        self.call('/devices/revoke',dict(id=result['id']))
        with self.assertRaises(HTTPError) as e:self.call('/events?after=0',key=token)
        self.assertEqual(e.exception.code,401)
    @patch.dict(server.os.environ,PLAYLOG_ORIGIN='https://play.example',STEAM_WEB_KEY='test')
    def test_revoked_login(self):
        from urllib.parse import parse_qsl,urlsplit,urlencode
        device=self.call('/devices/issue',dict(name='test'))
        link=self.call('/steam/start',{},key=device['token'])['url']
        fields=dict(parse_qsl(urlsplit(link).query))
        fields['state']=dict(parse_qsl(urlsplit(fields['openid.return_to']).query))['state']
        fields['openid.mode']='id_res'
        self.call('/devices/revoke',dict(id=device['id']))
        with patch.object(steam_login,'urlopen') as verify:
            with self.assertRaises(ValueError):steam_login.finish(urlencode(fields))
            verify.assert_not_called()
