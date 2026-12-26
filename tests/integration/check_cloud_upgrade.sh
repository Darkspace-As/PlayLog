#!/usr/bin/env bash
# Exercise the old encoder against the original reader and the checked-out client.
# No Keychain, cloud service, live preferences or real credentials are used.
set -euo pipefail
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
prior=477dc579b1a7b9a6df9448f9ce94fac0e8a6191f
current=9e09d51c839af67fb9f03a487e08840e580fff64
sources=(ios/AppShell/{AutomaticChecks,ModuleRegistry,BookWake,CloudMailbox,CloudConsent}.swift)
cat > "$scratch/Check.swift" <<'SWIFT'
import Foundation

@main @MainActor enum CheckUpgrade {
    static func main() throws {
        let domain = "playlog.synthetic.upgrade." + UUID().uuidString
        let suite = UserDefaults(suiteName: domain)!
        defer { suite.removePersistentDomain(forName: domain) }
        let archive = URL(fileURLWithPath: CommandLine.arguments[1])
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var samples = [Data]()
        #if !PRIOR
        let originals = try JSONDecoder().decode([Data].self, from: Data(contentsOf: archive))
        #endif
        for lane in CloudLane.allCases {
            for cellular: Bool? in [nil, false] {
                for seen in [false, true] {
                    for level in 0...4 {
                        for reason: CloudFailure? in [nil, .authentication, .conflict] {
                            defer { suite.removeObject(forKey: lane.service) }
                            #if PRIOR
                            var record = CloudConsent(grant: UUID())
                            record.cellular = cellular
                            record.observed = seen
                            record.frozen = reason
                            record.failures = level
                            record.outcome = reason == nil ? .waiting : .failed
                            record.last = now
                            try record.save(lane, replacing: nil, in: suite)
                            samples.append(suite.data(forKey: lane.service)!)
                            #else
                            let bytes = originals[samples.count]
                            suite.set(bytes, forKey: lane.service)
                            let old = CloudConsent.read(lane, in: suite)!
                            precondition(old.cellular == cellular && old.observed == seen && old.last == now)
                            precondition(old.frozen == reason && old.failures == level && !old.automaticPaused)
                            precondition(old.lastSuccess == nil && old.lastFailure == nil && old.retryAfter == nil)
                            precondition(suite.data(forKey: lane.service) == bytes)
                            var next = old
                            next.paused = true
                            next.retryAfter = now.addingTimeInterval(18_000)
                            try next.save(lane, replacing: old, in: suite)
                            let reopened = CloudConsent.read(lane, in: suite)!
                            precondition(reopened == next && reopened.grant == old.grant && !reopened.due(.halfHour, now: now))
                            next.paused = nil
                            try next.save(lane, replacing: reopened, in: suite)
                            precondition(next.earliest(.halfHour, now: now) == (reason == nil ? next.retryAfter : nil))
                            do { try old.save(lane, replacing: old, in: suite); fatalError("stale receipt") }
                            catch CloudFailure.configuration {}
                            suite.set(bytes.dropLast(), forKey: lane.service)
                            precondition(CloudConsent.read(lane, in: suite) == nil)
                            samples.append(bytes)
                            #endif
                        }
                    }
                }
            }
        }
        precondition(samples.count == 180)
        #if PRIOR
        try JSONEncoder().encode(samples).write(to: archive, options: .withoutOverwriting)
        #else
        print("PASS: 180 prior cloud receipts across three lanes, pause, retry dates, stale writers and truncation")
        #endif
    }
}
SWIFT
for revision in "$prior" "$current" HEAD; do
    echo "Checking cloud receipt code at $(git rev-parse "$revision")"
    git archive "$revision" -- "${sources[@]}" | tar -xf - -C "$scratch"
    flags=()
    if [[ $revision == "$prior" ]]; then flags+=(-DPRIOR); fi
    (
        cd "$scratch"
        swiftc -warnings-as-errors "${flags[@]}" "${sources[@]}" Check.swift -o check
        ./check "$scratch/receipts.json"
    )
done
