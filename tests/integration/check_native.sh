#!/usr/bin/env bash
# Run locally on a Mac with an available disposable iOS simulator. No remote jobs.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ $(uname -s) != Darwin ]]; then
    echo 'Blocked: iOS compilation requires macOS, Xcode 26 and the iOS SDK.' >&2
    exit 2
fi
for tool in xcodebuild xcodegen xcrun python3; do command -v "$tool" >/dev/null; done
version=$(xcodebuild -version | head -n 1)
[[ "$version" =~ ^Xcode\ ([0-9]+) ]] && [[ "${BASH_REMATCH[1]}" -ge 26 ]] || { echo 'Xcode 26 or newer required' >&2; exit 2; }
if [[ $# -ne 2 ]]; then echo 'Usage: check_native.sh <simulator-UUID> <new-results-directory>' >&2; exit 2; fi
sim=$1
xcrun simctl list devices available -j | python3 -c '
import json,sys
assert any(device["udid"] == sys.argv[1] and device["isAvailable"] for runtime,devices in json.load(sys.stdin)["devices"].items() if ".iOS-" in runtime for device in devices)
' "$sim"
mkdir "$2"
out=$(cd "$2" && pwd)
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
{ git rev-parse HEAD; git status --short; xcodebuild -version; xcodegen --version; } > "$out/environment.txt"
tar --exclude='.build' --exclude='*.xcodeproj' --exclude='.swiftpm' -cf - ios ios-tests ios-ui-tests miniapps | (cd "$temp" && tar xf -)
run_project() {
    local path=$1 name=$2 action=$3
    (cd "$temp/$path" && xcodegen generate --spec project.yml &&
        xcodebuild -project "$name.xcodeproj" -scheme "$name" -destination "platform=iOS Simulator,id=$sim" \
        -derivedDataPath "$temp/Derived-$name" -resultBundlePath "$out/$name.xcresult" \
        CODE_SIGNING_ALLOWED=NO "$action") 2>&1 | tee "$out/$name.log"
}
run_project ios/Modules/FilmLog/DevHost FilmLogDev build
run_project ios/Modules/BookLog/DevHost BookLogDev test
run_project ios PlayLog test
echo 'Inspect xcresult screenshots and test counts before native acceptance.'
