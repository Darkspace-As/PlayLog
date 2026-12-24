import Foundation

/// The host owns wake-ups only. The module must check its own grant and
/// archive again before reading a remote object and before committing.
enum BookWake {
    static let identifier = "app.darkspace.playlog.books.refresh"
    static let logKey = "app.darkspace.shell.books.wake.v1"

    static let intervalKey = "app.darkspace.shell.books.interval.v1"
    enum Interval: Int, CaseIterable {
        case halfHour = 30, twoHours = 120, sixHours = 360, daily = 1440
        var seconds: TimeInterval { TimeInterval(rawValue * 60) }

        static func read(_ defaults: UserDefaults) -> Self {
            guard let value = defaults.object(forKey: intervalKey) else { return .halfHour }
            guard let raw = value as? Int, let interval = Self(rawValue: raw) else { return .daily }
            return interval
        }
    }

    enum Gate: Equatable {
        case unsupported, restricted, invalid, disabled, paused, unauthorized, locked, ready
    }

    static func permission(registered: Bool, systemAllows: Bool, preferences: Data?,
                           checks: AutomaticChecks, protectedData: Bool, grant: () -> Bool?) -> Gate {
        guard registered else { return .unsupported }
        guard systemAllows else { return .restricted }
        guard let selection = ShellPreferences.validated(preferences), !checks.needsRepair else { return .invalid }
        guard selection.enabled(.books) else { return .disabled }
        guard !checks.pauseAll, !checks.paused.contains(.books) else { return .paused }
        guard protectedData, let enabled = grant() else { return .locked }
        return enabled ? .ready : .unauthorized
    }

    enum Result: String, Codable {
        case completed, skipped, blocked, failed, expired, cancelled, interrupted
        var successful: Bool { self == .completed || self == .skipped }
    }

    /// No timestamps of individual reads, account references, counts or provider errors.
    struct Receipt: Codable, Equatable {
        let date: Date
        let result: Result
        let failures: Int
        func earliest(_ interval: Interval) -> Date {
            // The system may run considerably later than the requested date.
            let minutes = [30, 30, 60, 120, 240][min(4, max(0, failures))]
            return date.addingTimeInterval(max(interval.seconds, Double(minutes * 60)))
        }

        static func restore(_ bytes: Data?, now: Date) -> Self? {
            guard let bytes, bytes.count <= 512,
                  let saved = try? JSONDecoder().decode(Self.self, from: bytes),
                  (0...4).contains(saved.failures), saved.date <= now,
                  now.timeIntervalSince(saved.date) < 7 * 86400 else { return nil }
            return saved
        }
    }

    struct Status: Equatable {
        var gate: Gate = .unsupported
        var running = false
        var draining = false
        var interval: Interval = .halfHour
        var queued: Date?
        var submissionFailed = false
        var last: Receipt?
    }
}

/// Main-actor isolation makes duplicate delivery, cancellation, expiry and
/// a late callback mutually exclusive. The iOS bridge only owns the OS task.
@MainActor final class BookWakeDriver {
    typealias Result = BookWake.Result
    private let defaults: UserDefaults
    private let now: () -> Date
    private let permission: () -> BookWake.Gate
    private let background: () -> Bool
    private let submit: (Date) throws -> Void
    private let unschedule: () -> Void
    private let operation: @MainActor () async -> Result
    private let budget: Duration
    private var operationTask: Task<Void, Never>?
    private var cutoff: Task<Void, Never>?
    private var active: UUID?
    private var executing: UUID?
    private var complete: ((Bool) -> Void)?
    private(set) var status: BookWake.Status
    var publish: (BookWake.Status) -> Void = { _ in }

    init(defaults: UserDefaults, now: @escaping () -> Date = Date.init,
         permission: @escaping () -> BookWake.Gate, background: @escaping () -> Bool,
         submit: @escaping (Date) throws -> Void, unschedule: @escaping () -> Void,
         budget: Duration = .seconds(20), operation: @escaping @MainActor () async -> Result) {
        self.defaults = defaults
        self.now = now
        self.permission = permission
        self.background = background
        self.submit = submit
        self.unschedule = unschedule
        self.operation = operation
        self.budget = budget
        self.status = BookWake.Status(interval: BookWake.Interval.read(defaults),
            last: BookWake.Receipt.restore(defaults.data(forKey: BookWake.logKey), now: now()))
    }

    /// A stale picker in another window must not silently shorten a newer interval.
    @discardableResult
    func setInterval(_ interval: BookWake.Interval, seen: BookWake.Interval) -> Bool {
        let actual = BookWake.Interval.read(defaults)
        let allowed = actual == seen && status.interval == seen
        if allowed { defaults.set(interval.rawValue, forKey: BookWake.intervalKey) }
        status.interval = BookWake.Interval.read(defaults)
        status.queued = nil
        reconcile()
        return allowed && status.interval == interval
    }

    /// Call on aggregate scene transitions, host changes and module revocation.
    func reconcile(invalidate: Bool = false) {
        let gate = permission()
        if let id = active, invalidate || gate != .ready || !background() {
            stop(id, result: gate == .locked ? .blocked : .cancelled)
            return
        }
        plan(gate)
    }

    private func plan(_ gate: BookWake.Gate, delivered: Bool = false) {
        status.gate = gate
        status.submissionFailed = false
        defer { publish(status) }
        if gate == .locked && !delivered {
            // Unknown Keychain state must neither create a new job nor destroy a pending one.
            return
        }
        guard gate == .ready || gate == .locked else {
            unschedule()
            status.queued = nil
            if gate == .unauthorized || gate == .disabled {
                defaults.removeObject(forKey: BookWake.logKey)
                status.last = nil
            }
            return
        }
        let time = now()
        let interval = status.interval
        let bound = max(interval.seconds, 4 * 3600)
        if !delivered, let queued = status.queued, queued > time, queued.timeIntervalSince(time) <= bound { return }
        let next = status.last?.earliest(interval)
        let date = next.flatMap { $0 > time && $0.timeIntervalSince(time) <= bound ? $0 : nil }
            ?? time.addingTimeInterval(interval.seconds)
        do {
            try submit(date)
            status.queued = date
        } catch {
            status.queued = nil
            status.submissionFailed = true
        }
    }

    @discardableResult
    func deliver(completion: @escaping (Bool) -> Void) -> UUID? {
        guard active == nil else { completion(false); return nil }
        status.queued = nil
        let gate = permission()
        guard gate == .ready, background() else {
            // An early delivery while locked cannot erase a previous failure or delay its retry.
            if gate == .locked, !waiting(at: now()) { record(.blocked) }
            plan(gate, delivered: true)
            completion(gate != .locked)
            return nil
        }
        // Replacing a pending system request can fail. A stale delivery must
        // not bypass backoff, even if the app was relaunched in the meantime.
        if executing != nil || waiting(at: now()) {
            plan(gate, delivered: true)
            completion(true)
            return nil
        }
        let id = UUID()
        active = id
        complete = completion
        status.running = true
        // Reserve the interval before any I/O. A cold launch can see an unfinished run.
        // The actual outcome replaces the reservation without counting a second failure.
        let reservation = BookWake.Receipt(date: now(), result: .interrupted,
                                           failures: min(4, (status.last?.failures ?? 0) + 1))
        defaults.set(try? JSONEncoder().encode(reservation), forKey: BookWake.logKey)
        // Keep the next wake scheduled even if iOS kills this process mid-run.
        plan(.ready, delivered: true)
        cutoff = Task { [weak self, budget] in
            do { try await Task.sleep(for: budget) } catch { return }
            self?.expire(id)
        }
        operationTask = Task { [weak self] in
            guard let self, active == id, !Task.isCancelled else { return }
            guard permission() == .ready, background() else { stop(id, result: .cancelled); return }
            executing = id
            let outcome = await operation()
            executing = nil
            guard active == id else {
                status.draining = false
                publish(status)
                return
            }
            finish(id, result: permission() == .ready && background() ? outcome : .cancelled)
        }
        return id
    }

    private func waiting(at time: Date) -> Bool {
        guard let last = status.last, last.date <= time, last.earliest(status.interval) > time else { return false }
        return last.result.successful || last.failures > 0
    }

    func expire(_ id: UUID) { stop(id, result: .expired) }

    private func stop(_ id: UUID, result: Result) {
        guard active == id else { return }
        operationTask?.cancel()
        finish(id, result: result)
    }

    private func record(_ result: Result) {
        let prior = status.last?.failures ?? 0
        let failures: Int
        switch result {
        case .failed, .expired, .interrupted: failures = min(4, prior + 1)
        case .blocked, .cancelled: failures = prior
        case .completed, .skipped: failures = 0
        }
        let receipt = BookWake.Receipt(date: now(), result: result, failures: failures)
        status.last = receipt
        defaults.set(try? JSONEncoder().encode(receipt), forKey: BookWake.logKey)
    }

    private func finish(_ id: UUID, result: Result) {
        guard active == id else { return }
        let callback = complete
        complete = nil
        active = nil
        operationTask = nil
        cutoff?.cancel()
        cutoff = nil
        status.running = false
        status.draining = executing == id
        record(result)
        plan(permission(), delivered: true)
        callback?(result.successful)
    }
}
