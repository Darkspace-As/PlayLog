import XCTest
@testable import BookLogCore
import BookLogSQLite

final class SmartShelvesTests:XCTestCase {
    private func sample()throws->ReedenPreview {
        func row(_ table:String,_ json:String)throws->SourceRow {try ReedenBackup.decodeRow(table:table,payload:Data(json.utf8))}
        let revision="\"update_at\":\"2026-01-01 12:00:00\""
        let values:[(String,String)]=[
            ("book","\"id\":\"a1\",\"title\":\"Synthetic Alpha\",\"author\":\"Author A\",\"type\":\"TXT\",\"category_id\":\"c1\",\"read_progress\":5000,\"read_finish_time\":\"2026-01-02 12:00:00\""),
            ("book","\"id\":\"b1\",\"title\":\"Synthetic Beta\",\"author\":\"Author B\",\"type\":\"EPUB\",\"category_id\":\"c2\",\"read_progress\":1000"),
            ("category","\"id\":\"c1\",\"name\":\"Shelf A\""),("category","\"id\":\"c2\",\"name\":\"Shelf B\""),
            ("book_tag","\"id\":\"t1\",\"name\":\"Tag A\""),("book_tag_relation","\"id\":\"r1\",\"book_id\":\"a1\",\"tag_id\":\"t1\""),("book_tag_relation","\"id\":\"r2\",\"book_id\":\"a1\",\"tag_id\":\"t1\""),
            ("read_record","\"id\":\"d1\",\"book_id\":\"a1\",\"date\":\"2026-01-01\",\"read_seconds\":3600,\"word_count\":6000"),
            ("read_record","\"id\":\"d2\",\"book_id\":\"b1\",\"date\":\"2026-01-02\",\"read_seconds\":1800,\"word_count\":3000"),
            ("read_record_hourly","\"id\":\"h1\",\"book_id\":\"a1\",\"date\":\"2026-01-01\",\"hour\":10,\"read_seconds\":1200"),
            ("read_record_hourly","\"id\":\"h2\",\"book_id\":\"b1\",\"date\":\"2026-01-02\",\"hour\":20,\"read_seconds\":900")]
        return try ReedenPreview(rows:values.map{try row($0.0,"{"+$0.1+","+revision+"}")})
    }
    func testFiltersAcrossAllGranularitiesAndDuplicateTags() async throws {
        let s=try ReedenStore(path:":memory:");_ = try await s.apply(sample(),account:"a");_ = try await s.apply(sample(),account:"b")
        let filters:[ReadingStatisticsFilter]=[.init(author:"Author A"),.init(format:"TXT"),.init(categoryID:"c1"),.init(tagID:"t1"),.init(author:"Author A",format:"TXT",categoryID:"c1",tagID:"t1")]
        for f in filters {let result=try await s.statistics(account:"a",from:"2026-01-01",to:"2026-01-31",filter:f);XCTAssertEqual(result.seconds,3600);XCTAssertEqual(result.words,6000);XCTAssertEqual(result.books,1);XCTAssertEqual(result.days,1);XCTAssertEqual(result.finished,1);XCTAssertEqual(result.hourlySeconds,1200);XCTAssertEqual(result.ranking.map(\.id),["a1"]);XCTAssertEqual(result.hours.map(\.hour),[10])}
        let mismatch=try await s.statistics(account:"a",filter:.init(author:"Author A",format:"EPUB"));XCTAssertNil(mismatch.seconds);XCTAssertEqual(mismatch.finished,0)
        let all=try await s.statistics(account:"a");XCTAssertEqual(all.seconds,5400)
        let empty=try await s.statistics(account:"none",filter:.init(tagID:"t1"));XCTAssertNil(empty.seconds)
        let injection=try await s.statistics(account:"a",filter:.init(author:"' OR 1=1 --"));XCTAssertNil(injection.seconds)
    }
    func testFacetOptionsSearchPaginationAndIsolation() async throws {
        let s=try ReedenStore(path:":memory:");_ = try await s.apply(sample(),account:"a")
        let one=try await s.statisticsOptions(account:"a",facet:.author,limit:1),two=try await s.statisticsOptions(account:"a",facet:.author,limit:1,offset:1),tag=try await s.statisticsOptions(account:"a",facet:.tag,query:"tag"),none=try await s.statisticsOptions(account:"b",facet:.tag)
        XCTAssertEqual(one.map(\.id),["Author A"]);XCTAssertEqual(two.map(\.id),["Author B"]);XCTAssertEqual(tag.map(\.id),["t1"]);XCTAssertTrue(none.isEmpty)
    }
    func testSmartShelfRuleUpdatesAndStaleEdits() async throws {
        let s=try ReedenStore(path:":memory:");_ = try await s.apply(sample(),account:"a")
        let shelf=try await s.saveSmartShelf(account:"a",name:"  My shelf  ",query:"Author A",filter:.finished,sort:.time,categoryID:"c1")
        XCTAssertEqual(shelf.name,"My shelf");let matches=try await s.smartShelfBooks(account:"a",id:shelf.id);XCTAssertEqual(matches.map(\.id),["a1"])
        do{_ = try await s.saveSmartShelf(account:"a",name:"my SHELF",query:"",filter:.all,sort:.title);XCTFail()}catch{XCTAssertEqual(error as? SmartShelfError,.duplicateName)}
        do{_ = try await s.saveSmartShelf(account:"b",name:"bad",query:"",filter:.all,sort:.title,categoryID:"c1");XCTFail()}catch{XCTAssertEqual(error as? SmartShelfError,.invalid)}
        let edited=try await s.saveSmartShelf(account:"a",expected:shelf,name:"My shelf",query:"Beta",filter:.reading,sort:.recent)
        let after=try await s.smartShelfBooks(account:"a",id:shelf.id);XCTAssertEqual(after.map(\.id),["b1"])
        do{try await s.deleteSmartShelf(account:"a",expected:shelf);XCTFail()}catch{XCTAssertEqual(error as? SmartShelfError,.changed)}
        do{try await s.deleteSmartShelf(account:"b",expected:edited);XCTFail()}catch{XCTAssertEqual(error as? SmartShelfError,.missing)}
        try await s.deleteSmartShelf(account:"a",expected:edited);let remaining=try await s.smartShelves(account:"a"),books=try await s.books(account:"a");XCTAssertTrue(remaining.isEmpty);XCTAssertEqual(books.count,2)
    }
    func testSmartShelfRecoveryAndV6Migration() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let s=try ReedenStore(path:":memory:");_ = try await s.apply(sample(),account:"a")
        let shelf=try await s.saveSmartShelf(account:"a",name:"Rule",query:"Alpha",filter:.all,sort:.title)
        let snap=try await s.exportSnapshot(directory:dir),staged=try await s.stageRecovery(from:snap,directory:dir),restored=try ReedenStore(path:staged.path)
        let result=try await restored.smartShelves(account:"a");XCTAssertEqual(result,[shelf])
        var db:OpaquePointer?;XCTAssertEqual(sqlite3_open(snap.path,&db),SQLITE_OK);guard let db else{return};let rc=sqlite3_exec(db,"DROP TABLE favorites_v9; DROP TABLE positions_v9; DROP TABLE source_holds_v8; DROP TABLE smart_shelves_v7; PRAGMA user_version=6;",nil,nil,nil);sqlite3_close(db);XCTAssertEqual(rc,SQLITE_OK)
        let legacy=try await s.stageRecovery(from:snap,directory:dir),migrated=try ReedenStore(path:legacy.path),summary=try await migrated.summary(account:"a"),rules=try await migrated.smartShelves(account:"a");XCTAssertEqual(summary.seconds,5400);XCTAssertTrue(rules.isEmpty)
    }
    func testAggregateReportHasNoIdentityOrBookNames() async throws {
        let s=try ReedenStore(path:":memory:");_ = try await s.apply(sample(),account:"private-account")
        let year=try await s.annualReview(account:"private-account",year:2026),report=year.aggregateReport
        XCTAssertTrue(report.contains("5400"));XCTAssertTrue(report.contains("手工记录时长（独立，秒）：未提供"));XCTAssertFalse(report.contains("Synthetic"));XCTAssertFalse(report.contains("Author A"));XCTAssertFalse(report.contains("Tag A"));XCTAssertFalse(report.contains("private-account"))
    }
}
