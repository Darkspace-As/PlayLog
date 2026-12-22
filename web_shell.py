"""Public, exact-match Web app shell registry; does not serve arbitrary paths."""
from pathlib import Path

ASSETS={'/recaps.js':('recaps.js','text/javascript'),'/manifest-api.js':('manifest-api.js','text/javascript'),'/local-tools.js':('local-tools.js','text/javascript'),'/miniapps.js':('miniapps.js','text/javascript'),'/theme.js':('theme.js','text/javascript'),'/manifest.webmanifest':('manifest.webmanifest','application/manifest+json'),'/sw.js':('sw.js','text/javascript'),'/app-icon.svg':('app-icon.svg','image/svg+xml'),'/discover.js':('discover.js','text/javascript'),'/identity.js':('identity.js','text/javascript'),'/icons.js':('icons.js','text/javascript'),'/stats.js':('stats.js','text/javascript'),'/':('index.html','text/html; charset=utf-8'),'/app.js':('app.js','text/javascript'),'/core.js':('core.js','text/javascript'),'/sync.js':('sync.js','text/javascript'),'/profile.js':('profile.js','text/javascript'),'/personal.js':('personal.js','text/javascript'),'/pages.js':('pages.js','text/javascript'),'/style.css':('style.css','text/css')}
SHELL_VERSION="v31"
VERSIONED={f"{path}?shell={SHELL_VERSION}":value for path,value in ASSETS.items() if path not in ("/","/sw.js")}
ROOT=Path(__file__).with_name("web")

def asset(path):
    entry=VERSIONED.get(path) or ASSETS.get(path)
    if entry is None:return None
    name,mime=entry
    return (ROOT/name).read_bytes(),mime
