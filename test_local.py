import os,json,sqlite3,tempfile,unittest,sys
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
import tracker

class LocalMode(unittest.TestCase):
    def test_offline_desktop(self):
        with tempfile.TemporaryDirectory() as tmp:
            original=Path.cwd()
            try:
                os.chdir(tmp)
                game=dict(title='Demo',platform='Epic',exe='Demo.exe')
                Path('games.json').write_text(json.dumps([game]))
                seen=SimpleNamespace(info={'exe':'Demo.exe'})
                fake=SimpleNamespace(process_iter=lambda _:[] if Path('stop.flag').exists() else [seen])
                with patch.dict(sys.modules,psutil=fake), patch.dict(os.environ,PLAYLOG_LOCAL='1',
                        PLAYLOG_KEY='',PLAYLOG_URL='',PLAYLOG_STOP='stop.flag'),patch.object(
                        tracker.time,'sleep',lambda _:Path('stop.flag').touch()),patch.object(tracker,'urlopen') as upload:
                    tracker.main()
                    upload.assert_not_called()
                self.assertFalse(Path('tracker.db').exists())
                db=sqlite3.connect('local-tracker.db')
                row=db.execute('select body from queue').fetchone()
                db.close()
                self.assertEqual(json.loads(row[0])['title'],'Demo')
            finally:
                os.chdir(original)
