"""Single-use Steam OpenID 2.0 assertions for a private PlayLog server."""
import os,re,secrets,time,threading
from urllib.parse import urlencode,urlsplit,parse_qsl
from urllib.request import urlopen
from library_sync import steam_games,steam_profile,steam_recent,records

OP='https://steamcommunity.com/openid/login'
NS='http://specs.openid.net/auth/2.0'
SELECT=NS+'/identifier_select'
pending={}
attempts={}
lock=threading.Lock()

def begin(check=None,principal=None):
    base=os.getenv('PLAYLOG_ORIGIN','').rstrip('/')
    parsed=urlsplit(base)
    if not os.getenv('STEAM_WEB_KEY') or parsed.scheme!='https' or not parsed.hostname or parsed.path or parsed.query or parsed.fragment:
        raise ValueError('configure server')
    token=secrets.token_urlsafe(32)
    callback=base+'/steam/return?state='+token
    with lock:
        for k in list(pending):
            if pending[k][0]<time.monotonic(): del pending[k]
        for k in list(attempts):
            if attempts[k]['expires']<time.monotonic(): del attempts[k]
        if len(pending)>=512 or (principal is not None and sum(a['principal']==principal and a['state'] in ('pending','processing') for a in attempts.values())>=8):
            raise ValueError('too many login attempts')
        pending[token]=(time.monotonic()+600,callback,check)
        if principal is not None:
            attempts[token]=dict(principal=principal,expires=time.monotonic()+600,state='pending',check=check)
    fields=dict(ns=NS,mode='checkid_setup',return_to=callback,realm=base+'/',identity=SELECT,claimed_id=SELECT)
    return OP+'?'+urlencode({'openid.'+k:v for k,v in fields.items()})

def token_from_url(url):
    fields=dict(parse_qsl(urlsplit(url).query))
    return dict(parse_qsl(urlsplit(fields['openid.return_to']).query))['state']

def outcome(token,principal):
    with lock:
        item=attempts.get(token)
        if not item or item['principal']!=principal: return None
        if item['expires']<time.monotonic(): return dict(state='expired')
        check=item.get('check')
        result={k:v for k,v in item.items() if k not in ('principal','expires','check')}
    # Do not hold the login lock while reading SQLite. A receipt belongs to
    # the original verified archive, even after the callback has completed.
    if check is not None and not check():return dict(state='expired')
    return result

def complete(token,state,**fields):
    with lock:
        item=attempts.get(token)
        if item and item['state']=='processing':
            item.update(state=state,**fields)
            item['expires']=time.monotonic()+600

def finish(query):
    pairs=parse_qsl(query,max_num_fields=40,strict_parsing=True)
    p=dict(pairs)
    if len(p)!=len(pairs): raise ValueError()
    with lock:
        expiry,callback,check=pending.pop(p['state'])
        if p['state'] in attempts: attempts[p['state']]['state']='processing'
    try:
        return verify_assertion(p,pairs,expiry,callback,check)
    except Exception:
        complete(p['state'],'failed')
        raise

def verify_assertion(p,pairs,expiry,callback,check):
    if (check is not None and not check()) or expiry<time.monotonic() or p['openid.return_to']!=callback: raise ValueError()
    if p['openid.mode']!='id_res' or p['openid.ns']!=NS or p['openid.op_endpoint']!=OP: raise ValueError()
    required={'op_endpoint','claimed_id','identity','return_to','response_nonce','assoc_handle'}
    if not required.issubset(p['openid.signed'].split(',')): raise ValueError()
    uid=re.fullmatch(r'https://steamcommunity\.com/openid/id/([0-9]{17})',p['openid.claimed_id'])
    if not uid or p['openid.identity']!=uid[0]: raise ValueError()
    fields={k:v for k,v in pairs if k.startswith('openid.')}
    fields['openid.mode']='check_authentication'
    with urlopen(OP,urlencode(fields).encode(),timeout=12) as res:
        if b'is_valid:true' not in res.read(8192).splitlines(): raise ValueError()
    account=read_account(uid[1])
    if expiry<time.monotonic() or (check is not None and not check()):raise ValueError('device revoked or login expired')
    return dict(account,uid=uid[1],check=check,expiry=expiry)

def read_account(uid):
    """Identity and library availability are separate; preserve missing vs empty."""
    key=os.getenv('STEAM_WEB_KEY','')
    batch=None
    profile=None
    if key:
        try:
            candidate=records(steam_games(uid,key),uid)
            if candidate and all(x['platform']=='Steam' and x['account']==uid for x in candidate):
                batch=candidate
                if any(x.get('appId') and x.get('steamRecentMinutes') is None for x in batch):
                    try:
                        recent=steam_recent(uid,key)
                        for row in batch:
                            app=row.get('appId')
                            # Owned library is the authoritative set; never add unknown games.
                            if row.get('steamRecentMinutes') is None and app in recent:
                                row['steamRecentMinutes']=recent[app]
                    except (OSError,ValueError,TypeError,KeyError,AttributeError):
                        pass
        except (OSError,ValueError,TypeError,KeyError,AttributeError):
            pass
        try:
            profile=steam_profile(uid,key)
        except (OSError,ValueError,TypeError,KeyError,AttributeError):
            pass
    return dict(games=batch,profile=profile)
