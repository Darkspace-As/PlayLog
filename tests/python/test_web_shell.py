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
                    if path=='/':
                        self.assertIn("connect-src 'self' https://raw.githubusercontent.com;",response.headers['Content-Security-Policy'])
                    self.assertEqual(response.headers['Cache-Control'],'no-store')
                    return response.headers['Content-Type'],response.read().decode()
            mime,data=read('/manifest.webmanifest')
            self.assertEqual(mime,'application/manifest+json')
            self.assertEqual(json.loads(data)['display'],'standalone')
            self.assertIn('manifest.webmanifest',read('/')[1])
            html=read('/')[1]
            self.assertEqual(sorted(html.index('src="/'+name+'.js?shell='+web_shell.SHELL_VERSION+'"') for name in ('core','sync','personal','manifest-api','local-tools','miniapps','profile','recaps','pages','app')),[html.index('src="/'+name+'.js?shell='+web_shell.SHELL_VERSION+'"') for name in ('core','sync','personal','manifest-api','local-tools','miniapps','profile','recaps','pages','app')])
            for path in ('/theme.js','/sw.js','/app-icon.svg','/discover.js','/identity.js','/app.js','/core.js','/sync.js','/manifest-api.js','/local-tools.js','/miniapps.js','/profile.js','/personal.js','/recaps.js','/pages.js','/style.css','/icons.js','/stats.js'):
                self.assertTrue(read(path)[1].strip())
            worker_script=read('/sw.js')[1]
            self.assertIn("r.headers.has('Authorization')",worker_script)
            cached=set(re.findall(r"'(/[^']*)'",re.search(r'const FILES=\[(.*?)\]',worker_script).group(1)))
            self.assertEqual(cached,{'/'}|set(web_shell.VERSIONED))
            self.assertIn('data-shell="'+web_shell.SHELL_VERSION+'"',html)
            for path in web_shell.VERSIONED:
                self.assertEqual(read(path),read(path.split('?')[0]))
            self.assertIsNone(web_shell.asset('/app.js?shell=v29'))
            self.assertEqual(json.loads(data)['icons'][0]['src'],'/app-icon.svg?shell='+web_shell.SHELL_VERSION)
            self.assertTrue(all(path in cached for path in re.findall(r'<script src="([^"]+)"',html)))
            self.assertIsNone(web_shell.asset('/../server.py'))
            self.assertIsNone(web_shell.asset('/core.js?private=1'))
            self.assertIn('disabled',re.search(r'<button id="add"[^>]*>',html).group())
            compose=(Path(__file__).resolve().parents[2] / 'compose.yaml').read_text()
            for module in ('web_shell.py','journal_schema.py'):
                self.assertIn(f'./{module}:/app/{module}:ro',compose)
        finally:
            http.shutdown();http.server_close();worker.join()
