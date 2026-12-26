import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import FilmLogCore

final class TraktResumeTests: XCTestCase {
    private let profile = UUID()
    private let account = UUID()
    private var source: Source { Source(.trakt, connection: account, profile: profile) }

    private func database() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("film.sqlite")
    }

    private func prepare(_ db: FilmStore) async throws {
        try await db.save(item: CatalogItem(source: .tmdbMovie, externalID: "7", title: "Synthetic", kind: .movie),
                          status: .watching, profile: profile)
    }

    private func stamp(_ second: Int = 0) throws -> TraktActivity {
        try TraktActivity.decode(Data("""
        {"movies":{"watched_at":"2026-12-01T00:00:0\(second).000Z"},"episodes":{"watched_at":"2026-11-30T12:00:00Z"}}
        """.utf8))
    }

    private func reply(_ page: Int, total: Int = 2, remote: Int = 7, offset: Int = 0) throws -> (Data, HTTPURLResponse) {
        let url = try XCTUnwrap(URL(string: "https://example.invalid/fixture"))
        let headers = ["X-Pagination-Page": "\(page)", "X-Pagination-Limit": "1",
                       "X-Pagination-Item-Count": "\(total)", "X-Pagination-Page-Count": "\(total)"]
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers))
        let row = """
        [{"id":\(page + offset),"type":"movie","movie":{"ids":{"trakt":10,"tmdb":\(remote)}},"ignored":"no-raw-body"}]
        """
        return (Data((total == 0 ? "[]" : row).utf8), response)
    }

    private func preview(_ db: FilmStore, other: Source? = nil, restart: Bool = false,
                         remote: Int = 7) async throws -> TraktSelection {
        let account = other ?? source
        let book = try await db.traktProgress(profile: account.profile)
        let next = try await TraktHistorySync.readTracked(source: account, pageLimit: 1, book: book, restart: restart,
            activity: { try self.stamp() }, read: { try self.reply($0, remote: remote) })
        guard case .preview(let batch) = next else { throw FilmError.invalid }
        return try await db.previewTraktHistory(batch)
    }

    func testActivitiesUseReadOnlyAuthorizationAndRequireBothTimestamps() throws {
        let request = try TraktHistorySync.activityRequest(token: "demo-token", clientID: "demo-client")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.absoluteString, "https://api.trakt.tv/sync/last_activities")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer demo-token")
        XCTAssertThrowsError(try TraktActivity.decode(Data(#"{"movies":{"watched_at":"2026-01-01T00:00:00Z"}}"#.utf8)))
        XCTAssertThrowsError(try TraktActivity.decode(Data(#"{"movies":{"watched_at":"unknown"},"episodes":{"watched_at":"2026-01-01T00:00:00Z"}}"#.utf8)))
        XCTAssertNotEqual(try stamp(), try stamp(1))
    }

    func testConfirmedBatchResumesAfterReopenAndSkipsUnchangedFinishedScan() async throws {
        let url = try database()
        var db = try FilmStore(url: url)
        try await prepare(db)
        let first = try await preview(db)
        let before = try await db.traktProgress(profile: profile)
        XCTAssertTrue(before.entries.isEmpty)
        do {
            _ = try await db.importTraktHistory(first, profile: profile, confirmOverlap: true)
            XCTFail("tracked preview needs an explicit progress commit")
        } catch FilmError.invalid {}
        let saved = try await db.commitTrackedTrakt(first, profile: profile, confirmOverlap: false, allowSkipping: false)
        XCTAssertEqual(saved.savedProgress?.nextPage, 2)
        XCTAssertEqual(saved.results, [.inserted])
        let bytes = try Data(contentsOf: url.appendingPathExtension("trakt-\(profile.uuidString).json"))
        let contents = String(decoding: bytes, as: UTF8.self)
        for key in ["Synthetic", "no-raw-body", "token", "clientID", "Authorization"] {
            XCTAssertFalse(contents.contains(key))
        }
        db = try FilmStore(url: url)
        let reopened = try await db.traktProgress(profile: profile)
        var requested = [Int]()
        let next = try await TraktHistorySync.readTracked(source: source, pageLimit: 1, book: reopened, restart: false,
            activity: { try self.stamp() }, read: { page in
                requested.append(page)
                return try self.reply(page)
            })
        XCTAssertEqual(requested, [1, 2])
        guard case .preview(let batch) = next else { return XCTFail("missing next page") }
        let second = try await db.previewTraktHistory(batch)
        XCTAssertEqual(second.preview.events.map(\.externalID), ["2"])
        let end = try await db.commitTrackedTrakt(second, profile: profile, confirmOverlap: false, allowSkipping: false)
        XCTAssertNotNil(end.savedProgress)
        XCTAssertNil(end.savedProgress?.nextPage)
        let book = try await db.traktProgress(profile: profile)
        let result = try await TraktHistorySync.readTracked(source: source, pageLimit: 2, book: book, restart: false,
            activity: { try self.stamp() }, read: { _ in XCTFail("unchanged scan should not fetch history"); throw FilmError.invalid })
        guard case .unchanged = result else { return XCTFail("expected unchanged") }
        let fresh = try await preview(db, restart: true)
        let repeated = try await db.commitTrackedTrakt(fresh, profile: profile, confirmOverlap: false, allowSkipping: false)
        XCTAssertEqual(repeated.results, [.repeated])
        let events = try await db.events(profile: profile)
        XCTAssertEqual(events.count, 2)
    }

    func testIsolationAcrossProfilesConnectionsFilesAndRestore() async throws {
        let url = try database()
        let db = try FilmStore(url: url)
        try await prepare(db)
        _ = try await db.commitTrackedTrakt(preview(db), profile: profile, confirmOverlap: true, allowSkipping: false)
        let other = Source(.trakt, connection: UUID(), profile: profile)
        let next = try await preview(db, other: other)
        XCTAssertEqual(next.batch.first, 1)
        _ = try await db.commitTrackedTrakt(next, profile: profile, confirmOverlap: true, allowSkipping: false)
        let book = try await db.traktProgress(profile: profile)
        XCTAssertEqual(Set(book.entries.map(\.id)), [source.connection, other.connection])
        let foreign = try await db.traktProgress(profile: UUID())
        XCTAssertTrue(foreign.entries.isEmpty)
        do {
            _ = try await TraktHistorySync.readTracked(source: source, pageLimit: 1, book: foreign, restart: false,
                activity: { XCTFail("foreign archive"); throw FilmError.invalid }, read: { _ in throw FilmError.invalid })
            XCTFail("foreign archive accepted")
        } catch FilmError.invalid {}
        let backup = try database()
        try await db.backup(to: backup)
        let restored = try FilmStore(url: backup)
        let absent = try await restored.traktProgress(profile: profile)
        XCTAssertTrue(absent.entries.isEmpty)
        let ext = "trakt-\(profile.uuidString).json"
        try FileManager.default.copyItem(at: url.appendingPathExtension(ext), to: backup.appendingPathExtension(ext))
        let copied = try await restored.traktProgress(profile: profile)
        XCTAssertTrue(copied.entries.isEmpty)
        try await db.forgetTraktProgress(source, expected: book)
        let retained = try await db.traktProgress(profile: profile)
        XCTAssertEqual(retained.entries.map(\.source), [other])
        let events = try await db.events(profile: profile)
        XCTAssertEqual(events.count, 2)
    }

    func testDriftBeforeDuringAndAtPageBoundaryNeverAdvancesProgress() async throws {
        let db = try FilmStore(url: database())
        try await prepare(db)
        _ = try await db.commitTrackedTrakt(preview(db), profile: profile, confirmOverlap: true, allowSkipping: false)
        let book = try await db.traktProgress(profile: profile)
        for scenario in 0..<3 {
            var tick = 0
            do {
                _ = try await TraktHistorySync.readTracked(source: source, pageLimit: 1, book: book, restart: false,
                    activity: {
                        tick += 1
                        return try self.stamp(scenario == 0 || (scenario == 1 && tick > 1) ? 1 : 0)
                    }, read: { page in
                        XCTAssertNotEqual(scenario, 0)
                        return try self.reply(page, offset: scenario == 2 ? 1 : 0)
                    })
                XCTFail("must reject activity drift or page drift")
            } catch FilmError.conflict {}
        }
        let unchanged = try await db.traktProgress(profile: profile)
        XCTAssertEqual(unchanged, book)
    }

    func testForgettingOnSecondConnectionInvalidatesPendingImport() async throws {
        let url = try database()
        let db = try FilmStore(url: url)
        try await prepare(db)
        _ = try await db.commitTrackedTrakt(preview(db), profile: profile, confirmOverlap: true, allowSkipping: false)
        let stale = try await preview(db)
        let other = try FilmStore(url: url)
        let saved = try await other.traktProgress(profile: profile)
        try await other.forgetTraktProgress(source, expected: saved)
        do {
            _ = try await db.commitTrackedTrakt(stale, profile: profile, confirmOverlap: true, allowSkipping: false)
            XCTFail("must not resurrect forgotten progress")
        } catch FilmError.conflict {}
        let events = try await db.events(profile: profile)
        XCTAssertEqual(events.count, 1)
        let book = try await db.traktProgress(profile: profile)
        XCTAssertTrue(book.entries.isEmpty)
    }

    func testUnmatchedRequiresConsentAndMalformedLocalMetadataFailsClosed() async throws {
        let url = try database()
        let db = try FilmStore(url: url)
        let pending = try await preview(db, remote: 99)
        XCTAssertEqual(pending.preview.unmatched, 1)
        do {
            _ = try await db.commitTrackedTrakt(pending, profile: profile, confirmOverlap: true, allowSkipping: false)
            XCTFail("missing skip consent")
        } catch FilmError.invalid {}
        let update = try await db.commitTrackedTrakt(pending, profile: profile, confirmOverlap: true, allowSkipping: true)
        XCTAssertEqual(update.savedProgress?.skipped, 1)
        let events = try await db.events(profile: profile)
        XCTAssertTrue(events.isEmpty)
        let location = url.appendingPathExtension("trakt-\(profile.uuidString).json")
        let invalid = Data("not progress".utf8)
        try invalid.write(to: location, options: .atomic)
        do { _ = try await db.traktProgress(profile: profile); XCTFail("corrupt progress ignored") }
        catch is DecodingError {}
        XCTAssertEqual(try Data(contentsOf: location), invalid)
    }

    private func restorePlan() async throws -> FilmRestorePlan {
        let original = try FilmStore(url: database())
        let film = try await original.save(item: .manual(title: "Restored movie", kind: .movie),
                                           status: .completed, profile: profile)
        try await original.recordMovieWatch(entryID: film.id, profile: profile, watchedAt: Date(timeIntervalSince1970: 1))
        let backup = try database()
        try await original.backup(to: backup)
        return try FilmRestorePlan(bytes: Data(contentsOf: backup), profile: profile)
    }

    func testInPlaceRestoreInvalidatesSkippedAndEmptyScansAndStaleEditors() async throws {
        let plan = try await restorePlan()
        for total in [0, 2] {
            let url = try database()
            let db = try FilmStore(url: url)
            let blank = try await db.traktProgress(profile: profile)
            let scan = try await TraktHistorySync.readTracked(source: source, pageLimit: 1, book: blank,
                restart: false, activity: { try self.stamp() }, read: { try self.reply($0, total: total) })
            guard case .preview(let batch) = scan else { return XCTFail("missing preview") }
            let first = try await db.previewTraktHistory(batch)
            _ = try await db.commitTrackedTrakt(first, profile: profile, confirmOverlap: true, allowSkipping: true)
            let initial = try await db.traktProgress(profile: profile)
            XCTAssertEqual(initial.entries.count, 1)
            let stale = try await preview(db, restart: true)
            let other = try FilmStore(url: url)
            try await other.restoreIntoEmptyArchive(plan, profile: profile)
            let reset = try await db.traktProgress(profile: profile)
            XCTAssertTrue(reset.entries.isEmpty)
            XCTAssertNotEqual(initial.file.revision, reset.file.revision)
            do {
                try await db.forgetTraktProgress(source, expected: initial)
                XCTFail("old editor should be invalid")
            } catch FilmError.conflict {}
            do {
                _ = try await db.commitTrackedTrakt(stale, profile: profile, confirmOverlap: true, allowSkipping: true)
                XCTFail("stale scan should not restore the cursor")
            } catch FilmError.conflict {}
            let events = try await db.events(profile: profile)
            XCTAssertEqual(events, plan.events)
        }
    }

    func testUnreadableProgressRollsBackRestoreBeforeReportingAnError() async throws {
        let plan = try await restorePlan()
        let url = try database(), db = try FilmStore(url: url)
        let sidecar = url.appendingPathExtension("trakt-\(profile.uuidString).json")
        let bytes = Data("not a location".utf8)
        try bytes.write(to: sidecar, options: .withoutOverwriting)
        do {
            try await db.restoreIntoEmptyArchive(plan, profile: profile)
            XCTFail("invalid progress must not result in a partially committed restore")
        } catch is DecodingError {}
        let occupied = try await db.hasArchiveData()
        XCTAssertFalse(occupied)
        XCTAssertEqual(try Data(contentsOf: sidecar), bytes)
    }
}
