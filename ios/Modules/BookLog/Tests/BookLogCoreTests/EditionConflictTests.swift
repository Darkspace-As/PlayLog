import XCTest
@testable import BookLogCore

final class EditionConflictTests: XCTestCase {
    private func preview(_ code: String, publisher: String = "P", revision: String = "2026-01-01 00:00:00") throws -> ReedenPreview {
        let data = try JSONSerialization.data(withJSONObject: [
            "id": "book", "title": "Synthetic work", "isbn": code, "publisher": publisher,
            "translator": "Example", "update_at": revision
        ])
        return ReedenPreview(rows: [try ReedenBackup.decodeRow(table: "book", payload: data)])
    }

    func testNewerDifferentISBNDoesNotOverwriteEditionOrManualRound() async throws {
        let store = try ReedenStore(path: ":memory:")
        _ = try await store.apply(preview("0141439513"), account: "A")
        let books = try await store.works(account: "A")
        let work = try XCTUnwrap(books.first)
        let editions = try await store.editions(account: "A", workID: work.id)
        let edition = try XCTUnwrap(editions.first)
        let round = try await store.startRound(account: "A", editionID: edition.id, day: "2026-01-01")
        let newer = try preview("9780306406157", revision: "2026-01-02 00:00:00")
        let result = try await store.apply(newer, account: "A")
        XCTAssertEqual(result.conflicts, 1)
        XCTAssertEqual(result.updated, 0)
        let matches = try await store.conflictDetails(account: "A", filter: .books, query: "SYNTHETIC")
        let selected = try XCTUnwrap(matches.first)
        XCTAssertEqual(selected.bookTitle, work.title)
        let notes = try await store.conflictDetails(account: "A", filter: .notes)
        XCTAssertTrue(notes.isEmpty)
        let byDate = try await store.conflictDetails(account: "A", query: "2026-01-02")
        XCTAssertEqual(byDate.first?.id, selected.id)
        let review = try await store.reviewConflict(account: "A", id: selected.id)
        XCTAssertTrue(review.editionMismatch)
        XCTAssertFalse(review.canResolve)
        XCTAssertTrue(review.canKeepCurrent)
        do { try await store.resolveConflict(account: "A", expected: review, choice: .acceptIncoming); XCTFail() }
        catch ConflictReviewError.unmatched {}
        try await store.resolveConflict(account: "A", expected: review, choice: .keepCurrent)
        let replay = try await store.apply(newer, account: "A")
        XCTAssertEqual(replay.previouslyResolved, 1)
        let savedEditions = try await store.editions(account: "A", workID: work.id)
        let history = try await store.rounds(account: "A", editionID: edition.id)
        XCTAssertEqual(savedEditions, editions)
        XCTAssertEqual(history, [round])
    }

    func testEquivalentIdentifiersAvoidFalseConflictAndDuplicateLocalEdition() async throws {
        let store = try ReedenStore(path: ":memory:")
        _ = try await store.apply(preview("0-14-143951-3"), account: "A")
        let item = CatalogEdition(id: "OL42M", title: "Synthetic", author: nil,
                                  editionTitle: nil, publisher: nil, isbn: "9780141439518")
        do { _ = try await store.addCatalogEdition(account: "A", item: item); XCTFail() }
        catch CatalogError.duplicate {}
        let changed = try await store.apply(preview("9780141439518", revision: "2026-01-02 00:00:00"), account: "A")
        XCTAssertEqual(changed.updated, 1)
        XCTAssertEqual(changed.conflicts, 0)
        XCTAssertEqual(OpenLibrarySearch.editionCodes("080442957X").primary, "9780804429573")
        XCTAssertEqual(OpenLibrarySearch.editionCodes("9780804429573").alternate, "080442957X")
        XCTAssertNil(OpenLibrarySearch.editionCodes("9791090636071").alternate)
        XCTAssertNil(OpenLibrarySearch.editionCodes("bad").primary)
    }

    func testSameEditionPublisherConflictIsVisibleAndRequiresConfirmation() async throws {
        let store = try ReedenStore(path: ":memory:")
        _ = try await store.apply(preview("0141439513"), account: "A")
        _ = try await store.apply(preview("0141439513", publisher: "Changed"), account: "A")
        let choices = try await store.conflictDetails(account: "A", filter: .books)
        let item = try XCTUnwrap(choices.first)
        let review = try await store.reviewConflict(account: "A", id: item.id)
        XCTAssertTrue(review.canResolve)
        XCTAssertEqual(review.incoming.publisher, "Changed")
        XCTAssertEqual(review.current?.publisher, "P")
        try await store.resolveConflict(account: "A", expected: review, choice: .acceptIncoming)
        let edition = try await store.editions(account: "A", workID: "source:book")
        XCTAssertEqual(edition.first?.publisher, "Changed")
    }
}
