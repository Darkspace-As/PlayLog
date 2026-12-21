"""Append-only event lineage proofs. A reused SQLite sequence is not the same event."""
import re

ZERO='0'*32
CURSOR='X-PlayLog-Cursor'
TOKEN='X-PlayLog-Checkpoint'

def init(db):
    db.execute('CREATE TABLE IF NOT EXISTS event_checkpoints(seq INTEGER PRIMARY KEY,token TEXT NOT NULL)')
    # Backfill only older databases; copied backups keep the original tokens.
    db.execute('''INSERT OR IGNORE INTO event_checkpoints
                  SELECT seq,lower(hex(randomblob(16))) FROM events''')
    db.execute('''CREATE TRIGGER IF NOT EXISTS events_checkpoint_insert
                  AFTER INSERT ON events BEGIN
                  UPDATE event_checkpoints SET token=lower(hex(randomblob(16))) WHERE seq>new.seq;
                  INSERT OR REPLACE INTO event_checkpoints VALUES(new.seq,lower(hex(randomblob(16))));
                  END''')
    db.execute('''CREATE TRIGGER IF NOT EXISTS events_checkpoint_delete
                  AFTER DELETE ON events BEGIN
                  DELETE FROM event_checkpoints WHERE seq=old.seq;
                  UPDATE event_checkpoints SET token=lower(hex(randomblob(16))) WHERE seq>old.seq; END''')

    db.execute('''CREATE TRIGGER IF NOT EXISTS events_checkpoint_update
                  AFTER UPDATE OF id,body ON events BEGIN
                  UPDATE event_checkpoints SET token=lower(hex(randomblob(16))) WHERE seq>=old.seq; END''')

def get(db,cursor=None):
    if cursor is None:
        cursor=db.execute('SELECT coalesce(max(seq),0) FROM events').fetchone()[0]
    if cursor==0:return dict(cursor=0,checkpoint=ZERO)
    row=db.execute('SELECT token FROM event_checkpoints JOIN events USING(seq) WHERE seq=?',(cursor,)).fetchone()
    return dict(cursor=cursor,checkpoint=row[0]) if row else None

def valid(proof):
    return (isinstance(proof,dict) and type(proof.get('cursor')) is int and
            0<=proof['cursor']<=999999999999999999 and isinstance(proof.get('checkpoint'),str)
            and re.fullmatch('[0-9a-f]{32}',proof['checkpoint']) is not None)

def matches(db,headers):
    cursor,token=headers.get(CURSOR),headers.get(TOKEN)
    if cursor is None and token is None:return True # Older clients; upgrade both ends.
    if not isinstance(cursor,str) or re.fullmatch('[0-9]{1,18}',cursor) is None:return False
    proof=get(db,int(cursor))
    return proof is not None and proof['checkpoint']==token

def headers(proof):
    if not valid(proof):raise ValueError('missing checkpoint')
    return {CURSOR:str(proof['cursor']),TOKEN:proof['checkpoint']}
