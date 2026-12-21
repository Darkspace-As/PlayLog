"""Read game metadata only from a user-authorized existing Heroic profile.

This adapter does not access authentication files, credentials, cookies,
launcher APIs. The catalog adapter exports only game metadata; the separate
installation adapter uses paths locally for process matching.
"""
import json
import os
import sys
from pathlib import Path

LIMIT = 32 * 1024 * 1024

def roots():
    home=Path.home()
    if os.getenv('HEROIC_CONFIG_PATH'): yield Path(os.environ['HEROIC_CONFIG_PATH'])
    if sys.platform=='win32' and os.getenv('APPDATA'):yield Path(os.environ['APPDATA'])/'heroic'
    if sys.platform=='darwin':yield home/'Library/Application Support/heroic'
    yield Path(os.getenv('XDG_CONFIG_HOME',str(home/'.config')))/'heroic'
    yield home/'.var/app/com.heroicgameslauncher.hgl/config/heroic'

def json_file(path):
    try:
        with path.open('rb') as f:raw=f.read(LIMIT+1)
        if len(raw)>LIMIT:raise ValueError()
        return json.loads(raw.decode('utf-8-sig'))
    except (OSError,ValueError,UnicodeError):return None

def read(root):
    result={}
    def add(platform,ident,title):
        if isinstance(ident,(str,int)) and not isinstance(ident,bool) and isinstance(title,str):
            ident,title=str(ident).strip(),title.strip()
            if ident and title and len(ident)<=256 and len(title)<=300:
                result[(platform,ident)]=dict(platform=platform,title=title,appId=ident)
    for platform,filename in [('Epic','legendary_library.json'),('GOG','gog_library.json')]:
        raw=json_file(root/'store_cache'/filename)
        games=raw.get('games') if isinstance(raw,dict) else raw
        if not isinstance(games,list):continue
        for row in games[:20000]:
            if not isinstance(row,dict) or row.get('is_dlc') is True:continue
            ident=(row.get('catalog_item_id') or row.get('catalogItemId') or row.get('app_name')) if platform=='Epic' else row.get('app_name')
            add(platform,ident,row.get('title'))
    raw=json_file(root/'nile_config/nile/library.json')
    if isinstance(raw,list):
        for row in raw[:20000]:
            if isinstance(row,dict) and isinstance(row.get('product'),dict):
                add('Amazon Games',row.get('id'),row['product'].get('title'))
    return list(result.values())

def catalog(locations=None):
    # A single profile only: never silently combine two account caches.
    for root in locations if locations is not None else roots():
        games=read(root)
        if games:return games
    return []

def installed(locations=None):
    """Read recognized local install manifests only; never send paths to a server.
    Account cache and install manifest must match within the same Heroic profile.
    """
    for root in locations if locations is not None else roots():
        root=Path(root)
        # Use the same first usable profile rule as catalog().
        if not read(root):continue
        library={}
        for platform,filename,manifest,key,pathkey in (
            ('Epic','legendary_library.json','legendaryConfig/legendary/installed.json','app_name','install_path'),
            ('GOG','gog_library.json','gog_store/installed.json','appName','install_path'),
            ('Amazon Games',None,'nile_config/nile/installed.json','id','path')):
            if filename:
                raw=json_file(root/'store_cache'/filename)
                rows=raw.get('games') if isinstance(raw,dict) else raw
            else:
                rows=json_file(root/'nile_config/nile/library.json')
            if not isinstance(rows,list) or len(rows)>20000:continue
            library.clear()
            for row in rows:
                if not isinstance(row,dict) or row.get('is_dlc') is True:continue
                ident=row.get('id') if platform=='Amazon Games' else row.get('app_name')
                title=(row['product'].get('title') if isinstance(row.get('product'),dict) else None) if platform=='Amazon Games' else row.get('title')
                app=(row.get('catalog_item_id') or row.get('catalogItemId') or ident) if platform=='Epic' else ident
                if isinstance(ident,(str,int)) and not isinstance(ident,bool) and isinstance(app,(str,int)) and not isinstance(app,bool) and str(app).strip() and len(str(app))<=256 and isinstance(title,str) and title.strip() and len(title)<=300:
                    library[str(ident)]=(str(app),title.strip())
            doc=json_file(root/manifest)
            if platform=='Epic' and isinstance(doc,dict):entries=list(doc.values())
            elif platform=='GOG' and isinstance(doc,dict):entries=doc.get('installed')
            else:entries=doc
            if not isinstance(entries,list) or len(entries)>20000:continue
            for row in entries:
                if not isinstance(row,dict) or row.get('is_dlc') is True:continue
                data=library.get(str(row.get(key)))
                rawpath=row.get(pathkey)
                if not data or not isinstance(rawpath,str) or not rawpath:continue
                try:
                    folder=Path(rawpath)
                    if not folder.is_absolute():continue
                    folder=folder.resolve()
                    # Reject locations encompassing the entire home, system, or launcher profile.
                    home=Path.home().resolve()
                    config=root.resolve()
                    if len(folder.parts)<3 or folder==home or folder in home.parents or folder==config or folder in config.parents or config in folder.parents or not folder.is_dir():continue
                    exe=''
                    value=row.get('executable')
                    if isinstance(value,str) and value.strip():
                        path=(folder/value).resolve()
                        if folder not in path.parents or not path.is_file():continue
                        exe=str(path)
                    yield dict(title=data[1],platform=platform,appId=data[0],folder=str(folder),exe=exe,source='heroic')
                except (OSError,ValueError,RuntimeError):continue
        return
