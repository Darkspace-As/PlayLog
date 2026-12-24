#if CHECK_BACKUP_LOCK
import Foundation
import FoundationNetworking
import BookLogCore
import BookLogUI

/// Faults straddle the server commit point. No engine receives the
/// counterpart's local archive or an unencrypted network fixture.
actor CloudTestServer: CloudTransport {
    let lane: CloudLane
    init(lane: CloudLane = .books) { self.lane = lane }
    private var packet: Data?
    private(set) var revision = 0
    private var failures = [412, 503]
    private var dropConfirmation = true
    private var corrupt = false
    private var version = 0
    private var bumps = 0
    private var same = false
    private var vanish = false
    private(set) var gets = 0
    private(set) var puts = 0
    func race(count: Int, sameTag: Bool = false, remove: Bool = false) {
        bumps = count
        same = sameTag
        vanish = remove
    }
    func dropNextConfirmation() { dropConfirmation = true }
    func tamper() { corrupt = true }
    func loseObject() { packet = nil }
    func send(_ request: URLRequest, limit: Int) throws -> CloudResponse {
        guard request.url?.absoluteString == "https://example.invalid/test/" + lane.filename else {
            throw Failure.wrongRecord
        }
        let tag = "\"r\(revision)-\(version)\""
        if request.httpMethod == "GET" {
            gets += 1
            guard var packet else { return .init(status: 404, tag: nil, bytes: Data()) }
            if corrupt { packet[42] ^= 1 }
            return .init(status: 200, tag: tag, bytes: packet)
        }
        guard request.httpMethod == "PUT", let data = request.httpBody,
              request.value(forHTTPHeaderField: "If-Match") == (packet == nil ? nil : tag),
              request.value(forHTTPHeaderField: "If-None-Match") == (packet == nil ? "*" : nil),
              data.count <= lane.purpose.maximum + 60, lane.purpose.recognizes(data),
              !BackupLock.Purpose.gameRelay.recognizes(data),
              data.range(of: Data("synthetic-".utf8)) == nil else { throw Failure.wrongRecord }
        puts += 1
        if bumps > 0 {
            bumps -= 1
            if !same { version += 1 }
            if vanish { packet = nil }
            return .init(status: 412, tag: nil, bytes: Data())
        }
        if !failures.isEmpty { return .init(status: failures.removeFirst(), tag: nil, bytes: Data()) }
        packet = data
        revision += 1
        if dropConfirmation {
            dropConfirmation = false
            throw URLError(.networkConnectionLost)
        }
        return .init(status: 204, tag: nil, bytes: Data())
    }
}

@MainActor private final class BookDevice {
    static let profile = "reeden.local-import"
    let store: ReedenStore
    let file: URL
    let settings: UserDefaults
    let suite = UUID().uuidString
    var authorization: CloudAccount!
    var permit: CloudPermit!

    init(_ directory: URL) throws {
        let db = directory.appendingPathComponent(UUID().uuidString + "/Database")
        try FileManager.default.createDirectory(at: db, withIntermediateDirectories: true)
        file = db.appendingPathComponent("private.sqlite")
        store = try ReedenStore(path: file.path)
        settings = UserDefaults(suiteName: suite)!
        settings.set(try JSONEncoder().encode(ShellPreferences()), forKey: ShellPreferences.storageKey)
    }

    func send(to peer: BookDevice) async throws {
        let draft = try await store.prepareExchangeExport(account: Self.profile)
        try await store.confirmExchangeExport(draft, account: Self.profile)
        let preview = try await peer.store.previewExchange(draft.data, account: Self.profile)
        _ = try await peer.store.commitExchange(preview, account: Self.profile, location: .init(original: peer.file),
                                                 choices: [:], trustNewPair: true)
    }

    func configure(_ secret: String) async throws {
        let binding = try await BookLogCloud.binding(databaseURL: file)
        let config = CloudAccount(lane: .books, grant: UUID(), binding: binding,
            directory: "https://example.invalid/test/", username: "fixture", access: UUID().uuidString, passphrase: secret)
        authorization = config
        var receipt = CloudConsent(grant: config.grant)
        receipt.conclude(.uploading, now: Date())
        try receipt.save(.books, replacing: nil, in: settings)
        permit = CloudPermit(lane: .books, grant: config.grant, defaults: settings)
        precondition(!receipt.due(.halfHour, now: Date()))
        precondition(CloudConsent.read(.games, in: settings) == nil)
        precondition(settings.data(forKey: CloudLane.books.service)?.range(of: Data(secret.utf8)) == nil)
    }

    @discardableResult func run(_ server: CloudTestServer, recovery: Bool = false, automatic: Bool = false) async throws -> CloudCycle.Result {
        let file = file, binding = authorization.binding
        let authorize: @Sendable () throws -> Void = { [permit = self.permit!] in try permit.check() }
        let request = CloudCycle(account: authorization, observed: CloudConsent.read(.books, in: settings)!.observed,
            transport: server, authorize: authorize, validate: { outgoing in
                if let outgoing {
                    return try await BookLogCloud.validateOutgoing(databaseURL: file, binding: binding, data: outgoing)
                }
                return try await BookLogCloud.validate(databaseURL: file, binding: binding)
            }, step: { incoming in
                try await BookLogCloud.step(databaseURL: file, binding: binding, incoming: incoming, authorize: authorize)
            }, markObserved: { [settings] in
                let previous = CloudConsent.read(.books, in: settings)!
                var next = previous
                next.observed = true
                try next.save(.books, replacing: previous, in: settings)
            })
        return try await request.run(recoveryOnly: recovery, automatic: automatic)
    }
}

enum CloudTest {
    @MainActor static func run(_ dir: URL) async throws {
        let a = try BookDevice(dir), b = try BookDevice(dir), server = CloudTestServer()
        defer { for device in [a, b] { device.settings.removePersistentDomain(forName: device.suite) } }
        try await a.send(to: b)
        try await b.send(to: a)
        let key = UUID().uuidString
        try await a.configure(key)
        try await b.configure(key)
        _ = try await a.store.createWork(account: BookDevice.profile, title: "synthetic-a")
        _ = try await b.store.createWork(account: BookDevice.profile, title: "synthetic-b")
        guard try await b.run(server) == .waiting else { throw Failure.wrongRecord }
        do { try await a.run(server); throw Failure.wrongRecord } catch CloudFailure.stale {}
        do { try await a.run(server); throw Failure.wrongRecord } catch CloudFailure.temporary {}
        do { try await a.run(server); throw Failure.wrongRecord } catch let error as URLError {
            guard error.code == .networkConnectionLost else { throw error }
        }
        guard try await a.run(server) == .waiting,
              case .recovery(let bytes) = try await b.run(server, recovery: true),
              BackupLock.Purpose.bookExchange.recognizes(bytes),
              try await b.store.localWorkCount(account: BookDevice.profile) == 1,
              try await b.run(server) == .uploaded, try await a.run(server) == .uploaded,
              try await b.run(server) == .uploaded, await server.revision == 4 else { throw Failure.wrongRecord }
        for device in [a, b] {
            guard try await device.store.localWorkCount(account: BookDevice.profile) == 2 else { throw Failure.wrongRecord }
        }
        // Exactly 16 MiB of note bodies plus metadata cannot fit the
        // single-packet bound. Exercise the actual two-device encryption
        // path after pairing, not just the module's manual file codec.
        let library = try await a.store.createWork(account: BookDevice.profile, title: "synthetic-large")
        let note = String(repeating: "x", count: 128 * 1024)
        var expected = Set<String>()
        for index in 0..<128 {
            let saved = try await a.store.createPersonalNote(account: BookDevice.profile, workID: library.id,
                kind: .note, title: "synthetic-\(index)", body: note)
            expected.insert(saved.id)
        }
        // An ETag-only change must not duplicate or skip the first page.
        let attempts = await server.puts, reads = await server.gets
        await server.race(count: 1)
        guard try await a.run(server, automatic: true) == .uploaded,
              await server.puts == attempts + 2, await server.gets == reads + 2,
              await server.revision == 5 else { throw Failure.wrongRecord }
        _ = try await b.store.createWork(account: BookDevice.profile, title: "synthetic-reverse")
        guard try await b.run(server) == .uploaded else { throw Failure.wrongRecord }
        let initial = try await b.store.personalNotes(account: BookDevice.profile, limit: 200).count
        guard initial > 0, initial < expected.count else { throw Failure.wrongRecord }
        await server.dropNextConfirmation()
        do { try await a.run(server); throw Failure.wrongRecord } catch let error as URLError {
            guard error.code == .networkConnectionLost else { throw error }
        }
        guard await server.revision == 7, try await a.run(server) == .waiting,
              await server.revision == 7, try await b.run(server) == .uploaded else { throw Failure.wrongRecord }
        let received = try await b.store.personalNotes(account: BookDevice.profile, limit: 200)
        guard received.count == expected.count, Set(received.map(\.id)) == expected,
              received.allSatisfy({ $0.body == note && $0.workID == library.id }),
              try await a.store.localWorkCount(account: BookDevice.profile) == 4,
              try await b.store.localWorkCount(account: BookDevice.profile) == 4 else { throw Failure.wrongRecord }
        print("PASS: encrypted BookLog split after \(initial) of 128 large notes, reverse edit and lost second upload acknowledgment")
        print("PASS: encrypted BookLog 412 recheck rebuilt one large page without duplicate notes")
        await server.tamper()
        do { try await a.run(server); throw Failure.wrongRecord } catch CloudFailure.altered {}
        await server.loseObject()
        do { try await a.run(server); throw Failure.wrongRecord } catch CloudFailure.disappeared {}
        b.permit.cancel()
        do { try await b.run(server); throw Failure.wrongRecord } catch is CancellationError {}
        let checks = AutomaticChecks()
        a.settings.set(checks.updating(.pause(.books), seen: checks), forKey: AutomaticChecks.key)
        do { try await a.run(server); throw Failure.wrongRecord } catch is CancellationError {}
        guard await server.revision == 8 else { throw Failure.wrongRecord }
        // A competing create followed by deletion must not recreate the object,
        // even in a later invocation of the same grant.
        let c = try BookDevice(dir), d = try BookDevice(dir), gone = CloudTestServer()
        defer { for device in [c,d] { device.settings.removePersistentDomain(forName: device.suite) } }
        try await c.send(to: d)
        try await d.send(to: c)
        try await c.configure(UUID().uuidString)
        _ = try await c.store.createWork(account: BookDevice.profile, title: "synthetic-missing")
        await gone.race(count: 1, remove: true)
        for _ in 0..<2 {
            do { try await c.run(gone, automatic: true); throw Failure.wrongRecord }
            catch CloudFailure.disappeared {}
        }
        guard await gone.puts == 1, await gone.gets == 3, await gone.revision == 0,
              CloudConsent.read(.books, in: c.settings)?.observed == true else { throw Failure.wrongRecord }
        print("PASS: missing object after competing create never recreated across two attempts")
        print("PASS: two SQLite archives, encrypted cloud turns, 412, 503, lost reply, recovery, tamper, loss and revoke")
    }
}
#endif
