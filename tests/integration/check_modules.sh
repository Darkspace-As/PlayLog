#!/usr/bin/env bash
# Portable suite. The SwiftUI pass is syntax-only and does not require an Apple SDK.
set -euo pipefail
cd "$(dirname "$0")/../.."
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
swift --version
swiftc ios/AppShell/ModuleRegistry.swift tests/integration/shell_contract.swift -o "$temp/shell"
"$temp/shell"
swiftc ios/AppShell/{ModuleRegistry,AutomaticChecks}.swift tests/integration/automatic_checks.swift -o "$temp/automatic"
"$temp/automatic"
swiftc ios/AppShell/{ModuleRegistry,AutomaticChecks,BookWake}.swift tests/integration/book_wake.swift -o "$temp/book-wake"
"$temp/book-wake"
# Stage the actual host sources beside the two package products. Never alter a checkout.
joint="$temp/tests/integration/Modules"
mkdir -p "$joint/Sources/ModuleCheck"
ln -s "$PWD/ios" "$temp/ios"
cp tests/integration/Modules/Package.swift "$joint"
cp tests/integration/Modules/Sources/ModuleCheck/*.swift tests/integration/backup_contract.swift \
    ios/AppShell/{ModuleRegistry,BackupSet,BookLogSummary,StableBackupFile}.swift "$joint/Sources/ModuleCheck"
if [[ -n "${PLAYLOG_SWIFT_CRYPTO:-}" ]]; then
    test "$(uname -s)" = Linux
    test -f "$PLAYLOG_SWIFT_CRYPTO/Package.swift"
    test -f /usr/include/openssl/evp.h
    mkdir -p "$joint/Sources/TestKDF"
    printf '#include <openssl/evp.h>\n' > "$joint/Sources/TestKDF/shim.h"
    printf 'module TestKDF [system] { header "shim.h" link "crypto" export * }\n' > "$joint/Sources/TestKDF/module.modulemap"
    python3 -m tests.integration.cloud_manager_source > "$joint/Sources/ModuleCheck/CloudManagerFixture.swift"
    cp ios/AppShell/{AutomaticChecks,BookWake,BackupLock,CloudConsent,CloudMailbox,CloudCycle}.swift "$joint/Sources/ModuleCheck"
else
    echo 'Backup encryption interoperability not run. Set PLAYLOG_SWIFT_CRYPTO to a local Swift Crypto checkout on Linux.'
fi
python3 -m tests.integration.game_backup_source > "$joint/Sources/ModuleCheck/GameTransfer.swift"
swift run --package-path "$joint" --scratch-path "$temp/modules" -j 4 -Xswiftc -DCHECK_HOST_BACKUP ModuleCheck "$PWD/ios/Modules/BookLog/DevHost/Fixtures/synthetic-ui.red"
if [[ "${PLAYLOG_CLOUD_TLS:-}" == 1 ]]; then
    test -n "${PLAYLOG_SWIFT_CRYPTO:-}"
    bash tests/integration/cloud_https_linux.sh "$temp/modules/debug/ModuleCheck"
fi
swift test --package-path ios/Modules/FilmLog --scratch-path "$temp/film" -j 4
BOOKLOG_SCALE=1 swift test --package-path ios/Modules/BookLog --scratch-path "$temp/book" -j 4 --skip LiveDAVLoopbackTests
# Exercise both shipped CLIs with tracked synthetic fixtures only. The UI
# sample has reading data and characters, but no user-defined shelf.
(
    cd ios/Modules/BookLog
    python3 -B Tools/verify_privacy_resources.py "$temp/book/debug"
    swift run --scratch-path "$temp/book" -j 4 booklog-demo > "$temp/demo.log"
    cat "$temp/demo.log"
    grep -Fxq 'Second import: duplicate, duplicate' "$temp/demo.log"
    grep -Fxq 'Daily total seconds: 5400' "$temp/demo.log"
    grep -Fxq 'Raw events: 2' "$temp/demo.log"
    swift run --scratch-path "$temp/book" -j 4 booklog-reeden-check DevHost/Fixtures/synthetic-ui.red
    python3 -B Tools/verify_reeden_check.py "$temp/book/debug/booklog-reeden-check"
)
echo 'PASS: BookLog synthetic CLI imports and replay'
echo 'HTTPS loopback requires its own trusted local test server. Run book_dav_linux.sh separately in disposable Linux.'
# Parse per target to avoid collisions between unrelated filenames.
for dir in ios/Modules/*/Sources/* ios/Modules/*/Tests/* ios/Modules/*/DevHost ios-tests ios-ui-tests; do
    find "$dir" -name '*.swift' -print0 | xargs -0 -n 100 sh -c 'if [ "$#" -gt 0 ]; then swiftc -frontend -parse -target arm64-apple-ios17.0 "$@"; fi' _
done
find ios -name Modules -prune -o -name '*.swift' -print0 | xargs -0 swiftc -frontend -parse -target arm64-apple-ios17.0
echo 'PASS: Swift syntax for iOS target. Apple SDK compilation remains separate.'
