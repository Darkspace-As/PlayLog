import XCTest
import Foundation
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

    func testLateRequestCannotReplaceAnotherArchiveOrGame() {
        let first=ScopedRequest(scope:["server-a","archive-a","steam-player-a","620"])
        let later=ScopedRequest(scope:first.scope)
        XCTAssertTrue(first.accepts(first,scope:first.scope))
        XCTAssertFalse(first.accepts(later,scope:first.scope))
        XCTAssertFalse(first.accepts(first,scope:["server-a","archive-b","steam-player-a","620"]))
        XCTAssertFalse(first.accepts(first,scope:["server-b","archive-a","steam-player-a","620"]))
        XCTAssertFalse(first.accepts(first,scope:["server-a","archive-a","steam-player-b","620"]))
        XCTAssertFalse(first.accepts(nil,scope:first.scope))
    }

    func testStoreRequestScopeSeparatesGamesRegionsAndConnections() throws {
        let a=try XCTUnwrap(URL(string:"https://a.example.invalid"))
        let b=try XCTUnwrap(URL(string:"https://b.example.invalid"))
        func scope(_ game:Int=620,_ region:String="cn",_ host:URL?=nil,_ credential:String="fixture-a",_ archive:String?="fixture-archive")->[String] {
            StoreRequestScope.game(game,region:region,base:host ?? a,key:credential,archive:archive)
        }
        let current=scope()
        XCTAssertEqual(current,scope())
        XCTAssertNotEqual(current,scope(621))
        XCTAssertNotEqual(current,scope(620,"jp"))
        XCTAssertNotEqual(current,scope(620,"cn",b))
        XCTAssertNotEqual(current,scope(620,"cn",a,"fixture-b"))
        XCTAssertNotEqual(current,scope(620,"cn",a,"fixture-a","archive-b"))
        XCTAssertNotEqual(scope(620,"cn",a,"fixture-a",nil),scope(620,"cn",a,"fixture-a",""))
        let local=StoreRequestScope.game(620,region:"cn",base:nil,key:"unused-a",archive:"x")
        XCTAssertEqual(local,StoreRequestScope.game(620,region:"cn",base:nil,key:"unused-b",archive:"y"))
        XCTAssertNotEqual(current,local)
    }

    func testScopedStoreResponsesAndReviewFiltersRejectLateResults() throws {
        let base=try XCTUnwrap(URL(string:"https://a.example.invalid"))
        let scope=StoreRequestScope.game(620,region:"cn",base:base,key:"fixture-a",archive:"fixture")
        let request=ScopedRequest(scope:scope)
        XCTAssertTrue(request.accepts(request,scope:scope))
        XCTAssertFalse(request.accepts(ScopedRequest(scope:scope),scope:scope))
        XCTAssertFalse(request.accepts(nil,scope:scope))
        XCTAssertFalse(request.accepts(request,scope:StoreRequestScope.game(620,region:"jp",base:base,key:"fixture-a",archive:"fixture")))
        XCTAssertFalse(request.accepts(request,scope:StoreRequestScope.game(620,region:"cn",base:base,key:"fixture-b",archive:"fixture")))
        let filter=ScopedRequest(scope:scope+["all|0|0"])
        XCTAssertFalse(filter.accepts(filter,scope:scope+["schinese|0|0"]))
    }

}
