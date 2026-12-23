"""Explicit, reversible cross-platform versions. No journal rows are rewritten."""
from contextlib import closing
import json, re, sqlite3, unicodedata

def init(db):
    db.execute("CREATE TABLE IF NOT EXISTS game_groups(singleton INTEGER PRIMARY KEY CHECK(singleton=1), revision INTEGER NOT NULL, body TEXT NOT NULL)")
    db.execute("INSERT OR IGNORE INTO game_groups VALUES(1,0,'[]')")

def snapshot(db):
    rev, body = db.execute("SELECT revision,body FROM game_groups WHERE singleton=1").fetchone()
    return dict(revision=rev,groups=json.loads(body))

def get(path):
    with closing(sqlite3.connect(path)) as db, db:
        return snapshot(db)

def validate(payload):
    if not isinstance(payload,dict) or type(payload.get('revision'))!=int or payload['revision']<0:
        raise ValueError()
    groups=payload.get('groups')
    if not isinstance(groups,list) or len(groups)>1000: raise ValueError()
    used=set(); group_ids=set(); result=[]
    for group in groups:
        if not isinstance(group,dict): raise ValueError()
        gid=group.get('id'); title=group.get('title'); members=group.get('members')
        if not isinstance(gid,str) or not re.fullmatch(r'[a-zA-Z0-9-]{1,80}',gid) or gid in group_ids: raise ValueError()
        if not isinstance(title,str) or not title.strip() or len(title)>2000: raise ValueError()
        if not isinstance(members,list) or not 2<=len(members)<=100: raise ValueError()
        group_ids.add(gid); clean=[]
        for m in members:
            if not isinstance(m,dict): raise ValueError()
            p=m.get('platform'); app=m.get('appId')
            if not isinstance(p,str) or not isinstance(app,str): raise ValueError()
            p=unicodedata.normalize('NFKC',p.strip()).lower(); app=app.strip()
            if not p or len(p)>256 or not app or len(app)>256 or (p,app) in used: raise ValueError()
            used.add((p,app)); clean.append(dict(platform=p,appId=app))
        result.append(dict(id=gid,title=title.strip(),members=clean))
    return result

def replace(path,payload,guard=None):
    groups=validate(payload)
    with closing(sqlite3.connect(path,timeout=10)) as db, db:
        db.execute("BEGIN IMMEDIATE")
        if guard:guard(db)
        old=snapshot(db)
        if old['revision']!=payload['revision']:
            return 409,old
        if old['groups']==groups: return 200,old
        revision=old['revision']+1
        db.execute("UPDATE game_groups SET revision=?,body=? WHERE singleton=1",(revision,json.dumps(groups,ensure_ascii=False)))
        return 200,dict(revision=revision,groups=groups)
