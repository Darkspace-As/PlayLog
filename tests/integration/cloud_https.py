"""Two synthetic WebDAV clients inside the temporary trust namespace only."""
import base64
import http.server
import ssl
import subprocess
import threading
import time


class Mailbox(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def respond(self, status, body=b"", tag=None):
        self.send_response(status)
        if self.path.startswith("/encoded/"):
            self.send_header("Content-Encoding", "other")
        self.send_header("Set-Cookie", "private=ignored")
        if status == 307:
            self.send_header("Location", "/never")
        if tag:
            self.send_header("ETag", tag)
        if not self.path.startswith("/stream/"):
            self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except OSError:
            pass  # The client rejects oversized bodies before they finish.

    def route(self):
        server = self.server
        server.calls.append((self.command, self.path))
        authorization = "Basic " + base64.b64encode(b"fixture:testing").decode()
        if (self.headers.get("Cookie") or self.headers.get("Authorization") != authorization
                or self.headers.get("Accept-Encoding") != "identity" or self.path == "/never"):
            server.failed = True
            return self.respond(400)
        if self.path == "/ok/BookLog.booklogsync":
            return self.respond(404)
        assert self.path.endswith("/PlayLog.gamerelay")
        route = self.path.split("/")[1]
        if route == "redirect":
            return self.respond(307)
        if route == "slow":
            time.sleep(1)
            return self.respond(404)
        if route == "ok":
            if self.command == "GET":
                return self.respond(200, server.data, server.tag) if server.tag else self.respond(404)
            assert self.headers.get("Content-Type") == "application/octet-stream"
            data = self.rfile.read(int(self.headers["Content-Length"]))
            match, create = self.headers.get("If-Match"), self.headers.get("If-None-Match")
            assert bool(match) != bool(create) and (match or create == "*")
            if (create and server.tag) or match != server.tag:
                return self.respond(412)
            server.data = data
            server.tag = '"rev-2"' if server.tag else '"rev-1"'
            return self.respond(204 if match else 201)
        if route in ("large", "stream"):
            return self.respond(200, b"x" * 257, '"large"')
        tag = {"weak": 'W/"v"', "multiple": '"a", "b"', "missing": None}.get(route, '"v"')
        self.respond({"auth": 401, "busy": 503, "partial": 206}.get(route, 200), b"opaque", tag)

    do_GET = do_PUT = route


def main():
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Mailbox) as server:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain("cert.pem", "key.pem")
        server.socket = context.wrap_socket(server.socket, server_side=True)
        server.calls, server.failed, server.tag = [], False, None
        worker = threading.Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            subprocess.run(["./cloud", f"https://127.0.0.1:{server.server_port}/"], check=True, timeout=30)
            assert not server.failed and server.data == b"opaque-2" and len(server.calls) == 20, server.calls
            print("PASS: 20 local HTTPS requests, including rejected and cancelled calls")
        finally:
            server.shutdown()
            worker.join()


if __name__ == "__main__":
    main()
