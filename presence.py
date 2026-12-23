"""Short-lived recorder observations, separate from the durable journal."""
from contextlib import closing
import json, re, sqlite3, time

TTL = 75
RETENTION = 7 * 86400
ID = re.compile(r'[a-zA-Z0-9-]{1,80}')

def init(db):
    db.execute("""CREATE TABLE IF NOT EXISTS recorder_presence(
      principal TEXT NOT NULL, instance TEXT NOT NULL, device TEXT NOT NULL,
      sampled INTEGER NOT NULL, received INTEGER NOT NULL, stopped INTEGER NOT NULL,
      sessions TEXT NOT NULL, PRIMARY KEY(principal,instance))""")

def validated(payload, now):
    if not isinstance(payload,dict): raise ValueError()
    instance=payload.get('instance'); name=payload.get('device'); stamp=payload.get('sampled')
    stopped=payload.get('stopped'); sessions=payload.get('sessions')
    if not isinstance(instance,str) or not ID.fullmatch(instance): raise ValueError()
    if not isinstance(name,str) or not name.strip() or len(name)>120: raise ValueError()
    if type(stamp)!=int or abs(stamp-now)>120 or type(stopped)!=bool: raise ValueError()
    if not isinstance(sessions,list) or len(sessions)>64 or (stopped and sessions): raise ValueError()
    cleaned=[]; ids=set()
    for row in sessions:
        if not isinstance(row,dict): raise ValueError()
        ident=row.get('id'); title=row.get('title'); platform=row.get('platform')
        start=row.get('start'); end=row.get('end')
        if not isinstance(ident,str) or not ID.fullmatch(ident) or ident in ids: raise ValueError()
        if any(not isinstance(v,str) or not v.strip() or len(v)>2000 for v in (title,platform)): raise ValueError()
        if type(start)!=int or type(end)!=int or not 0<=start<=end<=stamp or stamp-end>30: raise ValueError()
        cover=row.get('cover','')
        if not isinstance(cover,str) or len(cover)>2000: raise ValueError()
        ids.add(ident)
        cleaned.append(dict(id=ident,title=title,platform=platform,start=start,end=end,
                            cover=cover if cover.startswith('https://') else ''))
    return instance,name.strip(),stamp,stopped,cleaned

def update(path,principal,payload,now=None,guard=None):
    now=int(time.time()) if now is None else now
    instance,name,stamp,stopped,sessions=validated(payload,now)
    with closing(sqlite3.connect(path,timeout=10)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        if guard:guard(db)
        if principal!='owner' and not db.execute('SELECT 1 FROM devices WHERE id=? AND revoked=0',(principal,)).fetchone():
            return 403
        db.execute('DELETE FROM recorder_presence WHERE received<?',(now-RETENTION,))
        db.execute("DELETE FROM recorder_presence WHERE principal!='owner' AND principal NOT IN (SELECT id FROM devices WHERE revoked=0)")
        old=db.execute('SELECT sampled FROM recorder_presence WHERE principal=? AND instance=?',(principal,instance)).fetchone()
        if old and old[0]>stamp and now-old[0]<TTL:
            return 409
        if not old and db.execute('SELECT COUNT(*) FROM recorder_presence').fetchone()[0]>=100: return 429
        db.execute('INSERT OR REPLACE INTO recorder_presence VALUES(?,?,?,?,?,?,?)',
                   (principal,instance,name,stamp,now,int(stopped),json.dumps(sessions,ensure_ascii=False)))
        return 200

def listing(path,now=None):
    now=int(time.time()) if now is None else now
    with closing(sqlite3.connect(path)) as db, db:
        devices=[]
        rows=db.execute("""SELECT principal,instance,device,received,stopped,sessions FROM recorder_presence
          WHERE received>=? AND (principal='owner' OR principal IN (SELECT id FROM devices WHERE revoked=0))
          ORDER BY received DESC, instance""",(now-RETENTION,)).fetchall()
        for principal,instance,name,received,stopped,body in rows:
            age=max(0,now-received)
            # Expiry never manufactures an end event or extrapolates playtime.
            sessions=[] if stopped or age>TTL else json.loads(body)
            sessions=[row for row in sessions if not db.execute('SELECT 1 FROM events WHERE id=? LIMIT 1',(row['id'],)).fetchone()]
            state='stopped' if stopped else 'unknown' if age>TTL else 'playing' if sessions else 'idle'
            devices.append(dict(id=principal+':'+instance,name=name,lastSeen=received,state=state,sessions=sessions))
        return dict(serverTime=now,expiresAfter=TTL,devices=devices)
