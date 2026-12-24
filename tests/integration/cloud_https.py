"""Two synthetic WebDAV clients inside the temporary trust namespace only."""
import base64
import http.server
from pathlib import Path
import ssl
import subprocess
import threading
import time
from email.utils import formatdate


class Mailbox(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def respond(self, status, body=b"", tag=None):
        self.send_response(status)
        if self.path.startswith("/encoded/"):
            self.send_header("Content-Encoding", "other")
        self.send_header("Set-Cookie", "private=ignored")
        if self.path.startswith("/no-store/"):
            self.send_header("Cache-Control", "private, NO-STORE")
        if self.path.startswith("/limited/"):
            self.send_header("Retry-After", "7200")
        if self.path.startswith("/later/"):
            self.send_header("Retry-After", formatdate(time.time() + 5400, usegmt=True))
        if self.path.startswith("/invalid-delay/"):
            self.send_header("Retry-After", "-300")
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
        if self.path == "/paired/FilmLog.filmlogsync":
            if self.command == "GET":
                if server.film is None:
                    return self.respond(404)
                if server.rejected is not None and server.writes == 3:
                    if self.headers.get("If-None-Match") or server.fresh:
                        server.failed = True
                        return self.respond(400)
                    server.fresh = True
                if self.headers.get("If-None-Match") == server.revision:
                    server.film_hits += 1
                    return self.respond(304, tag=server.revision)
                return self.respond(200, server.film, server.revision)
            match, create = self.headers.get("If-Match"), self.headers.get("If-None-Match")
            data = self.rfile.read(int(self.headers["Content-Length"]))
            if (match != server.revision or create != ("*" if server.film is None else None)
                    or not data.startswith(b"FilmLogLocked/1\n") or b"synthetic-" in data
                    or self.headers.get("Content-Type") != "application/octet-stream"):
                server.failed = True
                return self.respond(412)
            # Change the validator between the cached read and the conditional PUT.
            # A retry has to fetch the full object, recheck it and reseal the reply.
            if server.writes == 3:
                if server.rejected is None:
                    server.rejected = data
                    server.revision = '"film-3-raced"'
                    return self.respond(412)
                if not server.fresh or server.rejected == data:
                    server.failed = True
                    return self.respond(400)
            server.film = data
            server.writes += 1
            server.revision = f'"film-{server.writes}"'
            return self.respond(201 if create else 204)
        assert self.path.endswith("/PlayLog.gamerelay")
        route = self.path.split("/")[1]
        if route == "unsolicited":
            return self.respond(304, tag='"fixed"')
        if route in {"conditional", "no-store", "bad-304", "weak-304", "invalid-200"}:
            candidate = self.headers.get("If-None-Match")
            if candidate is None:
                return self.respond(200, b"opaque-cache", '"fixed"')
            if route == "no-store" or candidate != '"fixed"':
                server.failed = True
                return self.respond(412)
            if route == "invalid-200":
                return self.respond(200, b"changed", '"fixed"')
            if route == "conditional":
                server.hits += 1
            return self.respond(304, tag={"bad-304": '"other"', "weak-304": 'W/"fixed"'}.get(route, '"fixed"'))
        if route in ("limited", "later", "invalid-delay"):
            if self.command == "PUT":
                if self.headers.get("If-None-Match") != "*" or self.rfile.read(int(self.headers["Content-Length"])) != b"opaque-2":
                    server.failed = True
            return self.respond(503 if route == "later" else 429)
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
        server.writes, server.film, server.revision = 0, None, None
        server.hits = server.film_hits = 0
        server.rejected, server.fresh = None, False
        worker = threading.Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            subprocess.run(["./cloud", f"https://127.0.0.1:{server.server_port}/"], check=True, timeout=30)
            assert not server.failed and server.data == b"opaque-2" and len(server.calls) == 37 and server.hits == 1, server.calls
            print("PASS: 37 local HTTPS requests, retry dates and seconds, encrypted object revalidation policy, revoked grants and cancellation")
            if Path("ModuleCheck").is_file():
                subprocess.run(["./ModuleCheck", "--film-loopback", f"https://127.0.0.1:{server.server_port}/"],
                               check=True, timeout=90)
                assert not server.failed and len(server.calls) == 37 + 17 and server.writes == 5 and server.film_hits == 1, server.calls
                assert server.fresh and server.rejected and server.data == b"opaque-2"
                print("PASS: 17 additional FilmLog HTTPS requests, 304 then 412, fresh full read, resealed reply and five accepted writes")
        finally:
            server.shutdown()
            worker.join()


if __name__ == "__main__":
    main()
