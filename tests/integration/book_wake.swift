import Foundation

@main @MainActor struct CheckBookWake {
    @MainActor final class Harness {
        let suite = "playlog.test." + UUID().uuidString
        lazy var settings = UserDefaults(suiteName: suite)!
        var time = Date(timeIntervalSince1970: 1_800_000_000)
        var gate = BookWake.Gate.ready
        var background = true
        var refused = false
        var requests: [Date] = []
        var cancelled = 0
        var runs = 0
        var replies: [Bool] = []
        var answer = BookWake.Result.completed
        var wait = false
        var linger = false
        var release: CheckedContinuation<Void, Never>?
        var observedCancellation = false
        var budget = Duration.seconds(20)

        lazy var driver = makeDriver()

        private func makeDriver() -> BookWakeDriver {
            BookWakeDriver(
                defaults: settings, now: { [unowned self] in time },
                permission: { [unowned self] in gate },
                background: { [unowned self] in background },
                submit: { [unowned self] date in
                    if refused { throw CocoaError(.fileWriteNoPermission) }
                    requests.append(date)
                },
                unschedule: { [unowned self] in cancelled += 1 },
                budget: budget,
                operation: { [unowned self] in
                    runs += 1
                    if wait {
                        do { try await Task.sleep(for: .seconds(5)) }
                        catch { observedCancellation = true }
                    }
                    if linger { await withCheckedContinuation { release = $0 } }
                    return answer // A provider can return success even after cancellation.
                })
        }

        @discardableResult func send() -> UUID? {
            driver.deliver { [unowned self] in replies.append($0) }
        }
        func clear() { settings.removePersistentDomain(forName: suite) }
    }

    static func until(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(2))
        }
        fatalError("Expected the driver to make progress")
    }

    static func main() async throws {
        try await multiplexed()
        try await pairedJobs()
        try await deferredSibling()
        try await serverDeadline()
        try await stagedReview()
        var combinations = 0
        for bits in 0..<128 {
            func set(_ bit: Int) -> Bool { (bits & (1 << bit)) != 0 }
            var preferences = ShellPreferences()
            preferences.setEnabled(set(2), for: .books)
            var checks = AutomaticChecks()
            if set(3) { checks = AutomaticChecks(stored: checks.updating(.pause(nil), seen: checks)) }
            if set(4) { checks = AutomaticChecks(stored: checks.updating(.pause(.books), seen: checks)) }
            let shared = try JSONEncoder().encode(preferences)
            var consultations = 0
            let gate = BookWake.permission(registered: set(0), systemAllows: set(1), preferences: shared,
                                           checks: checks, protectedData: set(5)) {
                consultations += 1
                return set(6)
            }
            let mayConsult = set(0) && set(1) && set(2) && !set(3) && !set(4) && set(5)
            precondition(consultations == (mayConsult ? 1 : 0))
            precondition((gate == .ready) == (mayConsult && set(6)))
            combinations += 1
        }
        let normal = try JSONEncoder().encode(ShellPreferences())
        let bad = String(decoding: normal, as: UTF8.self).replacingOccurrences(of: "{", with: "{\"last\":\"books\",")
        for bytes: Data? in [nil, Data(), Data(bad.utf8), Data(repeating: 0, count: 4097)] {
            let gate = BookWake.permission(registered: true, systemAllows: true, preferences: bytes,
                                           checks: .init(), protectedData: true) { fatalError() }
            precondition(gate == .invalid)
        }
        precondition(BookWake.permission(registered: true, systemAllows: true, preferences: normal,
                                         checks: .init(), protectedData: true) { nil } == .locked)
        precondition(BookWake.permission(registered: true, systemAllows: true, preferences: normal,
                                         checks: .init(stored: "bad"), protectedData: true) { fatalError() } == .invalid)
        print("PASS: \(combinations) background permission combinations, protected data and corrupt preferences")
        let host = Harness()
        defer { host.clear() }
        host.gate = .locked
        host.driver.reconcile()
        precondition(host.requests.isEmpty && host.cancelled == 0)
        precondition(host.send() == nil && host.replies == [false] && host.requests.count == 1)
        host.gate = .paused
        host.driver.reconcile()
        precondition(host.driver.status.queued == nil && host.cancelled == 1)
        for gate in [BookWake.Gate.invalid, .unauthorized, .disabled, .restricted, .unsupported, .paused] {
            host.gate = gate
            precondition(host.send() == nil && host.driver.status.queued == nil)
        }
        host.gate = .ready
        host.refused = true
        host.driver.reconcile()
        precondition(host.driver.status.submissionFailed)
        host.refused = false
        host.driver.reconcile()
        host.driver.reconcile()
        precondition(!host.driver.status.submissionFailed && host.requests.count == 2)
        host.background = false
        precondition(host.send() == nil && host.runs == 0)
        host.background = true
        host.replies = []
        let first = host.send()!
        precondition(host.send() == nil && host.replies == [false])
        try await until { host.replies.count == 2 }
        host.driver.expire(first)
        precondition(host.runs == 1 && host.replies == [false, true])
        precondition(host.send() == nil && host.runs == 1 && host.replies.last == true)
        print("PASS: locked deferral, disabled modules, OS refusal, foreground handoff and duplicate wakes")

        host.answer = .failed
        for delay in [30, 60, 120, 240, 240] {
            host.time = host.requests.last!
            host.send()
            try await until { !host.driver.status.running }
            precondition(host.requests.last == host.time.addingTimeInterval(Double(60 * delay)))
            precondition(host.replies.last == false)
        }
        var relaunchReplies = [Bool]()
        let restarted = BookWakeDriver(defaults: host.settings, now: { host.time },
            permission: { .ready }, background: { true },
            submit: { date in precondition(date == host.time.addingTimeInterval(4 * 3600)) },
            unschedule: { fatalError() }, operation: { fatalError("Early request escaped backoff") })
        precondition(restarted.deliver { relaunchReplies.append($0) } == nil)
        precondition(relaunchReplies == [true])
        let bytes = host.settings.data(forKey: BookWake.logKey)
        precondition(BookWake.Receipt.restore(bytes, now: host.time)?.failures == 4)
        precondition(BookWake.Receipt.restore(bytes, now: host.time.addingTimeInterval(-60)) == nil)
        precondition(BookWake.Receipt.restore(bytes, now: host.time.addingTimeInterval(8 * 86400)) == nil)
        precondition(BookWake.Receipt.restore(Data("{}".utf8), now: host.time) == nil)
        let planned = host.requests.last
        host.gate = .locked
        precondition(host.send() == nil && host.requests.last == planned)
        precondition(host.driver.status.last?.failures == 4)
        host.gate = .ready
        precondition(host.send() == nil && host.requests.last == planned)
        host.answer = .completed
        host.time = host.requests.last!
        host.send()
        try await until { !host.driver.status.running }
        precondition(host.driver.status.last?.failures == 0)
        print("PASS: bounded backoff, successful reset, clock changes and malformed diagnostic receipt")

        for interval in BookWake.Interval.allCases {
            let h = Harness()
            defer { h.clear() }
            let original = h.driver.status.interval
            precondition(h.driver.setInterval(interval, seen: original))
            precondition(h.driver.status.queued == h.time.addingTimeInterval(interval.seconds))
            precondition(BookWake.Interval.read(h.settings) == interval)
            if interval != original {
                precondition(!h.driver.setInterval(.halfHour, seen: original))
                precondition(h.driver.status.interval == interval)
            }
            h.answer = .skipped
            h.send()
            try await until { h.replies == [true] }
            h.time = h.time.addingTimeInterval(interval.seconds - 1)
            precondition(h.send() == nil && h.runs == 1)
            h.time = h.time.addingTimeInterval(1)
            h.send()
            try await until { h.runs == 2 }
            h.settings.set(-1, forKey: BookWake.intervalKey)
            precondition(!h.driver.setInterval(.halfHour, seen: .twoHours))
            precondition(h.driver.status.interval == .daily)
        }
        print("PASS: four minimum intervals, stale windows, malformed policy and skipped-check throttling")

        let blocked = Harness()
        defer { blocked.clear() }
        blocked.linger = true
        let token = blocked.send()!
        try await until { blocked.release != nil }
        let restart = BookWakeDriver(defaults: blocked.settings, now: { blocked.time },
            permission: { .ready }, background: { true }, submit: { _ in }, unschedule: { fatalError() },
            operation: { fatalError("Restart should have honored the reservation") })
        precondition(restart.status.last?.result == .interrupted)
        precondition(restart.deliver { precondition($0) } == nil)
        blocked.driver.expire(token)
        precondition(blocked.driver.status.draining && blocked.replies == [false])
        blocked.time = blocked.time.addingTimeInterval(1801)
        precondition(blocked.send() == nil && blocked.runs == 1)
        blocked.linger = false
        blocked.release?.resume()
        try await until { !blocked.driver.status.draining }
        precondition(blocked.driver.status.last?.result == .expired)
        blocked.send()
        try await until { blocked.replies == [false, true, true] }
        precondition(blocked.runs == 2 && blocked.driver.status.last?.result == .completed)
        print("PASS: interrupted launch, uncooperative cancellation, late completion, locked retry protection")

        for reason in 0..<6 {
            let h = Harness()
            defer { h.clear() }
            h.wait = true
            if reason == 5 { h.budget = .milliseconds(100) }
            let token = h.send()!
            try await until { h.runs == 1 }
            switch reason {
            case 0: h.gate = .paused; h.driver.reconcile()
            case 1: h.background = false; h.driver.reconcile()
            case 2: h.driver.expire(token)
            case 3: h.driver.reconcile(invalidate: true)
            case 4: h.gate = .locked; h.driver.reconcile()
            default: break
            }
            try await until { h.observedCancellation }
            h.driver.expire(token)
            precondition(h.replies == [false] && !h.driver.status.running)
            if reason == 2 || reason == 5 { precondition(h.driver.status.last?.result == .expired) }
            h.time = h.time.addingTimeInterval(1800)
            h.wait = false
            h.background = true
            h.gate = .ready
            h.send()
            h.driver.expire(token)
            try await until { h.replies.count == 2 }
            precondition(h.replies == [false, true])
            h.gate = .unauthorized
            h.driver.reconcile()
            precondition(h.settings.data(forKey: BookWake.logKey) == nil)
        }
        print("PASS: cancellation on pause, foreground, expiry, changed grant, lock and time budget; one completion")
    }
}

@MainActor private extension CheckBookWake {
    static func pairedJobs() async throws {
        let h = Harness()
        defer { h.clear() }
        var starts = [WakeJob]()
        var active = Set<ModuleID>()
        var paused = Set<WakeJob>()
        var held: WakeJob?
        func makePool() -> WakePool {
            WakePool(defaults: h.settings, now: { h.time }, gate: { paused.contains($0) ? .paused : .ready },
                     background: { h.background }, submit: { h.requests.append($0) }, cancel: {}, operation: { job in
                precondition(active.insert(job.module).inserted)
                defer { active.remove(job.module) }
                starts.append(job)
                if held == job { await withCheckedContinuation { h.release = $0 } }
                try? await Task.sleep(for: .milliseconds(5))
                return .completed
            })
        }
        for round in 0..<2 {
            let pool = makePool()
            pool.reconcile()
            h.time = h.requests.last!
            starts.removeAll()
            pool.deliver { h.replies.append($0) }
            try await until { h.replies.count == round + 1 }
            precondition(h.replies.last == true && Set(starts) == Set(WakeJob.allCases))
            precondition(starts.filter { $0.module == .film } == (round == 0 ? [.film, .filmCloud] : [.filmCloud, .film]))
            precondition(starts.filter { $0.module == .books } == (round == 0 ? [.reading, .bookCloud] : [.bookCloud, .reading]))
        }
        let pool = makePool()
        pool.reconcile()
        starts.removeAll()
        held = .film
        h.time = h.requests.last!
        pool.deliver { h.replies.append($0) }
        try await until { h.release != nil && starts.contains(.bookCloud) }
        precondition(!starts.contains(.filmCloud))
        paused.insert(.filmCloud)
        pool.reconcile()
        h.release?.resume()
        try await until { h.replies.count == 3 }
        precondition(!starts.contains(.filmCloud) && h.settings.object(forKey: WakeJob.filmCloud.dueKey) == nil)
        print("PASS: five jobs, same-database exclusion, cold-start rotation and withdrawal while queued")
    }

    static func serverDeadline() async throws {
        let h = Harness()
        defer { h.clear() }
        var starts = [WakeJob]()
        var visible = [WakeJob: BookWake.Status]()
        let initial = h.time.addingTimeInterval(300)
        var limit = h.time.addingTimeInterval(3600)
        for lane in [WakeJob.gameCloud, .filmCloud] { h.settings.set(initial, forKey: lane.dueKey) }
        func makePool() -> WakePool {
            let pool = WakePool(defaults: h.settings, now: { h.time },
                gate: { $0 == .gameCloud || $0 == .filmCloud ? .ready : .disabled },
                background: { true }, submit: { h.requests.append($0) }, cancel: {},
                operation: { job in starts.append(job); return .completed })
            pool.notBefore = { job, _ in job == .filmCloud ? limit : nil }
            pool.publish = { visible[$0] = $1 }
            pool.reconcile()
            return pool
        }
        let app = makePool()
        precondition(h.requests.last == initial && visible[.filmCloud]?.queued == limit)
        h.time = initial
        app.deliver { h.replies.append($0) }
        try await until { h.replies.count == 1 }
        precondition(starts == [.gameCloud] && visible[.filmCloud]?.last == nil)
        limit = h.time.addingTimeInterval(1200)
        let cold = makePool()
        precondition(h.requests.last == limit)
        cold.deliver { h.replies.append($0) }
        precondition(starts == [.gameCloud] && h.replies.count == 2 && h.requests.last == limit)
        h.time = limit
        cold.deliver { h.replies.append($0) }
        try await until { h.replies.count == 3 }
        precondition(starts == [.gameCloud, .filmCloud])
        print("PASS: per-job server delay, cold restart, independent sibling wake and late submission")
    }

    static func stagedReview() async throws {
        let h = Harness()
        defer { h.clear() }
        var jobs = [WakeJob]()
        var states = [WakeJob: BookWake.Status]()
        var awaiting = false
        var limit = h.time.addingTimeInterval(3600)
        func create() -> WakePool {
            let pool = WakePool(defaults: h.settings, now: { h.time }, gate: { job in
                if job == .film { return awaiting ? .waitingForReview : .ready }
                return job == .filmCloud ? .ready : .disabled
            }, background: { true }, submit: { h.requests.append($0) }, cancel: {},
            operation: { job in
                if job == .film { awaiting = true }
                jobs.append(job)
                return .completed
            })
            pool.notBefore = { job, _ in job == .film ? limit : nil }
            pool.publish = { states[$0] = $1 }
            return pool
        }
        let first = create()
        first.reconcile()
        precondition(states[.film]?.queued == limit)
        h.time = h.requests.last!
        first.deliver { h.replies.append($0) }
        try await until { h.replies.count == 1 }
        precondition(jobs == [.filmCloud] && h.time < limit)
        h.time = limit
        first.deliver { h.replies.append($0) }
        try await until { h.replies.count == 2 }
        precondition(h.replies == [true,true] && jobs.filter { $0 == .film }.count == 1)
        precondition(states[.film]?.last?.result == .completed && states[.film]?.gate == .waitingForReview)
        precondition(states[.film]?.queued == nil && h.settings.object(forKey: WakeJob.film.dueKey) == nil)
        let next = create()
        next.reconcile()
        precondition(states[.film]?.queued == nil && states[.film]?.last?.result == .completed)
        h.time = h.requests.last!
        next.deliver { h.replies.append($0) }
        try await until { h.replies.count == 3 }
        precondition(jobs.last == .filmCloud && jobs.filter { $0 == .film }.count == 1)
        awaiting = false
        limit = h.time.addingTimeInterval(14_400)
        next.reconcile()
        precondition(states[.film]?.queued == limit && states[.filmCloud]?.queued != nil)
        print("PASS: staged Simkl review parks only its reader, retains receipt and resumes after confirmation")
    }

    static func deferredSibling() async throws {
        let h = Harness()
        defer { h.clear() }
        var starts = [WakeJob]()
        var visible = [WakeJob: BookWake.Status]()
        let original = h.time.addingTimeInterval(123)
        for job in [WakeJob.film, .filmCloud] { h.settings.set(original, forKey: job.dueKey) }
        let pool = WakePool(defaults: h.settings, now: { h.time },
            gate: { $0.module == .film ? .ready : .disabled },
            background: { true }, submit: { h.requests.append($0) }, cancel: {},
            operation: { job in
                starts.append(job)
                if job == .film { await withCheckedContinuation { h.release = $0 } }
                return .completed
            })
        pool.publish = { visible[$0] = $1 }
        pool.reconcile()
        precondition(h.requests.last == original && visible[.filmCloud]?.queued == original)
        h.time = original
        let first = pool.deliver { h.replies.append($0) }!
        try await until { h.release != nil && visible[.filmCloud]?.waitingForArchive == true }
        let saved = BookWake.Receipt.restore(h.settings.data(forKey: WakeJob.filmCloud.logKey), now: h.time)
        precondition(saved?.result == .deferred && saved?.failures == 0)
        pool.expire(first)
        precondition(visible[.filmCloud]?.last?.result == .deferred && visible[.filmCloud]?.last?.failures == 0)
        precondition(visible[.film]?.draining == true && visible[.film]?.last?.failures == 1)
        precondition(h.replies == [false] && starts == [.film])
        h.time = h.requests.last!
        pool.deliver { h.replies.append($0) }
        try await until { visible[.filmCloud]?.waitingForArchive == true }
        pool.expire(first)
        try await Task.sleep(for: .milliseconds(5))
        precondition(starts == [.film])
        h.release?.resume()
        try await until { h.replies.count == 2 }
        precondition(h.replies.last == true && starts == [.film, .filmCloud])
        precondition(visible[.filmCloud]?.last?.result == .completed && visible[.film]?.draining == false)
        print("PASS: restored deadline, queued expiry without false failure, cancellation and real provider drain")
    }

    static func multiplexed() async throws {
        let h = Harness()
        defer { h.clear() }
        var jobs = [WakeJob]()
        var gates: [WakeJob: BookWake.Gate] = [.film: .paused, .filmCloud: .paused]
        let pool = WakePool(defaults: h.settings, now: { h.time }, gate: { gates[$0] ?? .ready },
            background: { h.background }, submit: { date in
                if h.refused { throw CocoaError(.fileWriteNoPermission) }
                h.requests.append(date)
            }, cancel: { h.cancelled += 1 }, operation: { job in
                jobs.append(job)
                if h.wait { do { try await Task.sleep(for: .seconds(5)) } catch { return .cancelled } }
                return job == .gameCloud ? .failed : .completed
            })
        h.refused = true
        pool.reconcile()
        precondition(pool.submissionFailed)
        h.refused = false
        pool.reconcile()
        precondition(h.requests == [h.time.addingTimeInterval(1800)])
        precondition(pool.setInterval(.daily, seen: .halfHour, for: .reading))
        precondition(pool.setInterval(.twoHours, seen: .halfHour, for: .bookCloud))
        precondition(h.requests.last == h.time.addingTimeInterval(1800) && pool.drivers[.gameCloud]?.status.interval == .halfHour)
        h.time = h.requests.last!
        let token = pool.deliver { h.replies.append($0) }!
        precondition(pool.deliver { h.replies.append($0) } == nil)
        try await until { h.replies.count == 2 }
        precondition(h.replies == [false, false] && jobs == [.gameCloud])
        precondition(pool.drivers[.gameCloud]?.status.last?.failures == 1)
        precondition(pool.drivers[.bookCloud]?.status.last == nil)
        precondition(h.settings.data(forKey: WakeJob.film.logKey) == nil)
        jobs.removeAll()
        gates[.film] = .ready
        pool.reconcile()
        h.time = h.requests.last!
        pool.deliver { h.replies.append($0) }
        pool.expire(token)
        try await until { h.replies.count == 3 }
        precondition(Set(jobs) == [.gameCloud, .film])
        precondition(h.requests.last == h.time.addingTimeInterval(1800))
        h.wait = true
        jobs.removeAll()
        h.time = h.requests.last!
        let active = pool.deliver { h.replies.append($0) }!
        try await until { jobs == [.film] }
        pool.expire(active)
        pool.expire(active)
        precondition(h.replies.count == 4 && h.replies.last == false)
        precondition(pool.drivers[.film]?.status.last?.result == .expired)
        precondition(pool.drivers[.gameCloud]?.status.last?.failures == 2)
        gates = Dictionary(uniqueKeysWithValues: WakeJob.allCases.map { ($0, .unauthorized) })
        pool.reconcile()
        precondition(h.cancelled > 0)
        precondition(WakeJob.allCases.allSatisfy { h.settings.data(forKey: $0.logKey) == nil })
        print("PASS: one system refresh, isolated gates, receipts and intervals, earliest request, expiry and retry")
    }
}
