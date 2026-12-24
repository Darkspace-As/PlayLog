import Foundation

@main enum HTTPSChecks {
    static func main() async throws {
        let root = CommandLine.arguments[1]
        func mailbox(_ path: String, lane: CloudLane = .games) -> CloudMailbox {
            let account = CloudAccount(lane: lane, grant: UUID(), binding: Data([1]), directory: root + path + "/",
                username: "fixture", access: "testing", passphrase: "synthetic-passphrase")
            return CloudMailbox(account: account, limit: 256, transport: CloudHTTPS())
        }
        func reject(_ failure: CloudFailure, _ work: () async throws -> Void) async throws {
            do { try await work(); fatalError("unexpected success") }
            catch let error as CloudFailure { precondition(error == failure) }
        }
        for bad in ["http://example.invalid/", "https://user@localhost/", root + "../",
                    root + "%2e%2e/", root + "a%2fb/", root + "x?query/", root + "x#fragment/",
                    root + "two//paths/", root + "%0d/", root + "no-trailing-slash"] {
            let account = CloudAccount(lane: .books, grant: UUID(), binding: Data([0]), directory: bad,
                username: "x", access: "y", passphrase: "synthetic-passphrase")
            precondition((try? account.endpoint()) == nil)
        }
        let box = mailbox("ok")
        let first = try await box.fetch()
        precondition(first == nil)
        let a = Data("opaque-1".utf8), b = Data("opaque-2".utf8)
        try await box.put(a, replacing: nil)
        try await reject(.stale) { try await box.put(b, replacing: nil) }
        let before = try await box.fetch()!
        precondition(before.bytes == a)
        try await box.put(b, replacing: before)
        try await reject(.stale) { try await box.put(a, replacing: before) }
        let after = try await box.fetch()!
        precondition(after.bytes == b && before.tag != after.tag)
        let other = try await mailbox("ok", lane: .books).fetch()
        precondition(other == nil)
        let recheck = mailbox("conditional")
        let firstCopy = try await recheck.fetch(allowReuse: true)!
        let same = try await recheck.fetch(revalidating: firstCopy, allowReuse: true)!
        precondition(same.tag == firstCopy.tag && same.bytes == firstCopy.bytes && same.reusable)
        let newGrant = mailbox("conditional")
        let another = try await newGrant.fetch(revalidating: firstCopy, allowReuse: true)!
        precondition(another.grant != firstCopy.grant)
        try await reject(.incompatible) { try await newGrant.put(b, replacing: firstCopy) }
        let privateBox = mailbox("no-store")
        let noStore = try await privateBox.fetch(allowReuse: true)!
        precondition(!noStore.reusable)
        _ = try await privateBox.fetch(revalidating: noStore, allowReuse: true)
        try await reject(.incompatible) { _ = try await mailbox("unsolicited").fetch(allowReuse: true) }
        for path in ["bad-304", "invalid-200", "weak-304"] {
            let unsafe = mailbox(path)
            let original = try await unsafe.fetch(allowReuse: true)!
            try await reject(.incompatible) { _ = try await unsafe.fetch(revalidating: original, allowReuse: true) }
        }
        for path in ["weak", "missing", "multiple", "redirect", "large", "stream", "partial", "encoded"] {
            try await reject(.incompatible) { _ = try await mailbox(path).fetch() }
        }
        try await reject(.authentication) { _ = try await mailbox("auth").fetch() }
        try await reject(.temporary) { _ = try await mailbox("busy").fetch() }
        try await reject(.temporary) { _ = try await mailbox("invalid-delay").fetch() }
        let now = Date(timeIntervalSince1970: 1_735_689_600)
        for value in ["0", "-1", "+4", "0.5", "5, 6", "Wed, 01 Jan 2025 00:00:00 GMT",
                      "Thu, 01 Jan 2025 01:00:00 GMT", String(repeating: "0", count: 65)] {
            precondition(CloudRetry.parse(value, now: now) == nil)
        }
        for legacy in ["Wednesday, 01-Jan-25 01:30:00 GMT", "Wed Jan  1 01:30:00 2025"] {
            precondition(CloudRetry.parse(legacy, now: now) == now.addingTimeInterval(5400))
        }
        precondition(CloudRetry.parse(" 00120 ", now: now) == now.addingTimeInterval(120))
        precondition(CloudRetry.parse(String(repeating: "9", count: 50), now: now) == now.addingTimeInterval(86_400))
        for (path, seconds) in [("limited", 7200.0), ("later", 5400.0)] {
            for writing in [false, true] {
                do {
                    if writing { try await mailbox(path).put(b, replacing: nil) }
                    else { _ = try await mailbox(path).fetch() }
                    fatalError("missing server delay")
                } catch let delay as CloudRetry {
                    precondition(abs(delay.until.timeIntervalSinceNow - seconds) < 5)
                }
            }
        }
        try await reject(.incompatible) { try await mailbox("redirect").put(b, replacing: nil) }
        let pending = Task { try await mailbox("slow").fetch() }
        try await Task.sleep(for: .milliseconds(200))
        pending.cancel()
        do { _ = try await pending.value; fatalError("ignored cancellation") } catch is CancellationError {}
        print("PASS: scoped conditional writes, stale writers, bounded reads, redirects, revocation and cancellation")
    }
}
