import SwiftUI
import Security
import BookLogUI
import FilmLogUI
import FilmLogCore
import UIKit

/// Credentials for each mailbox are separate from Reeden, platform
/// sessions, manual export passwords and all portable backup formats.
private enum CloudVault {
    private static func query(_ lane: CloudLane) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: lane.service,
         kSecAttrAccount as String: "device",
         kSecAttrSynchronizable as String: false]
    }

    static func add(_ value: CloudAccount) throws {
        var item = query(value.lane)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecValueData as String] = try JSONEncoder().encode(value)
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw CloudFailure.configuration }
    }

    static func read(_ lane: CloudLane, grant: UUID) throws -> CloudAccount {
        var item = query(lane)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var raw: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &raw) == errSecSuccess,
              let data = raw as? Data, data.count <= 16_384,
              let account = try? JSONDecoder().decode(CloudAccount.self, from: data),
              account.lane == lane, account.grant == grant else { throw CloudFailure.configuration }
        return account
    }

    static func clear(_ lane: CloudLane) throws {
        let status = SecItemDelete(query(lane) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw CloudFailure.configuration }
    }
}

@MainActor final class CloudManager: ObservableObject {
    static let shared = CloudManager()
    @Published private(set) var records = [CloudLane: CloudConsent]()
    @Published private(set) var busy = Set<CloudLane>()
    private var pairingEpoch = [CloudLane: UUID]()
    private var idleObjects = [CloudLane: CloudMailbox.Object]()
    private var running = [CloudLane: (CloudPermit, Task<CloudCycle.Result, Error>)]()

    private init() {
        for lane in CloudLane.allCases { records[lane] = CloudConsent.read(lane) }
    }

    func available(_ lane: CloudLane) -> Bool {
        lane.permitted() && UIApplication.shared.isProtectedDataAvailable &&
        AutomaticCheckStore.shared.value == AutomaticChecks(stored: UserDefaults.standard.object(forKey: AutomaticChecks.key))
    }

    func authorized(_ lane: CloudLane) -> Bool {
        guard let saved = records[lane], saved.frozen == nil, !saved.automaticPaused,
              saved == CloudConsent.read(lane) else { return false }
        return true
    }

    func reconcile(stopping: Bool = false) {
        for lane in CloudLane.allCases where !available(lane) || !authorized(lane) {
            idleObjects.removeValue(forKey: lane)
        }
        for (lane, (permit, task)) in running where stopping || !available(lane) {
            permit.cancel()
            task.cancel()
        }
    }

    func discardEncryptedCopies() {
        idleObjects.removeAll()
    }

    func connect(_ lane: CloudLane, directory: String, username: String,
                 access: String, passphrase: String, allowsCellular: Bool = true) async throws {
        guard available(lane), !busy.contains(lane), records[lane] == nil,
              BackupLock.validPassword(passphrase), UIApplication.shared.applicationState == .active else {
            throw CloudFailure.configuration
        }
        try Task.checkCancellation()
        // Binding an archive rotates its grant. Reject invalid destination
        // settings before touching a module's pending upload.
        _ = try CloudAccount.endpoint(lane: lane, directory: directory, username: username,
                                      access: access, passphrase: passphrase)
        busy.insert(lane)
        defer { busy.remove(lane) }
        let epoch = pairingEpoch[lane]
        let binding: Data
        do {
            switch lane {
            case .film: binding = try await FilmLogCloud.binding(databaseURL: BookWakeBridge.filmDatabase)
            case .books: binding = try await BookLogCloud.binding(databaseURL: BookWakeBridge.database)
            case .games: binding = try await GameRelayCloud.binding()
            }
        } catch is CancellationError { throw CancellationError() }
        catch FilmError.storage { throw CloudFailure.storage }
        catch is GameRelayCloud.RetryableChange { throw CloudFailure.localChange }
        catch { throw CloudFailure.conflict }
        try Task.checkCancellation()
        guard epoch == pairingEpoch[lane] else { throw CancellationError() }
        guard available(lane), UIApplication.shared.applicationState == .active,
              records[lane] == nil else { throw CloudFailure.configuration }
        let value = CloudAccount(lane: lane, grant: UUID(), binding: binding, directory: directory,
                                 username: username, access: access, passphrase: passphrase)
        _ = try value.endpoint()
        var initial = CloudConsent(grant: value.grant)
        initial.cellular = allowsCellular ? nil : false
        try CloudVault.add(value)
        do {
            _ = try CloudVault.read(lane, grant: value.grant)
            try initial.save(lane, replacing: nil)
        } catch {
            try? CloudVault.clear(lane)
            throw error
        }
        records[lane] = initial
        BookWakeBridge.shared.refresh()
    }

    /// Drop the in-flight lease immediately. Keep the vault item visible
    /// for explicit removal if the device is locked or the archive is reset.
    func pairingRevoked(_ lane: CloudLane) {
        pairingEpoch[lane] = UUID()
        idleObjects.removeValue(forKey: lane)
        running[lane]?.0.cancel()
        running[lane]?.1.cancel()
        guard let prior = records[lane] else { return }
        var frozen = prior
        frozen.conclude(.failed, error: .conflict, now: Date())
        // A failed persistence check must still close the in-memory gate.
        try? frozen.save(lane, replacing: prior)
        records[lane] = frozen
    }

    /// Invalidate locally first. Even a locked Keychain item can never
    /// start a new cycle after consent is removed.
    func disconnect(_ lane: CloudLane, seen: UUID?) throws {
        guard records[lane]?.grant == seen, CloudConsent.read(lane)?.grant == seen else {
            throw CloudFailure.configuration
        }
        running[lane]?.0.cancel()
        running[lane]?.1.cancel()
        idleObjects.removeValue(forKey: lane)
        records[lane] = nil
        UserDefaults.standard.removeObject(forKey: lane.service)
        BookWakeBridge.shared.refresh()
        try CloudVault.clear(lane)
        guard UserDefaults.standard.object(forKey: lane.service) == nil else { throw CloudFailure.configuration }
    }

    private func update(_ lane: CloudLane, grant: UUID, change: (inout CloudConsent) -> Void) throws {
        guard let prior = records[lane], prior.grant == grant else { throw CancellationError() }
        var next = prior
        change(&next)
        try next.save(lane, replacing: prior)
        records[lane] = next
    }

    /// Keep the grant and original mailbox while the user resolves a
    /// conflict. Do not let an old window resume a different pairing.
    func setPaused(_ lane: CloudLane, grant: UUID, seen: Bool, paused: Bool) throws {
        guard let prior = records[lane], prior.grant == grant, prior.automaticPaused == seen else {
            throw CloudFailure.configuration
        }
        if paused {
            running[lane]?.0.cancel()
            running[lane]?.1.cancel()
            idleObjects.removeValue(forKey: lane)
        }
        try update(lane, grant: grant) { $0.paused = paused ? true : nil }
        BookWakeBridge.shared.refresh()
    }

    func setCellular(_ lane: CloudLane, grant: UUID, seen: Bool, allowed: Bool) throws {
        guard let record = records[lane], record.grant == grant,
              record.allowsCellular == seen else { throw CloudFailure.configuration }
        if !allowed {
            running[lane]?.0.cancel()
            running[lane]?.1.cancel()
        }
        try update(lane, grant: grant) { $0.cellular = allowed ? nil : false }
    }

    private func cycle(_ account: CloudAccount, permit: CloudPermit, observed: Bool) -> CloudCycle {
        let binding = account.binding
        let lane = account.lane
        let authorize: @Sendable () throws -> Void = { try permit.check() }
        let cellular = records[lane]?.allowsCellular == true
        let transport = CloudHTTPS(allowsCellularAccess: cellular)
        return CloudCycle(account: account, observed: observed, transport: transport, authorize: authorize,
            validate: { [weak self] outgoing in
                guard self?.available(lane) == true else { throw CancellationError() }
                switch lane {
                case .games:
                    do {
                        if let outgoing { return try await GameRelayCloud.validateOutgoing(binding: binding, data: outgoing) }
                        return try await GameRelayCloud.validate(binding: binding)
                    } catch is GameRelayCloud.RetryableChange { throw CloudFailure.localChange }
                case .film:
                    if let outgoing {
                        return try await FilmLogCloud.validateOutgoing(databaseURL: BookWakeBridge.filmDatabase,
                                                                       binding: binding, data: outgoing)
                    }
                    return try await FilmLogCloud.validate(databaseURL: BookWakeBridge.filmDatabase, binding: binding)
                case .books:
                    if let outgoing {
                        return try await BookLogCloud.validateOutgoing(databaseURL: BookWakeBridge.database, binding: binding, data: outgoing)
                    }
                    return try await BookLogCloud.validate(databaseURL: BookWakeBridge.database, binding: binding)
                }
            }, step: { incoming in
                switch lane {
                case .games:
                    do { return try await GameRelayCloud.step(binding: binding, incoming: incoming, authorize: authorize) }
                    catch is GameRelayCloud.RetryableChange { throw CloudFailure.localChange }
                case .film:
                    do {
                        return try await FilmLogCloud.step(databaseURL: BookWakeBridge.filmDatabase, binding: binding,
                                                           incoming: incoming, authorize: authorize)
                    } catch FilmError.storage { throw CloudFailure.storage }
                case .books:
                    do {
                        return try await BookLogCloud.step(databaseURL: BookWakeBridge.database, binding: binding,
                                                           incoming: incoming, authorize: authorize)
                    } catch is BookLogCloud.StorageIssue { throw CloudFailure.storage }
                }
            }, markObserved: { [weak self] in
                try permit.check()
                guard let self else { throw CancellationError() }
                if self.records[lane]?.observed != true {
                    try self.update(lane, grant: account.grant) { $0.observed = true }
                }
            }, previous: idleObjects.removeValue(forKey: lane), retainIdle: { [weak self] object in
                try permit.check()
                guard let self, self.available(lane), self.records[lane]?.grant == account.grant,
                      object.belongs(to: account) else { throw CancellationError() }
                self.idleObjects[lane] = object
            })
    }

    /// Handoff to the background driver or an active scene is exclusive
    /// across windows. Recovery reads only the original encrypted object.
    func run(_ lane: CloudLane, grant: UUID, automatic: Bool, recovery: Bool = false) async throws -> CloudCycle.Result? {
        guard !busy.contains(lane), available(lane), let prior = records[lane], prior.grant == grant,
              prior == CloudConsent.read(lane) else { throw CancellationError() }
        if prior.serverDeadline(now: Date()) != nil {
            if automatic { return nil }
            throw CloudFailure.temporary
        }
        if automatic {
            let interval = BookWake.Interval.read(.standard, key: lane.job.intervalKey)
            guard prior.due(interval, now: Date()) else { return nil }
        }
        try Task.checkCancellation()
        busy.insert(lane)
        defer {
            running.removeValue(forKey: lane)
            busy.remove(lane)
        }
        let permit = CloudPermit(lane: lane, grant: grant, automatic: automatic)
        do {
            if !recovery {
                try update(lane, grant: grant) {
                    $0.lastAutomatic = automatic
                    $0.conclude(.uploading, now: Date())
                }
            }
            let account = try CloudVault.read(lane, grant: grant)
            let request = cycle(account, permit: permit, observed: prior.observed)
            let task = Task { try await request.run(recoveryOnly: recovery, automatic: automatic) }
            running[lane] = (permit, task)
            let result = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                permit.cancel()
                task.cancel()
            }
            try permit.check()
            if !recovery {
                try update(lane, grant: grant) { $0.conclude(result == .uploaded ? .uploaded : .waiting, now: Date()) }
            }
            return result
        } catch {
            idleObjects.removeValue(forKey: lane)
            let cancelled = error is CancellationError || Task.isCancelled
            let retry = cancelled ? nil : (error as? CloudRetry)?.until
            let failure = error as? CloudFailure ?? (error is URLError || retry != nil ? .temporary : .conflict)
            if !recovery || retry != nil {
                try update(lane, grant: grant) { record in
                    let now = Date()
                    if !recovery {
                        record.conclude(cancelled ? .cancelled : .failed, error: cancelled ? nil : failure, now: now)
                    }
                    if let retry, retry > now { record.retryAfter = min(retry, now.addingTimeInterval(86_400)) }
                }
            }
            if cancelled { throw CancellationError() }
            throw failure
        }
    }

    func background(_ lane: CloudLane) async -> BookWake.Result {
        guard let grant = records[lane]?.grant, authorized(lane) else { return .skipped }
        do {
            let result = try await run(lane, grant: grant, automatic: true)
            return result == nil ? .skipped : .completed
        } catch is CancellationError { return .cancelled }
        catch { return .failed }
    }

    func foreground(_ lane: CloudLane) async {
        while !Task.isCancelled {
            if let record = records[lane], authorized(lane), available(lane),
               UIApplication.shared.applicationState == .active,
               record.due(.read(.standard, key: lane.job.intervalKey), now: Date()) {
                _ = try? await run(lane, grant: record.grant, automatic: true)
                BookWakeBridge.shared.refresh()
            }
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
        }
    }
}
