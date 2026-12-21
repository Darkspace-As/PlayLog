"""Static web application shell test; does not claim browser installability."""
import json, unittest, threading, urllib.request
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
            for path in ('/theme.js','/sw.js','/app-icon.svg','/discover.js','/identity.js','/app.js','/style.css','/icons.js','/stats.js'):
                self.assertTrue(read(path)[1].strip())
            self.assertIn("r.headers.has('Authorization')",read('/sw.js')[1])
        finally:
            http.shutdown();http.server_close();worker.join()
