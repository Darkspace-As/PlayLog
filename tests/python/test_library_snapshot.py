from contextlib import closing
import json,sqlite3,unittest
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from unittest.mock import patch
from tests.python.test import server,url
from library_sync import upload_snapshot,records

class LibrarySnapshots(unittest.TestCase):
    def setUp(self):
        with closing(sqlite3.connect(server.DB)) as db, db:db.execute('delete from library_sources')
        self.alias='snapshot-fixture'
        self.games=[dict(title='Example '+str(i),platform='GOG',appId='snapshot-'+str(i)) for i in range(205)]

    def call(self,body=None,key=None):
        headers={'Authorization':'Bearer '+(key or server.KEY),'Content-Type':'application/json'}
        with urlopen(Request(url+'/library/'+('sources' if body is None else 'snapshot'),
                             data=None if body is None else json.dumps(body).encode(),headers=headers)) as res:
            return json.load(res)

    def payload(self,games=None,source='web-login',account=None):
        return dict(games=self.games if games is None else games,source=source,account=account or self.alias)

    def latest(self,item,account=None):
        uid=records([{**item,'account':account or self.alias}],account or self.alias)[0]['id']
        with closing(sqlite3.connect(server.DB)) as c, c:
            row=c.execute('select body from events where id=? order by seq desc limit 1',(uid,)).fetchone()
            return json.loads(row[0]) if row else None

    def test_large_replay_and_receipt(self):
        result=upload_snapshot(self.games,self.alias,'web-login',url,server.KEY)
        self.assertEqual(result['games'],205)
        self.assertEqual(self.call(self.payload())['changed'],0)
        self.assertEqual(self.call()[0]['games'],205)
        self.assertEqual(self.call()[0]['source'],'web-login')
        self.assertEqual(self.call()[0]['account'],self.alias)
        self.assertIsNotNone(self.latest(self.games[-1]))

    def test_transaction_and_metadata_only(self):
        item=dict(title='New game',platform='Epic',appId='snapshot-atomic',token='secret',minutes=99,account='untrusted')
        payload=self.payload([item])
        before=self.call()
        write=server.write_games
        def interrupted(db,batch):
            write(db,batch)
            raise ValueError()
        with patch.object(server,'write_games',side_effect=interrupted):
            with self.assertRaises(HTTPError):self.call(payload)
        self.assertEqual(self.call(),before)
        self.assertIsNone(self.latest(item))
        self.call(payload)
        result=self.latest(item)
        self.assertNotIn('token',result);self.assertNotIn('minutes',result)
        self.assertEqual(result['account'],self.alias)
        with self.assertRaises(HTTPError):self.call(self.payload([dict(item,appId='another'),dict(item,platform='Steam')]))
        self.assertIsNone(self.latest(dict(item,appId='another')))
        with self.assertRaises(HTTPError):self.call(self.payload([]))
        self.assertEqual(self.call()[0]['games'],1)

    def test_heroic_multiple_platforms_and_alias_isolation(self):
        games=[dict(title='Amazon',platform='Amazon Games',appId='snapshot-amazon'),self.games[0]]
        self.call(self.payload(games,'heroic','PC A'))
        self.call(self.payload(games,'heroic','PC B'))
        self.assertEqual(len(self.call()),4)
        self.assertEqual(self.latest(games[0],'PC A')['account'],'PC A')
        self.assertEqual(self.latest(games[0],'PC B')['account'],'PC B')
        with self.assertRaises(HTTPError):self.call(self.payload(games))
        with self.assertRaises(HTTPError) as err:self.call(key='wrong')
        self.assertEqual(err.exception.code,401)

    def test_no_loss_of_previous_metadata_or_removed_rows(self):
        account='preserve-snapshot'
        games=[dict(self.games[0],cover='https://example.com/art.jpg',minutes=90),self.games[1]]
        server.import_library(records(games,account))
        self.call(self.payload([self.games[0]],account=account))
        self.assertEqual(self.latest(games[0],account)['minutes'],90)
        self.assertEqual(self.latest(games[0],account)['cover'],'https://example.com/art.jpg')
        self.assertIsNotNone(self.latest(games[1],account))
