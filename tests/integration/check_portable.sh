#!/usr/bin/env bash
# Local Linux regression. Browser, isolated DAV and Apple SDK checks run separately.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ $(uname -s) != Linux ]]; then
    echo 'The process recorder check requires Linux.' >&2
    exit 2
fi
for tool in python3 node swift swiftc sha256sum; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 2; }
done
python3 -c 'import psutil'
failed=()
run_check() {
    local label=$1
    shift
    echo "===== $label ====="
    if "$@"; then
        echo "OK $label"
    else
        echo "FAILED $label" >&2
        failed+=("$label")
    fi
}
search_contract() {
    cat ios/StoreSearch.swift ios-search-contract.swift | swift -
}

# Each check is independent. A failed tool must not hide other modules' results.
run_check source python3 verify_source.py --integration --recorder --performance --swift-contract
for test in game_recovery game_pc_receipts game_accounts game_peer_sync game_relay game_cloud game_folder_runner game_public_updates game_journal; do
    run_check "$test" python3 -m "tests.integration.$test"
done
run_check search search_contract
run_check navigation-inventory python3 -m tests.integration.ios_validation_plan --matrix
for scheme in PlayLog BookLogDev FilmLogDev; do
    run_check "$scheme-inventory" python3 -m tests.integration.native_evidence --scheme "$scheme"
done
run_check modules bash tests/integration/check_modules.sh
echo 'Separate checks: browser, isolated HTTPS DAV and FilmLog pairing, Xcode, devices and authorized services.'
if (( ${#failed[@]} )); then
    printf 'Incomplete: %s\n' "${failed[@]}" >&2
    exit 1
fi
echo 'PASS: local Linux regression (XCTest inventories do not execute simulator tests).'
