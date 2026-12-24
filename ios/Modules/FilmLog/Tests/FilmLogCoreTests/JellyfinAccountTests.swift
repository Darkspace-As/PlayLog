import XCTest
@testable import FilmLogCore

final class JellyfinAccountTests: XCTestCase {
    private let identifier = "019ed069-d435-785d-a22a-ad3f07c8d70c"
    private let compact = "019ed069d435785da22aad3f07c8d70c"

    func testVerifyTokenOwnerAndPreserveLegacyLocalKey() throws {
        let data = Data("{\"Id\":\"\(identifier)\",\"Name\":\"Synthetic\"}".utf8)
        XCTAssertEqual(try JellyfinAccount.resolve(data, expected: ""), compact)
        XCTAssertEqual(try JellyfinAccount.resolve(data, expected: identifier.uppercased()), identifier.uppercased())
        XCTAssertThrowsError(try JellyfinAccount.resolve(data, expected: UUID().uuidString))
        XCTAssertThrowsError(try JellyfinAccount.resolve(Data(#"{"Id":"00000000000000000000000000000000"}"#.utf8), expected: ""))
        XCTAssertThrowsError(try JellyfinAccount.resolve(Data(#"{"Name":"Synthetic"}"#.utf8), expected: ""))
    }

    func testLegacySpellingNeedsAnUnambiguousVerifiedMatch() throws {
        let old = identifier.uppercased()
        XCTAssertEqual(try JellyfinAccount.preservingLegacySpelling(compact) { $0 == old }, old)
        XCTAssertEqual(try JellyfinAccount.preservingLegacySpelling(compact) { _ in false }, compact)
        XCTAssertThrowsError(try JellyfinAccount.preservingLegacySpelling(compact) { $0 == old || $0 == self.compact })
    }

    func testUseAuthenticatedCurrentUserAndScopedItemsThroughBasePath() throws {
        let url = try XCTUnwrap(URL(string: "https://example.invalid/jellyfin/"))
        let query = try JellyfinAccount.request(base: url, token: "demo-123")
        XCTAssertEqual(query.url?.absoluteString, "https://example.invalid/jellyfin/Users/Me")
        XCTAssertNil(query.value(forHTTPHeaderField: "X-Emby-Token"))
        XCTAssertEqual(query.value(forHTTPHeaderField: "Authorization"), "MediaBrowser Token=\"demo-123\"")
        let items = try JellyfinAccount.request(base: url, token: "demo-123", userID: identifier, start: 20)
        XCTAssertEqual(items.httpMethod, "GET")
        XCTAssertEqual(items.url?.path, "/jellyfin/Items")
        XCTAssertTrue(items.url?.query?.contains("UserId=\(compact)") == true)
        XCTAssertTrue(items.url?.query?.contains("StartIndex=20") == true)
        XCTAssertFalse(items.url?.absoluteString.contains("demo-123") == true)
        XCTAssertThrowsError(try JellyfinAccount.request(base: url, token: "bad\"header"))
        XCTAssertThrowsError(try JellyfinAccount.request(base: url, token: "demo", userID: "user"))
        XCTAssertThrowsError(try JellyfinAccount.request(base: URL(string: "http://example.invalid")!, token: "demo"))
    }
}
