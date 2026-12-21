"""Single-use Steam OpenID 2.0 assertions for a private PlayLog server."""
import os,re,secrets,time,threading
from urllib.parse import urlencode,urlsplit,parse_qsl
from urllib.request import urlopen
from library_sync import steam_games,records

OP='https://steamcommunity.com/openid/login'
NS='http://specs.openid.net/auth/2.0'
SELECT=NS+'/identifier_select'
pending={}
lock=threading.Lock()

def begin(check=None):
    base=os.getenv('PLAYLOG_ORIGIN','').rstrip('/')
    parsed=urlsplit(base)
    if not os.getenv('STEAM_WEB_KEY') or parsed.scheme!='https' or not parsed.hostname or parsed.path or parsed.query or parsed.fragment:
        raise ValueError('configure server')
    token=secrets.token_urlsafe(32)
    callback=base+'/steam/return?state='+token
    with lock:
        for k in list(pending):
            if pending[k][0]<time.monotonic(): del pending[k]
        pending[token]=(time.monotonic()+600,callback,check)
    fields=dict(ns=NS,mode='checkid_setup',return_to=callback,realm=base+'/',identity=SELECT,claimed_id=SELECT)
    return OP+'?'+urlencode({'openid.'+k:v for k,v in fields.items()})

def finish(query):
    pairs=parse_qsl(query,max_num_fields=40,strict_parsing=True)
    p=dict(pairs)
    if len(p)!=len(pairs): raise ValueError()
    with lock:
        expiry,callback,check=pending.pop(p['state'])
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
    batch=records(steam_games(uid[1],os.environ['STEAM_WEB_KEY']),uid[1])
    if check is not None and not check():raise ValueError('device revoked')
    return batch
