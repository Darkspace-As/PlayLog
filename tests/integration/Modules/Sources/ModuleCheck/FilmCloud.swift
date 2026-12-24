#if CHECK_BACKUP_LOCK
import Foundation
import FilmLogCore
import FilmLogUI

@MainActor private final class FilmDevice {
    let file: URL
    let store: FilmStore
    let local: String
    let settings: UserDefaults
    let suite = UUID().uuidString
    var account: CloudAccount!
    var permit: CloudPermit!
    var idle: CloudMailbox.Object?

    init(_ dir: URL) async throws {
        file = dir.appendingPathComponent(UUID().uuidString + ".sqlite")
        store = try FilmStore(url: file)
        local = try await FilmLogCloud.prepare(databaseURL: file)
        settings = UserDefaults(suiteName: suite)!
        settings.set(try JSONEncoder().encode(ShellPreferences()), forKey: ShellPreferences.storageKey)
    }

    func pair(_ peer: FilmDevice, key: String, root: String) async throws {
        try await FilmLogCloud.pair(databaseURL: file, peer: peer.local)
        let binding = try await FilmLogCloud.binding(databaseURL: file)
        account = CloudAccount(lane: .film, grant: UUID(), binding: binding, directory: root,
                               username: "fixture", access: "testing", passphrase: key)
        let consent = CloudConsent(grant: account.grant)
        try consent.save(.film, replacing: nil, in: settings)
        permit = CloudPermit(lane: .film, grant: account.grant, defaults: settings)
        guard CloudConsent.read(.books, in: settings) == nil, CloudConsent.read(.games, in: settings) == nil,
              settings.data(forKey: CloudLane.film.service)?.range(of: Data(key.utf8)) == nil else {
            throw Failure.wrongRecord
        }
    }

    @discardableResult
    func run(_ server: any CloudTransport, recovery: Bool = false, automatic: Bool = false) async throws -> CloudCycle.Result {
        let file = file, binding = account.binding
        let check: @Sendable () throws -> Void = { [permit = self.permit!] in try permit.check() }
        let prior = idle
        idle = nil
        let request = CloudCycle(account: account, observed: CloudConsent.read(.film, in: settings)!.observed,
            transport: server, authorize: check, validate: { outgoing in
                if let outgoing {
                    return try await FilmLogCloud.validateOutgoing(databaseURL: file, binding: binding, data: outgoing)
                }
                return try await FilmLogCloud.validate(databaseURL: file, binding: binding)
            }, step: { incoming in
                try await FilmLogCloud.step(databaseURL: file, binding: binding, incoming: incoming, authorize: check)
            }, markObserved: { [settings] in
                let previous = CloudConsent.read(.film, in: settings)!
                var next = previous
                next.observed = true
                try next.save(.film, replacing: previous, in: settings)
            }, previous: prior, retainIdle: { [weak self] in self?.idle = $0 })
        return try await request.run(recoveryOnly: recovery, automatic: automatic)
    }
}

enum FilmCloudTest {
    @MainActor static func run(_ dir: URL, https: String? = nil) async throws {
        let root = https ?? "https://example.invalid/test/"
        let fake = CloudTestServer(lane: .film)
        let server: any CloudTransport = https == nil ? fake : CloudHTTPS()
        let first = try await FilmDevice(dir), second = try await FilmDevice(dir)
        defer { for device in [first, second] { device.settings.removePersistentDomain(forName: device.suite) } }
        let (a, b) = first.local < second.local ? (first, second) : (second, first)
        let key = UUID().uuidString
        try await a.pair(b, key: key, root: root)
        try await b.pair(a, key: key, root: root)
        let profile = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
        let privateProfile = UUID()
        let movie = try CatalogItem.manual(title: "synthetic-film-a", kind: .movie)
        try await a.store.save(item: movie, status: .planned, profile: profile)
        try await b.store.save(item: .manual(title: "synthetic-film-b", kind: .series), status: .watching, profile: profile)
        try await a.store.save(item: movie, status: .completed, profile: privateProfile)
        guard try await b.run(server) == .waiting else { throw Failure.wrongRecord }
        if https == nil {
            do { try await a.run(server); throw Failure.wrongRecord } catch CloudFailure.stale {}
            do { try await a.run(server); throw Failure.wrongRecord } catch CloudFailure.temporary {}
            do { try await a.run(server); throw Failure.wrongRecord }
            catch let error as URLError where error.code == .networkConnectionLost {}
        } else {
            guard try await a.run(server) == .uploaded else { throw Failure.wrongRecord }
        }
        guard try await a.run(server) == .waiting,
              case .recovery(let copy) = try await b.run(server, recovery: true),
              BackupLock.Purpose.filmExchange.recognizes(copy),
              (try? BackupLock.open(copy, password: key, for: .bookExchange)) == nil,
              try await b.store.library(profile: profile).count == 1,
              try await b.run(server) == .uploaded, try await a.run(server) == .uploaded,
              try await b.run(server) == .waiting else { throw Failure.wrongRecord }
        try await b.store.save(item: movie, status: .completed, profile: profile)
        if https == nil {
            let initial = await fake.puts, reads = await fake.gets
            await fake.race(count: 1, sameTag: true)
            do { try await b.run(server, automatic: true); throw Failure.wrongRecord }
            catch CloudFailure.stale {}
            guard await fake.puts == initial + 1, await fake.gets == reads + 2 else { throw Failure.wrongRecord }
            await fake.race(count: 2)
            do { try await b.run(server, automatic: true); throw Failure.wrongRecord }
            catch CloudFailure.stale {}
            guard await fake.puts == initial + 3, await fake.gets == reads + 4,
                  await fake.revision == 3 else { throw Failure.wrongRecord }
            print("PASS: repeated FilmLog 412 bounded to one fresh read, unchanged ETag never reuploaded")
        }
        guard try await b.run(server, automatic: true) == .uploaded, try await a.run(server) == .uploaded,
              try await b.run(server) == .waiting, try await b.store.library(profile: privateProfile).isEmpty
        else { throw Failure.wrongRecord }
        for device in [a, b] {
            let entries = try await device.store.library(profile: profile)
            guard entries.count == 2, entries.first(where: { $0.item.id == movie.id })?.status == .completed
            else { throw Failure.wrongRecord }
        }
        if https == nil {
            await fake.tamper()
            do { try await a.run(server); throw Failure.wrongRecord } catch CloudFailure.altered {}
            await fake.loseObject()
            do { try await a.run(server); throw Failure.wrongRecord } catch CloudFailure.disappeared {}
            guard await fake.revision == 5 else { throw Failure.wrongRecord }
        }
        a.permit.cancel()
        do { try await a.run(server); throw Failure.wrongRecord } catch is CancellationError {}
        try await FilmLogCloud.unpair(databaseURL: b.file, localID: b.local)
        do { try await b.run(server); throw Failure.wrongRecord } catch CloudFailure.conflict {}
        print("PASS: FilmLog paired SQLite, encrypted deltas, idle receipt, reverse edit, profile isolation, recovery and revocation")
    }
}
#endif
