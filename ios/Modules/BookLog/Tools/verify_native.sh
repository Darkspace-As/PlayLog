#!/usr/bin/env bash
# Local macOS/Xcode 26 verification, no remote CI, signing, IPA or release.
set -euo pipefail
if [[ "$(uname -s)" != Darwin ]]; then echo 'Native verification requires macOS and Xcode 26.' >&2; exit 2; fi
for tool in xcodebuild xcrun xcodegen swift python3; do command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 2; }; done
version="$(xcodebuild -version | head -n1)"
[[ "$version" =~ ^Xcode\ ([0-9]+) ]] && [[ "${BASH_REMATCH[1]}" -ge 26 ]] || { echo 'Xcode 26 or newer is required.' >&2; exit 2; }
if [[ "${1:-}" == --list ]]; then xcrun simctl list devices available; exit 0; fi
[[ $# == 2 ]] || { echo 'Usage: verify_native.sh <simulator-UUID> <new-evidence-directory>' >&2; exit 2; }
[[ "$1" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] || { echo 'Invalid simulator UUID' >&2; exit 2; }
SIM="$1"
# Refuse an existing result directory instead of overwriting evidence.
mkdir "$2"
OUT="$(cd "$2" && pwd)"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/booklog-native.XXXXXXXX")"
trap 'rm -rf "$WORK"' EXIT
# Check target existence and availability using the installed simulator inventory.
xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if any(x.get("udid", "").upper()==sys.argv[1].upper() and x.get("isAvailable", False) for runtime, devices in d["devices"].items() if "iOS-" in runtime for x in devices) else 1)' "$SIM"
# Work on a temporary copy; never mutate any shared checkout.
(cd "$ROOT" && tar --exclude=.build --exclude=.git --exclude=Evidence --exclude='*.xcodeproj' --exclude='*.xcresult' -cf - Package.swift Sources Tests DevHost Fixtures Tools docs) | (cd "$WORK" && tar -xf -)
{ xcodebuild -version; swift --version; xcodegen --version; } > "$OUT/environment.txt"
(cd "$WORK" && BOOKLOG_SCALE=1 swift test --jobs 4 --skip LiveDAVLoopbackTests) 2>&1 | tee "$OUT/core.log"
(cd "$WORK/DevHost" && xcodegen generate --spec project.yml) 2>&1 | tee "$OUT/xcodegen.log"
(cd "$WORK/DevHost" && xcodebuild -project BookLogDev.xcodeproj -scheme BookLogDev -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "$WORK/DerivedData" -resultBundlePath "$OUT/BookLogDev.xcresult" CODE_SIGNING_ALLOWED=NO test) 2>&1 | tee "$OUT/native.log"
echo 'Local simulator test complete. Real device, visual review, widget registration, and authorized live DAV remain separate checks.'
