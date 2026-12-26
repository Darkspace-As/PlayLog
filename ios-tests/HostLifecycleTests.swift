import UIKit
import XCTest
@testable import PlayLog

final class HostLifecycleTests: XCTestCase {
    @MainActor func testCloudReceiptsDoNotGrantAccessAfterRemovalOrPause() throws {
        let suite = "shell.cloud.tests." + UUID().uuidString
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let consent = CloudConsent(grant: UUID())
        let permit = CloudPermit(lane: .books, grant: consent.grant, defaults: storage)
        try consent.save(.books, replacing: nil, in: storage)
        XCTAssertThrowsError(try permit.check())
        storage.set(try JSONEncoder().encode(ShellPreferences()), forKey: ShellPreferences.storageKey)
        try permit.check()
        XCTAssertThrowsError(try CloudPermit(lane: .games, grant: consent.grant, defaults: storage).check())
        let checks = AutomaticChecks()
        storage.set(checks.updating(.pause(.books), seen: checks), forKey: AutomaticChecks.key)
        XCTAssertThrowsError(try permit.check())
        storage.removeObject(forKey: AutomaticChecks.key)
        permit.cancel()
        XCTAssertThrowsError(try permit.check())
        let reset = CloudConsent(grant: UUID())
        try reset.save(.books, replacing: consent, in: storage)
        XCTAssertThrowsError(try consent.save(.books, replacing: consent, in: storage))
        XCTAssertThrowsError(try CloudPermit(lane: .books, grant: consent.grant, defaults: storage).check())
    }

    @MainActor func testCloudFailuresFreezeUntilManualReview() {
        let now = Date()
        var receipt = CloudConsent(grant: UUID())
        receipt.conclude(.failed, error: .temporary, now: now)
        receipt.conclude(.failed, error: .stale, now: now)
        XCTAssertFalse(receipt.due(.halfHour, now: now.addingTimeInterval(3599)))
        XCTAssertTrue(receipt.due(.halfHour, now: now.addingTimeInterval(3600)))
        receipt.conclude(.failed, error: .altered, now: now)
        XCTAssertFalse(receipt.due(.halfHour, now: now.addingTimeInterval(86400)))
        receipt.conclude(.waiting, now: now)
        XCTAssertTrue(receipt.due(.halfHour, now: now.addingTimeInterval(1800)))
    }

    @MainActor func testHiddenBookGrantIsNotQueriedWhenDisabledOrPaused() throws {
        var selection = ShellPreferences()
        selection.setEnabled(false, for: .books)
        var checks = AutomaticChecks()
        var queries = 0
        func permission() throws -> BookWake.Gate {
            let bytes = try JSONEncoder().encode(selection)
            return BookWake.permission(registered: true, systemAllows: true, preferences: bytes,
                                       checks: checks, protectedData: true) {
                queries += 1
                return true
            }
        }
        XCTAssertEqual(try permission(), .disabled)
        selection.setEnabled(true, for: .books)
        checks = AutomaticChecks(stored: checks.updating(.pause(.books), seen: checks))
        XCTAssertEqual(try permission(), .paused)
        XCTAssertEqual(queries, 0)
        checks = AutomaticChecks(stored: checks.updating(.resume(.books), seen: checks))
        XCTAssertEqual(try permission(), .ready)
        XCTAssertEqual(queries, 1)
    }

    @MainActor func testWakeIntervalSurvivesRestartAndRejectsStaleEdits() throws {
        let suite = "shell.wake.interval." + UUID().uuidString
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let now = Date()
        var requested: Date?
        let driver = BookWakeDriver(defaults: storage, now: { now }, permission: { .ready },
                                    background: { true }, submit: { requested = $0 }, unschedule: {}) { .completed }
        XCTAssertTrue(driver.setInterval(.sixHours, seen: .halfHour))
        XCTAssertEqual(requested, now.addingTimeInterval(6 * 3600))
        XCTAssertFalse(driver.setInterval(.twoHours, seen: .halfHour))
        XCTAssertEqual(BookWake.Interval.read(storage), .sixHours)
        let id = try XCTUnwrap(driver.deliver { _ in })
        let bytes = storage.data(forKey: BookWake.logKey)
        XCTAssertEqual(BookWake.Receipt.restore(bytes, now: now)?.result, .interrupted)
        driver.expire(id)
        XCTAssertEqual(driver.status.last?.failures, 1)
    }

    @MainActor func testExpiryBeforeLaunchCannotFinishTheNextWake() throws {
        let suite = "shell.wake.tests." + UUID().uuidString
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        var replies: [Bool] = []
        var calls = 0
        var clock = Date()
        let driver = BookWakeDriver(defaults: storage, now: { clock }, permission: { .ready },
                                    background: { true }, submit: { _ in }, unschedule: {}) {
            calls += 1
            return .completed
        }
        let first = try XCTUnwrap(driver.deliver { replies.append($0) })
        driver.expire(first)
        clock = clock.addingTimeInterval(1800)
        let second = try XCTUnwrap(driver.deliver { replies.append($0) })
        driver.expire(first)
        XCTAssertEqual(replies, [false])
        XCTAssertTrue(driver.status.running)
        driver.expire(second)
        XCTAssertEqual(calls, 0)
        XCTAssertEqual(replies, [false, false])
        XCTAssertEqual(driver.status.last?.result, .expired)
    }

    @MainActor func testShieldIsOpaqueAndScopedToItsWindow() throws {
        let windowA = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let windowB = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 600))
        let a = ScenePrivacy.Shield()
        let b = ScenePrivacy.Shield()
        let existing = UIView(frame: windowA.bounds)
        windowA.addSubview(existing)
        let count = windowA.subviews.count
        a.show(on: windowA)
        let cover = try XCTUnwrap(windowA.subviews.last)
        XCTAssertEqual(cover.accessibilityIdentifier, "shell.scene.privacy")
        XCTAssertTrue(cover.isOpaque)
        XCTAssertEqual(cover.frame, windowA.bounds)
        a.show(on: windowA)
        XCTAssertEqual(windowA.subviews.count, count + 1)
        b.show(on: windowB)
        a.hide()
        a.hide()
        XCTAssertTrue(windowA.subviews.last === existing)
        XCTAssertEqual(windowB.subviews.last?.accessibilityIdentifier, "shell.scene.privacy")
        b.hide()
        XCTAssertFalse(windowB.subviews.contains { $0.accessibilityIdentifier == "shell.scene.privacy" })
    }

    @MainActor func testPauseSurvivesRelaunchAndRejectsStaleResume() throws {
        let suite = "shell.tests." + UUID().uuidString
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let first = AutomaticCheckStore(defaults: storage)
        XCTAssertTrue(first.apply(.pause(.books), seen: first.value))
        let old = first.value
        let second = AutomaticCheckStore(defaults: storage)
        XCTAssertEqual(second.value, old)
        XCTAssertTrue(second.apply(.pause(.film), seen: second.value))
        XCTAssertFalse(first.apply(.resume(.books), seen: old))
        XCTAssertEqual(first.value.paused, [.books, .film])
        storage.set("unsupported", forKey: AutomaticChecks.key)
        let invalid = AutomaticCheckStore(defaults: storage)
        XCTAssertTrue(invalid.value.needsRepair)
        XCTAssertTrue(invalid.apply(.repair, seen: invalid.value))
        XCTAssertTrue(invalid.value.pauseAll)
        XCTAssertEqual(invalid.value.paused, [.games, .books, .film])
    }
}
