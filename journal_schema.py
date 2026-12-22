"""Portable event validation shared by the service and recorder; no database access."""
import re,time

def validate(x):
    if not re.fullmatch('[a-zA-Z0-9-]{1,80}',x['id']): raise ValueError()
    for k in ('title','platform','device','account','note','status','cover','achievement'):
        if not isinstance(x.get(k,''),str) or len(x.get(k,''))>2000: raise ValueError()
    if not all(x[k].strip() for k in ('title','platform','device')): raise ValueError()
    if not isinstance(x.get('appId',''),str) or len(x.get('appId',''))>256: raise ValueError()
    if any(type(x[k])!=int for k in ('start','end','rev')): raise ValueError()
    if not 0<=x['start']<=x['end']<=time.time()+300: raise ValueError()
    if type(x.get('deleted',False))!=bool: raise ValueError()

# Persist only the portable journal schema. Unknown client fields (including
# accidental account tokens) must never become durable history.
EVENT_FIELDS=frozenset(('id','title','platform','device','start','end','rev','account',
                        'note','status','cover','achievement','appId','deleted'))
LIBRARY_FIELDS=EVENT_FIELDS|{'kind','minutes'}

def clean_event(raw,library=False):
    if not isinstance(raw,dict):raise ValueError()
    item={k:v for k,v in raw.items() if k in (LIBRARY_FIELDS if library else EVENT_FIELDS)}
    validate(item)
    if item.get('cover') and not item['cover'].startswith('https://'):raise ValueError()
    return item

def event_receipt_matches(sent,received):
    """A receipt must acknowledge the submitted portable fields and advance revision."""
    if not isinstance(sent,dict) or not isinstance(received,dict):return False
    try:
        validate(received)
        if received['id']!=sent['id'] or type(sent['rev']) is not int or received['rev']<=sent['rev'] or received.get('kind') is not None:return False
        return all(sent.get(k,False if k=='deleted' else '')==received.get(k,False if k=='deleted' else '') for k in EVENT_FIELDS-{'rev'})
    except (ValueError,TypeError,KeyError):return False
