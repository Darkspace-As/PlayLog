import XCTest
@testable import FilmLogCore
final class ImportTests: XCTestCase {
    func testExplicitMappingAndUnknownFields() throws {
        let work = UUID(), profile = UUID(), source = Source(.file,connection:UUID(),profile:profile)
        let data = Data("[{\"externalID\":\"one\",\"work\":\"\(work.uuidString)\"}]".utf8)
        let rows = try HistoryImport.decodeJSON(data,source:source,allowedTargets:[Target(work:work)])
        XCTAssertEqual(rows.count,1); XCTAssertNil(rows[0].watchedAt); XCTAssertNil(rows[0].observedSeconds)
        XCTAssertThrowsError(try HistoryImport.decodeJSON(data,source:source,allowedTargets:[]))
    }
    func testTraktRequestCredentialsNotInURL() throws {
        let request = try TraktReadRequest.history(page:2,token:"fixture-token",clientID:"fixture-client")
        XCTAssertEqual(request.url?.host,"api.trakt.tv")
        XCTAssertEqual(request.value(forHTTPHeaderField:"Authorization"),"Bearer fixture-token")
        XCTAssertFalse(request.url!.absoluteString.contains("fixture-token"))
        XCTAssertThrowsError(try TraktReadRequest.history(page:1,token:"bad\nheader",clientID:"client"))
    }
}
