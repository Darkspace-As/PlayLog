"""Read game metadata only from a user-authorized existing Heroic profile.

This adapter does not access authentication files, credentials, cookies,
installed paths or launcher APIs. It is deliberately limited to game caches.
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
