"""Revocable client tokens for the single-owner archive. Only hashes are stored."""
from contextlib import closing
import hashlib
import re
import secrets
import sqlite3
import time

def init(c):
    c.execute("""create table if not exists devices(
        id text primary key, name text not null, digest text unique not null,
        created integer not null, seen integer not null, revoked integer not null default 0)""")

def digest(token):return hashlib.sha256(token.encode('ascii')).hexdigest()

def issue(db,name,guard=None):
    if not isinstance(name,str) or not name.strip() or len(name)>80:raise ValueError()
    token='pld_'+secrets.token_urlsafe(32)
    ident=secrets.token_hex(16);stamp=int(time.time())
    with closing(sqlite3.connect(db,timeout=10)) as c, c:
        c.execute('begin immediate')
        if guard:guard(c)
        if c.execute('select count(*) from devices where revoked=0').fetchone()[0]>=50:raise ValueError()
        c.execute('insert into devices values(?,?,?,?,?,0)',(ident,name.strip(),digest(token),stamp,0))
    return {'id':ident,'name':name.strip(),'token':token,'created':stamp}

def authenticate(db,token):
    if not isinstance(token,str) or not re.fullmatch(r'pld_[A-Za-z0-9_-]{43}',token):return None
    hashed=digest(token)
    with closing(sqlite3.connect(db,timeout=10)) as c, c:
        row=c.execute('select id,seen from devices where digest=? and revoked=0',(hashed,)).fetchone()
        if not row:return None
        stamp=int(time.time())
        if row[1]+60<stamp:c.execute('update devices set seen=? where id=? and revoked=0',(stamp,row[0]))
        return row[0]

def active(db,ident):
    with closing(sqlite3.connect(db)) as c, c:return c.execute('select 1 from devices where id=? and revoked=0',(ident,)).fetchone() is not None

def listing(db):
    with closing(sqlite3.connect(db)) as c, c:
        c.row_factory=sqlite3.Row
        return [dict(row) for row in c.execute('select id,name,created,seen,revoked from devices order by created desc')]

def revoke(db,ident,guard=None):
    if not isinstance(ident,str) or not re.fullmatch('[a-f0-9]{32}',ident):raise ValueError()
    with closing(sqlite3.connect(db)) as c, c:
        c.execute('BEGIN IMMEDIATE')
        if guard:guard(c)
        return c.execute('update devices set revoked=1 where id=?',(ident,)).rowcount>0
