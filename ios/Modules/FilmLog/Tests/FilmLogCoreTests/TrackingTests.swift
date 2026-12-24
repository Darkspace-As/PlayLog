import XCTest
@testable import FilmLogCore

final class TrackingTests: XCTestCase {
    func testOfflineEpisodeAndDiaryRoundTripWithoutExternalMatches() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try FilmStore(url: dir.appendingPathComponent("film.sqlite"))
        let p = UUID(), entry = try await store.save(item: .manual(title: "Fixture", kind: .anime), status: .watching, profile: p)
        try await store.addLocalEpisode(work: entry.id, profile: p, season: 1, number: 3, title: "")
        do { try await store.addLocalEpisode(work: entry.id, profile: p, season: 1, number: 3, title: "duplicate"); XCTFail("duplicate") }
        catch FilmError.conflict {}
        do { try await store.addLocalEpisode(work: entry.id, profile: UUID(), season: 1, number: 3, title: ""); XCTFail("foreign") }
        catch FilmError.invalid {}
        let seasons = try await store.allSeasons(profile: p)
        let ep = try XCTUnwrap(seasons.first?.episodes.first)
        let json = Data("[{\"id\":1,\"type\":\"episode\",\"episode\":{\"ids\":{\"trakt\":9,\"tmdb\":\(ep.remote.id)}}}]".utf8)
        let preview = try await store.previewTraktHistory(json, profile: p, connection: UUID())
        XCTAssertEqual(preview.unmatched, 1)
        try await store.recordEpisodeWatch(work: entry.id, episode: ep.id, profile: p, watchedAt: Date(timeIntervalSince1970: 100), observedSeconds: 123, diary: "Fixture note")
        var archive = PersonalArchive()
        archive.notes[entry.id] = PersonalNote(favorite: true)
        try await store.savePersonalArchive(archive, profile: p, expectedRevision: archive.revision)
        let backup = dir.appendingPathComponent("backup.sqlite")
        try await store.backup(to: backup)
        let plan = try FilmRestorePlan(bytes: Data(contentsOf: backup), profile: p)
        XCTAssertEqual(plan.personal?.notes[entry.id]?.favorite, true)
        XCTAssertEqual(plan.events.first?.diary, "Fixture note")
        XCTAssertEqual(plan.events.first?.observedSeconds, 123)
        XCTAssertEqual(plan.seasons, seasons)
    }

    func testCalendarFiltersRetiredInvalidAndForeignEpisodes() {
        let p = UUID(), work = UUID()
        func makeSeason(_ profile: UUID) -> StoredSeason {
            let episodes = ["2027-01-01", "2026-02-29", "2026-12-15", "2027-01-10"].enumerated().map { i, day in
                StoredEpisode(id: UUID(), remote: RemoteEpisode(id: Int64(i+1), number: i+1, title: "", airDate: day,
                                                               runtimeMinutes: nil, special: false), active: i != 3)
            }
            return StoredSeason(id: UUID(), profile: profile, work: work, remoteID: 1, number: 1, title: "", updatedAt: Date(), episodes: episodes)
        }
        let seasons = [makeSeason(p), makeSeason(UUID())]
        XCTAssertEqual(Broadcast.schedule(seasons: seasons, profile: p, followed: [work]).map(\.day), ["2026-12-15", "2027-01-01"])
        XCTAssertTrue(Broadcast.schedule(seasons: seasons, profile: p, followed: []).isEmpty)
    }

    func testKnownDurationDoesNotIncludeRuntimeOrOverflow() throws {
        let p = UUID(), target = Target(work: UUID())
        func stats(_ values: [Int?]) throws -> ArchiveStats {
            let events = try values.enumerated().map { index, seconds in
                try WatchEvent(source: Source(.manual, connection: p, profile: p), externalID: String(index),
                               target: target, watchedAt: nil, observedSeconds: seconds)
            }
            return ArchiveStats(events: events, profile: p, period: .all, anchor: Date())
        }
        XCTAssertNil(try stats([nil]).observedSeconds)
        XCTAssertNil(try stats([Int.max, 2]).observedSeconds)
        XCTAssertEqual(try stats([100, nil, 25]).observedSeconds, 125)
        XCTAssertEqual(try stats([100, nil, 25]).repeatedTargets, 2)
    }
}

extension TrackingTests {
    func testAnnualAndAllTimeDrilldownUseLocalPeriodsAndDistinctWorks() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        let first = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let nextMonth = try XCTUnwrap(calendar.date(byAdding: .month, value: 1, to: first))
        let p = UUID(), a = UUID(), b = UUID()
        func event(_ profile: UUID, _ work: UUID, _ date: Date?, _ episode: UUID? = nil) throws -> WatchEvent {
            try WatchEvent(source: Source(.manual, connection: profile, profile: profile), externalID: UUID().uuidString,
                           target: Target(work: work, episode: episode), watchedAt: date, observedSeconds: nil)
        }
        let rows = try [
            event(p, a, first.addingTimeInterval(-1)), event(p, a, first),
            event(p, b, first, UUID()), event(p, b, nextMonth, UUID()), event(p, UUID(), nil),
            event(UUID(), UUID(), nextMonth)
        ]
        let year = ArchiveStats(events: rows, profile: p, period: .year, anchor: first, calendar: calendar)
        XCTAssertEqual(year.distinctWorks, 2)
        XCTAssertEqual(year.segments.map(\.start), [nextMonth, first])
        XCTAssertEqual(year.segments.map { $0.events.count }, [1, 2])
        XCTAssertEqual(Set(year.segments.flatMap(\.events)), Set(year.events))
        let all = ArchiveStats(events: rows, profile: p, period: .all, anchor: first, calendar: calendar)
        XCTAssertEqual(all.distinctWorks, 3)
        XCTAssertEqual(all.segments.map { $0.events.count }, [3, 1])
        XCTAssertEqual(all.undatedEvents, 1)
        XCTAssertTrue(all.segments.flatMap(\.events).allSatisfy { $0.watchedAt != nil && $0.source.profile == p })
        let month = ArchiveStats(events: rows, profile: p, period: .month, anchor: first, calendar: calendar)
        XCTAssertTrue(month.segments.isEmpty)
        XCTAssertEqual(month.days.count, 1)
        XCTAssertEqual(month.events.count, 2)
    }
}
