import XCTest
import CSQLite
@testable import FilmLogCore

final class RestoreTests: XCTestCase {
    private func directory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func execute(_ sql: String, at file: URL) throws {
        var handle: OpaquePointer?
        defer { if let handle { sqlite3_close(handle) } }
        guard sqlite3_open(file.path, &handle) == SQLITE_OK, sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else {
            throw FilmError.storage("test setup")
        }
    }

    func testRestoreRoundTripAndRefuseOverwrite() async throws {
        let dir = try directory(), profile = UUID()
        let db = try FilmStore(url: dir.appendingPathComponent("source.sqlite"))
        let item = try CatalogItem(source: .tmdbMovie, externalID: "12", title: "Fixture", kind: .movie)
        let entry = try await db.save(item: item, status: .completed, profile: profile)
        let source = Source(.file, connection: UUID(), profile: profile)
        let rows = try [10, 30].map { seconds in
            try WatchEvent(source: source, externalID: "a", target: Target(work: entry.id),
                           watchedAt: nil, observedSeconds: seconds)
        }
        _ = try await db.ingest(rows)
        let server = Source(.emby, connection: UUID(), profile: profile)
        let data = Data(#"{"Items":[{"Id":"a","Type":"Movie","ProviderIds":{"Tmdb":"12"},"UserData":{"PlayCount":3}}]}"#.utf8)
        _ = try await db.saveServerSnapshots(data, source: server, capturedAt: Date(timeIntervalSince1970: 1))
        var archive = PersonalArchive()
        archive.notes[entry.id] = PersonalNote(rating: 8)
        try await db.savePersonalArchive(archive, profile: profile, expectedRevision: archive.revision)
        let backup = dir.appendingPathComponent("backup.sqlite")
        try await db.backup(to: backup)
        let bytes = try Data(contentsOf: backup)
        XCTAssertThrowsError(try FilmRestorePlan(bytes: bytes, profile: UUID()))
        let plan = try FilmRestorePlan(bytes: bytes, profile: profile)
        XCTAssertEqual(plan.inspection.eventRows, 1)
        let target = try FilmStore(url: dir.appendingPathComponent("target.sqlite"))
        do { try await target.restoreIntoEmptyArchive(plan, profile: UUID()); XCTFail("wrong profile") }
        catch FilmError.invalid {}
        try await target.restoreIntoEmptyArchive(plan, profile: profile)
        do { try await target.restoreIntoEmptyArchive(plan, profile: profile); XCTFail("overwrite") }
        catch FilmError.conflict {}
        let restored = dir.appendingPathComponent("restored.sqlite")
        try await target.backup(to: restored)
        let result = try FilmRestorePlan(bytes: Data(contentsOf: restored), profile: profile)
        XCTAssertEqual(result.works, [entry])
        XCTAssertEqual(result.events, [rows[0]])
        XCTAssertEqual(result.conflicts, [rows[1]])
        XCTAssertEqual(result.personal?.notes, archive.notes)
        XCTAssertEqual(result.snapshots.first?.playCount, 3)
    }

    func testRejectModifiedKeysForeignTablesAndDanglingEvents() async throws {
        let dir = try directory(), profile = UUID()
        let db = try FilmStore(url: dir.appendingPathComponent("source.sqlite"))
        let entry = try await db.save(item: .manual(title: "Fixture", kind: .movie), status: .planned, profile: profile)
        try await db.recordMovieWatch(entryID: entry.id, profile: profile, watchedAt: Date(timeIntervalSince1970: 100))
        for sql in ["UPDATE library SET identity='wrong'", "CREATE TABLE unrelated (x INT)",
                    "DELETE FROM library", "UPDATE events SET payload=x'00'"] {
            let backup = dir.appendingPathComponent(UUID().uuidString)
            try await db.backup(to: backup)
            try execute(sql, at: backup)
            XCTAssertThrowsError(try FilmRestorePlan(bytes: Data(contentsOf: backup), profile: profile))
        }
    }

    func testV4AndRollbackOnWriteFailure() async throws {
        let dir = try directory(), profile = UUID()
        let db = try FilmStore(url: dir.appendingPathComponent("source.sqlite"))
        let entry = try await db.save(item: .manual(title: "Fixture", kind: .movie), status: .planned, profile: profile)
        try await db.recordMovieWatch(entryID: entry.id, profile: profile, watchedAt: Date(timeIntervalSince1970: 100))
        let backup = dir.appendingPathComponent("old.sqlite")
        try await db.backup(to: backup)
        try execute("DROP TABLE source_snapshots; PRAGMA user_version=4", at: backup)
        let plan = try FilmRestorePlan(bytes: Data(contentsOf: backup), profile: profile)
        let file = dir.appendingPathComponent("live.sqlite"), target = try FilmStore(url: file)
        try execute("CREATE TRIGGER reject BEFORE INSERT ON events BEGIN SELECT RAISE(ABORT,'fixture'); END", at: file)
        do { try await target.restoreIntoEmptyArchive(plan, profile: profile); XCTFail("write failure") }
        catch FilmError.storage(_) {}
        let works = try await target.library(profile: profile)
        XCTAssertTrue(works.isEmpty)
        try execute("DROP TRIGGER reject", at: file)
        try await target.restoreIntoEmptyArchive(plan, profile: profile)
        let events = try await target.events(profile: profile)
        XCTAssertEqual(events.count, 1)
    }
}

extension RestoreTests {
    func testRejectForeignStoresWithoutMutationBeforeMigration() throws {
        let dir = try directory()
        for version in 0...5 {
            let file = dir.appendingPathComponent("foreign-\(version).sqlite")
            try execute("CREATE TABLE reading_log (profile TEXT); INSERT INTO reading_log VALUES('synthetic'); PRAGMA user_version=\(version)", at: file)
            let original = try Data(contentsOf: file)
            XCTAssertThrowsError(try FilmStore(url: file))
            XCTAssertEqual(try Data(contentsOf: file), original)
        }
        let file = dir.appendingPathComponent("spoof.sqlite")
        try execute("CREATE TABLE events (wrong INT); CREATE TABLE conflicts (wrong INT); PRAGMA user_version=1", at: file)
        let original = try Data(contentsOf: file)
        XCTAssertThrowsError(try FilmStore(url: file))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testOpenAndReopenAllHistoricalSchemas() async throws {
        let dir = try directory()
        for version in 0...5 {
            let file = dir.appendingPathComponent("v\(version).sqlite")
            let sql = FilmSchema.migrations.prefix(version).flatMap { $0 }.joined(separator: ";")
            try execute(sql + ";PRAGMA user_version=\(version)", at: file)
            _ = try FilmStore(url: file)
            let reopened = try FilmStore(url: file)
            let entries = try await reopened.library(profile: UUID())
            XCTAssertTrue(entries.isEmpty)
        }
    }
}
