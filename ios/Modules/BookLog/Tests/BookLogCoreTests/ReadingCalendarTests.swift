import XCTest
@testable import BookLogCore

final class ReadingCalendarTests: XCTestCase {
    private func fixture() throws -> ReedenPreview {
        let revision = "2024-03-01 00:00:00"
        func row(_ table: String, _ values: [String: Any]) throws -> SourceRow {
            var fields = values
            fields["update_at"] = revision
            return try ReedenBackup.decodeRow(table: table, payload: JSONSerialization.data(withJSONObject: fields))
        }
        var rows = [try row("book", ["id": "b", "title": "Fixture"])]
        for (number, seconds) in [(24, 360), (25, 180), (26, 0), (29, 600)] {
            rows.append(try row("read_record", ["id":"r\(number)", "date":"2024-02-\(number)",
                                               "read_seconds": seconds, "book_id":"b"]))
        }
        rows.append(try row("read_record_hourly", ["id":"h", "date":"2024-02-29", "hour":10,
                                                   "read_seconds":600, "book_id":"b"]))
        return ReedenPreview(rows: rows)
    }

    func testCalendarSeparatesDaysSourcesAndCompletionWithoutInferringHours() async throws {
        let store = try ReedenStore(path: ":memory:")
        _ = try await store.apply(fixture(), account: "A")
        let first = try await store.startRound(account: "A", editionID: "source:b", day: "2024-02-20")
        try await store.closeRound(account: "A", runID: first.id, day: "2024-02-21", state: .finished)
        let second = try await store.startRound(account: "A", editionID: "source:b", day: "2024-02-26")
        for day in ["2024-02-27", "2024-02-28", "2024-02-29"] {
            try await store.addManualEntry(account: "A", entry: .init(runID: second.id, day: day,
                zone: "Asia/Tokyo", seconds: 900))
        }
        try await store.closeRound(account: "A", runID: second.id, day: "2024-02-29", state: .finished)
        let calendar = try await store.readingCalendar(account: "A", year: 2024, month: 2)
        XCTAssertEqual(calendar.key, "2024-02")
        XCTAssertEqual(calendar.days.count, 29)
        XCTAssertEqual(calendar.leadingDays, 3)
        XCTAssertEqual(calendar.sourceStreak, 2)
        XCTAssertEqual(calendar.manualStreak, 3)
        XCTAssertNil(calendar.days[20].manualSeconds)
        XCTAssertEqual(calendar.days[20].completedRounds, 1)
        XCTAssertEqual(calendar.days[25].sourceSeconds, 0)
        XCTAssertEqual(calendar.days.last?.sourceSeconds, 600)
        XCTAssertEqual(calendar.days.last?.manualSeconds, 900)
        XCTAssertEqual(calendar.days.last?.completedRereads, 1)
        let report = try await store.monthlyReview(account: "A", year: 2024, month: 2)
        let annual = try await store.annualReview(account: "A", year: 2024)
        XCTAssertEqual(annual.months[1].manualSeconds, report.manualSeconds)
        XCTAssertNil(annual.months[0].manualSeconds)
        XCTAssertEqual(annual.manualDays, report.manualDays)
        XCTAssertEqual(annual.completedRounds, report.completedRounds)
        XCTAssertEqual(annual.completedRereads, report.completedRereads)
        XCTAssertEqual(report.source.seconds, calendar.days.compactMap(\.sourceSeconds).reduce(0,+))
        XCTAssertEqual(report.manualSeconds, calendar.days.compactMap(\.manualSeconds).reduce(0,+))
        let entries = try await store.manualHistory(account: "A", day: "2024-02-29")
        XCTAssertEqual(entries.map(\.entry.zone), ["Asia/Tokyo"])
        let other = try await store.readingCalendar(account: "B", year: 2024, month: 2, firstWeekday: 1)
        XCTAssertEqual(other.leadingDays, 4)
        XCTAssertFalse(other.days.contains(where: \.hasRecords))
    }

    func testInvalidDatesLeapCenturiesAndOutOfMonthFilters() async throws {
        let store = try ReedenStore(path: ":memory:")
        let y1900 = try await store.readingCalendar(account: "A", year: 1900, month: 2)
        let y2000 = try await store.readingCalendar(account: "A", year: 2000, month: 2)
        XCTAssertEqual(y1900.days.count, 28)
        XCTAssertEqual(y2000.days.count, 29)
        for (year, month, weekday) in [(1899,1,1),(2024,13,2),(2024,2,8)] {
            do { _ = try await store.readingCalendar(account: "A", year: year, month: month,
                                                     firstWeekday: weekday); XCTFail() }
            catch ReedenError.invalidMetadata {}
        }
        do { _ = try await store.manualHistory(account: "A", month: "2024-02", day: "2024-03-01"); XCTFail() }
        catch PersonalLibraryError.invalid {}
        do { _ = try await store.closedReadings(account: "A", day: "2024-02-30"); XCTFail() }
        catch PersonalLibraryError.invalid {}
    }

    func testReopenOnlyNewestRoundWithSameSnapshotPreservesEntriesAndPosition() async throws {
        let store = try ReedenStore(path: ":memory:")
        _ = try await store.apply(fixture(), account: "A")
        let first = try await store.startRound(account: "A", editionID: "source:b", day: "2024-02-01")
        try await store.closeRound(account: "A", runID: first.id, day: "2024-02-02", state: .abandoned)
        let old = try await store.rounds(account: "A", editionID: "source:b")
        let second = try await store.startRound(account: "A", editionID: "source:b", day: "2024-02-03")
        let marker = try ReadingPosition(page: 70, chapter: "三")
        try await store.setPosition(account: "A", runID: second.id, expected: nil, value: marker)
        let entry = ManualReadingEntry(runID: second.id, day: "2024-02-04", zone: "UTC", seconds: 1500)
        try await store.addManualEntry(account: "A", entry: entry)
        try await store.closeRound(account: "A", runID: second.id, day: "2024-02-04", state: .finished)
        let closed = try await store.rounds(account: "A", editionID: "source:b")
        let reread = try await store.closedReadings(account: "A", filter: .reread, day: "2024-02-04", query: "fixture")
        let abandoned = try await store.closedReadings(account: "A", filter: .abandoned)
        XCTAssertEqual(reread.map(\.id), [second.id])
        XCTAssertEqual(abandoned.map(\.id), [first.id])
        XCTAssertNil(abandoned.first?.seconds)
        do { try await store.reopenRound(account: "A", expected: old[0]); XCTFail() }
        catch RecordEditError.stale {}
        do { try await store.reopenRound(account: "B", expected: closed[0]); XCTFail() }
        catch RecordEditError.stale {}
        try await store.reopenRound(account: "A", expected: closed[0])
        do { try await store.reopenRound(account: "A", expected: closed[0]); XCTFail() }
        catch RecordEditError.stale {}
        let reading = try await store.activeReadings(account: "A")
        XCTAssertEqual(reading.first?.position, marker)
        XCTAssertEqual(reading.first?.round, 2)
        let kept = try await store.manualEntries(account: "A", runID: second.id)
        XCTAssertEqual(kept, [entry])
        let corrected = try await store.monthlyReview(account: "A", year: 2024, month: 2)
        XCTAssertEqual(corrected.completedRounds, 0)
    }

    func testHeldSourceRejectsHistoricalDetailsAndRoundMutation() async throws {
        let store = try ReedenStore(path: ":memory:")
        _ = try await store.apply(fixture(), account: "A")
        let round = try await store.startRound(account: "A", editionID: "source:b", day: "2024-02-01")
        try await store.holdSource(account: "A")
        do { _ = try await store.readingCalendar(account: "A", year: 2024, month: 2); XCTFail() }
        catch ReedenError.sourceHeld {}
        do { _ = try await store.closedReadings(account: "A"); XCTFail() }
        catch ReedenError.sourceHeld {}
        do { _ = try await store.books(account: "A"); XCTFail() }
        catch ReedenError.sourceHeld {}
        do { _ = try await store.annualReview(account: "A", year: 2024); XCTFail() }
        catch ReedenError.sourceHeld {}
        do { try await store.closeRound(account: "A", runID: round.id, day: "2024-02-21", state: .finished); XCTFail() }
        catch ReedenError.sourceHeld {}
        do { try await store.addManualEntry(account: "A", entry: .init(runID: round.id, day: "2024-02-10",
                                                                      zone: "UTC", seconds: 120)); XCTFail() }
        catch ReedenError.sourceHeld {}
        let held = try await store.sourcePrivacyHold(account: "A")
        try await store.acknowledgeSourceHold(account: "A", expected: XCTUnwrap(held))
        let after = try await store.activeReadings(account: "A")
        XCTAssertNil(after.first?.lastEntryDay)
    }
}
