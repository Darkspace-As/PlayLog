import Foundation

/// The host owns wake-ups only. The module must check its own grant and
/// archive again before reading a remote object and before committing.
enum BookWake {
    static let identifier = "app.darkspace.playlog.books.refresh"
    static let logKey = "app.darkspace.shell.books.wake.v1"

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
        case completed, skipped, blocked, failed, expired, cancelled
        var successful: Bool { self == .completed || self == .skipped }
    }

    /// No timestamps of individual reads, account references, counts or provider errors.
    struct Receipt: Codable, Equatable {
        let date: Date
        let result: Result
        let failures: Int
        var earliest: Date {
            // The system may run considerably later than the requested date.
            let minutes = [30, 30, 60, 120, 240][min(4, max(0, failures))]
            return date.addingTimeInterval(Double(minutes * 60))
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
        self.status = BookWake.Status(last: BookWake.Receipt.restore(defaults.data(forKey: BookWake.logKey), now: now()))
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
        if !delivered, let queued = status.queued, queued > time, queued.timeIntervalSince(time) <= 4 * 3600 { return }
        let next = status.last?.earliest
        let date = next.flatMap { $0 > time && $0.timeIntervalSince(time) <= 4 * 3600 ? $0 : nil }
            ?? time.addingTimeInterval(1800)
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
            if gate == .locked { record(.blocked) }
            plan(gate, delivered: true)
            completion(gate != .locked)
            return nil
        }
        // Replacing a pending system request can fail. A stale delivery must
        // not bypass backoff, even if the app was relaunched in the meantime.
        let time = now()
        if let last = status.last, last.date <= time, last.earliest > time,
           last.result == .completed || last.failures > 0 {
            plan(gate, delivered: true)
            completion(true)
            return nil
        }
        let id = UUID()
        active = id
        complete = completion
        status.running = true
        // Keep the next wake scheduled even if iOS kills this process mid-run.
        plan(.ready, delivered: true)
        cutoff = Task { [weak self, budget] in
            do { try await Task.sleep(for: budget) } catch { return }
            self?.expire(id)
        }
        operationTask = Task { [weak self] in
            guard let self, active == id, !Task.isCancelled else { return }
            guard permission() == .ready, background() else { stop(id, result: .cancelled); return }
            let outcome = await operation()
            guard active == id else { return }
            finish(id, result: permission() == .ready && background() ? outcome : .cancelled)
        }
        return id
    }

    func expire(_ id: UUID) { stop(id, result: .expired) }

    private func stop(_ id: UUID, result: Result) {
        guard active == id else { return }
        operationTask?.cancel()
        finish(id, result: result)
    }

    private func record(_ result: Result) {
        let prior = status.last?.failures ?? 0
        let failures = result == .failed || result == .expired ? min(4, prior + 1) : 0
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
        record(result)
        plan(permission(), delivered: true)
        callback?(result.successful)
    }
}
