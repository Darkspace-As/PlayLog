"""Bounded, read-only Steam store gateway for the authenticated Web client."""
import html
import json
import re
import threading
import time
from collections import OrderedDict
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, build_opener, HTTPRedirectHandler

REGIONS = {'cn':'中国大陆','hk':'中国香港','tw':'中国台湾','jp':'日本','us':'美国'}
STORE = 'https://store.steampowered.com'
API = 'https://api.steampowered.com'
MAX_BODY = 4 * 1024 * 1024
cache = OrderedDict()
lock = threading.Lock()
semaphore = threading.BoundedSemaphore(3)
blocked_until = {}
inflight = {}

class Throttled(Exception): pass
class Unavailable(Exception): pass
class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs): return None
opener = build_opener(NoRedirect())

def appid(value):
    if not isinstance(value,(int,str)) or isinstance(value,bool) or not re.fullmatch('[1-9][0-9]{0,9}',str(value)) or int(value)>4294967295:
        raise ValueError('app id')
    return int(value)

def region(value):
    if value not in REGIONS: raise ValueError('region')
    return value

def fetch(endpoint,query,ttl=300):
    addresses={
        'featured':STORE+'/api/featuredcategories',
        'search':STORE+'/api/storesearch/',
        'detail':STORE+'/api/appdetails',
        'deck':STORE+'/saleaction/ajaxgetdeckappcompatibilityreport',
        'players':API+'/ISteamUserStats/GetNumberOfCurrentPlayers/v1/',
        'reviews':API+'/IUserReviewsService/GetAppReviews/v1/',
        'news':API+'/ISteamNews/GetNewsForApp/v2/'
    }
    url=addresses[endpoint]+'?'+urlencode(query)
    with lock:
        stamp=time.monotonic()
        if url in cache and cache[url][0]>stamp:
            cache.move_to_end(url)
            return cache[url][1]
        if stamp<blocked_until.get(endpoint,0): raise Throttled()
        flight=inflight.get(url)
        if flight is None:
            flight={'done':threading.Event(),'error':Unavailable}
            inflight[url]=flight
            leader=True
        else:leader=False
    if not leader:
        # Multiple clients requesting the same URL share one upstream operation.
        if not flight['done'].wait(17):raise Throttled()
        if 'result' in flight:return flight['result']
        raise flight['error']()
    try:
        if not semaphore.acquire(timeout=1):raise Throttled()
        try:
            # Another request may have triggered rate limiting while we waited.
            with lock:
                if time.monotonic()<blocked_until.get(endpoint,0):raise Throttled()
            with opener.open(Request(url,headers={'User-Agent':'PlayLog/0.4','Accept':'application/json'}),timeout=15) as response:
                raw=response.read(MAX_BODY+1)
            if len(raw)>MAX_BODY: raise Unavailable()
            result=json.loads(raw)
            if not isinstance(result,dict): raise Unavailable()
            result["_playlog_received"]=int(time.time())
        except HTTPError as e:
            if e.code==429:
                retry=e.headers.get('Retry-After','') if e.headers else ''
                delay=max(60,int(retry)) if len(retry)<=10 and retry.isascii() and retry.isdigit() else 60
                with lock:
                    blocked_until[endpoint]=max(blocked_until.get(endpoint,0),time.monotonic()+delay)
                raise Throttled() from None
            raise Unavailable() from None
        except (OSError,ValueError):
            raise Unavailable() from None
        finally:
            semaphore.release()
        with lock:
            cache[url]=(time.monotonic()+ttl,result)
            cache.move_to_end(url)
            while len(cache)>64: cache.popitem(last=False)
            flight['result']=result
        return result
    except (Unavailable,Throttled) as exc:
        flight['error']=type(exc)
        raise
    finally:
        with lock:
            inflight.pop(url,None)
            flight['done'].set()

def clean(value,limit=8000):
    if not isinstance(value,str): return ''
    value=re.sub(r'(?i)<br\s*/?>|</(?:p|li|div)>','\n',value)
    return html.unescape(re.sub(r'<[^>]+>','',value)).strip()[:limit]

def strings(rows,key):
    if not isinstance(rows,list): return []
    return [clean(row.get(key),300) for row in rows[:100] if isinstance(row,dict) and isinstance(row.get(key),str)]

def https(value):
    return value[:2000] if isinstance(value,str) and value.startswith('https://') and len(value)<=2000 else ''

def item(raw, *, include_dlc=False):
    if not isinstance(raw,dict): return None
    try: ident=appid(raw.get('steam_appid',raw.get('id')))
    except ValueError: return None
    name=clean(raw.get('name'),300)
    kinds=('game','app',0,'dlc') if include_dlc else ('game','app',0)
    if not name or ('type' in raw and (type(raw['type']) not in (str,int) or raw['type'] not in kinds)): return None
    product_type=raw['type'] if isinstance(raw.get('type'),str) else None
    parent=None
    if product_type=='dlc' and isinstance(raw.get('fullgame'),dict):
        try: parent=appid(raw['fullgame'].get('appid'))
        except ValueError: pass
        if parent==ident:parent=None
    price=raw.get('price_overview') or raw.get('price') or raw
    if not isinstance(price,dict): price={}
    amount=price.get('final',price.get('final_price'))
    currency=price.get('currency')
    if not (type(amount) is int and 0<=amount<=1000000000 and isinstance(currency,str) and re.fullmatch('[A-Z]{3}',currency)):
        amount=currency=None
    initial=price.get('initial',price.get('original_price'))
    if type(initial) is not int or amount is None or initial<amount or initial>1000000000: initial=None
    discount=round(100-100*amount/initial) if initial and amount is not None and initial>amount else 0
    free=raw.get('is_free') is True
    formatted=clean(price.get('final_formatted'),40)
    label='免费' if free else (formatted or f'{currency} {amount/100:.2f}') if amount is not None else None
    if free: amount=currency=initial=None
    def names(key):
        data=raw.get(key)
        return '、'.join(clean(v,200) for v in data[:30] if isinstance(v,str)) if isinstance(data,list) else ''
    release=raw.get('release_date')
    release=clean(release.get('date'),100) if isinstance(release,dict) else ''
    features=strings(raw.get('categories'),'description')
    categories=raw.get('categories')
    ids={v['id'] for v in categories if isinstance(v,dict) and type(v.get('id')) is int} if isinstance(categories,list) else set()
    # Store capability IDs, not translated text heuristics. Absence is not
    # proof that a game does not support a mode or can be played offline.
    capability=[label for group,label in [
        ({2},'单人'),({1,9,20,36,37,38,39,47,48,49},'多人'),
        ({36,38,20},'在线多人'),({9,38,39,48},'合作'),
        ({24,37,39},'本地分屏'),({44},'远程同乐'),({23},'Steam 云存档'),
        ({27},'跨平台多人'),({28},'完整控制器支持'),({18},'部分控制器支持'),({30},'创意工坊')] if ids & group]
    meta=raw.get('metacritic')
    score=meta.get('score') if isinstance(meta,dict) else None
    achievements=raw.get('achievements')
    total=achievements.get('total') if isinstance(achievements,dict) else None
    dlc=[v for v in raw.get('dlc',[])[:100] if type(v) is int and 0<v<=4294967295] if isinstance(raw.get('dlc'),list) else []
    release_info=raw.get('release_date')
    coming=release_info.get('coming_soon') if isinstance(release_info,dict) else None
    coming=coming if type(coming) is bool else None
    genres=strings(raw.get('genres'),'description')
    systems=[label for key,label in [('windows','Windows'),('mac','macOS'),('linux','Linux')] if isinstance(raw.get('platforms'),dict) and raw['platforms'].get(key) is True]
    requirements=[]
    for key,title in [('pc_requirements','Windows'),('mac_requirements','macOS'),('linux_requirements','Linux')]:
        data=raw.get(key)
        if isinstance(data,dict):
            for field,kind in [('minimum','最低配置'),('recommended','推荐配置')]:
                if data.get(field): requirements.append([title+' · '+kind,clean(data[field],4000)])
    shots=raw.get('screenshots')
    shots=[https(row.get('path_full')) for row in shots[:10] if isinstance(row,dict)] if isinstance(shots,list) else []
    return dict(id=ident,name=name,product_type=product_type,parent_app_id=parent,image=https(raw.get('header_image')) or https(raw.get('large_capsule_image')) or f'https://cdn.cloudflare.steamstatic.com/steam/apps/{ident}/header.jpg',
                amount=amount,currency=currency,initial=initial,price=label,original=clean(price.get('initial_formatted'),40) if initial else None,discount=discount,free=free,
                description=clean(raw.get('short_description')),release=release,developers=names('developers'),publishers=names('publishers'),
                genres=genres,features=features,capabilities=capability,coming_soon=coming,
                full_description=clean(raw.get('about_the_game') or raw.get('detailed_description'),18000),
                metacritic=score if type(score) is int and 0<=score<=100 else None,
                achievement_total=total if type(total) is int and total>=0 else None,dlc=dlc,
                systems=systems,languages=clean(raw.get('supported_languages'),3000),requirements=requirements,shots=[s for s in shots if s])

def browse(shop,query=''):
    params=dict(cc=region(shop),l='schinese')
    if not isinstance(query,str) or len(query)>120: raise ValueError('search')
    if query:
        result=fetch('search',dict(params,term=query),90)
        if not isinstance(result.get('items'),list): raise Unavailable()
        return {'搜索':[x for raw in result['items'][:60] if (x:=item(raw))]}
    result=fetch('featured',params,600)
    groups={}
    for key,label in [('top_sellers','热销'),('specials','特惠'),('new_releases','新品'),('coming_soon','即将推出')]:
        value=result.get(key)
        if isinstance(value,dict) and isinstance(value.get('items'),list):
            groups[label]=[x for raw in value['items'][:60] if (x:=item(raw))]
    if not any(groups.values()): raise Unavailable()
    return groups

def details(ident,shop):
    ident=appid(ident)
    response=fetch('detail',dict(appids=ident,cc=region(shop),l='schinese'),300)
    raw=response.get(str(ident))
    if not isinstance(raw,dict) or raw.get('success') is not True: raise Unavailable()
    result=item(raw.get('data'),include_dlc=True)
    if not result or result['id']!=ident: raise Unavailable()
    result['checked']=response.get('_playlog_received')
    return result

def deck(ident,shop):
    # Public storefront report, not a partner API. Fail closed on changes.
    ident=appid(ident)
    result=fetch('deck',dict(nAppID=ident,cc=region(shop),l='schinese'),3600)
    raw=result.get('results')
    if result.get('success')!=1 or not isinstance(raw,dict):raise Unavailable()
    try: actual=appid(raw.get('appid'))
    except ValueError:raise Unavailable() from None
    if actual!=ident:raise Unavailable()
    category=raw.get('resolved_category')
    if type(category) is not int or category not in (0,1,2,3):raise Unavailable()
    return {'id':ident,'category':category,'checked':result.get('_playlog_received')}

def players(ident):
    result=fetch('players',dict(appid=appid(ident)),90)
    raw=result.get('response',{})
    if not isinstance(raw,dict) or raw.get('result')!=1 or type(raw.get('player_count')) is not int or raw['player_count']<0: raise Unavailable()
    return {'players':raw['player_count'],'checked':result.get('_playlog_received')}

def reviews(ident,language,order,cursor,kind,days=0):
    if language not in ('all','schinese') or order not in ('0','1') or kind not in ('0','1','2') or len(cursor)>1024 or days not in (0,30): raise ValueError('review filter')
    cursor=cursor or '*'
    query=dict(appid=appid(ident),languages=[language],display_language='schinese',filter=int(order),cursor=cursor,num_per_page=12,purchase_type=0,review_type=int(kind))
    if days:
        end=int(time.time())//3600*3600
        query.update(date_range_start=end-days*86400,date_range_end=end,num_per_page=1)
    response=fetch('reviews',dict(input_json=json.dumps(query,separators=(',',':'))),600)
    raw=response.get('response')
    if not isinstance(raw,dict): raise Unavailable()
    summary=raw.get('query_summary',{})
    if not isinstance(summary,dict): summary={}
    reviews_raw=raw.get('reviews')
    # A protobuf response can omit an empty repeated field. Accept only an
    # explicitly empty result, never an arbitrary malformed success response.
    if 'reviews' not in raw and (type(raw.get('total_matching')) is int and raw['total_matching']==0 or
                                  type(summary.get('num_reviews')) is int and summary['num_reviews']==0):
        reviews_raw=[]
    if not isinstance(reviews_raw,list):raise Unavailable()
    count,positive=summary.get('total_reviews'),summary.get('total_positive')
    valid=kind=='0' and cursor in ('','*') and type(count) is int and count>=0 and type(positive) is int and 0<=positive<=count and (not days or raw.get('total_matching')==count)
    rows=[]
    seen=set()
    for row in reviews_raw[:12]:
        if not isinstance(row,dict) or not isinstance(row.get('review'),str) or 'recommendationid' not in row or type(row.get('voted_up')) is not bool: continue
        ident=row['recommendationid']
        if type(ident) not in (int,str) or not re.fullmatch('[1-9][0-9]{0,19}',str(ident)) or str(ident) in seen:continue
        seen.add(str(ident))
        author=row.get('author') or {}
        def number(x): return x if type(x) is int and x>=0 else None
        rows.append(dict(id=str(row['recommendationid'])[:60],text=row['review'][:12000],positive=row.get('voted_up') is True,
                         created=number(row.get('timestamp_created')),helpful=number(row.get('votes_up')),minutes=number(author.get('playtime_at_review')) if isinstance(author,dict) else None))
    next_cursor=raw.get('cursor')
    return dict(entries=rows,cursor=next_cursor if rows and isinstance(next_cursor,str) and 0<len(next_cursor)<=1024 and next_cursor!=cursor else None,
                checked=response.get('_playlog_received'),count=count if valid else None,positive=positive if valid else None,label=clean(summary.get('review_score_desc'),120) if valid else None)

def news(ident):
    ident=appid(ident)
    root=fetch('news',dict(appid=ident,count=12,maxlength=400),600)
    source=root.get('appnews')
    if not isinstance(source,dict) or not isinstance(source.get('newsitems'),list):raise Unavailable()
    result=[]
    for raw in source['newsitems'][:12]:
        if not isinstance(raw,dict):continue
        title=clean(raw.get('title'),300)
        stamp=raw.get('date')
        if not title or type(stamp) is not int or stamp<=0:continue
        gid=str(raw.get('gid',''))
        address=https(raw.get('url')) or f'https://store.steampowered.com/news/app/{ident}'
        excerpt=clean(re.sub(r"\[(?:/?[a-zA-Z][^\]]{0,100})\]",'',raw.get('contents',''))[:2500],400) if isinstance(raw.get('contents'),str) else ''
        result.append(dict(id=gid[:80],title=title,date=stamp,source=clean(raw.get('feedlabel'),100),url=address,excerpt=excerpt))
    return dict(entries=result,checked=root.get('_playlog_received'))
