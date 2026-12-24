import XCTest
@testable import FilmLogCore
final class BackupInspectionTests: XCTestCase {
    func testInspectSnapshotAndRejectInvalidFile() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let store = try FilmStore(url:dir.appendingPathComponent("live.sqlite"))
        _ = try await store.save(item:.manual(title:"Fixture",kind:.movie),status:.planned,profile:UUID())
        let backup = dir.appendingPathComponent("backup.sqlite")
        try await store.backup(to:backup)
        let result = try FilmBackupInspector.inspect(url:backup)
        XCTAssertEqual(result.schemaVersion,4)
        XCTAssertEqual(result.libraryRows,1)
        XCTAssertEqual(result.eventRows,0)
        let bad = dir.appendingPathComponent("bad.sqlite")
        try Data("not a database".utf8).write(to:bad)
        XCTAssertThrowsError(try FilmBackupInspector.inspect(url:bad))
    }
}
