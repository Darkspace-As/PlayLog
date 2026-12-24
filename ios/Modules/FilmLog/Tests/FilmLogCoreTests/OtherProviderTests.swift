import XCTest
@testable import FilmLogCore
final class OtherProviderTests: XCTestCase {
    func testPlexHistoryKeepsUnknownDate() throws {
        let rows = try PlexHistoryReader.decode(Data(#"{"MediaContainer":{"Metadata":[{"historyKey":"1","ratingKey":"2","title":"Fixture"}]}}"#.utf8))
        XCTAssertEqual(rows.count,1); XCTAssertNil(rows.first?.viewedAt)
        let request = try PlexHistoryReader.request(base:URL(string:"https://example.com")!,token:"fixture")
        XCTAssertEqual(request.value(forHTTPHeaderField:"X-Plex-Token"),"fixture")
        XCTAssertFalse(request.url!.absoluteString.contains("fixture"))
    }
    func testSimklDoesNotInventProgress() throws {
        let result = try SimklReader.decode(Data(#"{"anime":[{"status":"watching"}]}"#.utf8))
        XCTAssertNil(result.anime?.first?.watched_episodes_count)
        XCTAssertNil(result.movies)
        XCTAssertThrowsError(try SimklReader.request(token:"bad\nheader",clientID:"fixture"))
    }
}
