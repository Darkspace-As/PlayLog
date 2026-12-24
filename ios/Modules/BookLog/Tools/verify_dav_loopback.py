#!/usr/bin/env python3
"""Run opt-in actual HTTPS against synthetic local DAV. No production server or trust bypass.
Linux only: use a temporary certificate bundle for the child process. A runtime that
ignores SSL_CERT_FILE may fail TLS validation; this is an unverified test, not a pass.
"""
import argparse
import base64
import http.server
import os
from pathlib import Path
import ssl
import subprocess
import tempfile
import threading

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = (ROOT / 'DevHost/Fixtures/synthetic-ui.red').read_bytes()
AUTH = 'Basic ' + base64.b64encode(b'synthetic:synthetic').decode()
requests = []

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def reply(self, status, body=b'', headers=None, declared=None):
        self.send_response(status)
        for k,v in (headers or {}).items(): self.send_header(k,v)
        self.send_header('Content-Length',str(len(body) if declared is None else declared))
        self.end_headers()
        if body: self.wfile.write(body)
    def allowed(self):
        requests.append((self.command,self.path,self.headers.get('If-None-Match')))
        if self.headers.get('Authorization') != AUTH:
            self.reply(401); return False
        return True
    def do_PROPFIND(self):
        if not self.allowed(): return
        if self.path!='/dav/' or self.headers.get('Depth')!='1': return self.reply(400)
        body = ('<D:multistatus xmlns:D="DAV:"><D:response><D:href>/dav/fixture.red</D:href><D:propstat><D:prop><D:resourcetype/><D:getetag>&quot;fixture-v1&quot;</D:getetag><D:getcontentlength>'+str(len(FIXTURE))+'</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response></D:multistatus>').encode()
        self.reply(207,body,{'Content-Type':'application/xml'})
    def do_GET(self):
        if not self.allowed(): return
        if self.path=='/dav/fixture.red':
            return self.reply(304,headers={'ETag':'"fixture-v1"'}) if self.headers.get('If-None-Match')=='"fixture-v1"' else self.reply(200,FIXTURE,{'ETag':'"fixture-v1"'})
        if self.path=='/dav/redirect.red': return self.reply(302,headers={'Location':'/dav/never-follow.red'})
        if self.path=='/dav/auth.red': return self.reply(401)
        if self.path=='/dav/large.red': return self.reply(200,declared=100000)
        self.reply(404)

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--certificate',type=Path,help='Existing test certificate trusted by the child runtime')
    parser.add_argument('--key',type=Path,help='Matching test key; never use a production key')
    args=parser.parse_args()
    if bool(args.certificate)!=bool(args.key): parser.error('Provide certificate and key together')
    with tempfile.TemporaryDirectory(prefix='booklog-dav-') as td:
        d=Path(td);cert=args.certificate.resolve() if args.certificate else d/'cert.pem';key=args.key.resolve() if args.key else d/'key.pem'
        if not args.certificate: subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','1','-subj','/CN=BookLog Loopback','-addext','subjectAltName=IP:127.0.0.1','-keyout',str(key),'-out',str(cert)],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        server=http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler)
        context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);context.load_cert_chain(cert,key);server.socket=context.wrap_socket(server.socket,server_side=True)
        thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
        env=os.environ.copy();env.update(BOOKLOG_DAV_TEST_ROOT=f'https://127.0.0.1:{server.server_port}/dav/',SSL_CERT_FILE=str(cert),CURL_CA_BUNDLE=str(cert),NO_PROXY='127.0.0.1,localhost',no_proxy='127.0.0.1,localhost')
        try:
            result=subprocess.run(['swift','test','--jobs','4','--filter','LiveDAVLoopbackTests'],cwd=ROOT,env=env,timeout=120)
            if result.returncode: raise SystemExit(result.returncode)
            expected=[('PROPFIND','/dav/',None),('GET','/dav/fixture.red',None),('GET','/dav/fixture.red','"fixture-v1"'),('GET','/dav/redirect.red',None),('GET','/dav/auth.red',None),('GET','/dav/large.red',None)]
            if requests!=expected: raise SystemExit('Unexpected network request sequence')
            print('Actual TLS DAV request sequence: PASS (six read-only requests, no redirect followed)')
        finally: server.shutdown();server.server_close()
