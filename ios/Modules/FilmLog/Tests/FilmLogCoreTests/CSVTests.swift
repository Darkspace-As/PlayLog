import XCTest
@testable import FilmLogCore
final class CSVTests: XCTestCase {
    func testQuotedIDAndUnknownFields() throws {
        let work = UUID(), source = Source(.file,connection:UUID(),profile:UUID())
        let header = "externalID,work,episode,watchedAt,observedSeconds\r\n"
        let data = Data((header + "\"a,b\",\(work.uuidString),,,\r\n").utf8)
        let rows = try HistoryImport.decodeCSV(data,source:source,allowedTargets:[Target(work:work)])
        XCTAssertEqual(rows.first?.externalID,"a,b")
        XCTAssertNil(rows.first?.watchedAt)
        XCTAssertThrowsError(try HistoryImport.decodeCSV(Data((header + "a,\(work.uuidString),,,bad").utf8),source:source,allowedTargets:[Target(work:work)]))
        XCTAssertThrowsError(try HistoryImport.decodeCSV(data,source:source,allowedTargets:[]))
    }
}
