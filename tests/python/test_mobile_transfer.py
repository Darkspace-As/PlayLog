from contextlib import closing
import json
import sqlite3
import uuid
from urllib.request import Request, urlopen
from urllib.error import HTTPError
from unittest import TestCase
from tests.python.test import server,url

class TransferTests(TestCase):
    def setUp(self):
        with closing(sqlite3.connect(server.DB)) as db, db: db.execute('delete from mobile_snapshots')
        self.uid=str(uuid.uuid4()).upper()
        self.route='/mobile/snapshots/'+self.uid
        self.packet=dict(format='playlog-mobile',version=1,device=self.uid,accounts=[],rows=[],
            personal=dict(format='playlog-personal',version=1,profiles=[],shelves=[]))
        self.headers={'Authorization':'Bearer '+server.KEY}
        info=self.call('/archive/info')
        self.headers.update({'X-PlayLog-Archive':info['id'],'X-PlayLog-Cursor':str(info['cursor']),
            'X-PlayLog-Checkpoint':info['checkpoint'],'X-PlayLog-Revision':'0'})

    def call(self,path,body=None):
        data=None if body is None else json.dumps(body).encode()
        with urlopen(Request(url+path,data,headers=self.headers),timeout=5) as res:return json.load(res)

    def rejected(self,status,packet=None):
        with self.assertRaises(HTTPError) as ctx:self.call(self.route,packet)
        self.assertEqual(ctx.exception.code,status)

    def test_roundtrip_conflict(self):
        self.assertEqual(self.call(self.route,self.packet)['revision'],1)
        self.assertEqual(self.call(self.route),self.packet)
        self.assertEqual(self.call('/mobile/snapshots')[0]['id'],self.uid)
        self.rejected(409,self.packet)
        self.headers['X-PlayLog-Revision']='1'
        self.assertEqual(self.call(self.route,self.packet)['revision'],2)
        self.headers['X-PlayLog-Archive']='0'*32
        self.rejected(412)
        self.rejected(412,self.packet)

    def test_no_credentials_or_other_devices(self):
        self.rejected(400,dict(self.packet,device='wrong'))
        self.rejected(400,dict(self.packet,rows=[dict(id='1',cookie='not allowed')]))
        self.rejected(400,dict(self.packet,version=2))
        token=self.call('/devices/issue',{'name':'preview'})['token']
        self.headers['Authorization']='Bearer '+token
        self.rejected(403)
        self.rejected(403,self.packet)
        self.headers={'Authorization':'Bearer '+server.KEY}
        self.rejected(412)
