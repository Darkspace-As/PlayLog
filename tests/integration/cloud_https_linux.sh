#!/usr/bin/env bash
# Only in a disposable Linux environment with private mount namespaces.
set -euo pipefail
cd "$(dirname "$0")/../.."
test "$(uname)" = Linux
umask 077
dir=$(mktemp -d)
trap 'rm -rf -- "$dir"' EXIT
swiftc ios/AppShell/CloudMailbox.swift tests/integration/cloud_https.swift -o "$dir/cloud"
cp tests/integration/cloud_https.py "$dir/"
if [[ $# == 1 ]]; then cp "$1" "$dir/ModuleCheck"; fi
cd "$dir"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj '/CN=PlayLog Loopback' \
    -addext 'subjectAltName=IP:127.0.0.1' -keyout key.pem -out cert.pem 2>/dev/null
unshare --mount --propagation private bash -ec '
    mount --bind "$PWD/cert.pem" /etc/ssl/certs/ca-certificates.crt
    python3 cloud_https.py
'
