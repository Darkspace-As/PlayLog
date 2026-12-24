import XCTest
import CSQLite
@testable import FilmLogCore

final class SimklSyncTests: XCTestCase {
    private let profile = UUID()
    private let first = "2026-01-01T00:00:00Z"
    private let second = "2026-01-02T00:00:00Z"
    private let fixture = Data(#"""
    {"movies":[
      {"movie":{"ids":{"simkl":1,"tmdb":"7"},"title":"Movie"},"status":"completed","user_rating":8},
      {"movie":{"ids":{"simkl":2,"tmdb":"8"},"title":"Unclear"},"status":"watching"},
      {"movie":{"ids":{"simkl":3},"title":"No TMDB"},"status":"completed"}
    ],"shows":[
      {"show":{"ids":{"simkl":4,"tmdb":"7"},"title":"Series","year":2026},"status":"watching"}
    ],"anime":[
      {"show":{"ids":{"simkl":5,"tmdb":"9"},"title":"Animation"},"status":"hold","anime_type":"tv"},
      {"show":{"ids":{"simkl":6,"tmdb":"10"},"title":"Unclear"},"status":"plantowatch"}
    ]}
    """#.utf8)

    private func store() throws -> FilmStore {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        return try FilmStore(url: file)
    }

    private func activity(_ value: String, removed: Bool = false) -> Data {
        let change = removed ? ",\"removed_from_list\":\"\(value)\"" : ""
        return Data("""
        {"all":"\(value)","movies":{"completed":"\(value)"\(change)},"tv_shows":{},"anime":{}}
        """.utf8)
    }

    private func batch() async throws -> SimklBatch {
        let result = try await SimklSync.read(account: 1, profile: profile, cursor: nil) { endpoint, since in
            XCTAssertNil(since)
            return endpoint == .activity ? self.activity(self.first) : self.fixture
        }
        guard case .review(let selection) = result else { throw FilmError.invalid }
        return selection
    }

    func testEndpointIdentityAndCursorNeverLeakToken() throws {
        XCTAssertEqual(try SimklSync.identity(Data(#"{"account":{"id":99}}"#.utf8)), 99)
        XCTAssertThrowsError(try SimklSync.identity(Data(#"{"user":{"id":99}}"#.utf8)))
        XCTAssertThrowsError(try SimklSync.identity(Data(#"{"account":{"id":0}}"#.utf8)))
        let query = try SimklSync.request(endpoint: .items, token: "private-token", clientID: "public", since: first)
        let url = try XCTUnwrap(query.url)
        XCTAssertEqual(url.path, "/sync/all-items")
        XCTAssertFalse(url.absoluteString.contains("private-token"))
        XCTAssertEqual(query.value(forHTTPHeaderField: "Authorization"), "Bearer private-token")
        XCTAssertEqual(query.value(forHTTPHeaderField: "User-Agent"), "FilmLog/1.0")
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let fields = Dictionary(uniqueKeysWithValues: try XCTUnwrap(parts.queryItems).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(fields, ["client_id":"public","app-name":"FilmLog","app-version":"1.0","date_from":first])
        XCTAssertThrowsError(try SimklSync.request(endpoint: .activity, token: "token", clientID: "public", since: first))
    }

    func testTypedMatchesPreserveStatusAndNeverSynthesizeWatches() async throws {
        let db = try store(), incoming = try await batch()
        let old = try await db.save(item: CatalogItem(source: .tmdbMovie, externalID: "7", title: "Local", kind: .movie),
                                    status: .planned, profile: profile)
        let plan = try await db.previewSimkl(incoming, profile: profile)
        XCTAssertEqual(plan.batch.received, 6)
        XCTAssertEqual(plan.batch.skipped, 3)
        XCTAssertEqual(plan.changes.map(\.id), [old.id])
        XCTAssertEqual(plan.additions.map(\.item.kind), [.series, .anime])
        XCTAssertEqual(plan.additions.map(\.status), [.watching, .paused])
        do {
            _ = try await db.commitSimkl(plan, profile: profile, account: 1, selectedChanges: [], allowSkipping: false)
            XCTFail("must acknowledge skipped items")
        } catch FilmError.invalid {}
        _ = try await db.commitSimkl(plan, profile: profile, account: 1, selectedChanges: [], allowSkipping: true)
        let saved = try await db.library(profile: profile)
        XCTAssertEqual(saved.count, 3)
        XCTAssertTrue(saved.contains(old))
        let next = try await db.previewSimkl(incoming, profile: profile)
        XCTAssertTrue(next.additions.isEmpty)
        _ = try await db.commitSimkl(next, profile: profile, account: 1, selectedChanges: [old.id], allowSkipping: true)
        let changed = try await db.library(profile: profile)
        XCTAssertEqual(changed.first { $0.id == old.id }?.item.title, "Local")
        XCTAssertEqual(changed.first { $0.id == old.id }?.status, .completed)
        let events = try await db.events(profile: profile)
        XCTAssertTrue(events.isEmpty)
        let personal = try await db.personalArchive(profile: profile)
        XCTAssertTrue(personal.notes.isEmpty)
    }

    func testUnchangedGateDeltaAndRemovalNeverDeleteLocalWorks() async throws {
        let db = try store()
        let plan = try await db.previewSimkl(batch(), profile: profile)
        let position = try await db.commitSimkl(plan, profile: profile, account: 1, selectedChanges: [], allowSkipping: true)
        try await db.checkSimklCursor(position, account: 1, profile: profile)
        let unchanged = try await SimklSync.read(account: 1, profile: profile, cursor: position) { endpoint, since in
            XCTAssertEqual(endpoint, .activity)
            XCTAssertNil(since)
            return self.activity(self.first)
        }
        guard case .unchanged = unchanged else { return XCTFail("did not skip unchanged catalog") }
        var calls = [SimklSync.Endpoint]()
        let delta = try await SimklSync.read(account: 1, profile: profile, cursor: position) { endpoint, since in
            calls.append(endpoint)
            if endpoint == .activity { return self.activity(self.second, removed: true) }
            XCTAssertEqual(since, self.first)
            return Data("{}".utf8)
        }
        XCTAssertEqual(calls, [.activity, .items])
        guard case .review(let update) = delta else { return XCTFail("missing review") }
        XCTAssertTrue(update.removals)
        let change = try await db.previewSimkl(update, profile: profile)
        let next = try await db.commitSimkl(change, profile: profile, account: 1, selectedChanges: [], allowSkipping: true)
        XCTAssertEqual(next.activity.all, second)
        let saved = try await db.library(profile: profile)
        XCTAssertEqual(saved.count, 3)
        let other = try store()
        do {
            try await other.checkSimklCursor(next, account: 1, profile: profile)
            XCTFail("missing local witness")
        } catch FilmError.conflict {}
        do {
            _ = try await SimklSync.read(account: 99, profile: profile, cursor: position) { _,_ in
                XCTFail("foreign account must not issue request")
                throw FilmError.invalid
            }
            XCTFail("foreign cursor")
        } catch FilmError.conflict {}
    }

    func testFailedStatusUpdateRollsBackPrecedingInserts() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let db = try FilmStore(url: file)
        let old = try await db.save(item: CatalogItem(source: .tmdbMovie, externalID: "7", title: "Local", kind: .movie),
                                    status: .planned, profile: profile)
        var handle: OpaquePointer?
        defer { if let handle { sqlite3_close(handle) } }
        XCTAssertEqual(sqlite3_open(file.path, &handle), SQLITE_OK)
        let trigger = "CREATE TRIGGER reject BEFORE UPDATE ON library BEGIN SELECT RAISE(ABORT,'fixture'); END"
        XCTAssertEqual(sqlite3_exec(handle, trigger, nil, nil, nil), SQLITE_OK)
        let plan = try await db.previewSimkl(batch(), profile: profile)
        do {
            _ = try await db.commitSimkl(plan, profile: profile, account: 1, selectedChanges: [old.id], allowSkipping: true)
            XCTFail("write failure")
        } catch FilmError.conflict {}
        let after = try await db.library(profile: profile)
        XCTAssertEqual(after, [old])
    }

    func testBackupCopyAndEmptyArchiveRestoreRejectOldCursor() async throws {
        let db = try store(), target = try store()
        let filled = try await db.previewSimkl(batch(), profile: profile)
        let matching = try await db.commitSimkl(filled, profile: profile, account: 1, selectedChanges: [], allowSkipping: true)
        let backup = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: backup) }
        try await db.backup(to: backup)
        let restored = try FilmRestorePlan(bytes: Data(contentsOf: backup), profile: profile)
        let copied = try FilmStore(url: backup)
        do {
            try await copied.checkSimklCursor(matching, account: 1, profile: profile)
            XCTFail("same work ids in a copied file")
        } catch FilmError.conflict {}
        let result = try await SimklSync.read(account: 1, profile: profile, cursor: nil) { endpoint, _ in
            endpoint == .activity ? self.activity(self.first) : Data("{}".utf8)
        }
        guard case .review(let empty) = result else { return XCTFail("empty batch missing") }
        let firstPlan = try await target.previewSimkl(empty, profile: profile)
        let position = try await target.commitSimkl(firstPlan, profile: profile, account: 1, selectedChanges: [], allowSkipping: true)
        try await target.checkSimklCursor(position, account: 1, profile: profile)
        try await target.restoreIntoEmptyArchive(restored, profile: profile)
        do {
            try await target.checkSimklCursor(position, account: 1, profile: profile)
            XCTFail("an empty scan must not mask restored works")
        } catch FilmError.conflict {}
    }

    func testStaleOrForeignPreviewCannotWrite() async throws {
        let db = try store()
        let selection = try await db.previewSimkl(batch(), profile: profile)
        for (account, p) in [(Int64(2), profile), (1, UUID())] {
            do {
                _ = try await db.commitSimkl(selection, profile: p, account: account, selectedChanges: [], allowSkipping: true)
                XCTFail("wrong account or profile")
            } catch FilmError.invalid {}
        }
        try await db.save(item: .manual(title: "Synthetic", kind: .movie), status: .planned, profile: profile)
        do {
            _ = try await db.commitSimkl(selection, profile: profile, account: 1, selectedChanges: [], allowSkipping: true)
            XCTFail("stale preview")
        } catch FilmError.conflict {}
        let local = try await db.library(profile: profile)
        XCTAssertEqual(local.count, 1)
    }

    func testMalformedResponseAndAmbiguousKeysDoNotManufactureMatches() async throws {
        do {
            _ = try await SimklSync.read(account: 1, profile: profile, cursor: nil) { endpoint,_ in
                endpoint == .activity ? self.activity(self.first) : Data(#"{"error":true}"#.utf8)
            }
            XCTFail("error body must not advance cursor")
        } catch SimklFailure.invalid {}
        let duplicate = Data(#"""
        {"shows":[{"status":"hold","show":{"ids":{"simkl":1,"tmdb":"6"},"title":"Fixture"}}],
         "anime":[{"status":"completed","anime_type":"tv","show":{"ids":{"simkl":2,"tmdb":"6"},"title":"Fixture"}}]}
        """#.utf8)
        let result = try await SimklSync.read(account: 1, profile: profile, cursor: nil) { endpoint,_ in
            endpoint == .activity ? self.activity(self.first) : duplicate
        }
        guard case .review(let items) = result else { return XCTFail("missing preview") }
        XCTAssertEqual(items.skipped, 2)
        XCTAssertTrue(items.items.isEmpty)
    }
}
