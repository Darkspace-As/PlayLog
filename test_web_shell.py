"""Static web application shell test; does not claim browser installability."""
import json, re, unittest, threading, urllib.request
from pathlib import Path
import web_shell
from http.server import ThreadingHTTPServer
import server

class ShellTest(unittest.TestCase):
    def test_web_manifest_and_shell(self):
        http=ThreadingHTTPServer(('127.0.0.1',0),server.API)
        worker=threading.Thread(target=http.serve_forever,daemon=True);worker.start()
        try:
            base=f'http://127.0.0.1:{http.server_port}'
            def read(path):
                with urllib.request.urlopen(base+path) as response:
                    self.assertEqual(response.headers['Cache-Control'],'no-store')
                    return response.headers['Content-Type'],response.read().decode()
            mime,data=read('/manifest.webmanifest')
            self.assertEqual(mime,'application/manifest+json')
            self.assertEqual(json.loads(data)['display'],'standalone')
            self.assertIn('manifest.webmanifest',read('/')[1])
            html=read('/')[1]
            self.assertEqual(sorted(html.index('src="/'+name+'.js"') for name in ('core','sync','personal','profile','pages','app')),[html.index('src="/'+name+'.js"') for name in ('core','sync','personal','profile','pages','app')])
            for path in ('/theme.js','/sw.js','/app-icon.svg','/discover.js','/identity.js','/app.js','/core.js','/sync.js','/profile.js','/personal.js','/pages.js','/style.css','/icons.js','/stats.js'):
                self.assertTrue(read(path)[1].strip())
            worker_script=read('/sw.js')[1]
            self.assertIn("r.headers.has('Authorization')",worker_script)
            cached=set(re.findall(r"'(/[^']*)'",re.search(r'const FILES=\[(.*?)\]',worker_script).group(1)))
            self.assertEqual(cached,set(web_shell.ASSETS)-{'/sw.js'})
            self.assertTrue(all('/'+name+'.js' in cached for name in re.findall(r'<script src="/(.*?)\.js"',html)))
            self.assertIsNone(web_shell.asset('/../server.py'))
            self.assertIsNone(web_shell.asset('/core.js?private=1'))
            self.assertIn('disabled',re.search(r'<button id="add"[^>]*>',html).group())
            compose=Path(__file__).with_name('compose.yaml').read_text()
            for module in ('web_shell.py','journal_schema.py'):
                self.assertIn(f'./{module}:/app/{module}:ro',compose)
        finally:
            http.shutdown();http.server_close();worker.join()
