import UIKit
import XCTest
@testable import PlayLog

final class HostLifecycleTests: XCTestCase {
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
