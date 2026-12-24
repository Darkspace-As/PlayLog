import XCTest
@testable import FilmLogCore
final class SyncTests: XCTestCase {
    func testTraktMatchingAndUnknownDuration() throws {
        let source = Source(.trakt,connection:UUID(),profile:UUID()), target = Target(work:UUID())
        let data = Data(#"[{"id":1,"type":"movie","movie":{"ids":{"trakt":9,"tmdb":42}}},{"id":2,"type":"movie","movie":{"ids":{"trakt":10,"tmdb":43}}}]"#.utf8)
        let preview = try TraktHistorySync.preview(data,source:source,movies:[42:target],episodes:[:])
        XCTAssertEqual(preview.received,2); XCTAssertEqual(preview.unmatched,1)
        XCTAssertEqual(preview.events.first?.target,target); XCTAssertNil(preview.events.first?.observedSeconds)
    }
}

extension SyncTests {
    func testUserIdentityAndSuspectedDuplicateWithoutMerging() throws {
        XCTAssertEqual(try TraktHistorySync.userIdentity(Data(#"{"user":{"ids":{"uuid":"synthetic"}}}"#.utf8)), "synthetic")
        XCTAssertThrowsError(try TraktHistorySync.userIdentity(Data(#"{"user":{"ids":{"uuid":""}}}"#.utf8)))
        XCTAssertThrowsError(try TraktHistorySync.userIdentity(Data(#"{"user":{"username":"name"}}"#.utf8)))
        let p = UUID(), t = Target(work: UUID())
        let source = Source(.trakt, connection: UUID(), profile: p)
        let data = Data(#"[{"id":1,"type":"movie","movie":{"ids":{"trakt":9,"tmdb":42}}}]"#.utf8)
        let page = try TraktHistorySync.preview(data,source:source,movies:[42:t],episodes:[:])
        let old = try WatchEvent(source: Source(.trakt, connection: UUID(), profile: p),
                                 externalID: "1", target: t, watchedAt: nil, observedSeconds: nil)
        XCTAssertEqual(page.needsReview(against: [old]), page.events)
        XCTAssertTrue(page.needsReview(against: page.events).isEmpty)
    }

    func testPreviewIsReadOnlyAndStaleMappingIsRejected() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = try FilmStore(url: file), p = UUID()
        let source = Source(.jellyfin, connection: UUID(), profile: p)
        let data = Data(#"{"Items":[{"Id":"a","Type":"Movie","ProviderIds":{"Tmdb":"42"},"UserData":{"Played":true}}]}"#.utf8)
        let now = Date()
        let before = try await store.previewServerSnapshots(data, source: source, capturedAt: now)
        XCTAssertEqual(before.unmatched, 1)
        try await store.save(item: CatalogItem(source:.tmdbMovie,externalID:"42",title:"Fixture",kind:.movie), status:.planned,profile:p)
        do {
            _ = try await store.saveServerSnapshots(data, source: source, capturedAt: now, expected: before.snapshots)
            XCTFail("must re-confirm after mapping changes")
        } catch FilmError.conflict {}
        let after = try await store.previewServerSnapshots(data, source: source, capturedAt: now)
        let empty = try await store.serverSnapshots(profile: p)
        XCTAssertTrue(empty.isEmpty)
        _ = try await store.saveServerSnapshots(data, source: source, capturedAt: now, expected: after.snapshots)
        let rows = try await store.serverSnapshots(profile: p)
        let foreign = try await store.serverSnapshots(profile: UUID())
        XCTAssertEqual(rows, after.snapshots)
        XCTAssertTrue(foreign.isEmpty)
        let duplicates = Data(#"{"Items":[{"Id":"a","Type":"Movie"},{"Id":"a","Type":"Movie"}]}"#.utf8)
        XCTAssertThrowsError(try ServerSnapshotReader.decode(duplicates, source: source, movies: [:], episodes: [:], capturedAt: now))
    }
}
