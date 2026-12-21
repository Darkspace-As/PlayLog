"""Public, exact-match Web app shell registry; does not serve arbitrary paths."""
from pathlib import Path

ASSETS={'/theme.js':('theme.js','text/javascript'),'/manifest.webmanifest':('manifest.webmanifest','application/manifest+json'),'/sw.js':('sw.js','text/javascript'),'/app-icon.svg':('app-icon.svg','image/svg+xml'),'/discover.js':('discover.js','text/javascript'),'/identity.js':('identity.js','text/javascript'),'/icons.js':('icons.js','text/javascript'),'/stats.js':('stats.js','text/javascript'),'/':('index.html','text/html; charset=utf-8'),'/app.js':('app.js','text/javascript'),'/core.js':('core.js','text/javascript'),'/sync.js':('sync.js','text/javascript'),'/profile.js':('profile.js','text/javascript'),'/personal.js':('personal.js','text/javascript'),'/pages.js':('pages.js','text/javascript'),'/style.css':('style.css','text/css')}
ROOT=Path(__file__).with_name("web")

def asset(path):
    if path not in ASSETS:return None
    name,mime=ASSETS[path]
    return (ROOT/name).read_bytes(),mime
