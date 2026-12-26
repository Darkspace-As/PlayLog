#!/usr/bin/env bash
# Run locally on a Mac with an available disposable iOS simulator. No remote jobs.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ $(uname -s) != Darwin ]]; then
    echo 'Blocked: iOS compilation requires macOS, Xcode 26 and the iOS SDK.' >&2
    exit 2
fi
for tool in xcodebuild xcodegen xcrun python3; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 2; }
done
version=$(xcodebuild -version | head -n 1)
[[ "$version" =~ ^Xcode\ ([0-9]+) ]] && [[ "${BASH_REMATCH[1]}" -ge 26 ]] || { echo 'Xcode 26 or newer required' >&2; exit 2; }
if [[ $# -ne 2 ]]; then echo 'Usage: check_native.sh <simulator-UUID> <new-results-directory>' >&2; exit 2; fi
sim=$1
[[ "$sim" =~ ^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$ ]] || exit 2
xcrun simctl list devices available -j | python3 -c '
import json,sys
if not any(device["udid"].upper() == sys.argv[1].upper() and device["isAvailable"]
           for runtime,devices in json.load(sys.stdin)["devices"].items()
           if ".iOS-" in runtime for device in devices):
    sys.exit("Unavailable iOS simulator")
' "$sim"
mkdir -- "$2"
out=$(cd "$2" && pwd)
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
{ echo "Simulator $sim"; git rev-parse HEAD; git status --short; xcodebuild -version; xcodegen --version; } > "$out/environment.txt"
tar --exclude='.build' --exclude='*.xcodeproj' --exclude='.swiftpm' -cf - ios ios-tests ios-ui-tests miniapps | (cd "$temp" && tar xf -)
run_project() {
    local path=$1 name=$2
    (cd "$temp/$path" && xcodegen generate --spec project.yml &&
        xcodebuild -project "$name.xcodeproj" -scheme "$name" -destination "platform=iOS Simulator,id=$sim" \
        -derivedDataPath "$temp/Derived-$name" -resultBundlePath "$out/$name.xcresult" \
        -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test) 2>&1 | tee "$out/$name.log" || return 1
    test -s "$out/$name.xcresult/Info.plist" || return 1
    local args=(--root "$temp" --scheme "$name")
    if [[ "$name" == PlayLog ]]; then
        args+=(--manifest "$temp/Derived-PlayLog/Build/Products/Debug-iphonesimulator/PlayLog.app/Info.plist")
    fi
    python3 tests/integration/native_evidence.py "${args[@]}" \
        --log "$out/$name.log" 2>&1 | tee "$out/$name.evidence.txt"
}

# A broken development host should not suppress evidence from the other two projects.
result=0
for scheme in FilmLogDev BookLogDev PlayLog; do
    case "$scheme" in
        PlayLog) path=ios ;;
        FilmLogDev) path=ios/Modules/FilmLog/DevHost ;;
        BookLogDev) path=ios/Modules/BookLog/DevHost ;;
    esac
    if run_project "$path" "$scheme"; then
        echo "$scheme PASS" | tee -a "$out/results.txt"
    else
        echo "$scheme INCOMPLETE" | tee -a "$out/results.txt"
        result=1
    fi
done
echo 'Review visual attachments and simulator logs before native acceptance.'
exit "$result"
