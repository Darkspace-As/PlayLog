"""Second isolated HTTPS sequence for the host wake and a foreground read."""
import http.server
import os
from pathlib import Path
import ssl
import subprocess
import sys
import threading


def main():
    # book_dav_linux.sh stages the synthetic server and this script together.
    base = Path(__file__).resolve().parent
    sys.path.insert(0, str(base / "BookLog/Tools"))
    from verify_dav_loopback import Handler, requests

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    cert = str(base / "cert.pem")
    context.load_cert_chain(cert, str(base / "key.pem"))
    server.socket = context.wrap_socket(server.socket, server_side=True)
    worker = threading.Thread(target=server.serve_forever, daemon=True)
    worker.start()
    try:
        env = dict(os.environ, BOOKLOG_DAV_TEST_ROOT=f"https://127.0.0.1:{server.server_port}/dav/",
                   SSL_CERT_FILE=cert, CURL_CA_BUNDLE=cert, NO_PROXY="127.0.0.1", no_proxy="127.0.0.1")
        subprocess.run(["swift", "test", "--jobs", "4", "--filter", "HostBookWakeHTTPSTests"],
                       cwd=base / "BookLog", env=env, check=True, timeout=120)
    finally:
        server.shutdown()
        server.server_close()
        worker.join()
    if requests != [("GET", "/dav/fixture.red", None), ("GET", "/dav/fixture.red", '"fixture-v1"')]:
        raise SystemExit("Unexpected host request sequence")
    print("PASS: authorized background HTTPS import, conditional foreground 304, no traffic after pause or revoke")


if __name__ == "__main__":
    main()
