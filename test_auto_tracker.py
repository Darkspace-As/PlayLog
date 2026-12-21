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
