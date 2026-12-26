import XCTest
@testable import BookLogCore

final class ReadingHistoryTests: XCTestCase {
    func testHistoryPreservesEntryDayZoneAndProgressAcrossRereads() async throws {
        let store = try ReedenStore(path: ":memory:")
        let work = try await store.createWork(account: "A", title: "Synthetic 100%")
        let edition = try await store.createEdition(account: "A", workID: work.id, label: "Paper")
        let first = try await store.startRound(account: "A", editionID: edition.id, day: "2024-02-28")
        let leap = ManualReadingEntry(id: "z", runID: first.id, day: "2024-02-29",
                                      zone: "Asia/Tokyo", seconds: 1800, words: 50, progress: 5000)
        try await store.addManualEntry(account: "A", entry: leap)
        try await store.closeRound(account: "A", runID: first.id, day: leap.day, state: .finished)
        let second = try await store.startRound(account: "A", editionID: edition.id, day: "2024-03-01")
        for id in ["b", "a"] {
            try await store.addManualEntry(account: "A", entry: .init(id: id, runID: second.id,
                day: "2024-03-02", zone: "UTC", seconds: 1200))
        }
        let all = try await store.manualHistory(account: "A", query: "sYnTheTiC")
        XCTAssertEqual(all.map(\.id), ["a", "b", "z"])
        XCTAssertEqual(all.map(\.round), [2, 2, 1])
        XCTAssertNil(all.first?.entry.progress)
        let page = try await store.manualHistory(account: "A", query: "paper", limit: 1, offset: 1)
        XCTAssertEqual(page, [all[1]])
        let filtered = try await store.manualHistory(account: "A", query: "02-29", month: "2024-02")
        XCTAssertEqual(filtered.map(\.entry), [leap])
        let unknown = try await store.manualHistory(account: "A", query: "_%")
        XCTAssertTrue(unknown.isEmpty)
        let other = try await store.manualHistory(account: "B")
        XCTAssertTrue(other.isEmpty)
        let monthly = try await store.monthlyReview(account: "A", year: 2024, month: 3)
        XCTAssertEqual(monthly.manualSeconds, 2400)
        XCTAssertNil(monthly.source.seconds)
    }

    func testCurrentRoundsKeepExplicitPositionsWithoutCreatingTime() async throws {
        let store = try ReedenStore(path: ":memory:")
        let work = try await store.createWork(account: "A", title: "Synthetic work")
        let older = try await store.createEdition(account: "A", workID: work.id, label: "Print")
        let newer = try await store.createEdition(account: "A", workID: work.id, label: "EPUB")
        let one = try await store.startRound(account: "A", editionID: older.id, day: "2024-03-01")
        let two = try await store.startRound(account: "A", editionID: newer.id, day: "2024-03-02")
        let mark = try ReadingPosition(page: 23, chapter: "第二章")
        try await store.setPosition(account: "A", runID: two.id, expected: nil, value: mark)
        let recent = try await store.activeReadings(account: "A", limit: 1)
        XCTAssertEqual(recent.first?.position, mark)
        XCTAssertNil(recent.first?.lastEntryDay)
        let seconds = try await store.manualSeconds(account: "A")
        XCTAssertNil(seconds)
        try await store.addManualEntry(account: "A", entry: .init(runID: one.id, day: "2024-03-03",
                                                                zone: "UTC", seconds: 950))
        let ordered = try await store.activeReadings(account: "A")
        XCTAssertEqual(ordered.map(\.id), [one.id, two.id])
        XCTAssertEqual(ordered.first?.lastEntryDay, "2024-03-03")
        let next = try await store.activeReadings(account: "A", offset: 1)
        XCTAssertEqual(next, recent)
        try await store.closeRound(account: "A", runID: one.id, day: "2024-03-04", state: .abandoned)
        let remaining = try await store.activeReadings(account: "A")
        XCTAssertEqual(remaining, recent)
        let other = try await store.activeReadings(account: "B")
        XCTAssertTrue(other.isEmpty)
    }

    func testHistoryRejectsInvalidFiltersAndHeldSource() async throws {
        let store = try ReedenStore(path: ":memory:")
        for month in ["2023-13", "2024-1", "2024-02-01", ""] {
            do { _ = try await store.manualHistory(account: "A", month: month); XCTFail() }
            catch PersonalLibraryError.invalid {}
        }
        do { _ = try await store.manualHistory(account: "A", query: "\0"); XCTFail() }
        catch PersonalLibraryError.invalid {}
        do { _ = try await store.activeReadings(account: "A", offset: -1); XCTFail() }
        catch PersonalLibraryError.invalid {}
        try await store.holdSource(account: "A")
        do { _ = try await store.manualHistory(account: "A"); XCTFail() }
        catch ReedenError.sourceHeld {}
        do { _ = try await store.activeReadings(account: "A"); XCTFail() }
        catch ReedenError.sourceHeld {}
    }
}
