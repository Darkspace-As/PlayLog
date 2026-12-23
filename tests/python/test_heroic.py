import tempfile,json,unittest
from pathlib import Path
from heroic_library import catalog
from library_sync import records

class HeroicTests(unittest.TestCase):
    def test_metadata_only_and_single_profile(self):
        with tempfile.TemporaryDirectory() as a,tempfile.TemporaryDirectory() as b:
            root=Path(a)
            (root/'store_cache').mkdir()
            (root/'nile_config/nile').mkdir(parents=True)
            (root/'store_cache/legendary_library.json').write_text(json.dumps({'games':[{'title':'Epic Game','app_name':'e','catalog_item_id':'real','authToken':'SECRET','install_path':'PRIVATE'},{'title':'DLC','app_name':'d','is_dlc':True}]}))
            (root/'store_cache/gog_library.json').write_text(json.dumps({'games':[{'title':'GOG Game','app_name':'123'}]}))
            (root/'nile_config/nile/library.json').write_text(json.dumps([{'id':'abc','product':{'title':'Amazon Game'},'token':'SECRET'}]))
            (root/'nile_config/nile/auth.json').write_text('not a game file')
            (Path(b)/'store_cache').mkdir()
            (Path(b)/'store_cache/gog_library.json').write_text(json.dumps({'games':[{'title':'Other account','app_name':'456'}]}))
            games=catalog([root,Path(b)])
            self.assertEqual(len(games),3)
            self.assertEqual(games[0]['appId'],'real')
            self.assertEqual({g['platform'] for g in games},{'Epic','GOG','Amazon Games'})
            payload=json.dumps(records(games,'Heroic'))
            self.assertNotIn('SECRET',payload);self.assertNotIn('PRIVATE',payload)
            self.assertNotIn('Other account',payload)
    def test_invalid_cache(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder);(root/'store_cache').mkdir()
            (root/'store_cache/gog_library.json').write_text('broken')
            self.assertEqual(catalog([root]),[])

    def test_installed_game_mapping_and_local_only_paths(self):
        from heroic_library import installed
        from tracker import mapping,match_processes
        with tempfile.TemporaryDirectory() as directory:
            base=Path(directory);root=base/'profile';game=base/'games'/'Amazon'
            for folder in (root/'store_cache',root/'nile_config/nile',root/'legendaryConfig/legendary',game):
                folder.mkdir(parents=True,exist_ok=True)
            (game/'game.exe').touch()
            (root/'nile_config/nile/library.json').write_text(json.dumps([{'id':'amazon-1','product':{'title':'Amazon Game'},'token':'secret'}]))
            (root/'nile_config/nile/installed.json').write_text(json.dumps([{'id':'amazon-1','path':str(game)},{'id':'unknown','path':str(game)},{'id':'amazon-1','path':'/'}]))
            rows=list(installed([root]))
            self.assertEqual(len(rows),1)
            self.assertEqual(rows[0]['appId'],'amazon-1')
            self.assertEqual(match_processes(mapping(rows),[str(game/'game.exe')]),{'Amazon Games:amazon-1'})
            self.assertFalse(match_processes(mapping(rows),[str(game/'crashreporter.exe')]))
            self.assertNotIn(str(game),json.dumps(catalog([root])))

    def test_epic_gog_installed_identity_and_paths(self):
        from heroic_library import installed
        from tracker import mapping,match_processes,merge_discovered
        with tempfile.TemporaryDirectory() as directory:
            base=Path(directory);root=base/'profile';epic=base/'games'/'Epic';gog=base/'games'/'GOG'
            for folder in (root/'store_cache',root/'legendaryConfig/legendary',root/'gog_store',epic,gog):
                folder.mkdir(parents=True,exist_ok=True)
            (epic/'epic.exe').touch();(gog/'gog.exe').touch()
            (root/'store_cache/legendary_library.json').write_text(json.dumps({'games':[{'app_name':'epic-runner','catalog_item_id':'epic-catalog','title':'Epic Game'}]}))
            (root/'store_cache/gog_library.json').write_text(json.dumps({'games':[{'app_name':'123','title':'GOG Game'}]}))
            (root/'legendaryConfig/legendary/installed.json').write_text(json.dumps({'epic-runner':{'app_name':'epic-runner','install_path':str(epic),'executable':'epic.exe'}}))
            (root/'gog_store/installed.json').write_text(json.dumps({'installed':[{'appName':'123','install_path':str(gog)}]}))
            rows=list(installed([root]))
            self.assertEqual({g['appId'] for g in rows},{'epic-catalog','123'})
            self.assertEqual(match_processes(mapping(rows),[str(epic/'epic.exe'),str(gog/'gog.exe')]),{'Epic:epic-catalog','GOG:123'})
            previous=[dict(title='GOG Game',platform='GOG',appId='123',enabled=False)]
            self.assertNotIn('GOG:123',mapping(merge_discovered(previous,rows)))
            doc={'installed':[{'appName':'123','install_path':str(gog),'executable':'../Epic/epic.exe'}]}
            (root/'gog_store/installed.json').write_text(json.dumps(doc))
            self.assertNotIn('GOG', [g['platform'] for g in installed([root])])
