import Foundation
import XCTest
import BookLogCore

/// Only staged into the temporary package built by book_dav_linux.sh.
final class HostBookWakeHTTPSTests: XCTestCase {
    @MainActor private final class Device {
        var checks = AutomaticChecks()
        var connection: DAVConnectionSettings?
        var selection = ShellPreferences()
        var replies = [Bool]()
        var queued = false
        var outcome: BookBackgroundWorker.Outcome?

        func gate(_ location: BookArchiveLocation) -> BookWake.Gate {
            BookWake.permission(registered: true, systemAllows: true,
                                preferences: try? JSONEncoder().encode(selection),
                                checks: checks, protectedData: true) {
                BookBackgroundWorker.authorization(location: location, load: load)
            }
        }

        var load: BookBackgroundWorker.Load {
            { [self] archive in archive == "original" ? connection : nil }
        }
    }

    @MainActor func testBackgroundToForegroundConditionalRead() async throws {
        let root = try XCTUnwrap(ProcessInfo.processInfo.environment["BOOKLOG_DAV_TEST_ROOT"])
        guard let url = URL(string: root), url.host == "127.0.0.1", url.scheme == "https"
        else { return XCTFail("Expected isolated loopback") }
        let id = UUID().uuidString
        let local = try XCTUnwrap(UserDefaults(suiteName: id))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer {
            local.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: dir)
        }
        let file = dir.appendingPathComponent("source.sqlite")
        let store = try ReedenStore(path: file.path)
        let location = BookArchiveLocation(original: file)
        let connection = try DAVConnectionSettings(root: root, path: "fixture.red",
            user: "synthetic", password: "synthetic", autoRefresh: false)
        let device = Device()
        device.connection = connection
        let driver = BookWakeDriver(defaults: local, permission: { device.gate(location) },
            background: { true }, submit: { _ in device.queued = true },
            unschedule: { device.queued = false }, operation: {
                let result = await BookBackgroundWorker.perform(location: location, digest: nil, load: device.load)
                device.outcome = result
                switch result {
                case .updated, .unchanged: return .completed
                case .skipped: return .skipped
                default: return .failed
                }
            })
        driver.reconcile()
        XCTAssertEqual(driver.status.gate, .unauthorized)
        XCTAssertFalse(device.queued)
        device.connection = try connection.settingBackgroundRefresh(true, location: location)
        device.checks = AutomaticChecks(stored: device.checks.updating(.pause(nil), seen: device.checks))
        XCTAssertNil(driver.deliver { device.replies.append($0) })
        XCTAssertEqual(driver.status.gate, .paused)
        device.checks = AutomaticChecks(stored: device.checks.updating(.resume(nil), seen: device.checks))
        driver.reconcile()
        XCTAssertTrue(device.queued)
        XCTAssertNotNil(driver.deliver { device.replies.append($0) })
        for _ in 0..<2_000 where driver.status.running { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(device.replies, [true, true])
        XCTAssertEqual(device.outcome, .updated)
        XCTAssertTrue(device.queued)
        let account = "reeden.local-import"
        let summary = try await store.summary(account: account)
        XCTAssertEqual(summary.books, 1)
        XCTAssertEqual(summary.seconds, 3600)
        let manual = BackupSynchronizer(store: store)
        let result = try await manual.synchronize(dav: WebDAVReadOnly(root: url), segments: ["fixture.red"],
            account: account, credentials: DAVCredentials(username: "synthetic", password: "synthetic"),
            receiptScope: connection.receiptScope)
        guard case .notModified = result else { return XCTFail("Lost the background receipt") }
        device.selection.setEnabled(false, for: .books)
        driver.reconcile()
        XCTAssertFalse(device.queued)
        XCTAssertNil(driver.deliver { device.replies.append($0) })
        device.connection = nil
        device.selection.setEnabled(true, for: .books)
        driver.reconcile(invalidate: true)
        XCTAssertNil(driver.deliver { device.replies.append($0) })
        XCTAssertFalse(device.queued)
        XCTAssertNil(local.data(forKey: BookWake.logKey))
    }
}
