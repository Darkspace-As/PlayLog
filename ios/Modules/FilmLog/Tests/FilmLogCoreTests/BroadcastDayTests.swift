import XCTest
@testable import FilmLogCore

final class BroadcastDayTests: XCTestCase {
    func testGregorianBoundariesAndStrictLabels() {
        for day in ["2024-02-29", "2000-02-29", "2027-12-31"] { XCTAssertTrue(BroadcastDay.isValid(day)) }
        for day in ["1900-02-29", "2026-02-29", "2026-04-31", "2026-01-00", "2026-13-01", "2026-1-1",
                    "0000-01-01", "2026-01-02Z", "2026/12/21", "2026-0x-12", "２０２６-01-02"] {
            XCTAssertFalse(BroadcastDay.isValid(day))
        }
    }

    func testWindowUsesLocalTodayAcrossZonesAndDSTWithoutRewritingDates() throws {
        func row(_ day: String) -> Broadcast {
            let remote = RemoteEpisode(id: 1, number: 1, title: "Fixture", airDate: day, runtimeMinutes: nil, special: false)
            return Broadcast(work: UUID(), day: day, season: 1, episode: StoredEpisode(id: UUID(), remote: remote, active: true))
        }
        let rows = ["2026-03-06", "2026-03-07", "2026-03-08", "2026-03-13", "2026-03-14", "2026-03-15"].map(row)
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-08T07:40:00Z"))
        let west = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let east = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        XCTAssertEqual(BroadcastDay.label(for: now, zone: west), "2026-03-07")
        XCTAssertEqual(BroadcastDay.label(for: now, zone: east), "2026-03-08")
        XCTAssertEqual(BroadcastDay.filter(rows, window: .week, now: now, zone: west), Array(rows[1...3]))
        XCTAssertEqual(BroadcastDay.filter(rows, window: .week, now: now, zone: east), Array(rows[2...4]))
        XCTAssertEqual(BroadcastDay.filter(rows, window: .earlier, now: now, zone: east), Array(rows.prefix(2)))
        XCTAssertEqual(BroadcastDay.filter(rows, window: .all, now: now, zone: east), rows)
    }

    func testManualAirDateEditPreservesHistoryRejectsStaleWriteAndClearsUnknown() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let db = try FilmStore(url: url)
        let profile = UUID()
        let work = try await db.save(item: .manual(title: "Synthetic", kind: .anime), status: .watching, profile: profile)
        do {
            try await db.addLocalEpisode(work: work.id, profile: profile, season: 1, number: 1, title: "", airDate: "2025-02-29")
            XCTFail("invalid day")
        } catch FilmError.invalid {}
        try await db.addLocalEpisode(work: work.id, profile: profile, season: 1, number: 1, title: "", airDate: "2026-09-01")
        let original = try await db.allSeasons(profile: profile)
        let episode = try XCTUnwrap(original.first?.activeEpisodes.first)
        XCTAssertEqual(episode.remote.airDate, "2026-09-01")
        let before = try await db.events(profile: profile)
        XCTAssertTrue(before.isEmpty)
        try await db.recordEpisodeWatch(work: work.id, episode: episode.id, profile: profile, watchedAt: Date(timeIntervalSince1970: 1))
        let updated = try await db.updateLocalAirDate(work: work.id, profile: profile, expected: episode, airDate: "2026-09-02")
        XCTAssertEqual(updated.id, episode.id)
        do {
            try await db.updateLocalAirDate(work: work.id, profile: profile, expected: episode, airDate: nil)
            XCTFail("stale edit")
        } catch FilmError.conflict {}
        do {
            try await db.updateLocalAirDate(work: work.id, profile: UUID(), expected: updated, airDate: nil)
            XCTFail("foreign profile")
        } catch FilmError.invalid {}
        let catalog = try await db.allSeasons(profile: profile)
        XCTAssertEqual(Broadcast.schedule(seasons: catalog, profile: profile, followed: [work.id]).map(\.day), ["2026-09-02"])
        let backup = url.appendingPathExtension("backup")
        defer { try? FileManager.default.removeItem(at: backup) }
        try await db.backup(to: backup)
        let plan = try FilmRestorePlan(bytes: Data(contentsOf: backup), profile: profile)
        XCTAssertEqual(plan.seasons, catalog)
        try await db.updateLocalAirDate(work: work.id, profile: profile, expected: updated, airDate: nil)
        let cleared = try await db.allSeasons(profile: profile)
        XCTAssertNil(cleared.first?.activeEpisodes.first?.remote.airDate)
        let events = try await db.events(profile: profile)
        XCTAssertEqual(events.map(\.target), [Target(work: work.id, episode: episode.id)])
        XCTAssertEqual(cleared.first?.progress(events: events).completed, 1)
    }
}
