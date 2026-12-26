import XCTest
import CSQLite
@testable import FilmLogCore

final class ConflictChoiceTests: XCTestCase {
    private let profile = UUID()

    private func file() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func fixture(_ store: FilmStore) async throws -> [WatchEvent] {
        let film = try await store.save(item: .manual(title: "Fixture", kind: .movie), status: .completed, profile: profile)
        let source = Source(.manual, connection: profile, profile: profile)
        let id = UUID().uuidString
        let variants = try [1, 2, 3].map { n in
            try WatchEvent(source: source, externalID: id, target: Target(work: film.id),
                           watchedAt: Date(timeIntervalSince1970: TimeInterval(n)), observedSeconds: 10 * n, diary: "Note \(n)")
        }
        let results = try await store.ingest(variants)
        XCTAssertEqual(results, [.inserted, .conflict, .conflict])
        return variants
    }

    func testSwapIsReversibleInRestoredArchiveAndDoesNotDoubleCount() async throws {
        let db = try FilmStore(url: file())
        let rows = try await fixture(db)
        try await db.preferConflict(rows[1], over: rows[0], profile: profile)
        let backup = file()
        try await db.backup(to: backup)
        let plan = try FilmRestorePlan(bytes: Data(contentsOf: backup), profile: profile)
        XCTAssertEqual(plan.events, [rows[1]])
        XCTAssertEqual(Set(plan.conflicts), [rows[0], rows[2]])
        let report = ArchiveStats(events: plan.events, profile: profile, period: .all, anchor: Date())
        XCTAssertEqual(report.observedSeconds, 20)
        let restored = try FilmStore(url: file())
        try await restored.restoreIntoEmptyArchive(plan, profile: profile)
        try await restored.preferConflict(rows[0], over: rows[1], profile: profile)
        let active = try await restored.events(profile: profile)
        let pending = try await restored.historyConflicts(profile: profile)
        XCTAssertEqual(active, [rows[0]])
        XCTAssertEqual(Set(pending), [rows[1], rows[2]])
    }

    func testForeignProfileFabricatedChoiceAndStaleSelectionRejected() async throws {
        let db = try FilmStore(url: file())
        let rows = try await fixture(db)
        do {
            try await db.preferConflict(rows[1], over: rows[0], profile: UUID())
            XCTFail("wrong profile")
        } catch FilmError.invalid {}
        let missing = try WatchEvent(source: rows[0].source, externalID: rows[0].externalID,
                                     target: rows[0].target, watchedAt: nil, observedSeconds: nil)
        do {
            try await db.preferConflict(missing, over: rows[0], profile: profile)
            XCTFail("not in archive")
        } catch FilmError.conflict {}
        try await db.preferConflict(rows[1], over: rows[0], profile: profile)
        do {
            try await db.preferConflict(rows[2], over: rows[0], profile: profile)
            XCTFail("stale comparison")
        } catch FilmError.conflict {}
        let active = try await db.events(profile: profile)
        XCTAssertEqual(active, [rows[1]])
    }

    func testSecondUpdateFailureRollsBackFirst() async throws {
        let url = file(), db = try FilmStore(url: url)
        let rows = try await fixture(db)
        var raw: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &raw), SQLITE_OK)
        defer { sqlite3_close(raw) }
        let trigger = "CREATE TRIGGER fail_choice BEFORE UPDATE ON conflicts BEGIN SELECT RAISE(ABORT,'fixture'); END"
        XCTAssertEqual(sqlite3_exec(raw, trigger, nil, nil, nil), SQLITE_OK)
        do {
            try await db.preferConflict(rows[1], over: rows[0], profile: profile)
            XCTFail("must roll back")
        } catch FilmError.storage {}
        let active = try await db.events(profile: profile)
        let pending = try await db.historyConflicts(profile: profile)
        XCTAssertEqual(active, [rows[0]])
        XCTAssertEqual(Set(pending), [rows[1], rows[2]])
    }
}
