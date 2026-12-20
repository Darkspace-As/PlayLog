"""Single-owner sync service. Run behind a TLS reverse proxy."""
import steam_login
import os, sqlite3, json, secrets, time, re
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

DB = os.getenv("DB", "playlog.db")
KEY = os.environ["PLAYLOG_KEY"]
if len(KEY)<24 or not KEY.isascii():
    raise ValueError("Set a random ASCII PLAYLOG_KEY (24+ characters)")
with sqlite3.connect(DB) as db:
    db.execute("CREATE TABLE IF NOT EXISTS events(seq INTEGER PRIMARY KEY, id TEXT, body TEXT)")
    db.execute("CREATE INDEX IF NOT EXISTS history ON events(id,seq)")

def validate(x):
    if not re.fullmatch('[a-zA-Z0-9-]{1,80}',x['id']): raise ValueError()
    for k in ('title','platform','device','account','note','status','cover','achievement'):
        if not isinstance(x.get(k,''),str) or len(x.get(k,''))>2000: raise ValueError()
    if not all(x[k].strip() for k in ('title','platform','device')): raise ValueError()
    if any(type(x[k])!=int for k in ('start','end','rev')): raise ValueError()
    if not 0<=x['start']<=x['end']<=time.time()+300: raise ValueError()
    if type(x.get('deleted',False))!=bool: raise ValueError()

def import_library(items):
    if not isinstance(items,list) or len(items)>100: raise ValueError()
    changed=0
    with sqlite3.connect(DB,timeout=10) as c:
        c.execute('BEGIN IMMEDIATE')
        for item in items:
            validate(item)
            if item.get('kind')!='library' or not item['id'].startswith('lib-') or item['start'] or item['end']: raise ValueError()
            if not isinstance(item.get('appId',''),str): raise ValueError()
            if 'minutes' in item and (type(item['minutes'])!=int or not 0<=item['minutes']<=100000000): raise ValueError()
            if item.get('platform') in ('Epic','GOG') and item.get('appId'):
                from library_sync import records
                item['id']=records([item],item.get('account',''))[0]['id']
            row=c.execute('select body from events where id=? order by seq desc limit 1',(item['id'],)).fetchone()
            if row:
                prior=json.loads(row[0])
                if prior.get('kind')!='library': raise ValueError()
                if prior.get('deleted'): continue
                item={**prior,**item}
                if item==prior: continue
            c.execute('insert into events(id,body) values(?,?)',(item['id'],json.dumps(item)))
            changed+=1
    return changed

class API(BaseHTTPRequestHandler):
    def reply(self,status,obj,mime='application/json'):
        data=obj if isinstance(obj,bytes) else json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type",mime)
        self.send_header("Content-Length",str(len(data)))
        self.send_header("Cache-Control","no-store")
        self.send_header("Referrer-Policy","no-referrer")
        self.send_header("Content-Security-Policy","default-src 'self'; img-src https: data:; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'")
        self.end_headers()
        self.wfile.write(data)

    def authorized(self):
        return secrets.compare_digest(self.headers.get('Authorization','').encode(),('Bearer '+KEY).encode())

    def log_request(self,code="-",size="-"):
        self.log_message("%s %s %s",self.command,self.path.split("?")[0],code)

    def do_GET(self):
        if self.path.startswith('/steam/return?'):
            try:
                batch=steam_login.finish(self.path.split('?',1)[1])
                count=import_library(batch)
            except Exception:
                return self.reply(400,'登录或读取失败，请返回游迹检查游戏隐私设置并重新登录。'.encode(),'text/plain; charset=utf-8')
            return self.reply(200,f'Steam 已读取 {len(batch)} 款游戏，更新 {count} 款。请返回游迹。'.encode(),'text/plain; charset=utf-8')

        files={'/stats.js':('stats.js','text/javascript'),'/':('index.html','text/html; charset=utf-8'),'/app.js':('app.js','text/javascript'),'/style.css':('style.css','text/css')}
        if self.path in files:
            name,mime=files[self.path]
            return self.reply(200,(Path(__file__).parent/'web'/name).read_bytes(),mime)
        if not self.authorized(): return self.reply(401,{})
        match=re.fullmatch(r'/events\?after=([0-9]{1,18})',self.path)
        if not match: return self.reply(404,{})
        with sqlite3.connect(DB) as c:
            rows=c.execute('SELECT seq,body FROM events WHERE seq>? ORDER BY seq LIMIT 500',(int(match[1]),))
            self.reply(200,[dict(json.loads(b),rev=s) for s,b in rows])

    def do_POST(self):
        if not self.authorized(): return self.reply(401,{})
        if self.path=='/steam/start':
            try: return self.reply(200,dict(url=steam_login.begin()))
            except ValueError: return self.reply(503,dict(error='Steam configuration required'))
        if self.path not in ('/events','/library'): return self.reply(404,{})
        try:
            n=int(self.headers['Content-Length'])
            if not 0<n<=(2000000 if self.path=="/library" else 65536): raise ValueError()
            x=json.loads(self.rfile.read(n))
            if self.path=='/library': return self.reply(200,dict(changed=import_library(x)))
            if x.get('kind') is not None or x['id'].startswith('lib-'): raise ValueError()
            validate(x)
        except (ValueError,TypeError,KeyError,AttributeError):
            return self.reply(400,{})
        with sqlite3.connect(DB,timeout=10) as c:
            c.execute('BEGIN IMMEDIATE')
            old=c.execute('SELECT seq,body FROM events WHERE id=? ORDER BY seq DESC LIMIT 1',(x['id'],)).fetchone()
            if old and json.loads(old[1])==x:
                rev=old[0]
            elif x['rev']!=(old[0] if old else 0):
                return self.reply(409,dict(json.loads(old[1]),rev=old[0]) if old else {})
            else:
                rev=c.execute('INSERT INTO events(id,body) VALUES(?,?)',(x['id'],json.dumps(x))).lastrowid
        self.reply(200,dict(x,rev=rev))

if __name__=='__main__':
    ThreadingHTTPServer((os.getenv('HOST','127.0.0.1'),8787),API).serve_forever()
