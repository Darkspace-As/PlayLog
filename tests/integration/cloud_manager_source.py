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
    static var database: URL { fatalError("fixture must not open a real archive") }
    func refresh() {}
}
@MainActor private enum CloudVault {
    static var item: CloudAccount?
    static func add(_ value: CloudAccount) throws {
        guard item == nil else { throw Failure.wrongRecord }
        item = value
    }
    static func read(_ lane: CloudLane, grant: UUID) throws -> CloudAccount {
        guard let item, item.grant == grant, item.lane == lane else { throw Failure.wrongRecord }
        return item
    }
    static func clear(_ lane: CloudLane) throws { item = nil }
}

private actor ScriptedTransport: CloudTransport {
    static let shared = ScriptedTransport()
    var requests = 0
    func send(_ request: URLRequest, limit: Int) async throws -> CloudResponse {
        requests += 1
        if requests == 1 { return .init(status: 404, tag: nil, bytes: Data()) }
        if requests == 2 {
            guard let bytes = request.httpBody,
                  try BackupLock.open(bytes, password: "Synthetic-Game-Setup", for: .gameRelay) == Data([7]) else {
                throw Failure.wrongRecord
            }
            return .init(status: 201, tag: nil, bytes: Data())
        }
        return .init(status: 403, tag: nil, bytes: Data())
    }
}
@MainActor private enum GameRelayCloud {
    static func binding() async throws -> Data { Data([1]) }
    static func validate(binding: Data) async throws -> Bool { binding == Data([1]) }
    static func validateOutgoing(binding: Data, data: Data) async throws -> Bool { data == Data([7]) }
    static func step(binding: Data, incoming: Data?, authorize: @escaping @Sendable () throws -> Void) async throws -> Data? {
        try authorize()
        return Data([7])
    }
}
"""

TEST = r"""
@MainActor enum CloudManagerTest {
    static func run() async throws {
        defer { suite.removePersistentDomain(forName: suiteName) }
        suite.set(try JSONEncoder().encode(ShellPreferences()), forKey: ShellPreferences.storageKey)
        let manager = CloudManager.shared
        try await manager.connect(.games, directory: "https://example.invalid/cloud/",
                                  username: "synthetic", access: UUID().uuidString,
                                  passphrase: "Synthetic-Game-Setup")
        guard let id = manager.records[.games]?.grant,
              manager.authorized(.games), !manager.authorized(.books),
              await manager.background(.games) == .completed,
              manager.records[.games]?.outcome == .uploaded,
              manager.records[.games]?.observed == true,
              await manager.background(.games) == .skipped else { throw Failure.wrongRecord }
        do { _ = try await manager.run(.games, grant: id, automatic: false); throw Failure.wrongRecord }
        catch CloudFailure.authentication {}
        guard !manager.authorized(.games), manager.records[.games]?.frozen == .authentication,
              await manager.background(.games) == .skipped else { throw Failure.wrongRecord }
        do { try manager.disconnect(.games, seen: UUID()); throw Failure.wrongRecord }
        catch CloudFailure.configuration {}
        guard CloudVault.item?.grant == id else { throw Failure.wrongRecord }
        try manager.disconnect(.games, seen: id)
        guard CloudVault.item == nil, manager.records.isEmpty, manager.busy.isEmpty,
              await ScriptedTransport.shared.requests == 3 else { throw Failure.wrongRecord }
        print("PASS: host cloud controller with test services, failed consent, interval, stale window and disconnect")
    }
}
#endif
"""


def main():
    source = (ROOT / "ios/AppShell/CloudManager.swift").read_text(encoding="utf8")
    source = source[source.index("@MainActor final class CloudManager:"):]
    for marker, replacement in [
        ("final class CloudManager:", "private final class CloudManager:"),
        ("CloudHTTPS()", "ScriptedTransport.shared"),
        ("UserDefaults.standard", "suite"),
        ("lane.permitted()", "lane.permitted(in: suite)"),
        ("CloudConsent.read(lane)", "CloudConsent.read(lane, in: suite)"),
        ("save(lane, replacing: nil)", "save(lane, replacing: nil, in: suite)"),
        ("save(lane, replacing: prior)", "save(lane, replacing: prior, in: suite)"),
        ("CloudPermit(lane: lane, grant: grant)", "CloudPermit(lane: lane, grant: grant, defaults: suite)"),
        (".read(.standard,", ".read(suite,"),
    ]:
        assert marker in source, marker
        source = source.replace(marker, replacement)
    assert ".standard" not in source and "CloudHTTPS" not in source
    print(FIXTURE + source + TEST)


if __name__ == "__main__":
    main()
