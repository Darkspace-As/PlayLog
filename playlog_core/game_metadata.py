"""Exact external game identity lookup; no title guessing or private platform requests."""
import json,os,re,time,threading
from urllib.request import Request
from urllib.error import HTTPError
from urllib.parse import urlencode
from tracker_store import safe_open
from datetime import datetime,timezone
from playlog_core import store_catalog

class Missing(Exception):pass
SOURCE={'gog':'GOG','epic':'Epic Games Store','amazon games':'Amazon ADG'}
# Resolve canonical source names via the source table, not deprecated numeric categories.
SOURCE_ALIASES={'gog':{'gog'},'epic':{'epic games store','epic game store'},'amazon games':{'amazon adg','amazon games'}}
LOCK=threading.RLock()
TOKEN=None
CACHE={}
NEGATIVE={}
LAST_REQUEST=0.0
BLOCKED_UNTIL=0.0
def fetch_json(req,limit=2*1024*1024):
    with safe_open(req,timeout=12) as res:
        raw=res.read(limit+1)
    if len(raw)>limit:raise ValueError()
    return json.loads(raw)
def token():
    global TOKEN
    cid=os.getenv('IGDB_CLIENT_ID','');secret=os.getenv('IGDB_CLIENT_SECRET','')
    if not cid or not secret:raise Missing('资料源未启用')
    now=time.monotonic()
    if TOKEN and TOKEN[0]==cid and TOKEN[1]>now:return cid,TOKEN[2]
    body=urlencode(dict(client_id=cid,client_secret=secret,grant_type='client_credentials')).encode()
    data=fetch_json(Request('https://id.twitch.tv/oauth2/token',data=body),65536)
    access=data['access_token'];expires=data['expires_in']
    if not isinstance(access,str) or not 1<=len(access)<=4096 or type(expires) is not int or expires<=0:raise ValueError()
    TOKEN=(cid,now+max(0,min(expires,86400)-60),access)
    return cid,access
def api(endpoint,query):
    global LAST_REQUEST,BLOCKED_UNTIL,TOKEN
    if endpoint not in ('external_game_sources','external_games','games'):raise ValueError()
    # Conservative client-side spacing; never fan out a mapping lookup in parallel.
    with LOCK:
        now=time.monotonic()
        if now<BLOCKED_UNTIL:raise store_catalog.Throttled()
        wait=0.35-(now-LAST_REQUEST)
        if wait>0:time.sleep(wait)
        cid,access=token()
        LAST_REQUEST=time.monotonic()
        try:
            response=fetch_json(Request('https://api.igdb.com/v4/'+endpoint,data=query.encode(),
                              headers={'Client-ID':cid,'Authorization':'Bearer '+access,'Content-Type':'text/plain'}))
        except HTTPError as exc:
            if exc.code==401:TOKEN=None
            if exc.code==429:
                try:delay=int(exc.headers.get('Retry-After','60'))
                except (ValueError,AttributeError):delay=60
                BLOCKED_UNTIL=time.monotonic()+max(30,min(600,delay))
                raise store_catalog.Throttled() from None
            raise
        if not isinstance(response,list):raise ValueError()
        return response

def text(value,n=250):
    return value.strip()[:n] if isinstance(value,str) else ''
def names(value):
    return [text(v.get('name')) for v in value[:30] if isinstance(v,dict) and text(v.get('name'))] if isinstance(value,list) else []
def art(value,shape):
    # IGDB image IDs are not arbitrary URLs.
    if isinstance(value,dict) and isinstance(value.get('image_id'),str) and re.fullmatch('[A-Za-z0-9_]{1,64}',value['image_id']):
        return 'https://images.igdb.com/igdb/image/upload/t_'+shape+'/'+value['image_id']+'.jpg'
    return ''
def igdb(platform,appid):
    # Safe APICalypse literals. No punctuation capable of injecting query clauses.
    if platform not in SOURCE or not re.fullmatch('[A-Za-z0-9_.:-]{1,200}',appid):raise Missing()
    sources=api('external_game_sources','fields id,name; limit 500;')
    ids=[x['id'] for x in sources if isinstance(x,dict) and type(x.get('id')) is int and x['id']>0 and text(x.get('name')).lower() in SOURCE_ALIASES[platform]]
    if len(ids)!=1:raise Missing()
    source=ids[0]
    links=api('external_games',f'fields uid,game,external_game_source; where external_game_source = {source} & uid = "{appid}"; limit 25;')
    if len(links)>=25:raise Missing()
    games={x['game'] for x in links if isinstance(x,dict) and x.get('uid')==appid and x.get('external_game_source')==source and type(x.get('game')) is int and x['game']>0}
    if len(games)!=1:raise Missing()
    game=next(iter(games))
    result=api('games',f'fields id,name,summary,first_release_date,genres.name,game_modes.name,platforms.name,cover.image_id,screenshots.image_id,involved_companies.developer,involved_companies.publisher,involved_companies.company.name; where id = {game}; limit 2;')
    if len(result)!=1 or result[0].get('id')!=game or not text(result[0].get('name')):raise Missing()
    raw=result[0];release=raw.get('first_release_date')
    date=datetime.fromtimestamp(release,timezone.utc).date().isoformat() if type(release) is int and 0<release<4102444800 else ''
    companies=raw.get('involved_companies')
    companies=companies[:40] if isinstance(companies,list) else []
    company=lambda flag:[text(x['company'].get('name')) for x in companies if isinstance(x,dict) and x.get(flag) is True and isinstance(x.get('company'),dict) and text(x['company'].get('name'))]
    shots=raw.get('screenshots')
    return dict(source='IGDB',name=text(raw.get('name')),description=text(raw.get('summary'),8000),release=date,
                genres=names(raw.get('genres')),modes=names(raw.get('game_modes')),systems=names(raw.get('platforms')),
                developers=company('developer'),publishers=company('publisher'),languages='',cover=art(raw.get('cover'),'cover_big'),
                shots=[a for row in shots[:8] if (a:=art(row,'screenshot_big'))] if isinstance(shots,list) else [],checked=int(time.time()))
def metadata(platform,appid):
    platform=platform.strip().lower()
    if platform=='steam':
        game=store_catalog.details(appid,'cn')
        return dict(source='Steam',name=game['name'],description=game['description'],release=game['release'],
                    genres=game['genres'],modes=game['capabilities'],systems=game['systems'],
                    developers=[s for s in game['developers'].split('、') if s],publishers=[s for s in game['publishers'].split('、') if s],
                    languages=game['languages'],cover=game['image'],shots=game['shots'],checked=game.get('checked') or int(time.time()),stale=False)
    key=(platform,appid)
    with LOCK:
        old=CACHE.get(key)
        if old and old['checked']+86400>time.time():return dict(old,stale=False)
        if NEGATIVE.get(key,0)>time.monotonic():
            if old:return dict(old,stale=True)
            raise Missing()
        try:
            result=igdb(platform,appid)
            if len(CACHE)>=1000:CACHE.pop(next(iter(CACHE)))
            CACHE[key]=result
            NEGATIVE.pop(key,None)
            return dict(result,stale=False)
        except Missing:
            if os.getenv('IGDB_CLIENT_ID') and os.getenv('IGDB_CLIENT_SECRET'):
                if len(NEGATIVE)>=1000:NEGATIVE.pop(next(iter(NEGATIVE)))
                NEGATIVE[key]=time.monotonic()+600
            if old:return dict(old,stale=True)
            raise
        except store_catalog.Throttled:
            if old:return dict(old,stale=True)
            raise
        except (OSError,ValueError,TypeError,KeyError,AttributeError):
            if old:return dict(old,stale=True)
            raise store_catalog.Unavailable()
