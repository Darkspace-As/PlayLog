import XCTest
import BookLogSQLite
@testable import BookLogCore

final class ReadingPositionTests: XCTestCase {
    func testProgressStaleChangesRereadsAndIsolation() async throws {
        let store = try ReedenStore(path: ":memory:")
        let work = try await store.createWork(account: "A", title: "Synthetic")
        let edition = try await store.createEdition(account: "A", workID: work.id, label: "Print")
        let first = try await store.startRound(account: "A", editionID: edition.id, day: "2026-01-01")
        let marker = try ReadingPosition(page: 42, chapter: "第六章")
        try await store.setPosition(account: "A", runID: first.id, expected: nil, value: marker)
        do {
            try await store.setPosition(account: "A", runID: first.id, expected: nil, value: nil)
            XCTFail("stale bookmark overwrote new data")
        } catch RecordEditError.stale {}
        try await store.closeRound(account: "A", runID: first.id, day: "2026-01-02", state: .finished)
        let next = try await store.startRound(account: "A", editionID: edition.id, day: "2026-01-03")
        let old = try await store.position(account: "A", runID: first.id)
        let fresh = try await store.position(account: "A", runID: next.id)
        let other = try await store.position(account: "B", runID: first.id)
        let seconds = try await store.manualSeconds(account: "A")
        XCTAssertEqual(old, marker)
        XCTAssertNil(fresh)
        XCTAssertNil(other)
        XCTAssertNil(seconds)
        XCTAssertThrowsError(try ReadingPosition(page: 0, chapter: "章"))
        XCTAssertThrowsError(try ReadingPosition(page: nil, chapter: " "))
    }

    func testFavoritesAndPositionsSurviveRecoveryAndLegacyUpgrade() async throws {
        let store = try ReedenStore(path: ":memory:")
        let work = try await store.createWork(account: "A", title: "Synthetic")
        let edition = try await store.createEdition(account: "A", workID: work.id, label: "EPUB")
        let round = try await store.startRound(account: "A", editionID: edition.id, day: "2026-01-01")
        let marker = try ReadingPosition(page: nil, chapter: "后记")
        try await store.setPosition(account: "A", runID: round.id, expected: nil, value: marker)
        for _ in 0..<2 { try await store.setFavorite(account: "A", workID: work.id, enabled: true) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let snapshot = try await store.exportSnapshot(directory: folder)
        let staged = try await store.stageRecovery(from: snapshot, directory: folder)
        let recovered = try ReedenStore(path: staged.path)
        let matches = try await recovered.favorites(account: "A")
        let other = try await recovered.favorites(account: "B")
        let position = try await recovered.position(account: "A", runID: round.id)
        XCTAssertEqual(matches, [work])
        XCTAssertTrue(other.isEmpty)
        XCTAssertEqual(position, marker)
        try await recovered.setFavorite(account: "A", workID: work.id, enabled: false)
        let removed = try await recovered.favorite(account: "A", workID: work.id)
        XCTAssertFalse(removed)

        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(snapshot.path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db,"DROP TABLE favorites_v9; DROP TABLE positions_v9; PRAGMA user_version=8;",nil,nil,nil), SQLITE_OK)
        sqlite3_close(db)
        let v8 = try await store.stageRecovery(from: snapshot, directory: folder)
        let upgraded = try ReedenStore(path: v8.path)
        let books = try await upgraded.works(account: "A")
        let empty = try await upgraded.favorites(account: "A")
        XCTAssertEqual(books, [work])
        XCTAssertTrue(empty.isEmpty)
    }
}
