import XCTest
@testable import BookLogCore

final class CharacterNetworkTests: XCTestCase {
    private func row(_ table:String,_ body:String)throws->SourceRow {
        try ReedenBackup.decodeRow(table:table,payload:Data(("{"+body+",\"update_at\":\"2026-02-01 12:00:00\"}").utf8))
    }
    private func fixture() throws -> ReedenPreview {
        let rows = try [
            row("book", "\"id\":\"b1\",\"title\":\"Synthetic work\""),
            row("book", "\"id\":\"b2\",\"title\":\"Other synthetic work\""),
            row("book_character", "\"id\":\"p1\",\"book_id\":\"b1\",\"name\":\"Same name\",\"aliases\":\"Alpha\",\"sort_order\":1"),
            row("book_character", "\"id\":\"p2\",\"book_id\":\"b1\",\"name\":\"Same name\",\"aliases\":\"Beta\",\"sort_order\":2"),
            row("book_character", "\"id\":\"p3\",\"book_id\":\"b1\",\"name\":\"Gamma\",\"sort_order\":3"),
            row("book_character", "\"id\":\"p4\",\"book_id\":\"b2\",\"name\":\"Foreign book\""),
            row("book_character_relation", "\"id\":\"e1\",\"book_id\":\"b1\",\"from_role_id\":\"p1\",\"to_role_id\":\"p2\",\"relation_type\":\"Friend\""),
            row("book_character_relation", "\"id\":\"e2\",\"book_id\":\"b1\",\"from_role_id\":\"p2\",\"to_role_id\":\"p1\",\"relation_type\":\"Rival\""),
            row("book_character_relation", "\"id\":\"e3\",\"book_id\":\"b1\",\"from_role_id\":\"p1\",\"to_role_id\":\"p3\""),
            row("book_character_relation", "\"id\":\"e4\",\"book_id\":\"b1\",\"from_role_id\":\"p1\",\"to_role_id\":\"p1\""),
            row("book_character_relation", "\"id\":\"e5\",\"book_id\":\"b1\",\"from_role_id\":\"p1\",\"to_role_id\":\"p4\""),
            row("book_character_relation", "\"id\":\"e6\",\"book_id\":\"b1\",\"from_role_id\":\"p1\",\"to_role_id\":\"missing\"")
        ]
        return ReedenPreview(rows:rows)
    }
    func testIdentityAndBookAccountIsolation() async throws {
        let store = try ReedenStore(path:":memory:")
        _ = try await store.apply(fixture(),account:"a")
        _ = try await store.apply(fixture(),account:"b")
        let graph = try await store.characterNetwork(account:"a",bookID:"b1")
        XCTAssertEqual(graph.people.map(\.id),["p1","p2","p3"])
        XCTAssertEqual(graph.edges.map(\.id),["e1","e2","e3","e4"])
        XCTAssertEqual(graph.unresolvedCount,2)
        XCTAssertEqual(graph.people(matching:"same").map(\.id),["p1","p2"])
        XCTAssertEqual(graph.people(matching:"BETA").map(\.id),["p2"])
        let empty=try await store.characterNetwork(account:"none",bookID:"b1")
        XCTAssertTrue(empty.people.isEmpty); XCTAssertTrue(empty.edges.isEmpty)
        let other=try await store.characterNetwork(account:"a",bookID:"b2")
        XCTAssertEqual(other.people.map(\.id),["p4"]); XCTAssertTrue(other.edges.isEmpty)
    }
    func testBoundedNeighborhoodRetainsDirectionAndSelfEdges() async throws {
        let store=try ReedenStore(path:":memory:"); _ = try await store.apply(fixture(),account:"a")
        let graph=try await store.characterNetwork(account:"a",bookID:"b1")
        let small=try XCTUnwrap(graph.neighborhood(focusID:"p1",limit:1))
        XCTAssertEqual(small.neighbors.map(\.id),["p2"]); XCTAssertEqual(small.remainingNeighborCount,1)
        XCTAssertEqual(small.neighbors[0].edges.map(\.fromID),["p1","p2"])
        XCTAssertEqual(small.neighbors[0].edges.map(\.toID),["p2","p1"])
        XCTAssertEqual(small.selfEdges.map(\.id),["e4"])
        XCTAssertNil(try graph.neighborhood(focusID:"p4")); XCTAssertThrowsError(try graph.neighborhood(focusID:"p1",limit:13))
        let full=try XCTUnwrap(graph.neighborhood(focusID:"p1")); XCTAssertEqual(full.neighbors.map(\.id),["p2","p3"]); XCTAssertEqual(full.remainingNeighborCount,0)
    }
    func testLayoutPresetsPreserveEverySectionAndFallback() {
        for layout in ReadingHomeLayout.allCases {
            XCTAssertEqual(layout.sections.count,ReadingHomeSection.allCases.count)
            XCTAssertEqual(Set(layout.sections),Set(ReadingHomeSection.allCases))
        }
        XCTAssertEqual(ReadingHomeLayout.resolved("future"),.balanced)
        XCTAssertEqual(ReadingHomeLayout.focus.sections.first,.library)
        XCTAssertEqual(ReadingHomeLayout.analytics.sections[1],.heatmap)
    }
    func testPosterDataRetainsMissingMonthsAndSeparatesManual() async throws {
        let store=try ReedenStore(path:":memory:")
        let daily=try row("read_record","\"id\":\"d1\",\"book_id\":\"b1\",\"date\":\"2026-03-02\",\"read_seconds\":3600,\"word_count\":6000")
        let zero=try row("read_record","\"id\":\"d2\",\"book_id\":\"b1\",\"date\":\"2026-04-01\",\"read_seconds\":0")
        _ = try await store.apply(.init(rows:fixture().rows+[daily,zero]),account:"a")
        let work=try await store.createWork(account:"a",title:"Local only")
        let edition=try await store.createEdition(account:"a",workID:work.id,label:"Local edition")
        let round=try await store.startRound(account:"a",editionID:edition.id,day:"2026-03-02")
        _ = try await store.addManualEntry(account:"a",entry:.init(runID:round.id,day:"2026-03-02",zone:"Asia/Tokyo",seconds:900))
        let review=try await store.annualReview(account:"a",year:2026)
        let poster=AnnualPosterData(review:review)
        XCTAssertEqual(poster.sourceSeconds,3600); XCTAssertEqual(poster.words,6000)
        XCTAssertEqual(poster.monthSeconds.count,12); XCTAssertNil(poster.monthSeconds[0]); XCTAssertEqual(poster.monthSeconds[2],3600); XCTAssertEqual(poster.monthSeconds[3],0); XCTAssertEqual(poster.manualSeconds,900)
        let empty=AnnualPosterData(review:try await store.annualReview(account:"a",year:2025))
        XCTAssertNil(empty.sourceSeconds); XCTAssertTrue(empty.monthSeconds.allSatisfy{$0==nil})
    }

    func testStandaloneSeedFixture() async throws {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture=root.appendingPathComponent("DevHost/Fixtures/synthetic-ui.red")
        let preview=try ReedenBackup.read(Data(contentsOf:fixture)),store=try ReedenStore(path:":memory:")
        _ = try await store.apply(preview,account:"reeden.local-import")
        let graph=try await store.characterNetwork(account:"reeden.local-import",bookID:"synthetic-b1")
        XCTAssertEqual(graph.people.map(\.name),["Synthetic Lead","Synthetic Ally"])
        XCTAssertEqual(graph.edges.count,1)
        let continuing=try await store.searchBooks(account:"reeden.local-import",filter:.reading,sort:.recent,limit:3)
        XCTAssertEqual(continuing.map(\.title),["Synthetic Novel"])
    }
}
