import XCTest
@testable import PlayLog

final class PageWindowTests: XCTestCase {
    func testConsumedOrRepeatedCursorStopsAndFailureCanRetry() {
        var pages = PageWindow<String>()
        pages.receive("*",next:"a",added:3)
        XCTAssertTrue(pages.canRequest("a"))
        // A failed request does not commit the cursor.
        XCTAssertTrue(pages.canRequest("a"))
        pages.receive("a",next:"b",added:1)
        XCTAssertFalse(pages.canRequest("a"))
        pages.receive("b",next:"a",added:1)
        XCTAssertNil(pages.next)
        pages = PageWindow()
        pages.receive("*",next:"*",added:12)
        XCTAssertNil(pages.next)
    }

    func testZeroGrowthAndFilteredPagesCannotLoop() {
        var pages = PageWindow<Int>()
        pages.receive(0,next:25,added:25,visibleGrowth:false)
        XCTAssertTrue(pages.canRequest(25))
        pages.receive(25,next:50,added:17,visibleGrowth:false)
        XCTAssertTrue(pages.paused)
        XCTAssertFalse(pages.canRequest(50))
        pages.filtersChanged()
        XCTAssertTrue(pages.canRequest(50))
        pages.receive(50,next:75,added:0)
        XCTAssertNil(pages.next)
        XCTAssertFalse(pages.paused)
    }
}
