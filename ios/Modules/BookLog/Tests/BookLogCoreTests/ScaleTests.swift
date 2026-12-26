import Foundation
import XCTest
@testable import BookLogCore
final class ScaleTests:XCTestCase {
    func testLargeLibraryStorage() async throws {
        // Opt-in repeatable synthetic stress test. Measures the staging/query layer, not ZIP decoding or UI.
        guard ProcessInfo.processInfo.environment["BOOKLOG_SCALE"]=="1" else{throw XCTSkip("Set BOOKLOG_SCALE=1 for large storage test")}
        let start=Date(),store=try ReedenStore(path:":memory:");var rows:[SourceRow]=[];rows.reserveCapacity(160000)
        let rev="2026-01-01 00:00:00"
        func row(_ table:String,_ id:String,_ book:String?=nil,_ day:String?=nil,_ seconds:Int?=nil,_ title:String?=nil)->SourceRow {
            let payload=title.map{"{\"title\":\"\($0)\"}"} ?? "{}"
            return SourceRow(table:table,id:id,revision:rev,payload:payload,bookID:book,day:day,hour:nil,seconds:seconds,words:seconds.map{_ in 1000},title:title,author:title.map{_ in "合成作者"},progress:title.map{_ in 500},finish:nil)
        }
        for i in 0..<10000{rows.append(row("book","b\(i)",nil,nil,nil,"合成书 \(i)"));for j in 1...10{rows.append(row("read_record","d\(i)-\(j)","b\(i)",String(format:"2026-01-%02d",j),60))};for j in 0..<5{rows.append(row("book_notes","n\(i)-\(j)","b\(i)"))}}
        let before=Date(),result=try await store.apply(ReedenPreview(rows:rows),account:"synthetic-scale"),insertTime=Date().timeIntervalSince(before);XCTAssertEqual(result.inserted,160000)
        let queryStart=Date(),s=try await store.statistics(account:"synthetic-scale",from:"2026-01-01",to:"2026-01-31"),q=try await store.searchBooks(account:"synthetic-scale",query:"合成书",limit:100),n=try await store.notes(account:"synthetic-scale",limit:100),report=try await store.integrity(account:"synthetic-scale");let queryTime=Date().timeIntervalSince(queryStart)
        XCTAssertEqual(s.seconds,6000000);XCTAssertEqual(s.books,10000);XCTAssertEqual(s.days,10);XCTAssertEqual(q.count,100);XCTAssertEqual(n.count,100);XCTAssertTrue(report.healthy)
        let repeatStart=Date(),duplicate=try await store.apply(ReedenPreview(rows:rows),account:"synthetic-scale");XCTAssertEqual(duplicate.duplicate,160000);XCTAssertEqual(duplicate.inserted,0)
        print(String(format:"SYNTHETIC SCALE: 10000 books / 100000 daily / 50000 notes; import %.3fs, queries+integrity %.3fs, repeat %.3fs, total %.3fs",insertTime,queryTime,Date().timeIntervalSince(repeatStart),Date().timeIntervalSince(start)))
    }
}
