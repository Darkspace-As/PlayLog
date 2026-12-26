"""Login success is identity verification, not a guarantee of upstream data."""
from contextlib import closing
import io,json,sqlite3,unittest
from urllib.request import Request,urlopen
from urllib.parse import urlsplit,parse_qsl,urlencode
from urllib.error import HTTPError
from unittest.mock import patch
from tests.python.test import server,url
from library_sync import steam_profile
import library_sync
from playlog_core import steam_login

@patch.dict(server.os.environ,PLAYLOG_ORIGIN='https://play.example',STEAM_WEB_KEY='test')
class SteamConnection(unittest.TestCase):
    uid='76561198000009991'
    profile={'name':'Test Player','avatar':'https://avatars.steamstatic.com/example.jpg'}
    raw=[dict(title='One',platform='Steam',appId='92171',minutes=60)]
    def setUp(self):
        recent=patch.object(steam_login,"steam_recent",return_value={})
        recent.start();self.addCleanup(recent.stop)
        with closing(sqlite3.connect(server.DB)) as c, c:
            for table in ('linked_steam','steam_profiles','steam_activity'):
                c.execute('delete from '+table)
    def req(self,path,post=False):
        req=Request(url+path,headers={'Authorization':'Bearer '+server.KEY},method='POST' if post else 'GET')
        with urlopen(req) as res:return json.load(res)
    def attempt(self):
        start=self.req('/steam/start',True)
        fields=dict(parse_qsl(urlsplit(start['url']).query))
        fields.update(state=start['attempt'])
        fields['openid.mode']='id_res'
        fields['openid.identity']=fields['openid.claimed_id']='https://steamcommunity.com/openid/id/'+self.uid
        fields['openid.op_endpoint']=steam_login.OP
        fields['openid.signed']='op_endpoint,identity,claimed_id,response_nonce,return_to,assoc_handle'
        return start['attempt'],url+'/steam/return?'+urlencode(fields)
    def connect(self,failure=False):
        token,callback=self.attempt()
        with patch.object(steam_login,'urlopen') as verify,patch.object(steam_login,'steam_profile',return_value=self.profile),patch.object(steam_login,'steam_games',side_effect=OSError('offline') if failure else None,return_value=self.raw):
            verify.return_value.__enter__.return_value.read.return_value=b'is_valid:true\n'
            with urlopen(callback) as res:page=res.read().decode()
        return self.req('/steam/status?attempt='+token),page
    def test_verified_login_retry_without_relogin_and_unlink(self):
        result,page=self.connect(True)
        self.assertEqual(result['state'],'success')
        self.assertIsNone(result['games'])
        self.assertFalse(result['libraryAvailable'])
        self.assertIn('无需重新登录',page)
        info=self.req('/steam/accounts')[0]
        self.assertEqual((info['uid'],info['name'],info['synced'],info['failed']),(self.uid,self.profile['name'],0,1))
        self.assertEqual(self.req('/steam/activity')[0]['entries'],[])
        with patch.object(steam_login,'steam_games',return_value=self.raw),patch.object(steam_login,'steam_profile',side_effect=OSError):
            self.req('/steam/'+self.uid+'/refresh',True)
        info=self.req('/steam/accounts')[0]
        self.assertEqual((info['games'],info['failed'],info['name']),(1,0,self.profile['name']))
        self.assertGreater(info['synced'],0)
        # Re-login fails to read library: keep past successful snapshot and paused preference.
        self.req('/steam/'+self.uid+'/pause',True)
        result,_=self.connect(True)
        self.assertFalse(result['libraryAvailable'])
        current=self.req('/steam/accounts')[0]
        self.assertEqual((current['games'],current['synced'],current['automatic'],current['failed']),(1,info['synced'],0,1))
        self.req('/steam/'+self.uid+'/unlink',True)
        self.assertEqual(self.req('/steam/accounts'),[])
        with closing(sqlite3.connect(server.DB)) as c, c:
            self.assertEqual(c.execute('select count(*) from steam_profiles where uid=?',(self.uid,)).fetchone()[0],0)
    def test_invalid_assertion_does_not_link(self):
        token,callback=self.attempt()
        with patch.object(steam_login,'urlopen') as verify,patch.object(steam_login,'steam_games') as read:
            verify.return_value.__enter__.return_value.read.return_value=b'is_valid:false\n'
            with self.assertRaises(HTTPError):urlopen(callback)
            read.assert_not_called()
        self.assertEqual(self.req('/steam/status?attempt='+token)['state'],'failed')
        self.assertEqual(self.req('/steam/accounts'),[])
    def test_profile_identity_and_avatar_validation(self):
        for uid,avatar in [(self.uid,self.profile['avatar']),(self.uid,'https://other.example/secret'),('76561198000000000',self.profile['avatar'])]:
            body={'response':{'players':[{'steamid':uid,'personaname':'Example','avatarfull':avatar}]}}
            with patch.object(library_sync,'urlopen',return_value=io.BytesIO(json.dumps(body).encode())) as request:
                if uid!=self.uid:
                    with self.assertRaises(ValueError):steam_profile(self.uid,'test')
                else:
                    profile=steam_profile(self.uid,'test')
                    self.assertEqual(profile['avatar'],avatar if avatar==self.profile['avatar'] else '')
                self.assertEqual(urlsplit(request.call_args.args[0]).hostname,'api.steampowered.com')

    def test_recent_is_optional_and_only_enriches_owned_games(self):
        rows=[dict(title='A',platform='Steam',appId='11',minutes=50,steamRecentMinutes=None),
              dict(title='B',platform='Steam',appId='12',minutes=60,steamRecentMinutes=0),
              dict(title='C',platform='Steam',appId='13',minutes=70)]
        with patch.object(steam_login,'steam_games',return_value=rows),patch.object(steam_login,'steam_recent',return_value={'11':23,'12':40,'99':10}),patch.object(steam_login,'steam_profile',return_value=None):
            result=steam_login.read_account(self.uid)['games']
        self.assertEqual({r['appId']:r.get('steamRecentMinutes') for r in result},{'11':23,'12':0,'13':None})
        from library_sync import steam_recent
        body={'response':{'total_count':2,'games':[{'appid':11,'playtime_2weeks':23},{'appid':12,'playtime_2weeks':False}]}}
        with patch.object(library_sync,'urlopen',return_value=io.BytesIO(json.dumps(body).encode())) as request:
            self.assertEqual(steam_recent(self.uid,'test'),{'11':23})
            self.assertEqual(urlsplit(request.call_args.args[0]).hostname,'api.steampowered.com')
        body['response']['total_count']=3
        with patch.object(library_sync,'urlopen',return_value=io.BytesIO(json.dumps(body).encode())):
            with self.assertRaises(ValueError):steam_recent(self.uid,'test')
