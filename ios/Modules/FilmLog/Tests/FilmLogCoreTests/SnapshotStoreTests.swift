import XCTest
@testable import FilmLogCore
final class SnapshotStoreTests: XCTestCase {
    func testSnapshotsPersistWithoutInventingHistory() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let url = dir.appendingPathComponent("film.sqlite"), p = UUID(), store = try FilmStore(url:url)
        _ = try await store.save(item:CatalogItem(source:.tmdbMovie,externalID:"42",title:"Fixture",kind:.movie),status:.planned,profile:p)
        let source = Source(.jellyfin,connection:UUID(),profile:p)
        let data = Data(#"{"Items":[{"Id":"a","Type":"Movie","ProviderIds":{"Tmdb":"42"},"UserData":{"Played":true,"PlayCount":3}}]}"#.utf8)
        _ = try await store.saveServerSnapshots(data,source:source,capturedAt:Date(timeIntervalSince1970:100))
        let reopened = try FilmStore(url:url), rows = try await reopened.serverSnapshots(source:source)
        XCTAssertEqual(rows.count,1); XCTAssertEqual(rows.first?.playCount,3)
        let events = try await reopened.events(profile:p); XCTAssertTrue(events.isEmpty)
    }
}
