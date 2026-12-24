import XCTest
@testable import BookLogCore

final class OpenLibraryTests: XCTestCase {
    private static let fixture = Data(#"""
    {"docs":[
      {"title":"Fixture","author_name":["A","B"],"publisher":["wrong"],"isbn":["wrong"],
       "editions":{"docs":[{"key":"/books/OL42M","title":"Selected","publisher":["P"],"isbn":["9780141439518","0141439513"]},
         {"key":"/books/OL42M"},{"key":"/books/OL43M"},{"key":"bad"}]}},
      {"title":"Missing editions"}
    ]}
    """#.utf8)

    func testQueryPrivacyAndISBNValidation() throws {
        let query = "C++ & 笔记 #1"
        let request = try OpenLibrarySearch.request(field: .title, text: query)
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.host, "openlibrary.org")
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.path, "/search.json")
        XCTAssertEqual(request.timeoutInterval, 12)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertNil(request.httpBody)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.map(\.name), ["title","fields","limit"])
        XCTAssertEqual(items.first?.value, query)
        XCTAssertFalse(url.absoluteString.contains("+"))
        XCTAssertEqual(OpenLibrarySearch.isbn("978-0-14-143951-8"), "9780141439518")
        XCTAssertEqual(OpenLibrarySearch.isbn("0-14-143951-3"), "0141439513")
        XCTAssertNil(OpenLibrarySearch.isbn("9780141439519"))
        XCTAssertThrowsError(try OpenLibrarySearch.request(field: .title, text: " \n"))
        XCTAssertThrowsError(try OpenLibrarySearch.request(field: .isbn, text: "123"))
    }

    func testEditionScopedMappingMissingFieldsAndLimits() throws {
        let items = try OpenLibrarySearch.decode(Self.fixture)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.first?.author, "A、B")
        XCTAssertEqual(items.first?.editionTitle, "Selected")
        XCTAssertEqual(items.first?.publisher, "P")
        XCTAssertNil(items.last?.publisher)
        XCTAssertNil(items.last?.isbn)
        XCTAssertEqual(try OpenLibrarySearch.decode(Self.fixture, requiredISBN: "0141439513").first?.isbn, "0141439513")
        XCTAssertTrue(try OpenLibrarySearch.decode(Self.fixture, requiredISBN: "0000000000").isEmpty)
        XCTAssertThrowsError(try OpenLibrarySearch.decode(Data("{}".utf8)))
        XCTAssertThrowsError(try OpenLibrarySearch.decode(Data(count: 524289)))
    }

    func testThrottleFailureAndNoAutomaticWrites() async throws {
        let search = OpenLibrarySearch(send: { _ in OpenLibraryTests.fixture })
        let store = try ReedenStore(path: ":memory:")
        let result = try await search.search(field: .title, text: "Fixture")
        let existing = try await store.works(account: "local")
        XCTAssertTrue(existing.isEmpty)
        do { _ = try await search.search(field: .title, text: "Again"); XCTFail() }
        catch CatalogError.rateLimited {}
        let limited = OpenLibrarySearch(send: { _ in throw BackupSyncError.httpStatus(429) })
        do { _ = try await limited.search(field: .title, text: "Fixture"); XCTFail() }
        catch CatalogError.rateLimited {}
        let unavailable = OpenLibrarySearch(send: { _ in throw BackupSyncError.redirect })
        do { _ = try await unavailable.search(field: .title, text: "Fixture"); XCTFail() }
        catch CatalogError.unavailable {}
        let item = try XCTUnwrap(result.first)
        let work = try await store.addCatalogEdition(account: "local", item: item)
        do { _ = try await store.addCatalogEdition(account: "local", item: item); XCTFail() }
        catch CatalogError.duplicate {}
        let saved = try await store.works(account: "local")
        XCTAssertEqual(saved, [work])
        let editions = try await store.editions(account: "local", workID: work.id)
        XCTAssertEqual(editions.first?.isbn, "9780141439518")
        let seconds = try await store.manualSeconds(account: "local")
        XCTAssertNil(seconds)
        let other = try await store.works(account: "other")
        XCTAssertTrue(other.isEmpty)
    }
}
