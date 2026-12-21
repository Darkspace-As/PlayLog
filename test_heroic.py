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
