"""Compile the real manager against BookLogUI on Linux with Apple services replaced.

The fixture has no live keychain, no private iOS state, and no outbound URLSession.
Synthetic app preferences are confined to a unique suite. Never run on an iPhone.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

FIXTURE = r"""
#if os(Linux) && CHECK_BACKUP_LOCK
import Foundation
import FoundationNetworking
import BookLogUI
import FilmLogUI
import FilmLogCore

private let suiteName = "playlog.cloud.manager." + UUID().uuidString
private let suite = UserDefaults(suiteName: suiteName)!
private protocol ObservableObject {}
@propertyWrapper private struct Published<Value> { var wrappedValue: Value }
@MainActor private final class UIApplication {
    enum State { case active, background }
    static let shared = UIApplication()
    var applicationState = State.active
    var isProtectedDataAvailable = true
}
@MainActor private final class AutomaticCheckStore {
    static let shared = AutomaticCheckStore()
    var value = AutomaticChecks()
}
@MainActor private final class BookWakeBridge {
    static let shared = BookWakeBridge()
    static var filmDatabase: URL { suiteURL.appendingPathComponent("film.sqlite") }
    static let suiteURL = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName)
    static var database: URL { fatalError("fixture must not open a real archive") }
    func refresh() {}
}
@MainActor private enum CloudVault {
    static var items = [CloudLane: CloudAccount]()
    static func add(_ value: CloudAccount) throws {
        guard items[value.lane] == nil else { throw Failure.wrongRecord }
        items[value.lane] = value
    }
    static func read(_ lane: CloudLane, grant: UUID) throws -> CloudAccount {
        guard let item = items[lane], item.grant == grant, item.lane == lane else { throw Failure.wrongRecord }
        return item
    }
    static func clear(_ lane: CloudLane) throws { items.removeValue(forKey: lane) }
}

private struct ScriptedTransport: CloudTransport {
    let cellular: Bool
    static let shared = TransportLog()
    func send(_ request: URLRequest, limit: Int) async throws -> CloudResponse {
        guard cellular == (request.url?.lastPathComponent == CloudLane.games.filename) else {
            throw Failure.wrongRecord
        }
        return try await Self.shared.send(request, limit: limit)
    }
}

private actor TransportLog: CloudTransport {
    var requests = 0
    var filmRequests = 0
    func send(_ request: URLRequest, limit: Int) async throws -> CloudResponse {
        if request.url?.lastPathComponent == CloudLane.film.filename {
            filmRequests += 1
            if filmRequests == 1 && request.httpMethod == "GET" {
                return .init(status: 404, tag: nil, bytes: Data())
            }
            guard filmRequests == 2, request.httpMethod == "PUT", let bytes = request.httpBody,
                  BackupLock.Purpose.filmExchange.recognizes(bytes) else { throw Failure.wrongRecord }
            return .init(status: 201, tag: nil, bytes: Data())
        }
        requests += 1
        if requests == 1 { return .init(status: 404, tag: nil, bytes: Data()) }
        if requests == 2 {
            guard let bytes = request.httpBody,
                  try BackupLock.open(bytes, password: "Synthetic-Game-Setup", for: .gameRelay) == Data([7]) else {
                throw Failure.wrongRecord
            }
            guard request.value(forHTTPHeaderField: "If-None-Match") == "*" else { throw Failure.wrongRecord }
            return .init(status: 412, tag: nil, bytes: Data())
        }
        if requests == 3 {
            guard request.httpMethod == "GET", request.value(forHTTPHeaderField: "If-None-Match") == nil
            else { throw Failure.wrongRecord }
            let newer = try BackupLock.seal(Data([8]), password: "Synthetic-Game-Setup", for: .gameRelay)
            return .init(status: 200, tag: "\"peer\"", bytes: newer)
        }
        if requests == 4 {
            guard request.httpMethod == "PUT", request.value(forHTTPHeaderField: "If-Match") == "\"peer\"",
                  request.value(forHTTPHeaderField: "If-None-Match") == nil,
                  let bytes = request.httpBody,
                  try BackupLock.open(bytes, password: "Synthetic-Game-Setup", for: .gameRelay) == Data([9])
            else { throw Failure.wrongRecord }
            return .init(status: 204, tag: nil, bytes: Data())
        }
        if requests == 5 {
            return .init(status: 429, tag: nil, bytes: Data(), retryAfter: Date().addingTimeInterval(10_800))
        }
        return .init(status: 403, tag: nil, bytes: Data())
    }
}
@MainActor private enum GameRelayCloud {
    struct RetryableChange: Error, Sendable {}
    static func binding() async throws -> Data { Data([1]) }
    static var transient = false
    static func validate(binding: Data) async throws -> Bool {
        if transient { throw RetryableChange() }
        return binding == Data([1])
    }
    static func validateOutgoing(binding: Data, data: Data) async throws -> Bool { data == Data([7]) || data == Data([9]) }
    static func step(binding: Data, incoming: Data?, authorize: @escaping @Sendable () throws -> Void) async throws -> Data? {
        try authorize()
        if let incoming {
            guard incoming == Data([8]) else { throw Failure.wrongRecord }
            return Data([9])
        }
        return Data([7])
    }
}
"""

TEST = r"""
@MainActor enum CloudManagerTest {
    static func run() async throws {
        defer { suite.removePersistentDomain(forName: suiteName) }
        suite.set(try JSONEncoder().encode(ShellPreferences()), forKey: ShellPreferences.storageKey)
        var manager = CloudManager.shared
        try await manager.connect(.games, directory: "https://example.invalid/cloud/",
                                  username: "synthetic", access: UUID().uuidString,
                                  passphrase: "Synthetic-Game-Setup")
        guard let id = manager.records[.games]?.grant,
              manager.authorized(.games), !manager.authorized(.books),
              await manager.background(.games) == .completed,
              manager.records[.games]?.outcome == .uploaded,
              manager.records[.games]?.lastAutomatic == true,
              let lastSuccess = manager.records[.games]?.lastSuccess,
              manager.records[.games]?.observed == true,
              await manager.background(.games) == .skipped else { throw Failure.wrongRecord }
        guard let raw = suite.data(forKey: CloudLane.games.service), raw.count <= 1024,
              let plain = String(data: raw, encoding: .utf8), !plain.contains("https:"),
              !plain.contains("synthetic"), !plain.contains("Synthetic-Game-Setup") else { throw Failure.wrongRecord }
        let automatic = CloudPermit(lane: .games, grant: id, automatic: true, defaults: suite)
        try manager.setPaused(.games, grant: id, seen: false, paused: true)
        guard !manager.authorized(.games), await manager.background(.games) == .skipped,
              CloudConsent.read(.games, in: suite)?.automaticPaused == true, CloudVault.items.count == 1
        else { throw Failure.wrongRecord }
        do { try automatic.check(); throw Failure.wrongRecord } catch is CancellationError {}
        try CloudPermit(lane: .games, grant: id, defaults: suite).check()
        do {
            try manager.setPaused(.games, grant: id, seen: false, paused: false)
            throw Failure.wrongRecord
        } catch CloudFailure.configuration {}
        try manager.setPaused(.games, grant: id, seen: true, paused: false)
        guard manager.authorized(.games) else { throw Failure.wrongRecord }
        GameRelayCloud.transient = true
        do { _ = try await manager.run(.games, grant: id, automatic: false); throw Failure.wrongRecord }
        catch CloudFailure.localChange {}
        GameRelayCloud.transient = false
        guard manager.authorized(.games), manager.records[.games]?.frozen == nil,
              await manager.background(.games) == .skipped else { throw Failure.wrongRecord }
        do { _ = try await manager.run(.games, grant: id, automatic: false); throw Failure.wrongRecord }
        catch CloudFailure.temporary {}
        guard let prior = CloudConsent.read(.games, in: suite),
              prior.lastSuccess == lastSuccess, prior.lastAutomatic == false, prior.lastFailure == .temporary,
              let until = prior.retryAfter, until.timeIntervalSinceNow > 10_700,
              prior.earliest(.halfHour, now: Date()) == until,
              prior.earliest(.daily, now: Date())! > until,
              prior.earliest(.halfHour, now: until) == until,
              manager.authorized(.games), await manager.background(.games) == .skipped else { throw Failure.wrongRecord }
        for recovery in [false, true] {
            do {
                _ = try await manager.run(.games, grant: id, automatic: false, recovery: recovery)
                throw Failure.wrongRecord
            } catch CloudFailure.temporary {}
        }
        guard await ScriptedTransport.shared.requests == 5 else { throw Failure.wrongRecord }
        // Advance just the isolated receipt past expiry.
        var expired = prior
        expired.retryAfter = Date().addingTimeInterval(-10)
        try expired.save(.games, replacing: prior, in: suite)
        let resumedManager = CloudManager()
        do { _ = try await resumedManager.run(.games, grant: id, automatic: false); throw Failure.wrongRecord }
        catch CloudFailure.authentication {}
        manager = resumedManager
        guard !manager.authorized(.games), manager.records[.games]?.frozen == .authentication,
              await manager.background(.games) == .skipped else { throw Failure.wrongRecord }
        do { try manager.disconnect(.games, seen: UUID()); throw Failure.wrongRecord }
        catch CloudFailure.configuration {}
        let directory = BookWakeBridge.suiteURL
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let film = BookWakeBridge.filmDatabase
        let profile = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
        let db = try FilmStore(url: film)
        try await db.save(item: .manual(title: "synthetic-manager", kind: .movie), status: .planned, profile: profile)
        let local = try await FilmLogCloud.prepare(databaseURL: film)
        let peer = "FFFFFFFF-FFFF-4FFF-BFFF-FFFFFFFFFFFF"
        // Generate a valid peer on the other side of the lexicographic tie break.
        let other = local < peer ? peer : "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF"
        try await FilmLogCloud.pair(databaseURL: film, peer: other)
        let old = try await FilmLogCloud.binding(databaseURL: film)
        do {
            try await manager.connect(.film, directory: "http://example.invalid/", username: "fixture",
                                      access: UUID().uuidString, passphrase: "Synthetic-Film-Setup")
            throw Failure.wrongRecord
        } catch CloudFailure.configuration {}
        guard try await FilmLogCloud.validate(databaseURL: film, binding: old) else { throw Failure.wrongRecord }
        try await manager.connect(.film, directory: "https://example.invalid/cloud/", username: "fixture",
                                  access: UUID().uuidString, passphrase: "Synthetic-Film-Setup", allowsCellular: false)
        guard let filmID = manager.records[.film]?.grant, filmID != id, manager.authorized(.film),
              !manager.authorized(.games), CloudVault.items[.games]?.grant == id,
              CloudVault.items[.film]?.grant == filmID, !manager.authorized(.books),
              await manager.background(.film) == .completed, manager.records[.film]?.outcome == .uploaded,
              await manager.background(.film) == .skipped else { throw Failure.wrongRecord }
        guard CloudConsent.read(.film, in: suite)?.allowsCellular == false,
              CloudConsent.read(.games, in: suite)?.allowsCellular == true else { throw Failure.wrongRecord }
        try manager.setCellular(.film, grant: filmID, seen: false, allowed: true)
        let earlier = CloudPermit(lane: .film, grant: filmID, defaults: suite)
        try earlier.check()
        try manager.setCellular(.film, grant: filmID, seen: true, allowed: false)
        do { try earlier.check(); throw Failure.wrongRecord } catch is CancellationError {}
        do {
            try manager.setCellular(.film, grant: filmID, seen: true, allowed: true)
            throw Failure.wrongRecord
        } catch CloudFailure.configuration {}
        try manager.disconnect(.games, seen: id)
        guard manager.authorized(.film), CloudVault.items.count == 1 else { throw Failure.wrongRecord }
        try await FilmLogCloud.unpair(databaseURL: film, localID: local)
        manager.pairingRevoked(.film)
        guard await manager.background(.film) == .skipped,
              CloudConsent.read(.film, in: suite)?.frozen == .conflict else { throw Failure.wrongRecord }
        do { _ = try await manager.run(.film, grant: filmID, automatic: false); throw Failure.wrongRecord }
        catch CloudFailure.conflict {}
        guard manager.records[.film]?.frozen == .conflict, !manager.authorized(.film),
              await ScriptedTransport.shared.filmRequests == 2 else { throw Failure.wrongRecord }
        try manager.disconnect(.film, seen: filmID)
        guard CloudVault.items.isEmpty, manager.records.isEmpty, manager.busy.isEmpty,
              await ScriptedTransport.shared.requests == 6 else { throw Failure.wrongRecord }
        print("PASS: automatic first-write race re-read a different authenticated packet before conditional replacement")
        print("PASS: independent pause, stale controls, persisted server backoff and recovery throttling")
        print("PASS: per-grant cellular policy, superseded permission and stale picker rejection")
        print("PASS: host cloud controller with test services, failed consent, interval, stale window and disconnect")
    }
}
#endif
"""


def main():
    source = (ROOT / "ios/AppShell/CloudManager.swift").read_text(encoding="utf8")
    source = source[source.index("@MainActor final class CloudManager:"):]
    for marker, replacement in [
        ("private init()", "fileprivate init()"),
        ("final class CloudManager:", "private final class CloudManager:"),
        ("CloudHTTPS(allowsCellularAccess: cellular)", "ScriptedTransport(cellular: cellular)"),
        ("UserDefaults.standard", "suite"),
        ("lane.permitted()", "lane.permitted(in: suite)"),
        ("CloudConsent.read(lane)", "CloudConsent.read(lane, in: suite)"),
        ("save(lane, replacing: nil)", "save(lane, replacing: nil, in: suite)"),
        ("save(lane, replacing: prior)", "save(lane, replacing: prior, in: suite)"),
        ("CloudPermit(lane: lane, grant: grant, automatic: automatic)", "CloudPermit(lane: lane, grant: grant, automatic: automatic, defaults: suite)"),
        (".read(.standard,", ".read(suite,"),
    ]:
        assert marker in source, marker
        source = source.replace(marker, replacement)
    assert ".standard" not in source and "CloudHTTPS" not in source
    for line in source.splitlines():
        if ".save(" in line or "CloudConsent.read(" in line:
            assert "in: suite" in line, "Persistent receipt outside test suite"
    print(FIXTURE + source + TEST)


if __name__ == "__main__":
    main()
