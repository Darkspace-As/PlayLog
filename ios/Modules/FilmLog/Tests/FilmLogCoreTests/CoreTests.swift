import XCTest
@testable import FilmLogCore
final class CoreTests: XCTestCase {
    let profile = UUID(), connection = UUID(), target = Target(work: UUID())
    func event(_ id: String, source: Source, seconds: Int? = nil) throws -> WatchEvent { try WatchEvent(source:source,externalID:id,target:target,watchedAt:Date(timeIntervalSince1970:1000),observedSeconds:seconds) }
    func testJellyfinSnapshotNotHistory() throws {
        let source = Source(.jellyfin,connection:connection,profile:profile)
        let data = Data(#"{"ItemId":"synthetic","Played":true,"PlayCount":3,"PlaybackPositionTicks":650000000,"LastPlayedDate":"2026-12-01T00:00:00Z"}"#.utf8)
        let s = try JellyfinFixtureAdapter.decode(data,source:source,target:target,capturedAt:Date()); XCTAssertEqual(s.positionSeconds,65); XCTAssertEqual(s.playCount,3)
        let missing = try JellyfinFixtureAdapter.decode(Data(#"{"ItemId":"synthetic"}"#.utf8),source:source,target:target,capturedAt:Date()); XCTAssertNil(missing.positionSeconds); XCTAssertNil(missing.played)
    }
    func testTraktHistoryAndUnknownDuration() throws {
        let data = Data(#"[{"id":12345678901,"watched_at":"2026-12-01T00:00:00.123Z","type":"movie","movie":{"ids":{"trakt":42}}},{"id":12345678902,"watched_at":"2026-12-02T00:00:00Z","type":"movie","movie":{"ids":{"trakt":42}}}]"#.utf8)
        let source = Source(.trakt,connection:connection,profile:profile)
        let events = try TraktFixtureAdapter.decode(data,source:source) { _,_ in self.target }; XCTAssertEqual(events.count,2); XCTAssertNotEqual(events[0].externalID,events[1].externalID); XCTAssertNil(events[0].observedSeconds)
        XCTAssertThrowsError(try TraktFixtureAdapter.decode(data,source:source) { _,_ in nil })
    }
    func testMatchIsReviewOnly() throws {
        let a = try event("1",source:Source(.trakt,connection:connection,profile:profile)); let b = try event("2",source:Source(.jellyfin,connection:UUID(),profile:profile)); XCTAssertEqual(match(a,b),.review)
        let c = try event("3",source:Source(.trakt,connection:connection,profile:profile)); XCTAssertEqual(match(a,c),.distinct)
        let d = try event("1",source:Source(.trakt,connection:connection,profile:UUID())); XCTAssertEqual(match(a,d),.distinct)
    }
    func testSQLiteRepeatConflictIsolationBackup() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true); defer { try? FileManager.default.removeItem(at:dir) }
        let url = dir.appendingPathComponent("film.sqlite"), backup = dir.appendingPathComponent("backup.sqlite")
        let store = try FilmStore(url:url), src = Source(.trakt,connection:connection,profile:profile), other = UUID()
        let a = try event("1",source:src), b = try event("2",source:src), conflict = try event("1",source:src,seconds:60), isolated = try event("1",source:Source(.trakt,connection:connection,profile:other))
        let results = try await store.ingest([a,a,b,conflict,isolated]); XCTAssertEqual(results,[.inserted,.repeated,.inserted,.conflict,.inserted]); let rows = try await store.events(profile:profile); XCTAssertEqual(Set(rows),Set([a,b])); let otherRows = try await store.events(profile:other); XCTAssertEqual(otherRows,[isolated])
        try await store.backup(to:backup); let reopened = try FilmStore(url:backup); let restored = try await reopened.events(profile:profile); XCTAssertEqual(Set(restored),Set([a,b]))
        do { try await store.backup(to:backup); XCTFail("must refuse overwrite") } catch {}
    }
    func testInvalidFields() throws { XCTAssertThrowsError(try event("",source:Source(.manual,connection:connection,profile:profile))); XCTAssertThrowsError(try event("a",source:Source(.manual,connection:connection,profile:profile),seconds:-1)) }
}
