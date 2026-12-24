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

    func testRealNearLimitExportRestoreAndOversizedMergeRollback() async throws {
        let dir = try directory(), profile = UUID()
        let source = try FilmStore(url: dir.appendingPathComponent("source.sqlite"))
        let movie = try CatalogItem.manual(title: "Capacity fixture", kind: .movie)
        let entry = try await source.save(item: movie, status: .completed, profile: profile)
        let origin = Source(.manual, connection: profile, profile: profile)
        let diary = String(repeating: "x", count: 32_768)
        func records(_ range: Range<Int>) throws -> [WatchEvent] {
            try range.map { index in
                try WatchEvent(source: origin, externalID: String(format: "00000000-0000-0000-0000-%012d", index),
                               target: Target(work: entry.id), watchedAt: nil, observedSeconds: index, diary: diary)
            }
        }
        // Follow actual page growth instead of assuming the platform page size.
        var n = 0
        var size = try await source.backupInventory()
        while size.bytes < 63_500_000 {
            let next = n + max(1, min(100, Int(63_500_000 - size.bytes) / 50_000))
            _ = try await source.ingest(records(n..<next))
            n = next
            size = try await source.backupInventory()
        }
        XCTAssertTrue(size.exportable)
        XCTAssertEqual(size.events, Int64(n))
        let portable = dir.appendingPathComponent("backup.sqlite")
        try await source.exportBackup(to: portable)
        let length = try portable.resourceValues(forKeys: [.fileSizeKey]).fileSize
        XCTAssertEqual(length, Int(size.bytes))
        let plan = try FilmRestorePlan(bytes: Data(contentsOf: portable), profile: profile)
        XCTAssertEqual(plan.events.count, n)
        XCTAssertEqual(plan.events.first?.diary, diary)
        let receiver = try FilmStore(url: dir.appendingPathComponent("restored.sqlite"))
        try await receiver.restoreIntoEmptyArchive(plan, profile: profile)
        let rebuilt = try await receiver.backupInventory()
        XCTAssertEqual(rebuilt.events, size.events)
        XCTAssertTrue(rebuilt.exportable)
        let addition = try FilmStore(url: dir.appendingPathComponent("extra.sqlite"))
        let extra = try await addition.save(item: .manual(title: "Additional", kind: .movie), status: .planned, profile: profile)
        let extraEvents = try (0..<32).map { index in
            try WatchEvent(source: origin, externalID: UUID().uuidString, target: Target(work: extra.id),
                           watchedAt: nil, observedSeconds: index, diary: diary)
        }
        _ = try await addition.ingest(extraEvents)
        let extraFile = dir.appendingPathComponent("additional-backup.sqlite")
        try await addition.exportBackup(to: extraFile)
        let extraPlan = try FilmRestorePlan(bytes: Data(contentsOf: extraFile), profile: profile)
        let preview = try await receiver.previewMerge(extraPlan, profile: profile)
        XCTAssertEqual(preview.events.count, 32)
        do {
            try await receiver.commitMerge(preview, profile: profile)
            XCTFail("over-limit merge committed")
        } catch FilmArchiveCapacity.exceeded {}
        let rolledBack = try await receiver.backupInventory()
        XCTAssertEqual(rolledBack.events, rebuilt.events)
        XCTAssertEqual(rolledBack.works, rebuilt.works)
        XCTAssertEqual(rolledBack.bytes, rebuilt.bytes)
        _ = try await source.ingest(records(n..<n+32))
        let oversized = try await source.backupInventory()
        XCTAssertFalse(oversized.exportable)
        let forbidden = dir.appendingPathComponent("oversized.sqlite")
        do { try await source.exportBackup(to: forbidden); XCTFail("oversized snapshot") }
        catch FilmError.invalid {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: forbidden.path))
        print("FilmBackup-large events=\(n) source=\(size.bytes) restored=\(rebuilt.bytes) rollback=\(rolledBack.bytes) refused=\(oversized.bytes)")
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

extension RestoreTests {
    func testBackupInventoryUsesMainArchiveOnlyAndReflectsPairingBlock() async throws {
        let dir = try directory(), profile = UUID()
        let url = dir.appendingPathComponent("main.sqlite")
        let local = try FilmStore(url: url)
        let empty = try await local.backupInventory()
        XCTAssertEqual(empty.events, 0)
        XCTAssertEqual(empty.works, 0)
        XCTAssertFalse(empty.personal)
        let initial = try await local.pairedForCloud()
        XCTAssertFalse(initial)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["main.sqlite"])
        let code = try await local.prepareCloud()
        try await local.pairCloud(peer: UUID())
        let blocked = try await local.pairedForCloud()
        XCTAssertTrue(blocked)
        let paired = try await local.backupInventory()
        XCTAssertEqual(paired.bytes, empty.bytes)
        try await local.unpairCloud(localID: XCTUnwrap(UUID(uuidString: code)))
        let unlocked = try await local.pairedForCloud()
        XCTAssertFalse(unlocked)
        let movie = try await local.save(item: .manual(title: "Inventory", kind: .movie), status: .planned, profile: profile)
        let source = Source(.file, connection: UUID(), profile: profile)
        let history = try [1, 2].map {
            try WatchEvent(source: source, externalID: "same", target: Target(work: movie.id),
                           watchedAt: nil, observedSeconds: $0)
        }
        _ = try await local.ingest(history)
        var personal = PersonalArchive()
        personal.notes[movie.id] = PersonalNote(review: "Private")
        try await local.savePersonalArchive(personal, profile: profile, expectedRevision: personal.revision)
        let facts = try await local.backupInventory()
        XCTAssertEqual(facts.events, 1)
        XCTAssertEqual(facts.conflicts, 1)
        XCTAssertTrue(facts.personal)
        let destination = dir.appendingPathComponent("snapshot.sqlite")
        try await local.exportBackup(to: destination)
        XCTAssertEqual(Int64(try Data(contentsOf: destination).count), facts.bytes)
    }

    func testDuplicateLogicalKeysWithDifferentSourceSpellingsAreRejectedBeforePreview() async throws {
        let dir = try directory(), profile = UUID()
        let store = try FilmStore(url: dir.appendingPathComponent("main.sqlite"))
        let item = try CatalogItem(source: .tmdbMovie, externalID: "12", title: "Fixture", kind: .movie)
        let entry = try await store.save(item: item, status: .completed, profile: profile)
        let source = Source(.file, connection: UUID(), profile: profile)
        let history = try [100, 200].map {
            try WatchEvent(source: source, externalID: "event", target: Target(work: entry.id),
                           watchedAt: nil, observedSeconds: $0)
        }
        _ = try await store.ingest(history)
        let server = Source(.emby, connection: UUID(), profile: profile)
        let data = Data(#"{"Items":[{"Id":"abc","Type":"Movie","ProviderIds":{"Tmdb":"12"},"UserData":{"PlayCount":2}}]}"#.utf8)
        _ = try await store.saveServerSnapshots(data, source: server, capturedAt: Date(timeIntervalSince1970: 12))
        for (table, key) in [("events", "external_id"), ("conflicts", "external_id"), ("source_snapshots", "item")] {
            let copy = dir.appendingPathComponent(UUID().uuidString)
            try await store.backup(to: copy)
            try execute("INSERT INTO \(table) SELECT ' ' || source,\(key),payload FROM \(table)", at: copy)
            XCTAssertThrowsError(try FilmRestorePlan(bytes: Data(contentsOf: copy), profile: profile))
        }
    }
}
