import Foundation

/// Stored locally, separately per application. No path, credentials,
/// exchange contents or device identities belong in this receipt.
struct CloudConsent: Codable, Equatable, Sendable {
    enum Outcome: String, Codable, Sendable { case uploading, uploaded, waiting, failed, cancelled }
    let grant: UUID
    var observed = false
    var frozen: CloudFailure?
    var last: Date?
    var outcome: Outcome?
    var failures = 0
    // Missing in earlier grants. Preserve the original network policy.
    var cellular: Bool?
    // Both optional fields are omitted in legacy receipts. An explicit
    // pause affects automatic exchange, not manually requested recovery.
    var paused: Bool?
    var automaticPaused: Bool { paused == true }
    var retryAfter: Date?
    var lastSuccess: Date?
    var lastFailure: CloudFailure?
    var lastAutomatic: Bool?

    func serverDeadline(now: Date) -> Date? {
        guard let date = retryAfter, date > now, date.timeIntervalSince(now) <= 86_400 else { return nil }
        return date
    }

    var allowsCellular: Bool { cellular ?? true }

    static func read(_ lane: CloudLane, in defaults: UserDefaults = .standard) -> Self? {
        guard let data = defaults.data(forKey: lane.service), data.count <= 1024,
              let record = try? JSONDecoder().decode(Self.self, from: data),
              (0...4).contains(record.failures), data == record.encoded() else { return nil }
        return record
    }

    private func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(self)
    }

    @MainActor func save(_ lane: CloudLane, replacing prior: Self?, in defaults: UserDefaults = .standard) throws {
        guard Self.read(lane, in: defaults) == prior,
              prior != nil || defaults.object(forKey: lane.service) == nil,
              let data = encoded() else { throw CloudFailure.configuration }
        defaults.set(data, forKey: lane.service)
        guard Self.read(lane, in: defaults) == self else { throw CloudFailure.configuration }
    }

    func earliest(_ interval: BookWake.Interval, now: Date) -> Date? {
        guard frozen == nil, !automaticPaused else { return nil }
        let floor = serverDeadline(now: now) ?? now
        guard let last, last <= now else { return floor }
        let receipt = BookWake.Receipt(date: last, result: .completed, failures: failures)
        return max(floor, receipt.earliest(interval))
    }

    func due(_ interval: BookWake.Interval, now: Date) -> Bool {
        guard let next = earliest(interval, now: now) else { return false }
        return next <= now
    }

    mutating func conclude(_ result: Outcome, error: CloudFailure? = nil, now: Date) {
        last = now
        outcome = result
        if serverDeadline(now: now) == nil { retryAfter = nil }
        if result == .waiting || result == .uploaded {
            lastSuccess = now
            lastFailure = nil
            failures = 0
            frozen = nil
        } else if let error {
            lastFailure = error
            failures = min(4, failures + 1)
            if error != .temporary && error != .stale && error != .localChange { frozen = error }
        }
    }
}

extension CloudLane {
    var job: WakeJob {
        switch self {
        case .games: .gameCloud
        case .books: .bookCloud
        case .film: .filmCloud
        }
    }
    func permitted(in defaults: UserDefaults = .standard) -> Bool {
        guard let state = ShellPreferences.validated(defaults.data(forKey: ShellPreferences.storageKey)),
              state.enabled(job.module) else { return false }
        let policy = AutomaticChecks(stored: defaults.object(forKey: AutomaticChecks.key))
        return !policy.needsRepair && !policy.pauseAll && !policy.paused.contains(job.module)
    }
}

/// A running request has one revocable lease, never an account-wide flag.
/// The module also calls this synchronously inside its write transaction.
final class CloudPermit: @unchecked Sendable {
    private let lane: CloudLane
    private let grant: UUID
    private let allowsCellular: Bool
    private let automatic: Bool
    private let defaults: UserDefaults
    private let lock = NSLock()
    private var valid = true

    init(lane: CloudLane, grant: UUID, automatic: Bool = false, defaults: UserDefaults = .standard) {
        self.automatic = automatic
        self.lane = lane
        self.grant = grant
        self.allowsCellular = CloudConsent.read(lane, in: defaults)?.allowsCellular ?? false
        self.defaults = defaults
    }

    func cancel() {
        lock.lock()
        valid = false
        lock.unlock()
    }

    func check() throws {
        try Task.checkCancellation()
        lock.lock()
        defer { lock.unlock() }
        guard valid, lane.permitted(in: defaults),
              let consent = CloudConsent.read(lane, in: defaults), consent.grant == grant,
              !automatic || (!consent.automaticPaused && consent.frozen == nil),
              !allowsCellular || consent.allowsCellular else { throw CancellationError() }
    }
}
