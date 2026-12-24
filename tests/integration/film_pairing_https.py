"""Verify production FilmLog pairing over isolated TLS, including the exact network sequence."""
import http.server
import json
import os
from pathlib import Path
import re
import ssl
import subprocess
import threading
from urllib.parse import urlsplit, parse_qs

# Values exist only in this local fixture and have no authority outside this process.
TOKEN = "synthetic-film-session"
SECRET = "f" * 64
ACCOUNT = "a" * 32
INIT = "/QuickConnect/Initiate"
LOGIN = "/Users/AuthenticateWithQuickConnect"
LOGOUT = "/Sessions/Logout"
EXPECTED = [
    "/fixture" + INIT, "/fixture" + LOGIN, "/fixture/Users/Me",
    "/fixture/Items", "/fixture/Items", "/fixture" + LOGOUT, "/fixture/Users/Me",
    "/denied" + INIT, "/denied" + LOGIN, "/wrong" + INIT, "/wrong" + LOGIN,
    "/wrong" + LOGOUT, "/redirect" + INIT, "/large" + INIT,
]


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def respond(self, status, payload=None):
        body = b"" if payload is None else json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Set-Cookie", "ignored=fixture")
        if status == 307:
            self.send_header("Location", "/never")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def process(self):
        request = urlsplit(self.path)
        path = request.path
        state = self.server
        state.calls.append(path)
        if state.calls != EXPECTED[:len(state.calls)]:
            raise ValueError("Unexpected endpoint")
        expected_method = "GET" if path.endswith(("/Me", "/Items")) else "POST"
        if self.command != expected_method or self.headers.get("Cookie") or self.headers.get("X-Emby-Token"):
            raise ValueError("Unexpected method or credentials")
        if TOKEN in self.path or SECRET in self.path or (request.query and not path.endswith("/Items")):
            raise ValueError("Unexpected query")
        header = self.headers.get("Authorization", "")
        if path.endswith((INIT, LOGIN)):
            device = re.search(r'DeviceId="([0-9a-fA-F-]{36})"', header)
            if not device or TOKEN in header or SECRET in header:
                raise ValueError("Unexpected pairing header")
            if path.endswith(INIT):
                if path.startswith("/redirect/"):
                    return self.respond(307)
                if path.startswith("/large/"):
                    return self.respond(200, {"data": "x" * 65536})
                state.device = device[1]
                return self.respond(200, {"Authenticated": False, "Secret": SECRET,
                                          "Code": "012345", "DeviceId": state.device})
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size < 512 or json.loads(self.rfile.read(size)) != {"Secret": SECRET} or device[1] != state.device:
                raise ValueError("Unexpected exchange")
            if path.startswith("/denied/"):
                return self.respond(401)
            state.active = True
            return self.respond(200, {"SessionInfo": {"DeviceId": state.device},
                                      "User": {"Id": ACCOUNT}, "AccessToken": TOKEN})
        if f'Token="{TOKEN}"' not in header:
            raise ValueError("Missing session")
        if not state.active:
            return self.respond(401)
        if path.endswith(LOGOUT):
            state.active = False
            return self.respond(204)
        if path.endswith("/Me"):
            return self.respond(200, {"Id": ACCOUNT})
        args = parse_qs(request.query)
        index = state.calls.count("/fixture/Items") - 1
        if args["UserId"] != [ACCOUNT] or args["StartIndex"] != [str(index)]:
            raise ValueError("Unexpected user or page")
        return self.respond(200, {"Items": [{"Id": str(index), "Type": "Movie"}],
                                  "TotalRecordCount": 2, "StartIndex": index})

    def do_GET(self):
        try:
            self.process()
        except (BrokenPipeError, ConnectionResetError):
            if self.path != "/large" + INIT:
                self.server.failed = True
        except Exception:
            self.server.failed = True
            self.respond(400)

    do_POST = do_GET


def main():
    root = Path(__file__).resolve().parent
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(root / "cert.pem", root / "key.pem")
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        server.calls, server.failed, server.active = [], False, False
        server.socket = context.wrap_socket(server.socket, server_side=True)
        worker = threading.Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            env = {k: v for k, v in os.environ.items() if not k.lower().endswith("_proxy")}
            env["FILMLOG_LOOPBACK"] = f"https://127.0.0.1:{server.server_port}"
            subprocess.run(["swift", "test", "--jobs", "3", "--filter", "HostFilmPairingHTTPSTests"],
                           cwd=root / "FilmLog", env=env, check=True, timeout=240)
        finally:
            server.shutdown()
            worker.join()
        if server.failed or server.active or server.calls != EXPECTED:
            raise SystemExit("Unexpected profile, session state or request sequence")
    print("PASS: 14 isolated HTTPS requests, temporary Jellyfin pairing, two pages, logout, denial and limits")


if __name__ == "__main__":
    main()
