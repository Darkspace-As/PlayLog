import XCTest
@testable import FilmLogCore
final class ServerSnapshotTests: XCTestCase {
    func testSnapshotNotHistory() throws {
        let target = Target(work:UUID()), source = Source(.emby,connection:UUID(),profile:UUID())
        let data = Data(#"{"Items":[{"Id":"a","Type":"Movie","ProviderIds":{"Tmdb":"42"},"UserData":{"Played":true,"PlayCount":3,"PlaybackPositionTicks":650000000}},{"Id":"b","Type":"Movie"}],"TotalRecordCount":2}"#.utf8)
        let result = try ServerSnapshotReader.decode(data,source:source,movies:[42:target],episodes:[:],capturedAt:Date())
        XCTAssertEqual(result.snapshots.count,1); XCTAssertEqual(result.unmatched,1)
        XCTAssertEqual(result.snapshots.first?.positionSeconds,65); XCTAssertEqual(result.snapshots.first?.playCount,3)
    }
    func testRequestUsesHeaderAndHTTPS() throws {
        let request = try ServerSnapshotReader.request(provider:.jellyfin,base:URL(string:"https://example.com/jellyfin")!,userID:"abc",token:"fixture")
        XCTAssertEqual(request.url?.path,"/jellyfin/Users/abc/Items")
        XCTAssertEqual(request.value(forHTTPHeaderField:"X-Emby-Token"),"fixture")
        XCTAssertFalse(request.url!.absoluteString.contains("fixture"))
        XCTAssertThrowsError(try ServerSnapshotReader.request(provider:.emby,base:URL(string:"http://example.com")!,userID:"abc",token:"fixture"))
    }
}
