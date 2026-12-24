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

    func due(_ interval: BookWake.Interval, now: Date) -> Bool {
        guard frozen == nil else { return false }
        guard let last, last <= now else { return true }
        let receipt = BookWake.Receipt(date: last, result: .completed, failures: failures)
        return now >= receipt.earliest(interval)
    }

    mutating func conclude(_ result: Outcome, error: CloudFailure? = nil, now: Date) {
        last = now
        outcome = result
        if result == .waiting || result == .uploaded {
            failures = 0
            frozen = nil
        } else if let error {
            failures = min(4, failures + 1)
            if error != .temporary && error != .stale { frozen = error }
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
    private let defaults: UserDefaults
    private let lock = NSLock()
    private var valid = true

    init(lane: CloudLane, grant: UUID, defaults: UserDefaults = .standard) {
        self.lane = lane
        self.grant = grant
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
              CloudConsent.read(lane, in: defaults)?.grant == grant else { throw CancellationError() }
    }
}
