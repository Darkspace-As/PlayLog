"""Personal game profiles, separate from platform snapshots and play sessions."""
import json,re,secrets,time,unicodedata
from library_sync import records

STATES=('未设置','未玩','在玩','通关','搁置','放弃')
def init(c):
    c.execute('''CREATE TABLE IF NOT EXISTS player_profiles(
        platform TEXT, kind TEXT, value TEXT, revision TEXT NOT NULL, body TEXT NOT NULL,
        PRIMARY KEY(platform,kind,value))''')
    c.execute("CREATE TABLE IF NOT EXISTS player_shelves(singleton INTEGER PRIMARY KEY CHECK(singleton=1), revision INTEGER NOT NULL, body TEXT NOT NULL)")
    c.execute("INSERT OR IGNORE INTO player_shelves VALUES(1,0,'[]')")

def norm(x):
    if not isinstance(x,str):raise ValueError()
    return unicodedata.normalize('NFKC',x.strip()).lower()

def text(x,limit,empty=True):
    if not isinstance(x,str) or len(x)>limit or (not empty and not x.strip()) or '\x00' in x:raise ValueError()
    return x.strip()

def identity(x):
    if not isinstance(x,dict) or set(x)!= {'platform','kind','value'}:raise ValueError()
    platform=norm(text(x['platform'],120,False))
    kind=x['kind']
    if kind not in ('id','title'):raise ValueError()
    value=text(x['value'],256 if kind=='id' else 300,False)
    if kind=='title':value=norm(value)
    return dict(platform=platform,kind=kind,value=value)

def stamp(x):
    if x is not None and (type(x) is not int or not 0<x<=int(time.time())+300):raise ValueError()
    return x

def validate(x):
    required={'identity','revision','status','favorite','rating','collections','note','completedAt','challenges'}
    if not isinstance(x,dict) or not required<=set(x)<=required|{'pastCompletions'}:raise ValueError()
    ident=identity(x['identity'])
    rev=x['revision']
    if not isinstance(rev,str) or (rev and not re.fullmatch('[a-f0-9]{32}',rev)):raise ValueError()
    if x['status'] not in STATES or type(x['favorite']) is not bool:raise ValueError()
    rating=x['rating']
    if rating is not None and (type(rating) is not int or not 1<=rating<=10):raise ValueError()
    collections=x['collections']
    if not isinstance(collections,list) or len(collections)>12:raise ValueError()
    collections=list(dict.fromkeys(text(t,40,False) for t in collections))
    challenges=x['challenges']
    if not isinstance(challenges,list) or len(challenges)>30:raise ValueError()
    clean=[];seen=set()
    for item in challenges:
        if not isinstance(item,dict) or not {'id','title'}<=set(item)<={'id','title','doneAt'}:raise ValueError()
        key=text(item['id'],80,False)
        if not re.fullmatch('[a-zA-Z0-9-]{1,80}',key) or key in seen:raise ValueError()
        seen.add(key)
        clean.append(dict(id=key,title=text(item['title'],120,False),doneAt=stamp(item.get('doneAt'))))
    history=x.get('pastCompletions',[])
    if not isinstance(history,list) or len(history)>100 or any(t is None for t in history):raise ValueError()
    history=sorted(set(stamp(t) for t in history))
    result=dict(identity=ident,revision=rev,status=x['status'],favorite=x['favorite'],rating=rating,
                collections=collections,note=text(x['note'],2000),completedAt=stamp(x['completedAt']),challenges=clean)
    if history:result['pastCompletions']=history
    return result

def listing(c):
    return [json.loads(body) for body, in c.execute('SELECT body FROM player_profiles ORDER BY platform,kind,value')]

def put(c,value):
    value=validate(value)
    key=tuple(value['identity'][k] for k in ('platform','kind','value'))
    old=c.execute('SELECT revision,body FROM player_profiles WHERE platform=? AND kind=? AND value=?',key).fetchone()
    if value['revision']!=(old[0] if old else ''):
        return 409,json.loads(old[1]) if old else {}
    if not old and c.execute('SELECT count(*) FROM player_profiles').fetchone()[0]>=10000:raise ValueError()
    # Preserve prior rounds even with an older client that omits the new field.
    # Editing the current completion date is a correction, not another round.
    if old:
        before=json.loads(old[1])
        history=set(before.get('pastCompletions',[]))|set(value.get('pastCompletions',[]))
        if before['status']=='通关' and value['status']!='通关' and before['completedAt'] is not None:
            history.add(before['completedAt'])
        if len(history)>100:raise ValueError()
        if history:value['pastCompletions']=sorted(history)
    value['revision']=secrets.token_hex(16)
    c.execute('INSERT OR REPLACE INTO player_profiles VALUES(?,?,?,?,?)',(*key,value['revision'],json.dumps(value,ensure_ascii=False)))
    return 200,value

def achievements(c):
    """Only verified current-generation cached achievements; no hidden/unlinked data."""
    rows=[]
    for uid,appid,stamp,body in c.execute('''SELECT a.uid,a.appid,a.stamp,a.body FROM achievement_cache a
        JOIN linked_steam l ON l.uid=a.uid AND l.generation=a.generation ORDER BY a.stamp DESC LIMIT 500'''):
        lib=records([dict(title='Steam',platform='Steam',appId=appid)],uid)[0]['id']
        game=c.execute('SELECT body FROM events WHERE id=? ORDER BY seq DESC LIMIT 1',(lib,)).fetchone()
        if not game:continue
        item=json.loads(game[0])
        if item.get('deleted'):continue
        entries=json.loads(body)
        unlocked=[e for e in entries if e.get('unlocked') is True]
        dated=[dict(id=e['id'],name=e['name'],time=e['unlockTime'],icon=e.get('icon',''),rarity=e.get('rarity')) for e in unlocked
               if type(e.get('unlockTime')) is int and 0<e['unlockTime']<=time.time()+300]
        dated.sort(key=lambda e:e['time'],reverse=True)
        rows.append(dict(uid=uid,appId=appid,title=item['title'],updated=stamp,total=len(entries),unlocked=len(unlocked),recent=dated[:12]))
    return rows

# A saved shelf is just a named query, never a copy of games or credentials.
def shelves(c):
    revision,body=c.execute('SELECT revision,body FROM player_shelves WHERE singleton=1').fetchone()
    return dict(revision=revision,items=json.loads(body))

def validate_shelves(items):
    if not isinstance(items,list) or len(items)>50:raise ValueError()
    ids=set();names=set();out=[]
    for row in items:
        if not isinstance(row,dict) or set(row)!= {'id','name','platform','progress','collection','search'}:raise ValueError()
        uid=text(row['id'],80,False);name=text(row['name'],40,False)
        if not re.fullmatch('[a-zA-Z0-9-]{1,80}',uid) or uid in ids or norm(name) in names:raise ValueError()
        progress=row['progress']
        if progress not in ('','收藏',*STATES):raise ValueError()
        ids.add(uid);names.add(norm(name))
        out.append(dict(id=uid,name=name,platform=text(row['platform'],120),progress=progress,collection=text(row['collection'],40),search=text(row['search'],120)))
    return out

def write_shelves(c,old,items):
    if old['items']==items:return old
    revision=old['revision']+1
    c.execute('UPDATE player_shelves SET revision=?,body=? WHERE singleton=1',(revision,json.dumps(items,ensure_ascii=False)))
    return dict(revision=revision,items=items)

def replace_shelves(c,payload):
    if not isinstance(payload,dict) or set(payload)!= {'revision','items'} or type(payload['revision']) is not int or payload['revision']<0:raise ValueError()
    items=validate_shelves(payload['items'])
    old=shelves(c)
    if old['revision']!=payload['revision']:return 409,old
    return 200,write_shelves(c,old,items)

def bundle(c):
    return dict(format='playlog-personal',version=1,profiles=listing(c),shelves=shelves(c)['items'])

def validate_bundle(payload):
    if not isinstance(payload,dict) or set(payload)!= {'format','version','profiles','shelves'} or payload['format']!='playlog-personal' or type(payload['version']) is not int or payload['version']!=1:raise ValueError()
    if not isinstance(payload['profiles'],list) or len(payload['profiles'])>10000:raise ValueError()
    profiles=[validate(p) for p in payload['profiles']]
    ids=[tuple(p['identity'][k] for k in ('platform','kind','value')) for p in profiles]
    if len(set(ids))!=len(ids):raise ValueError()
    return profiles,validate_shelves(payload['shelves'])

def import_bundle(c,payload):
    profiles,items=validate_bundle(payload)
    old=shelves(c)
    prior_ids={x['id'] for x in old['items']}
    prior_names={norm(x['name']) for x in old['items']}
    extra=[x for x in items if x['id'] not in prior_ids and norm(x['name']) not in prior_names]
    if len(old['items'])+len(extra)>50:raise ValueError()
    added=retained=0
    for p in profiles:
        key=tuple(p['identity'][k] for k in ('platform','kind','value'))
        if c.execute('SELECT 1 FROM player_profiles WHERE platform=? AND kind=? AND value=?',key).fetchone():
            retained+=1;continue
        p['revision']=''
        status,_=put(c,p)
        if status!=200:raise ValueError()
        added+=1
    write_shelves(c,old,old['items']+extra)
    return dict(profilesAdded=added,profilesRetained=retained,shelvesAdded=len(extra),shelvesRetained=len(items)-len(extra))
