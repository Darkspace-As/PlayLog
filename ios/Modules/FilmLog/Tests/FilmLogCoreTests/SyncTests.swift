import XCTest
@testable import FilmLogCore
final class SyncTests: XCTestCase {
    func testTraktMatchingAndUnknownDuration() throws {
        let source = Source(.trakt,connection:UUID(),profile:UUID()), target = Target(work:UUID())
        let data = Data(#"[{"id":1,"type":"movie","movie":{"ids":{"trakt":9,"tmdb":42}}},{"id":2,"type":"movie","movie":{"ids":{"trakt":10,"tmdb":43}}}]"#.utf8)
        let preview = try TraktHistorySync.preview(data,source:source,movies:[42:target],episodes:[:])
        XCTAssertEqual(preview.received,2); XCTAssertEqual(preview.unmatched,1)
        XCTAssertEqual(preview.events.first?.target,target); XCTAssertNil(preview.events.first?.observedSeconds)
    }
}
