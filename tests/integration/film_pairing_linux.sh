#!/usr/bin/env bash
# Only in a disposable Linux environment with private mount namespaces.
set -euo pipefail
cd "$(dirname "$0")/../.."
test "$(uname)" = Linux
umask 077
dir=$(mktemp -d)
trap 'rm -rf -- "$dir"' EXIT
cp -r ios/Modules/FilmLog "$dir/FilmLog"
cp tests/integration/film_pairing_https.py "$dir/"
cp tests/integration/HostFilmPairingHTTPSTests.swift "$dir/FilmLog/Tests/FilmLogCoreTests/"
cp tests/integration/FilmCloudScaleTests.swift "$dir/FilmLog/Tests/FilmLogCoreTests/"
cd "$dir"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj '/CN=FilmLog Loopback' \
    -addext 'subjectAltName=IP:127.0.0.1' -keyout key.pem -out cert.pem 2>/dev/null
unshare --mount --propagation private bash -ec '
    mount --bind "$PWD/cert.pem" /etc/ssl/certs/ca-certificates.crt
    python3 film_pairing_https.py
'
# Run separately from the TLS fixture and its private trust namespace.
swift test --package-path FilmLog --skip-build --filter FilmCloudScaleTests
