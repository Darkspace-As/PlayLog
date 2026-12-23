"""Recorder destination regression: same origin, different server archive."""
from contextlib import closing
import json
import os
import sqlite3
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.request import Request,urlopen
from tests.python.test import server,url
import tracker_store as store
import tracker

class ArchiveIdentity(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.before=Path.cwd()
        os.chdir(self.tmp.name)
        self.old=store.archive_identity(url,server.KEY)
        self.new='a'*32 if self.old!='a'*32 else 'b'*32
    def tearDown(self):
        self.replace(self.old)
        os.chdir(self.before)
        self.tmp.cleanup()
    def replace(self,identity):
        with closing(sqlite3.connect(server.DB)) as db, db:
            db.execute("UPDATE archive_meta SET value=? WHERE key='id'",(identity,))
    def test_queue_preserved_on_archive_change(self):
        self.assertEqual(store.resolve_archive(url,server.KEY),self.old)
        previous=store.database(url,self.old)
        now=123
        with closing(store.open_db(previous)) as db, db:
            tracker.tick(db,{'game':dict(title='Scope test',platform='Epic')},{'game'},now,'PC')
            tracker.tick(db,{},set(),now+5,'PC')
            queued=db.execute('SELECT id FROM queue').fetchone()[0]
        self.replace(self.new)
        with self.assertRaises(store.ArchiveChanged):
            store.resolve_archive(url,server.KEY)
        with closing(store.open_db(previous)) as db, db:
            self.assertEqual(store.flush_one(db,url,server.KEY,archive=self.old),'archive_changed')
            self.assertEqual(db.execute('SELECT id FROM queue').fetchone()[0],queued)
        self.assertEqual(store.switch_archive(url,server.KEY,self.new),self.new)
        self.assertNotEqual(store.database(url,self.new),previous)
        self.assertFalse(store.database(url,self.new).exists())
        with closing(sqlite3.connect(server.DB)) as db, db:
            self.assertIsNone(db.execute('SELECT id FROM events WHERE id=?',(queued,)).fetchone())
        self.assertTrue(previous.exists())
        self.replace(self.old)
        self.assertEqual(store.switch_archive(url,server.KEY,self.old),self.old)
        with closing(store.open_db(previous)) as db, db:
            self.assertEqual(store.flush_one(db,url,server.KEY,archive=self.old),'sent')
            self.assertEqual(db.execute('SELECT count(*) FROM queue').fetchone()[0],0)
    def test_offline_only_uses_prior_verified_identity(self):
        def offline(*args,**kwargs):raise OSError('offline')
        self.assertIsNone(store.resolve_archive(url,server.KEY,offline))
        store.remember_binding(url,self.old)
        self.assertEqual(store.resolve_archive(url,server.KEY,offline),self.old)
        self.assertNotEqual(store.database(url,self.old),store.database(url))
    def test_presence_does_not_leak_after_switch(self):
        store.remember_binding(url,self.old)
        path=store.database(url,self.old)
        with closing(store.open_db(path)) as db, db:
            tracker.tick(db,{'game':dict(title='Private game',platform='Epic')},{'game'},int(time.time()),'PC')
            tracker.tick(db,{},set(),int(time.time()),'PC')
            db.execute("INSERT OR REPLACE INTO tracker_meta VALUES('last_scan',?)",(str(int(time.time())),))
        self.replace(self.new)
        store.worker(path,url,server.KEY,'PC',threading.Event(),archive=self.old)
        with closing(store.open_db(path)) as db, db:
            self.assertEqual(db.execute("SELECT value FROM tracker_meta WHERE key='sync_status'").fetchone()[0],'archive_changed')
            self.assertEqual(db.execute("SELECT count(*) FROM queue").fetchone()[0],1)
        with self.assertRaises(ValueError):
            store.worker(path,url,server.KEY,'PC',threading.Event())
    def test_confirmation_cannot_rebind_twice_changed_target(self):
        store.remember_binding(url,self.old)
        with self.assertRaises(store.ArchiveChanged):
            store.switch_archive(url,server.KEY,self.new)
        self.assertEqual(store.binding(url),self.old)
    def test_login_callback_authorization_stays_in_original_archive(self):
        from playlog_core import steam_login
        observed=[]
        def begin(check,principal):
            self.assertEqual(principal,'owner')
            observed.append(check)
            return 'https://steamcommunity.com/openid/login'
        with patch.object(steam_login,'begin',side_effect=begin),patch.object(steam_login,'token_from_url',return_value='test'):
            req=Request(url+'/steam/start',data=b'',headers={'Authorization':'Bearer '+server.KEY,'X-PlayLog-Archive':self.old})
            with urlopen(req) as response:self.assertEqual(response.status,200)
        self.assertTrue(observed[0]())
        self.replace(self.new)
        self.assertFalse(observed[0]())

    def test_legacy_never_selected_implicitly(self):
        with closing(store.open_db(store.database(url))) as db, db:
            db.execute("INSERT INTO queue VALUES('legacy','{}')")
        archive=store.resolve_archive(url,server.KEY)
        scoped=store.database(url,archive)
        self.assertFalse(scoped.exists())
        with closing(store.open_db(scoped)) as db, db:
            db.execute("INSERT INTO queue VALUES('current','{}')")
        self.assertEqual(store.recover_legacy(url,archive),scoped)
        with closing(store.open_db(scoped)) as db, db:
            self.assertEqual({i for i, in db.execute("SELECT id FROM queue")},{'legacy','current'})
        self.assertTrue(store.database(url).exists())

if __name__=='__main__':unittest.main()
