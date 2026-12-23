"""One-way import. Never upload platform credentials or installation paths."""
import csv, hashlib, json, re, time
from urllib.parse import urlencode,urlsplit
from urllib.request import Request,urlopen

def steam_cover(app):
    return f'https://cdn.cloudflare.steamstatic.com/steam/apps/{app}/library_600x900.jpg' if re.fullmatch('[0-9]+',str(app)) else ''

def steam_games(user,key):
    if not re.fullmatch('[0-9]{17}',user) or not key:
        raise ValueError('需要 17 位 SteamID 和 Web API Key')
    # Public Web API host; never substitute a publisher credential or leak a key.
    args=urlencode(dict(key=key,input_json=json.dumps(dict(steamid=int(user),include_appinfo=True,include_played_free_games=True),separators=(',',':'))))
    with urlopen('https://api.steampowered.com/IPlayerService/GetOwnedGames/v1/?'+args,timeout=20) as response:
        body=response.read(16*1024*1024+1)
    if len(body)>16*1024*1024:raise ValueError('Steam 游戏库响应过大')
    envelope=json.loads(body)
    root=envelope.get('response') if isinstance(envelope,dict) else None
    games=root.get('games') if isinstance(root,dict) else None
    # Missing and empty responses are ambiguous (privacy vs actually empty).
    if not isinstance(games,list) or not 0<len(games)<=20000:
        raise ValueError('没有返回游戏，请核对权限和隐私设置。原有记录未改动。')
    count=root.get('game_count')
    if count is not None and (type(count) is not int or count!=len(games)):
        raise ValueError('Steam 返回的游戏数量与列表不一致')
    def number(value,maximum,minimum=0):
        return value if type(value) is int and minimum<=value<=maximum else None
    result=[]
    seen=set()
    for g in games:
        if not isinstance(g,dict) or number(g.get('appid'),4294967295,1) is None:raise ValueError('Steam 游戏库格式异常')
        app=str(g['appid'])
        if app in seen:raise ValueError('Steam 游戏库包含重复 AppID')
        seen.add(app)
        name=g.get('name')
        result.append(dict(title=name.strip()[:300] if isinstance(name,str) and name.strip() else app,
                           platform='Steam',appId=app,minutes=number(g.get('playtime_forever'),100000000),
                           steamRecentMinutes=number(g.get('playtime_2weeks'),14*24*60),
                           steamLastPlayed=number(g.get('rtime_last_played'),min(4102444800,int(time.time())+300),1)))
    return result

def steam_recent(user,key):
    """Return only explicitly reported recent playtime; absence is not zero."""
    if not re.fullmatch('[0-9]{17}',user) or not key:raise ValueError()
    args=urlencode(dict(key=key,input_json=json.dumps(dict(steamid=int(user),count=0),separators=(',',':'))))
    with urlopen('https://api.steampowered.com/IPlayerService/GetRecentlyPlayedGames/v1/?'+args,timeout=8) as response:
        body=response.read(4*1024*1024+1)
    if len(body)>4*1024*1024:raise ValueError()
    envelope=json.loads(body)
    root=envelope.get('response') if isinstance(envelope,dict) else None
    if not isinstance(root,dict):raise ValueError()
    games=root.get('games')
    count=root.get('total_count')
    if count==0 and type(count) is int and games in (None,[]):return {}
    if not isinstance(games,list) or len(games)>20000:raise ValueError()
    if count is not None and (type(count) is not int or count!=len(games)):raise ValueError()
    result={}
    seen=set()
    for game in games:
        if not isinstance(game,dict):raise ValueError()
        app=game.get('appid')
        if type(app) is not int or not 1<=app<=4294967295 or app in seen:raise ValueError()
        seen.add(app)
        minutes=game.get('playtime_2weeks')
        if type(minutes) is int and 0<=minutes<=20160:result[str(app)]=minutes
    return result

def steam_profile(user,key):
    """Optional public profile from Steam; never a prerequisite for library sync."""
    if not re.fullmatch('[0-9]{17}',user) or not key: raise ValueError()
    args=urlencode(dict(key=key,steamids=user))
    with urlopen('https://api.steampowered.com/ISteamUser/GetPlayerSummaries/v2/?'+args,timeout=8) as response:
        body=response.read(65537)
    if len(body)>65536:raise ValueError()
    root=json.loads(body)
    players=root.get('response',{}).get('players',[])
    if not isinstance(players,list) or len(players)!=1 or players[0].get('steamid')!=user:raise ValueError()
    player=players[0]
    name=player.get('personaname')
    avatar=player.get('avatarfull')
    if not isinstance(name,str) or not name.strip(): raise ValueError()
    # Permit only Steam's public image hosts, not arbitrary profile URLs.
    if not isinstance(avatar,str) or len(avatar)>1024:avatar=''
    parts=urlsplit(avatar)
    if (parts.scheme!='https' or parts.netloc not in ('avatars.akamai.steamstatic.com','avatars.cloudflare.steamstatic.com','avatars.steamstatic.com','cdn.akamai.steamstatic.com','cdn.cloudflare.steamstatic.com') or parts.query or parts.fragment):
        avatar=''
    return dict(name=name.strip()[:128],avatar=avatar)

# Anonymous GOG profile API. Request destination is constructed, not supplied
# by the player; redirects and cookies are deliberately unavailable.
class GOGUnavailable(ValueError): pass

def gog_username(value):
    if not isinstance(value,str):raise ValueError('请输入 GOG 用户名')
    value=value.strip()
    if not value or len(value)>1024 or '\\' in value:raise ValueError('用户名无效')
    if '/' in value:
        from urllib.parse import unquote
        u=urlsplit(value)
        if u.scheme!='https' or u.netloc not in ('gog.com','www.gog.com','gog.com:443','www.gog.com:443') or u.query or u.fragment:
            raise ValueError('GOG 主页链接无效')
        parts=u.path.strip('/').split('/')
        if len(parts) not in (2,3) or parts[0]!='u' or (len(parts)==3 and parts[2]!='games'):
            raise ValueError('GOG 主页链接无效')
        value=unquote(parts[1])
    if value in ('.','..') or not 1<=len(value)<=100 or not all(c.isalnum() or c in '_.-' for c in value):
        raise ValueError('用户名无效')
    return value

def public_gog_games(owner,fetch=None):
    from urllib.parse import quote,urlunsplit
    from urllib.request import build_opener,HTTPRedirectHandler
    if gog_username(owner)!=owner:raise ValueError('用户名无效')
    limit=4*1024*1024
    deadline=time.monotonic()+90
    class NoRedirect(HTTPRedirectHandler):
        def redirect_request(self,*args,**kwargs):return None
    if fetch is None:
        opener=build_opener(NoRedirect())
        def fetch(url):
            try:
                with opener.open(Request(url,headers={'Accept':'application/hal+json, application/json'}),timeout=12) as response:
                    if response.geturl()!=url or response.status!=200:raise GOGUnavailable('GOG 公开页不可用')
                    body=response.read(limit+1)
                if len(body)>limit:raise GOGUnavailable('GOG 响应过大')
                return json.loads(body)
            except (OSError,ValueError) as e:raise GOGUnavailable('GOG 公开页不可用') from e
    def integer(value,maximum):
        return value if type(value) is int and 0<=value<=maximum else None
    def identifier(value):
        if type(value) is int:value=str(value)
        return value if isinstance(value,str) and re.fullmatch(r'[1-9][0-9]{0,19}',value) else None
    def image(value):
        if not isinstance(value,str) or len(value)>2000:return ''
        try:
            u=urlsplit('https:'+value if value.startswith('//') else value)
            if u.scheme=='https' and u.hostname and u.hostname.endswith('.gog-statics.com') and u.netloc==u.hostname:
                return urlunsplit((u.scheme,u.netloc,u.path,'',''))
        except ValueError:pass
        return ''
    rows=[];ids=set();player=None;pages=None;total=None
    for page in range(1,201):
        if time.monotonic()>=deadline:raise GOGUnavailable('读取超时')
        url='https://www.gog.com/u/'+quote(owner,safe='')+'/games/stats?'+urlencode(dict(sort='total_playtime',order='desc',page=page))
        body=fetch(url)
        if not isinstance(body,dict):raise GOGUnavailable('公开列表格式异常')
        current=integer(body.get('page'),200);count=integer(body.get('pages'),200);expected=integer(body.get('total'),10000)
        embedded=body.get('_embedded')
        items=embedded.get('items') if isinstance(embedded,dict) else None
        if current!=page or count is None or expected is None or not isinstance(items,list):
            raise GOGUnavailable('公开列表格式异常')
        if page==1:pages,total=count,expected
        if pages!=count or total!=expected or not pages or not total or page>pages or not items:
            raise GOGUnavailable('空库、隐私或分页发生变化')
        for item in items:
            game=item.get('game') if isinstance(item,dict) else None
            if not isinstance(game,dict):raise GOGUnavailable('游戏资料异常')
            app=identifier(game.get('id'));title=game.get('title')
            if not app or app in ids or not isinstance(title,str) or not title.strip() or len(title.strip())>300:
                raise GOGUnavailable('游戏标识或分页重复')
            ids.add(app)
            row=dict(platform='GOG',title=title.strip(),appId=app,cover=image(game.get('image')))
            stats=item.get('stats')
            if stats is not None and not isinstance(stats,dict):raise GOGUnavailable('统计格式异常')
            if stats:
                if len(stats)!=1:raise GOGUnavailable('玩家统计不明确')
                uid,values=next(iter(stats.items()))
                if not identifier(uid) or not isinstance(values,dict) or (player is not None and player!=uid):
                    raise GOGUnavailable('玩家统计不一致')
                player=uid
                minutes=integer(values.get('playtime'),100000000)
                if minutes is not None:row['minutes']=minutes
            # Never guess ownership from title; only an explicit product type
            # can exclude a non-game from the automatically imported library.
            kind=str(game.get('productType','')).lower()
            if kind not in ('dlc','addon','expansion','extra','soundtrack','other'):rows.append(row)
            if len(ids)>total:raise GOGUnavailable('分页数量不一致')
        if page==pages:break
    if len(ids)!=total or not rows:raise GOGUnavailable('未完整读取公开游戏')
    return rows,player

def records(games,alias):
    results={}
    for g in games:
        name=g['title'].strip()
        platform=g['platform'].strip()
        account=(g.get('account') or alias).strip()
        app=str(g.get('appId') or '').strip()
        identity=json.dumps([platform,account,app or name],ensure_ascii=False)
        uid='lib-'+hashlib.sha256(identity.encode()).hexdigest()
        cover=g.get('cover') or (steam_cover(app) if platform=='Steam' else '')
        if not name or not platform or (cover and not cover.startswith('https://')):
            raise ValueError('请检查名称、平台和封面链接')
        item=dict(id=uid,kind='library',title=name,platform=platform,device='导入',account=account,
                  appId=app,cover=cover,start=0,end=0,rev=0)
        if g.get('minutes') not in (None,''):
            item['minutes']=int(g['minutes'])
            if not 0<=item['minutes']<=100000000: raise ValueError('累计分钟数超出范围')
        if platform=='Steam':
            for field,lower,upper in [('steamRecentMinutes',0,14*24*60),('steamLastPlayed',1,4102444800)]:
                if field in g:
                    value=g[field]
                    if value is not None and (type(value) is not int or not lower<=value<=upper):raise ValueError('Steam 活动字段无效')
                    item[field]=value
        if uid in results and results[uid]!=item: raise ValueError('同一游戏有多个值，请先合并')
        results[uid]=item
    return list(results.values())

def upload(items,base,key):
    from tracker_store import archive_identity,binding,safe_open,ArchiveChanged,saved_history
    from archive_history import headers as proof_headers
    base=base.rstrip('/')
    u=urlsplit(base)
    if not u.hostname or (u.scheme!='https' and not (u.scheme=='http' and u.hostname in ('localhost','127.0.0.1'))):
        raise ValueError('请使用 HTTPS 或本机地址')
    archive=archive_identity(base,key)
    if binding(base) not in (None,archive):raise ArchiveChanged('档案已变化，请先确认新连接')
    headers={'Authorization':'Bearer '+key,'Content-Type':'application/json','X-PlayLog-Archive':archive}
    proof=saved_history(base,archive)
    if proof:headers.update(proof_headers(proof))
    count=0
    for i in range(0,len(items),100):
        req=Request(base+'/library',json.dumps(items[i:i+100],ensure_ascii=False).encode(),headers)
        with safe_open(req,timeout=30) as response: count+=json.load(response)['changed']
    return count

def upload_snapshot(games,alias,source,base,key,archive=None):
    """Send one complete confirmed catalog; no partial batch success."""
    from tracker_store import archive_identity,binding,safe_open,ArchiveChanged,saved_history
    from archive_history import headers as proof_headers
    base=base.rstrip('/')
    u=urlsplit(base)
    if not u.hostname or (u.scheme!='https' and not (u.scheme=='http' and u.hostname in ('localhost','127.0.0.1'))):
        raise ValueError('请使用 HTTPS 或本机地址')
    clean=[{k:g[k] for k in ('platform','title','appId','cover') if k in g} for g in games]
    body=json.dumps(dict(source=source,account=alias,games=clean),ensure_ascii=False).encode()
    req=Request(base+'/library/snapshot',body,{'Authorization':'Bearer '+key,'Content-Type':'application/json'})
    archive=archive or archive_identity(base,key)
    if binding(base) not in (None,archive):raise ArchiveChanged('档案已变化，请先确认新连接')
    req.add_header('X-PlayLog-Archive',archive)
    proof=saved_history(base,archive)
    if proof:
        for name,value in proof_headers(proof).items():req.add_header(name,value)
    with safe_open(req,timeout=60) as response:return json.load(response)

def window():
    import tkinter as tk
    from tkinter import ttk,filedialog,messagebox
    import os,threading,queue
    root=tk.Tk()
    root.title('PlayLog · 导入游戏库')
    box=ttk.Frame(root,padding=20)
    box.pack(fill='both',expand=True)
    fields=[]
    for name,value,mask in [('服务器',os.getenv('PLAYLOG_URL','http://127.0.0.1:8787'),False),('同步密钥',os.getenv('PLAYLOG_KEY',''),True),('账号别名','主账号',False),('SteamID64','',False),('Steam Web API Key','',True)]:
        ttk.Label(box,text=name).pack(anchor='w')
        field=ttk.Entry(box,width=52,show='●' if mask else '')
        field.insert(0,value);field.pack(pady=4);fields.append(field)
    status=tk.StringVar(value='文件导入无需填写 Steam 凭据')
    results=queue.Queue()
    def run(job):
        def task():
            try: results.put((True,job()))
            except Exception as e: results.put((False,str(e) if type(e)==ValueError else type(e).__name__+'，请核对文件、网络和凭据后重试'))
        for b in buttons:b.config(state='disabled')
        status.set('处理中…')
        threading.Thread(target=task,daemon=True).start()
    def poll():
        if not results.empty():
            ok,value=results.get()
            for b in buttons:b.config(state='normal')
            if ok and isinstance(value,tuple):
                items,url,key=value
                if messagebox.askyesno('确认导入',f'将 {len(items)} 款游戏同步到 {url}，不上传程序路径。'):
                    run(lambda:upload(items,url,key))
                else: status.set('已取消')
            else: status.set(f'新增或更新 {value} 款游戏' if ok else value)
        root.after(150,poll)
    def choose(steam):
        url,key,alias,user,secret=[f.get().strip() for f in fields]
        path=None if steam else filedialog.askopenfilename()
        if not steam and not path:return
        def read():
            if steam: games=steam_games(user,secret)
            else:
                with open(path,encoding='utf-8-sig') as f:
                    games=list(csv.DictReader(f)) if path.lower().endswith('.csv') else json.load(f)
            return records(games,alias),url,key
        run(read)
    buttons=[ttk.Button(box,text='读取 Steam 游戏库',command=lambda:choose(True)),ttk.Button(box,text='选择 CSV 或 JSON',command=lambda:choose(False))]
    for b in buttons:b.pack(fill='x',pady=5)
    ttk.Label(box,textvariable=status,wraplength=360).pack()
    poll();root.mainloop()

if __name__=='__main__':window()
