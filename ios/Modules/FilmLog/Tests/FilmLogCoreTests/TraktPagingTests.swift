import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import FilmLogCore

final class TraktPagingTests: XCTestCase {
    private let source = Source(.trakt, connection: UUID(), profile: UUID())

    private func reply(_ ids: [Int], page: Int, total: Int? = 5, limit: Int = 2,
                       overrides: [String:String] = [:]) throws -> (Data, HTTPURLResponse) {
        var fields: [String:String] = [:]
        if let total {
            fields = ["x-pagination-page": "\(page)", "x-pagination-limit": "\(limit)",
                      "x-pagination-page-count": "\(total == 0 ? 0 : (total - 1) / limit + 1)",
                      "x-pagination-item-count": "\(total)"]
        }
        fields.merge(overrides) { _, new in new }
        let url = try XCTUnwrap(URL(string: "https://example.invalid/test"))
        let http = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: fields))
        let rows = ids.map { id in
            #"{"id":\#(id),"type":"movie","movie":{"ids":{"trakt":1,"tmdb":\#(id)}}}"#
        }
        return (Data(("[" + rows.joined(separator: ",") + "]").utf8), http)
    }

    func testHeaderLimitsAndRevalidatedContinuation() async throws {
        var requested = [Int]()
        let first = try await TraktHistorySync.readBatch(source: source, first: 1, pageLimit: 2) { page in
            requested.append(page)
            return try self.reply(page == 1 ? [1, 2] : [3, 4], page: page)
        }
        XCTAssertEqual(requested, [1, 2])
        XCTAssertEqual(first.rows.map(\.id), [1, 2, 3, 4])
        let cursor = try XCTUnwrap(first.more)
        XCTAssertEqual(cursor.page, 3)
        let next = try await TraktHistorySync.readBatch(source: source, first: 3, pageLimit: 5, continuation: cursor) { page in
            requested.append(page)
            return try self.reply(page == 2 ? [3, 4] : [5], page: page)
        }
        XCTAssertEqual(requested, [1, 2, 2, 3])
        XCTAssertEqual(next.rows.map(\.id), [5])
        XCTAssertNil(next.more)
        XCTAssertEqual(next.total, 5)
        let other = Source(.trakt, connection: UUID(), profile: source.profile)
        for account in [source, other] {
            do {
                _ = try await TraktHistorySync.readBatch(source: account, first: 3, pageLimit: 1, continuation: cursor) { page in
                    XCTAssertEqual(account, self.source)
                    return try self.reply([4, 3], page: page)
                }
                XCTFail("must reject a changed account or shifted previous page")
            } catch FilmError.conflict {}
        }
    }

    func testMissingHeadersStopAtOnePageAndEmptyIsKnown() async throws {
        let legacy = try await TraktHistorySync.readBatch(source: source, first: 1, pageLimit: 9) { page in
            XCTAssertEqual(page, 1)
            return try self.reply([1], page: page, total: nil)
        }
        XCTAssertNil(legacy.total)
        XCTAssertNil(legacy.more)
        let empty = try await TraktHistorySync.readBatch(source: source, first: 1, pageLimit: 2) { page in
            try self.reply([], page: page, total: 0)
        }
        XCTAssertEqual(empty.total, 0)
        XCTAssertNil(empty.more)
        let capped = try await TraktHistorySync.readBatch(source: source, first: 10_000, pageLimit: 2) { page in
            try self.reply([1, 2], page: page, total: 20_001)
        }
        XCTAssertTrue(capped.exceedsLimit)
        XCTAssertNil(capped.more)
    }

    func testRejectDriftDuplicateMissingMetadataAndGaps() async throws {
        let stable = try reply([1, 2], page: 1)
        let invalid = try [reply([2, 3], page: 2), reply([3, 4], page: 2, total: 6),
                           reply([3, 4], page: 1), reply([3, 4], page: 2, total: nil),
                           reply([3], page: 2), reply([3, 4], page: 2, overrides: ["x-pagination-page-count":"4"]),
                           reply([3, 4], page: 2, total: nil, overrides: ["x-pagination-page":"2"]),
                           reply([3, 4], page: 2, overrides: ["x-pagination-limit":"0"])]
        for bad in invalid {
            do {
                _ = try await TraktHistorySync.readBatch(source: source, first: 1, pageLimit: 2) { page in
                    page == 1 ? stable : bad
                }
                XCTFail("inconsistent page accepted")
            } catch FilmError.conflict {}
        }
        do {
            _ = try await TraktHistorySync.readBatch(source: source, first: 1, pageLimit: 2) { page in
                if page == 2 { throw SyncReadError.rateLimited }
                return stable
            }
            XCTFail("rate limit should abort the batch")
        } catch SyncReadError.rateLimited {}
    }

    func testCancelledOrInvalidBatchNeverReturnsPartialPreview() async throws {
        for count in [0, 11] {
            do {
                _ = try await TraktHistorySync.readBatch(source: source, first: 1, pageLimit: count) { _ in
                    XCTFail("invalid batch must not request a page")
                    throw FilmError.invalid
                }
                XCTFail("invalid page limit")
            } catch FilmError.invalid {}
        }
        let first = try reply([1, 2], page: 1)
        let source = self.source
        let read = Task {
            try await TraktHistorySync.readBatch(source: source, first: 1, pageLimit: 2) { page in
                XCTAssertEqual(page, 1)
                withUnsafeCurrentTask { $0?.cancel() }
                return first
            }
        }
        do {
            _ = try await read.value
            XCTFail("cancelled selection")
        } catch is CancellationError {}
    }

    func testReviewedSelectionRejectsWritesAndWrongProfile() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let db = try FilmStore(url: url)
        let profile = source.profile
        let item = try CatalogItem(source: .tmdbMovie, externalID: "1", title: "Offline movie", kind: .movie)
        let local = try await db.save(item: item, status: .watching, profile: profile)
        let old = Source(.trakt, connection: UUID(), profile: profile)
        _ = try await db.ingest([WatchEvent(source: old, externalID: "1", target: Target(work: local.id),
                                            watchedAt: nil, observedSeconds: nil)])
        let batch = try await TraktHistorySync.readBatch(source: source, first: 1, pageLimit: 3) { page in
            try self.reply(page == 1 ? [1, 2] : [3], page: page, total: 3)
        }
        let stale = try await db.previewTraktHistory(batch)
        XCTAssertEqual(stale.review.count, 1)
        XCTAssertNil(stale.preview.events.first?.watchedAt)
        XCTAssertEqual(stale.preview.unmatched, 2)
        do {
            _ = try await db.importTraktHistory(stale, profile: profile, confirmOverlap: false)
            XCTFail("overlap not accepted")
        } catch FilmError.invalid {}
        do {
            _ = try await db.importTraktHistory(stale, profile: UUID(), confirmOverlap: true)
            XCTFail("wrong profile")
        } catch FilmError.invalid {}
        let writer = try FilmStore(url: url)
        try await writer.save(item: CatalogItem(source: .tmdbMovie, externalID: "3", title: "Other", kind: .movie),
                              status: .watching, profile: profile)
        do {
            _ = try await db.importTraktHistory(stale, profile: profile, confirmOverlap: true)
            XCTFail("local archive changed")
        } catch FilmError.conflict {}
        let previous = try await db.events(profile: profile)
        XCTAssertEqual(previous.count, 1)
        let current = try await db.previewTraktHistory(batch)
        let saved = try await db.importTraktHistory(current, profile: profile, confirmOverlap: true)
        XCTAssertEqual(saved, [.inserted, .inserted])
        let again = try await db.previewTraktHistory(batch)
        let repeated = try await db.importTraktHistory(again, profile: profile, confirmOverlap: true)
        XCTAssertEqual(repeated, [.repeated, .repeated])
        let all = try await db.events(profile: profile)
        XCTAssertEqual(all.count, 3)
    }
}
