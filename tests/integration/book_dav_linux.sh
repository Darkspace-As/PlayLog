#!/usr/bin/env bash
# Run only in a disposable Linux test environment with private mount namespaces.
# No modification to the host's CA bundle or to the original package.
set -euo pipefail
cd "$(dirname "$0")/../.."
test "$(uname)" = Linux
umask 077
dir=$(mktemp -d)
trap 'rm -rf -- "$dir"' EXIT
cp -r ios/Modules/BookLog "$dir/BookLog"
cp tests/integration/book_background_https.py "$dir/"
cp ios/AppShell/{ModuleRegistry,AutomaticChecks,BookWake}.swift tests/integration/HostBookWakeHTTPSTests.swift \
    "$dir/BookLog/Tests/BookLogCoreTests/"
cd "$dir"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj '/CN=BookLog Loopback' \
    -addext 'subjectAltName=IP:127.0.0.1' -keyout key.pem -out cert.pem 2>/dev/null
# Only the local test process sees this single self-signed synthetic loopback certificate.
unshare --mount --propagation private bash -ec '
    mount --bind "$PWD/cert.pem" /etc/ssl/certs/ca-certificates.crt
    python3 BookLog/Tools/verify_dav_loopback.py --key key.pem --certificate cert.pem
    python3 book_background_https.py
'
