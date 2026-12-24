import XCTest
import BookLogSQLite
@testable import BookLogCore

final class DatabaseBoundaryTests: XCTestCase {
    private func foreignDatabase(_ url: URL, sql: String) throws {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
    }

    func testForeignDatabaseAndSameVersionRejectedBeforeWAL() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        for version in [0, 1, 3, 4, 5, 6, 7, 8, 999] {
            let url = root.appendingPathComponent("other-\(version).sqlite")
            try foreignDatabase(url, sql: "CREATE TABLE library(id TEXT); INSERT INTO library VALUES('fixture'); PRAGMA user_version=\(version);")
            let before = try Data(contentsOf: url)
            XCTAssertThrowsError(try ReedenStore(path: url.path))
            XCTAssertThrowsError(try ReadingStore(path: url.path))
            XCTAssertEqual(try Data(contentsOf: url), before)
            for suffix in ["-wal", "-shm", "-journal"] {
                XCTAssertFalse(FileManager.default.fileExists(atPath: url.path + suffix))
            }
        }
    }

    func testUnknownTriggersAndForeignApplicationIDFailClosed() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try ReedenStore(path: ":memory:")
        let file = try await source.exportSnapshot(directory: root)
        try foreignDatabase(file, sql: "CREATE TRIGGER other AFTER INSERT ON diagnostics BEGIN SELECT 1; END;")
        let before = try Data(contentsOf: file)
        XCTAssertThrowsError(try ReedenStore(path: file.path))
        XCTAssertEqual(try Data(contentsOf: file), before)
        let other = root.appendingPathComponent("empty.sqlite")
        try foreignDatabase(other, sql: "PRAGMA application_id=7;")
        XCTAssertThrowsError(try ReedenStore(path: other.path))
        XCTAssertThrowsError(try ReadingStore(path: other.path))
    }

    func testBothStoresReopenTheirOwnArchiveAndRejectEachOther() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("reading.sqlite")
        let synthetic = root.appendingPathComponent("synthetic.sqlite")
        let store = try ReedenStore(path: original.path)
        _ = try await store.createWork(account: "test", title: "Fixture")
        let reopened = try ReedenStore(path: original.path)
        let rows = try await reopened.works(account: "test")
        XCTAssertEqual(rows.count, 1)
        XCTAssertThrowsError(try ReadingStore(path: original.path))
        _ = try ReadingStore(path: synthetic.path)
        _ = try ReadingStore(path: synthetic.path)
        XCTAssertThrowsError(try ReedenStore(path: synthetic.path))
        let link = root.appendingPathComponent("link.sqlite")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
        XCTAssertThrowsError(try ReedenStore(path: link.path))
    }
}
