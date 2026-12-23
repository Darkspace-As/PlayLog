import unittest,tempfile,os
from pathlib import Path
from tracker import mapping,match_processes,merge_discovered
class AutoTrackTests(unittest.TestCase):
    def test_game_folder_and_helpers(self):
        with tempfile.TemporaryDirectory() as t:
            root=Path(t)
            game=root/'Game';neighbor=root/'Game-Other';epic=root/'Epic'
            games=mapping([dict(title='Game',platform='Steam',appId='12',folder=str(game),exe=''),
                           dict(title='Epic',platform='Epic',appId='abc',exe=str(epic/'game.exe'))])
            self.assertEqual(match_processes(games,[str(game/'bin/game.exe'),str(game/'game2.exe'),str(epic/'game.exe')]),{'Steam:12','Epic:abc'})
            self.assertFalse(match_processes(games,[str(game/'crashreporter.exe'),str(game/'launcher.exe'),str(neighbor/'game.exe')]))
            self.assertEqual(match_processes(games,[str(epic/'game.exe')]),{'Epic:abc'})
    def test_explicit_mapping_and_pause(self):
        with tempfile.TemporaryDirectory() as t:
            root=Path(t);exe=str(root/'bin/main.exe')
            original=[dict(title='Game',platform='Steam',appId='12',exe=exe,enabled=False)]
            new=[dict(title='Game',platform='Steam',appId='12',folder=str(root),exe='')]
            merged=merge_discovered(original,new)
            self.assertEqual(len(merged),1);self.assertEqual(merged[0]['exe'],exe)
            self.assertFalse(mapping(merged))
            merged[0]['enabled']=True
            games=mapping(merged)
            self.assertEqual(match_processes(games,[exe]),{'Steam:12'})
            self.assertEqual(match_processes(games,[str(root/'other.exe')]),set())

class LifecycleTests(unittest.TestCase):
    def test_restart_separates_even_short_gap(self):
        import sqlite3,json,tracker
        db=sqlite3.connect(':memory:')
        db.executescript('create table active(path text primary key,body text);create table queue(id text primary key,body text);')
        games=mapping([dict(title='Game',platform='Steam',appId='12',exe='game.exe')])
        tracker.tick(db,games,{'Steam:12'},100,'PC')
        tracker.tick(db,games,{'Steam:12'},105,'PC')
        with db:tracker.recover_active(db)
        tracker.tick(db,games,{'Steam:12'},110,'PC')
        tracker.tick(db,games,{'Steam:12'},115,'PC')
        tracker.tick(db,games,set(),120,'PC')
        rows=sorted([json.loads(r[0]) for r in db.execute('select body from queue')],key=lambda x:x['start'])
        self.assertEqual([(r['start'],r['end']) for r in rows],[(100,105),(110,115)])
        self.assertIn('重新启动',rows[0]['note'])
        self.assertNotEqual(rows[0]['id'],rows[1]['id'])
        db.close()
    def test_suspend_midnight_clock_change_and_two_games(self):
        import sqlite3,json,tracker
        db=sqlite3.connect(':memory:')
        db.executescript('create table active(path text primary key,body text);create table queue(id text primary key,body text);')
        games=mapping([dict(title='A',platform='Steam',appId='12',exe='a.exe'),dict(title='B',platform='Epic',appId='13',exe='b.exe')])
        running=set(games)
        tracker.tick(db,games,running,86395,'PC')
        self.assertFalse(tracker.interrupted_sample((86395,100),(86400,105)))
        tracker.tick(db,games,running,86400,'PC')
        self.assertTrue(tracker.interrupted_sample((86400,105),(86430,110)))
        tracker.tick(db,games,running,86430,'PC',True)
        tracker.tick(db,games,running,86435,'PC')
        tracker.tick(db,games,set(),86440,'PC')
        rows=[json.loads(r[0]) for r in db.execute('select body from queue')]
        self.assertEqual(len(rows),4)
        self.assertTrue(all(r['end']-r['start']==5 for r in rows))
        self.assertTrue(tracker.interrupted_sample((86440,120),(86401,125)))
        db.close()
    def test_lock_and_reacquire(self):
        import tracker,subprocess,sys
        with tempfile.TemporaryDirectory() as t:
            lock=str(Path(t)/'recorder.lock')
            script='import tracker,sys\ntry:\n with tracker.recorder_lock(sys.argv[1]):pass\nexcept tracker.RecorderBusy:sys.exit(2)'
            with tracker.recorder_lock(lock):
                self.assertEqual(subprocess.run([sys.executable,'-c',script,lock]).returncode,2)
            self.assertEqual(subprocess.run([sys.executable,'-c',script,lock]).returncode,0)
    def test_ambiguous_paths_not_attributed(self):
        with tempfile.TemporaryDirectory() as t:
            games=mapping([dict(title='A',platform='Steam',appId='12',folder=t),dict(title='B',platform='GOG',appId='13',folder=t,source='heroic')])
            self.assertEqual(match_processes(games,[str(Path(t)/'game.exe')]),set())
            games=mapping([dict(title='A',platform='Steam',appId='12',exe=t+'/game.exe'),dict(title='B',platform='GOG',appId='13',exe=t+'/game.exe',source='heroic')])
            self.assertEqual(match_processes(games,[t+'/game.exe']),set())
