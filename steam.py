"""Read local Steam manifests; capture verified install directories."""
import os
import re
import json
from pathlib import Path

def roots():
    if os.getenv('STEAM_ROOT'):
        yield Path(os.environ['STEAM_ROOT'])
    yield Path(os.getenv('ProgramFiles(x86)','C:/Program Files (x86)'))/'Steam'
    yield Path.home()/'.local/share/Steam'
    yield Path.home()/'.steam/steam'
    yield Path.home()/'.var/app/com.valvesoftware.Steam/data/Steam'
    yield Path.home()/'Library/Application Support/Steam'

def catalog(locations=None):
    seen=set()
    for root in (locations if locations is not None else roots()):
        libraries=[root]
        try:
            config=(root/'steamapps/libraryfolders.vdf').read_text(encoding='utf-8-sig')
            libraries.extend(Path(s.replace('\\\\','\\')) for s in re.findall(r'"path"\s+"([^"]+)"',config))
        except (OSError,UnicodeError):
            pass
        for lib in libraries:
            for path in (lib/'steamapps').glob('appmanifest_*.acf'):
                try:
                    data=dict(re.findall(r'"(\w+)"\s+"([^"]+)"',path.read_text(encoding='utf-8-sig')))
                    common=(path.parent/'common').resolve()
                    folder=(common/data['installdir']).resolve()
                    if common not in folder.parents or not folder.is_dir() or not re.fullmatch(r'[1-9][0-9]{0,9}',data['appid']) or (data['appid'],folder) in seen or data['appid']=='228980':continue
                    entry=dict(title=data['name'],platform='Steam',appId=data['appid'],folder=str(folder),exe='')
                    seen.add((entry['appId'],folder))
                    yield entry
                except (KeyError,OSError,UnicodeError):
                    continue

if __name__=='__main__':
    print(json.dumps(list(catalog()),indent=2))
