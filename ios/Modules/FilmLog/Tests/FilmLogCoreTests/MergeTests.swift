import XCTest
import CSQLite
@testable import FilmLogCore

final class MergeTests: XCTestCase {
    private let profile = UUID()
    private let day = Date(timeIntervalSince1970: 1000)

    private func file() -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        return file
    }

    private func backup(_ db: FilmStore) async throws -> FilmRestorePlan {
        let url = file()
        try await db.backup(to: url)
        return try FilmRestorePlan(bytes: Data(contentsOf: url), profile: profile)
    }

    func testMergeUsesProviderIDPreservesLocalEditsAndRetainsConflicts() async throws {
        let local = try FilmStore(url: file()), origin = try FilmStore(url: file())
        let film = try CatalogItem(source: .tmdbMovie, externalID: "12", title: "Fixture", kind: .movie)
        let a = try await local.save(item: film, status: .planned, profile: profile)
        let b = try await origin.save(item: film, status: .completed, profile: profile)
        let c = try await origin.save(item: .manual(title: "Fixture", kind: .movie), status: .planned, profile: profile)
        let eventID = UUID()
        try await local.recordMovieWatch(entryID: a.id, profile: profile, watchedAt: day, eventID: eventID, diary: "Local")
        try await origin.recordMovieWatch(entryID: b.id, profile: profile, watchedAt: day, eventID: eventID, diary: "Remote")
        try await origin.recordMovieWatch(entryID: b.id, profile: profile, watchedAt: day.addingTimeInterval(500))
        let list = UUID()
        var personal = PersonalArchive()
        personal.notes[a.id] = PersonalNote(rating: 9)
        personal.collections = [FilmCollection(id: list, name: "Local", works: [a.id])]
        try await local.savePersonalArchive(personal, profile: profile, expectedRevision: personal.revision)
        var remote = PersonalArchive()
        remote.notes[b.id] = PersonalNote(rating: 4)
        remote.notes[c.id] = PersonalNote(favorite: true)
        remote.collections = [FilmCollection(id: list, name: "Remote", works: [b.id]),
                              FilmCollection(name: "New", works: [c.id, b.id])]
        try await origin.savePersonalArchive(remote, profile: profile, expectedRevision: remote.revision)

        let incoming = try await backup(origin)
        let preview = try await local.previewMerge(incoming, profile: profile)
        XCTAssertEqual(preview.works, [c])
        XCTAssertEqual(preview.events.first?.target.work, a.id)
        XCTAssertEqual(preview.conflicts.first?.diary, "Remote")
        XCTAssertEqual(preview.skipped, [.work: 1, .note: 1, .collection: 1])
        XCTAssertEqual(preview.addedNotes, 1)
        XCTAssertEqual(preview.addedCollections, 1)
        let before = try await local.library(profile: profile)
        XCTAssertEqual(before, [a])
        try await local.commitMerge(preview, profile: profile)
        let saved = try await backup(local)
        XCTAssertEqual(Set(saved.works), [a, c])
        XCTAssertEqual(saved.personal?.notes[a.id]?.rating, 9)
        XCTAssertEqual(saved.personal?.notes[c.id]?.favorite, true)
        XCTAssertEqual(saved.personal?.collections.map(\.name), ["Local", "New"])
        XCTAssertEqual(saved.personal?.collections.last?.works, [c.id, a.id])
        XCTAssertEqual(saved.events.count, 2)
        XCTAssertEqual(saved.events.compactMap(\.diary), ["Local"])
        XCTAssertEqual(saved.conflicts.compactMap(\.diary), ["Remote"])
        let other = try await local.historyConflicts(profile: UUID())
        XCTAssertTrue(other.isEmpty)
        let repeated = try await local.previewMerge(incoming, profile: profile)
        XCTAssertFalse(repeated.hasChanges)
    }

    func testProfileConnectionAndStalePreviewsFailClosed() async throws {
        let path = file()
        let first = try FilmStore(url: path), second = try FilmStore(url: path)
        let origin = try FilmStore(url: file())
        try await origin.save(item: .manual(title: "New", kind: .series), status: .planned, profile: profile)
        let plan = try await backup(origin)
        do { _ = try await first.previewMerge(plan, profile: UUID()); XCTFail("foreign profile") }
        catch FilmError.invalid {}
        let preview = try await first.previewMerge(plan, profile: profile)
        do { try await first.commitMerge(preview, profile: UUID()); XCTFail("wrong profile") }
        catch FilmError.invalid {}
        do { try await second.commitMerge(preview, profile: profile); XCTFail("wrong connection") }
        catch FilmError.conflict {}
        try await second.save(item: .manual(title: "External", kind: .movie), status: .planned, profile: profile)
        do { try await first.commitMerge(preview, profile: profile); XCTFail("external write") }
        catch FilmError.conflict {}
        let newPreview = try await first.previewMerge(plan, profile: profile)
        try await first.save(item: .manual(title: "Local", kind: .movie), status: .planned, profile: profile)
        do { try await first.commitMerge(newPreview, profile: profile); XCTFail("own write") }
        catch FilmError.conflict {}
        let result = try await first.library(profile: profile)
        XCTAssertEqual(Set(result.map(\.item.title)), ["Local", "External"])
    }

    func testMidMergeFailureRollsBackAddedWorks() async throws {
        let path = file(), local = try FilmStore(url: path), origin = try FilmStore(url: file())
        let existing = try await local.save(item: .manual(title: "Local", kind: .movie), status: .watching, profile: profile)
        let entry = try await origin.save(item: .manual(title: "New", kind: .movie), status: .planned, profile: profile)
        try await origin.recordMovieWatch(entryID: entry.id, profile: profile, watchedAt: day)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, "CREATE TRIGGER reject BEFORE INSERT ON events BEGIN SELECT RAISE(ABORT,'fixture'); END", nil, nil, nil), SQLITE_OK)
        let plan = try await backup(origin)
        let preview = try await local.previewMerge(plan, profile: profile)
        do { try await local.commitMerge(preview, profile: profile); XCTFail("simulated disk failure") }
        catch FilmError.storage(_) {}
        let after = try await local.library(profile: profile)
        XCTAssertEqual(after, [existing])
    }

    func testSeasonRemappingAndImportedServerStatesUseLocalIdentities() async throws {
        let local = try FilmStore(url: file()), origin = try FilmStore(url: file())
        let series = try CatalogItem(source: .tmdbTV, externalID: "7", title: "Fixture", kind: .series)
        let a = try await local.save(item: series, status: .watching, profile: profile)
        let b = try await origin.save(item: series, status: .watching, profile: profile)
        let season = RemoteSeason(id: 1, number: 1, title: "S", episodes: [
            RemoteEpisode(id: 3, number: 2, title: "E", airDate: nil, runtimeMinutes: nil, special: false)
        ])
        let first = try await local.cacheSeason(season, work: a.id, profile: profile, seriesID: 7)
        let second = try await origin.cacheSeason(season, work: b.id, profile: profile, seriesID: 7)
        try await origin.recordEpisodeWatch(work: b.id, episode: second.episodes[0].id, profile: profile, watchedAt: day)
        let source = Source(.emby, connection: UUID(), profile: profile)
        let data = Data(#"{"Items":[{"Id":"a","Type":"Episode","ProviderIds":{"Tmdb":"3"},"UserData":{"Played":true}}]}"#.utf8)
        _ = try await origin.saveServerSnapshots(data, source: source, capturedAt: day)
        let plan = try await backup(origin)
        let preview = try await local.previewMerge(plan, profile: profile)
        let expected = Target(work: a.id, episode: first.episodes[0].id)
        XCTAssertEqual(preview.events.first?.target, expected)
        XCTAssertEqual(preview.snapshots.first?.target, expected)
        try await local.commitMerge(preview, profile: profile)
        let result = try await backup(local)
        XCTAssertEqual(result.seasons, [first])
        XCTAssertEqual(result.snapshots.first?.target, expected)
    }

    func testOverlappingProvidersAreReportedWithoutAddingHistory() async throws {
        let local = try FilmStore(url: file()), origin = try FilmStore(url: file())
        let movie = try CatalogItem.manual(title: "Fixture", kind: .movie)
        let a = try await local.save(item: movie, status: .watching, profile: profile)
        let b = try await origin.save(item: movie, status: .watching, profile: profile)
        try await local.recordMovieWatch(entryID: a.id, profile: profile, watchedAt: day)
        let other = try WatchEvent(source: Source(.file,connection: UUID(),profile:profile), externalID: "event",
                                   target: Target(work: b.id), watchedAt: day.addingTimeInterval(60), observedSeconds: nil)
        _ = try await origin.ingest([other])
        let plan = try await backup(origin)
        let preview = try await local.previewMerge(plan, profile: profile)
        XCTAssertEqual(preview.skipped[.possibleDuplicate], 1)
        XCTAssertFalse(preview.hasChanges)
    }
}

extension MergeTests {
    func testLocalEpisodeNumbersAndServerDatesAreNotMergeKeys() async throws {
        let local = try FilmStore(url: file()), origin = try FilmStore(url: file())
        let before = try await local.hasArchiveData()
        XCTAssertFalse(before)
        let series = try CatalogItem.manual(title: "Local series", kind: .anime)
        let film = try CatalogItem(source: .tmdbMovie, externalID: "22", title: "Movie", kind: .movie)
        let source = Source(.jellyfin, connection: UUID(), profile: profile)
        for db in [local, origin] {
            let show = try await db.save(item: series, status: .watching, profile: profile)
            try await db.addLocalEpisode(work: show.id, profile: profile, season: 1, number: 2, title: "Fixture")
            let all = try await db.allSeasons(profile: profile)
            let episode = try XCTUnwrap(all.first?.episodes.first)
            try await db.recordEpisodeWatch(work: show.id, episode: episode.id, profile: profile, watchedAt: day)
            try await db.save(item: film, status: .watching, profile: profile)
            let data = Data(#"{"Items":[{"Id":"a","Type":"Movie","ProviderIds":{"Tmdb":"22"},"UserData":{"Played":true}}]}"#.utf8)
            _ = try await db.saveServerSnapshots(data, source: source, capturedAt: db === local ? day : day.addingTimeInterval(60))
        }
        let after = try await local.hasArchiveData()
        XCTAssertTrue(after)
        let preview = try await local.previewMerge(backup(origin), profile: profile)
        XCTAssertEqual(preview.skipped, [.season: 1, .history: 1, .serverState: 1])
        XCTAssertFalse(preview.hasChanges)
    }
}

extension MergeTests {
    func testOverlapWindowMatchesPairwiseReviewAcrossSourceRuns() async throws {
        let local = try FilmStore(url: file()), origin = try FilmStore(url: file())
        let film = try CatalogItem.manual(title: "Repeated", kind: .movie)
        let a = try await local.save(item: film, status: .completed, profile: profile)
        let b = try await origin.save(item: film, status: .completed, profile: profile)
        let source = Source(.file, connection: UUID(), profile: profile)
        let other = Source(.trakt, connection: UUID(), profile: profile)
        let existing = try (0...300).map { i in
            try WatchEvent(source: i == 200 ? other : source, externalID: "local-\(i)", target: Target(work: a.id),
                           watchedAt: day.addingTimeInterval(Double(i)), observedSeconds: nil)
        }
        _ = try await local.ingest(existing)
        let imported = try [79, 80, 200, 320, 321, 600].map { i in
            try WatchEvent(source: source, externalID: "backup-\(i)", target: Target(work: b.id),
                           watchedAt: day.addingTimeInterval(Double(i)), observedSeconds: nil)
        }
        _ = try await origin.ingest(imported)
        let preview = try await local.previewMerge(backup(origin), profile: profile)
        XCTAssertEqual(preview.skipped[.possibleDuplicate], 3)
        XCTAssertEqual(Set(preview.events.map(\.externalID)), ["backup-79", "backup-321", "backup-600"])
    }
}

extension MergeTests {
    func testOnlyExplicitRewatchesAreIncludedWithTheirAlternateVersions() async throws {
        let local = try FilmStore(url: file()), origin = try FilmStore(url: file())
        let film = try CatalogItem.manual(title: "Independent", kind: .movie)
        let a = try await local.save(item: film, status: .completed, profile: profile)
        let b = try await origin.save(item: film, status: .completed, profile: profile)
        try await local.recordMovieWatch(entryID: a.id, profile: profile, watchedAt: day)
        let source = Source(.file, connection: UUID(), profile: profile)
        let watched = try [("first", 12), ("second", 30), ("first", 16)].map { id, seconds in
            try WatchEvent(source: source, externalID: id, target: Target(work: b.id),
                           watchedAt: day.addingTimeInterval(10), observedSeconds: seconds)
        }
        _ = try await origin.ingest(watched)
        let snapshot = try await backup(origin)
        let plain = try await local.previewMerge(snapshot, profile: profile)
        XCTAssertFalse(plain.hasChanges)
        XCTAssertEqual(plain.overlaps.count, 2)
        XCTAssertEqual(plain.skipped[.possibleDuplicate], 2)
        XCTAssertEqual(plain.skipped[.history], 1)
        let item = try XCTUnwrap(plain.overlaps.first { $0.candidate.externalID == "first" })
        XCTAssertEqual(item.example.source.provider, .manual)
        XCTAssertEqual(item.candidate.target, item.example.target)
        XCTAssertThrowsError(try plain.includingRewatches([UUID()]))
        XCTAssertFalse(try plain.includingRewatches([]).hasChanges)
        let chosen = try plain.includingRewatches([item.id])
        XCTAssertThrowsError(try chosen.includingRewatches([item.id]))
        XCTAssertEqual(chosen.confirmedRewatches, 1)
        XCTAssertEqual(chosen.events.map(\.observedSeconds), [12])
        XCTAssertEqual(chosen.conflicts.map(\.observedSeconds), [16])
        XCTAssertEqual(chosen.skipped, [.possibleDuplicate: 1])
        XCTAssertFalse(plain.hasChanges)
        try await local.commitMerge(chosen, profile: profile)
        let result = try await backup(local)
        XCTAssertEqual(result.events.count, 2)
        XCTAssertTrue(result.events.allSatisfy { $0.target.work == a.id })
        XCTAssertEqual(result.conflicts, chosen.conflicts)
        let again = try await local.previewMerge(snapshot, profile: profile)
        XCTAssertFalse(again.hasChanges)
        XCTAssertEqual(again.overlaps.map(\.candidate.externalID), ["second"])
        XCTAssertThrowsError(try again.includingRewatches([item.id]))
    }

    func testStaleRewatchSelectionCannotOverrideInterveningCloudOrLocalEdit() async throws {
        let path = file(), origin = try FilmStore(url: file())
        let local = try FilmStore(url: path)
        let other = try FilmStore(url: path)
        let movie = try CatalogItem.manual(title: "Synthetic", kind: .movie)
        let a = try await local.save(item: movie, status: .watching, profile: profile)
        let b = try await origin.save(item: movie, status: .watching, profile: profile)
        try await local.recordMovieWatch(entryID: a.id, profile: profile, watchedAt: day)
        _ = try await origin.ingest([WatchEvent(source: Source(.file, connection: UUID(), profile: profile),
                                               externalID: "sample", target: Target(work: b.id),
                                               watchedAt: day.addingTimeInterval(120), observedSeconds: nil)])
        let original = try await local.previewMerge(backup(origin), profile: profile)
        let choice = try original.includingRewatches([XCTUnwrap(original.overlaps.first?.id)])
        try await other.save(item: movie, status: .completed, profile: profile)
        do { try await local.commitMerge(choice, profile: profile); XCTFail("stale choice") }
        catch FilmError.conflict {}
        let current = try await local.events(profile: profile)
        XCTAssertEqual(current.map(\.source.provider), [.manual])
    }

    func testCapacityChecksRollBackActualSQLitePageGrowth() async throws {
        let local = try FilmStore(url: file()), empty = try FilmStore(url: file()), origin = try FilmStore(url: file())
        let prior = try await local.save(item: .manual(title: "Keep", kind: .movie), status: .watching, profile: profile)
        let next = try await origin.save(item: .manual(title: "More", kind: .movie), status: .planned, profile: profile)
        let events = try (1...6).map { n in
            try WatchEvent(source: Source(.manual, connection: profile, profile: profile),
                           externalID: UUID().uuidString, target: Target(work: next.id),
                           watchedAt: day.addingTimeInterval(Double(n)), observedSeconds: n,
                           diary: String(repeating: "f", count: 30_000))
        }
        _ = try await origin.ingest(events)
        let plan = try await backup(origin)
        let preview = try await local.previewMerge(plan, profile: profile)
        let limit = try await local.backupInventory().bytes
        do { try await local.commitMerge(preview, profile: profile, limit: Int(limit)); XCTFail("oversized") }
        catch FilmArchiveCapacity.exceeded {}
        do { try await empty.restoreIntoEmptyArchive(plan, profile: profile, limit: Int(limit)); XCTFail("oversized") }
        catch FilmArchiveCapacity.exceeded {}
        let stillBlank = try await empty.hasArchiveData()
        let preserved = try await local.library(profile: profile)
        let facts = try await local.backupInventory()
        XCTAssertFalse(stillBlank)
        XCTAssertEqual(preserved, [prior])
        XCTAssertEqual(facts.events, 0)
        XCTAssertEqual(facts.bytes, limit)
        let refreshed = try await local.previewMerge(plan, profile: profile)
        try await local.commitMerge(refreshed, profile: profile)
        let updated = try await local.backupInventory()
        XCTAssertEqual(updated.events, 6)
        XCTAssertGreaterThan(updated.bytes, limit)
        XCTAssertTrue(updated.exportable)
    }
}
