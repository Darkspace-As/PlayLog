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

        static func read(_ defaults: UserDefaults, key: String = BookWake.intervalKey) -> Self {
            guard let value = defaults.object(forKey: key) else { return .halfHour }
            guard let raw = value as? Int, let interval = Self(rawValue: raw) else { return .daily }
            return interval
        }
    }

    enum Gate: Equatable {
        case unsupported, restricted, invalid, disabled, paused, unauthorized, locked, waitingForReview, ready
    }

    static func permission(module: ModuleID = .books, registered: Bool, systemAllows: Bool, preferences: Data?,
                           checks: AutomaticChecks, protectedData: Bool, grant: () -> Bool?) -> Gate {
        guard registered else { return .unsupported }
        guard systemAllows else { return .restricted }
        guard let selection = ShellPreferences.validated(preferences), !checks.needsRepair else { return .invalid }
        guard selection.enabled(module) else { return .disabled }
        guard !checks.pauseAll, !checks.paused.contains(module) else { return .paused }
        guard protectedData, let enabled = grant() else { return .locked }
        return enabled ? .ready : .unauthorized
    }

    enum Result: String, Codable {
        case completed, skipped, blocked, failed, expired, cancelled, interrupted, deferred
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
        var waitingForArchive = false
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
    private let logKey: String
    private let intervalKey: String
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
    private var waiters = [UUID: CheckedContinuation<Void, Never>]()
    private var complete: ((Bool) -> Void)?
    private(set) var status: BookWake.Status
    var publish: (BookWake.Status) -> Void = { _ in }

    init(defaults: UserDefaults, job: WakeJob = .reading, now: @escaping () -> Date = Date.init,
         permission: @escaping () -> BookWake.Gate, background: @escaping () -> Bool,
         submit: @escaping (Date) throws -> Void, unschedule: @escaping () -> Void,
         budget: Duration = .seconds(20), operation: @escaping @MainActor () async -> Result) {
        self.defaults = defaults
        logKey = job.logKey
        intervalKey = job.intervalKey
        self.now = now
        self.permission = permission
        self.background = background
        self.submit = submit
        self.unschedule = unschedule
        self.operation = operation
        self.budget = budget
        self.status = BookWake.Status(interval: BookWake.Interval.read(defaults, key: intervalKey),
            last: BookWake.Receipt.restore(defaults.data(forKey: logKey), now: now()))
    }

    /// A stale picker in another window must not silently shorten a newer interval.
    @discardableResult
    func setInterval(_ interval: BookWake.Interval, seen: BookWake.Interval) -> Bool {
        let actual = BookWake.Interval.read(defaults, key: intervalKey)
        let allowed = actual == seen && status.interval == seen
        if allowed { defaults.set(interval.rawValue, forKey: intervalKey) }
        status.interval = BookWake.Interval.read(defaults, key: intervalKey)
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
                defaults.removeObject(forKey: logKey)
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
    func deliver(after sibling: BookWakeDriver? = nil, completion: @escaping (Bool) -> Void) -> UUID? {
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
        // Time spent queued for a sibling is not a provider failure. Record
        // interrupted work only when a provider can actually start.
        status.waitingForArchive = sibling != nil
        reserve(queued: status.waitingForArchive)
        // Keep the next wake scheduled even if iOS kills this process mid-run.
        plan(.ready, delivered: true)
        cutoff = Task { [weak self, budget] in
            do { try await Task.sleep(for: budget) } catch { return }
            self?.expire(id)
        }
        operationTask = Task { [weak self] in
            guard let self, active == id, !Task.isCancelled else { return }
            if let sibling {
                await sibling.waitForIdle()
                guard active == id, !Task.isCancelled else { return }
            }
            guard permission() == .ready, background() else { stop(id, result: .cancelled); return }
            if status.waitingForArchive {
                status.waitingForArchive = false
                reserve(queued: false)
                publish(status)
            }
            executing = id
            let outcome = await operation()
            executing = nil
            guard active == id else {
                status.draining = false
                resumeIfIdle()
                publish(status)
                return
            }
            // A successful review-only fetch consumes the last eligible wake.
            // Keep its success receipt while withdrawing future requests.
            let gate = permission()
            let accepted = gate == .ready || (gate == .waitingForReview && outcome == .completed)
            finish(id, result: accepted && background() ? outcome : .cancelled)
        }
        return id
    }

    private func reserve(queued: Bool) {
        let prior = status.last?.failures ?? 0
        let reservation = BookWake.Receipt(date: now(), result: queued ? .deferred : .interrupted,
                                           failures: queued ? prior : min(4, prior + 1))
        defaults.set(try? JSONEncoder().encode(reservation), forKey: logKey)
    }

    // A provider can ignore cancellation while committing. Wait for its real
    // exit, without waking the process every 40 ms or holding a polling timer.
    private func waitForIdle() async {
        let token = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled || (!status.running && !status.draining) { continuation.resume() }
                else { waiters[token] = continuation }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.waiters.removeValue(forKey: token)?.resume() }
        }
    }

    private func resumeIfIdle() {
        guard !status.running && !status.draining else { return }
        let ready = waiters
        waiters.removeAll()
        for waiter in ready.values { waiter.resume() }
    }

    private func waiting(at time: Date) -> Bool {
        guard let last = status.last, last.date <= time, last.earliest(status.interval) > time else { return false }
        return last.result.successful || last.failures > 0
    }

    func expire(_ id: UUID) { stop(id, result: status.waitingForArchive ? .deferred : .expired) }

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
        case .blocked, .cancelled, .deferred: failures = prior
        case .completed, .skipped: failures = 0
        }
        let receipt = BookWake.Receipt(date: now(), result: result, failures: failures)
        status.last = receipt
        defaults.set(try? JSONEncoder().encode(receipt), forKey: logKey)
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
        status.waitingForArchive = false
        status.draining = executing == id
        resumeIfIdle()
        record(result)
        plan(permission(), delivered: true)
        callback?(result.successful)
    }
}

enum WakeJob: String, CaseIterable, Sendable {
    case reading, film, gameCloud, bookCloud, filmCloud
    var module: ModuleID {
        switch self {
        case .reading, .bookCloud: return .books
        case .gameCloud: return .games
        case .film, .filmCloud: return .film
        }
    }
    var sibling: WakeJob? {
        switch self {
        case .reading: .bookCloud
        case .bookCloud: .reading
        case .film: .filmCloud
        case .filmCloud: .film
        case .gameCloud: nil
        }
    }
    var dueKey: String { logKey + ".due" }
    var logKey: String {
        self == .reading ? BookWake.logKey : "app.darkspace.shell.\(rawValue).wake.v1"
    }
    var intervalKey: String {
        self == .reading ? BookWake.intervalKey : "app.darkspace.shell.\(rawValue).interval.v1"
    }
}

/// iOS allows one pending refresh request per app. Combine dates, never
/// credentials, outcomes or backoff. One delivery gets exactly one reply.
@MainActor final class WakePool {
    typealias Submit = (Date) throws -> Void
    private var requests = [WakeJob: Date]()
    private var submitted: Date?
    private var active = [WakeJob: UUID]()
    private var batch: UUID?
    private var remaining = Set<WakeJob>()
    private var followers = Set<WakeJob>()
    private var success = true
    private var reply: ((Bool) -> Void)?
    private let submit: Submit
    private let cancel: () -> Void
    private let defaults: UserDefaults
    private let now: () -> Date
    private let gate: (WakeJob) -> BookWake.Gate
    private let background: () -> Bool
    private let operation: @MainActor (WakeJob) async -> BookWake.Result
    private(set) var drivers = [WakeJob: BookWakeDriver]()
    private(set) var submissionFailed = false
    var publish: (WakeJob, BookWake.Status) -> Void = { _, _ in }
    // The foreground may update a cloud receipt after a background request
    // was reserved. Keep the reservation separate from that moving lower bound.
    var notBefore: (WakeJob, Date) -> Date? = { _, _ in nil }

    private func effectiveDate(_ job: WakeJob, at time: Date) -> Date? {
        guard let reserved = requests[job] else { return nil }
        guard let limit = notBefore(job, time), limit > time,
              limit.timeIntervalSince(time) <= 86_400 else { return reserved }
        return max(reserved, limit)
    }

    init(defaults: UserDefaults, now: @escaping () -> Date = Date.init,
         gate: @escaping (WakeJob) -> BookWake.Gate, background: @escaping () -> Bool,
         submit: @escaping Submit, cancel: @escaping () -> Void,
         operation: @escaping @MainActor (WakeJob) async -> BookWake.Result) {
        self.defaults = defaults
        self.now = now
        self.gate = gate
        self.background = background
        self.submit = submit
        self.cancel = cancel
        self.operation = operation
        for job in WakeJob.allCases {
            // Preserve first-run minimum intervals across early system wakes and relaunches.
            if let saved = defaults.object(forKey: job.dueKey) as? Date,
               saved.timeIntervalSince(now()) <= 86400 { requests[job] = saved }
            let driver = BookWakeDriver(defaults: defaults, job: job, now: now,
                permission: { gate(job) }, background: background,
                submit: { [weak self] date in
                    guard let self else { return }
                    if self.batch == nil, self.requests[job] != nil { return }
                    self.requests[job] = date
                    defaults.set(date, forKey: job.dueKey)
                },
                unschedule: { [weak self] in
                    self?.requests.removeValue(forKey: job)
                    defaults.removeObject(forKey: job.dueKey)
                },
                operation: { await operation(job) })
            driver.publish = { [weak self] status in self?.show(job, status) }
            drivers[job] = driver
        }
    }

    private func show(_ job: WakeJob, _ status: BookWake.Status) {
        var visible = status
        // A cold launch recomputes the nominal interval, but any earlier
        // reservation retained by the pool still owns the actual deadline.
        visible.queued = effectiveDate(job, at: now())
        visible.submissionFailed = submissionFailed && requests[job] != nil
        publish(job, visible)
    }

    private func schedule() {
        let time = now()
        if let date = requests.keys.compactMap({ effectiveDate($0, at: time) }).min() {
            if submitted != date || submissionFailed {
                do {
                    try submit(date)
                    submitted = date
                    submissionFailed = false
                } catch { submissionFailed = true }
            }
        } else if !drivers.values.contains(where: { $0.status.gate == .locked }) {
            cancel()
            submitted = nil
            submissionFailed = false
        }
        for (job, driver) in drivers { show(job, driver.status) }
    }

    func reconcile(invalidate: Set<WakeJob> = []) {
        for (job, driver) in drivers { driver.reconcile(invalidate: invalidate.contains(job)) }
        schedule()
    }

    func setInterval(_ interval: BookWake.Interval, seen: BookWake.Interval, for job: WakeJob) -> Bool {
        if drivers[job]?.status.interval == seen {
            requests.removeValue(forKey: job)
            defaults.removeObject(forKey: job.dueKey)
            submitted = nil
        }
        let changed = drivers[job]?.setInterval(interval, seen: seen) == true
        schedule()
        return changed
    }

    @discardableResult
    func deliver(_ completion: @escaping (Bool) -> Void) -> UUID? {
        guard batch == nil else { completion(false); return nil }
        let id = UUID()
        batch = id
        submitted = nil
        success = true
        let time = now()
        let due = WakeJob.allCases.filter { job in
            if let date = effectiveDate(job, at: time) { return date <= time }
            return false
        }
        remaining = Set(due)
        followers.removeAll()
        // Capture one order before any driver starts. Rotate on the next
        // simultaneous wake, even after a cold start or an iOS expiration.
        for first in [WakeJob.reading, .film] {
            guard let second = first.sibling, remaining.contains(first), remaining.contains(second) else { continue }
            let key = first.logKey + ".next"
            let follower = defaults.string(forKey: key) == second.rawValue ? first : second
            followers.insert(follower)
            defaults.set(follower.rawValue, forKey: key)
        }
        if due.isEmpty {
            batch = nil
            reconcile()
            completion(true)
            return nil
        }
        reply = completion
        for job in due {
            let sibling = job.sibling.flatMap { drivers[$0] }
            let wait = followers.contains(job) || sibling?.status.draining == true
            let token = drivers[job]?.deliver(after: wait ? sibling : nil) { [weak self] ok in
                self?.finished(job, id, ok)
            }
            if let token { active[job] = token }
        }
        // The reservation survives a process kill even before the first provider answers.
        schedule()
        return batch
    }

    private func finished(_ job: WakeJob, _ id: UUID, _ ok: Bool) {
        guard batch == id, remaining.remove(job) != nil else { return }
        active.removeValue(forKey: job)
        success = success && ok
        guard remaining.isEmpty else { return }
        batch = nil
        let callback = reply
        reply = nil
        schedule()
        callback?(success)
    }

    func expire(_ id: UUID) {
        guard id == batch else { return }
        for (job, token) in Array(active) { drivers[job]?.expire(token) }
    }
}
