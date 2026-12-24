import XCTest
@testable import FilmLogCore
final class ImportStoreTests: XCTestCase {
    func testImportIsIdempotentAndRejectsForeignWork() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let store = try FilmStore(url:dir.appendingPathComponent("film.sqlite")), p = UUID(), connection = UUID()
        let entry = try await store.save(item:.manual(title:"Fixture",kind:.movie),status:.completed,profile:p)
        let data = Data("[{\"externalID\":\"one\",\"work\":\"\(entry.id.uuidString)\"}]".utf8)
        let first = try await store.importHistoryJSON(data,profile:p,connection:connection)
        let second = try await store.importHistoryJSON(data,profile:p,connection:connection)
        XCTAssertEqual(first,[.inserted]); XCTAssertEqual(second,[.repeated])
        do { _ = try await store.importHistoryJSON(data,profile:UUID(),connection:connection); XCTFail("foreign work") } catch FilmError.invalid {}
        let rows = try await store.events(profile:p)
        XCTAssertEqual(rows.count,1); XCTAssertNil(rows.first?.watchedAt)
    }
}
