from contextlib import closing
from tests.python.test import server,url
import unittest,json,sqlite3,time
from unittest.mock import patch
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from playlog_core import game_metadata, watchlist, store_catalog

class JournalTests(unittest.TestCase):
    def setUp(self):
        with closing(sqlite3.connect(server.DB)) as c, c:c.execute('delete from player_profiles')
    def call(self,path,body=None,headers=None):
        with urlopen(Request(url+path,None if body is None else json.dumps(body).encode(),
            {'Authorization':'Bearer '+server.KEY,**(headers or {})})) as r:return json.load(r)
    def profile(self):
        return dict(identity=dict(platform='Steam',kind='id',value='812345'),revision='',status='通关',
            favorite=True,rating=9,collections=['独立游戏','独立游戏'],note='记录',completedAt=100,
            challenges=[dict(id='challenge-1',title='第一次通关',doneAt=100)])
    def test_revision_and_archive(self):
        data=self.profile()
        with closing(sqlite3.connect(server.DB)) as c, c:before=c.execute('select count(*) from events').fetchone()[0]
        saved=self.call('/personal/profiles',data)
        self.assertEqual(saved['identity']['platform'],'steam')
        self.assertEqual(saved['collections'],['独立游戏'])
        self.assertEqual(len(saved['revision']),32)
        self.assertEqual(self.call('/personal/profiles'),[saved])
        with self.assertRaises(HTTPError) as err:self.call('/personal/profiles',data)
        self.assertEqual(err.exception.code,409)
        self.assertEqual(json.load(err.exception),saved)
        with self.assertRaises(HTTPError) as err:self.call('/personal/profiles',dict(saved,rating=11))
        self.assertEqual(err.exception.code,400)
        with self.assertRaises(HTTPError) as err:self.call('/personal/profiles',saved,{'X-PlayLog-Archive':'wrong'})
        self.assertEqual(err.exception.code,412)
        changed=self.call('/personal/profiles',dict(saved,note='second device'))
        self.assertNotEqual(changed['revision'],saved['revision'])
        with closing(sqlite3.connect(server.DB)) as c, c:self.assertEqual(c.execute('select count(*) from events').fetchone()[0],before)
    def test_repeat_completion_history_legacy_clients_and_revision(self):
        first=self.call('/personal/profiles',self.profile())
        replay=self.call('/personal/profiles',dict(first,status='在玩',completedAt=None))
        self.assertEqual(replay['pastCompletions'],[100])
        second=self.call('/personal/profiles',dict(replay,status='通关',completedAt=200))
        self.assertEqual(second['pastCompletions'],[100])
        corrected=self.call('/personal/profiles',dict(second,completedAt=201))
        self.assertEqual(corrected['pastCompletions'],[100]) # correction is not a round
        legacy={k:v for k,v in corrected.items() if k!='pastCompletions'}
        again=self.call('/personal/profiles',dict(legacy,status='在玩',completedAt=None))
        self.assertEqual(again['pastCompletions'],[100,201])
        with self.assertRaises(HTTPError) as err:self.call('/personal/profiles',corrected)
        self.assertEqual(err.exception.code,409)
        self.assertEqual(json.load(err.exception),again)
        self.assertEqual(self.call('/personal/bundle')['profiles'],[again])

    def test_invalid_or_excess_completion_history_retains_prior(self):
        value=self.call('/personal/profiles',self.profile())
        for invalid in ([None],[True],[0],[int(time.time())+3600],list(range(1,102)),'100'):
            with self.subTest(invalid=invalid):
                with self.assertRaises(HTTPError) as err:self.call('/personal/profiles',dict(value,pastCompletions=invalid))
                self.assertEqual(err.exception.code,400)
                self.assertEqual(self.call('/personal/profiles'),[value])
        filled=self.call('/personal/profiles',dict(value,completedAt=101,pastCompletions=list(range(1,101))))
        with self.assertRaises(HTTPError) as err:self.call('/personal/profiles',dict(filled,completedAt=None,status='在玩'))
        self.assertEqual(err.exception.code,400)
        self.assertEqual(self.call('/personal/profiles'),[filled])

    def test_achievement_visibility(self):
        uid='76561198000000991';appid='812346'
        server.link_steam(server.steam_login.records([dict(title='Fixture Journal',platform='Steam',appId=appid)],uid))
        entries=[dict(id='known',name='Known',unlocked=True,unlockTime=100,icon='',rarity=5),dict(id='unknown',name='Unknown',unlocked=True,unlockTime=None),dict(id='locked',name='Locked',unlocked=False,unlockTime=100)]
        with closing(sqlite3.connect(server.DB)) as c, c:
            gen=c.execute('select generation from linked_steam where uid=?',(uid,)).fetchone()[0]
            c.execute('insert into achievement_cache values(?,?,?,?,?)',(uid,appid,gen,int(time.time()),json.dumps(entries)))
        result=[x for x in self.call('/personal/achievements') if x['uid']==uid]
        self.assertEqual((result[0]['total'],result[0]['unlocked']), (3,2))
        self.assertEqual([x['id'] for x in result[0]['recent']],['known'])
        self.call('/steam/'+uid+'/unlink',{})
        self.assertFalse(any(x['uid']==uid for x in self.call('/personal/achievements')))
    @patch.object(game_metadata,'api')
    def test_metadata_exact_only(self,api):
        api.side_effect=[
            [{'id':7,'name':'GOG'}],
            [{'uid':'exact-123','external_game_source':7,'game':22}],
            [{'id':22,'name':'Correct','genres':[{'name':'Adventure'}],'cover':{'image_id':'co123'}}]]
        row=game_metadata.igdb('gog','exact-123')
        self.assertEqual(row['name'],'Correct')
        self.assertEqual(row['genres'],['Adventure'])
        self.assertTrue(row['cover'].startswith('https://images.igdb.com/'))
        api.side_effect=[[{'id':7,'name':'GOG'}],[{'uid':'exact-123','external_game_source':7,'game':22},{'uid':'exact-123','external_game_source':7,'game':23}]]
        with self.assertRaises(game_metadata.Missing):game_metadata.igdb('gog','exact-123')
        with self.assertRaises(game_metadata.Missing):game_metadata.igdb('gog','bad";')
    @patch.object(store_catalog,'details')
    def test_release_transition(self,fetch):
        app=812347;region='jp'
        fetch.return_value=dict(name='New',image='',coming_soon=True,release='TBD',amount=None,currency=None)
        row=self.call('/watch/add',dict(id=app,region=region))
        self.assertTrue(row['comingSoon'])
        def sample(state):
            with closing(watchlist.connect(server.DB)) as c, c:watchlist.observe(c,app,region,dict(fetch.return_value,coming_soon=state),int(time.time()))
        sample(None)
        self.assertTrue(watchlist.get(server.DB,app,region)['comingSoon'])
        sample(False);sample(False)
        alerts=self.call('/watch/alerts')
        items=[x for x in alerts['releases'] if x['appid']==app]
        self.assertEqual(len(items),1)
        self.assertFalse(items[0]['seen'])
        self.call('/watch/release-seen',dict(through=items[0]['id']))
        self.assertTrue(next(x for x in self.call('/watch/alerts')['releases'] if x['appid']==app)['seen'])
        self.call('/watch/remove',dict(id=app,region=region))
        self.assertFalse(any(x['appid']==app for x in self.call('/watch/alerts')['releases']))
