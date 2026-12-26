import XCTest
@testable import FilmLogCore
final class BangumiTests: XCTestCase {
    func testCollectionStatusAndUnknownProgress() throws {
        let page = try BangumiReader.decode(Data(#"{"total":2,"data":[{"subject_id":42,"type":3,"ep_status":4},{"subject_id":43,"type":2}]}"#.utf8))
        XCTAssertEqual(page.data.first?.status,.watching)
        XCTAssertEqual(page.data.first?.ep_status,4)
        XCTAssertNil(page.data.last?.ep_status)
        XCTAssertEqual(page.data.last?.status,.completed)
        XCTAssertThrowsError(try BangumiReader.request(username:"../x",token:"fixture"))
    }
}
