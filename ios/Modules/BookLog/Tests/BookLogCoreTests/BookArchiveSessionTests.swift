import XCTest
@testable import BookLogCore

final class BookArchiveSessionTests: XCTestCase {
    @MainActor func testOtherWindowCannotPublishOrRevokeAfterSwitchAndSwitchBack() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let location = BookArchiveLocation(original: root.appendingPathComponent("BookLog.sqlite"))
        _ = try ReedenStore(path: location.original.path)
        let recovery = ArchiveRecoveryCoordinator(location: location, account: "A")
        let digest = ReadingDigestChannel(directory: root.appendingPathComponent("Automation"))
        let first = BookArchiveSession.shared(for: location)
        let second = BookArchiveSession.shared(for: location)
        XCTAssertTrue(first === second)
        let old = first.generation
        try digest.enable()
        let outstanding = try second.beginDigestChange(window: old, archive: "original")
        try await first.change(window: old, archive: "original", disable: { try digest.disable() }) {
            XCTAssertFalse(digest.isEnabled())
            XCTAssertThrowsError(try second.beginDigestChange(window: old, archive: "original"))
            _ = try await recovery.createEmptyArchive()
        }
        let current = try location.activeID()
        XCTAssertNotEqual(first.generation, old)
        try first.check(window: first.generation, archive: current)
        try digest.enable()
        let value = try ReadingDigest(now: Date(), zone: .current, sourceSeconds: nil,
                                      sourceWords: nil, sourceBooks: nil, manualSeconds: 900)
        try digest.publish(value)
        XCTAssertThrowsError(try second.checkPublication(window: old, archive: "original", revision: outstanding))
        XCTAssertThrowsError(try second.beginDigestChange(window: old, archive: "original"))
        XCTAssertThrowsError(try second.check(window: old, archive: current))
        XCTAssertEqual(digest.status(now: value.generatedAt), .available(value))
        try await first.change(window: first.generation, archive: current, disable: { try digest.disable() }) {
            try await recovery.switchTo("original")
        }
        XCTAssertEqual(try location.activeID(), "original")
        XCTAssertThrowsError(try second.beginDigestChange(window: old, archive: "original"))
        XCTAssertFalse(digest.isEnabled())
    }

    @MainActor func testConsentCycleRevokesOldPublicationEvenForSameArchive() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let location = BookArchiveLocation(original: root.appendingPathComponent("BookLog.sqlite"))
        let session = BookArchiveSession.shared(for: location)
        let other = BookArchiveSession.shared(for: location)
        let generation = session.generation
        let earlier = try session.beginDigestChange(window: generation, archive: "original")
        _ = try other.beginDigestChange(window: generation, archive: "original")
        let latest = try other.beginDigestChange(window: generation, archive: "original")
        XCTAssertThrowsError(try session.checkPublication(window: generation, archive: "original", revision: earlier))
        try other.checkPublication(window: generation, archive: "original", revision: latest)
        XCTAssertThrowsError(try other.check(window: generation, archive: "missing"))
        let separate = BookArchiveSession.shared(for: .init(original: root.appendingPathComponent("test/B.sqlite")))
        XCTAssertFalse(separate === session)
    }

    @MainActor func testSelectionFailureReleasesWindowAndFailedRevocationAbortsSwitch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let session = BookArchiveSession.shared(for: .init(original: root.appendingPathComponent("A.sqlite")))
        let old = session.generation
        do {
            try await session.change(window: old, archive: "original", disable: { throw ReadingDigestError.invalid }) {
                XCTFail("Selection should not proceed")
            }
            XCTFail()
        } catch ReadingDigestError.invalid {}
        do {
            try await session.change(window: old, archive: "original", disable: {}) {
                throw ArchiveRecoveryError.missingArchive
            }
            XCTFail()
        } catch ArchiveRecoveryError.missingArchive {}
        try session.check(window: old, archive: "original")
        XCTAssertFalse(session.changingArchive)
    }

    @MainActor func testSharedForegroundThrottleAndServerCooldown() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let location = BookArchiveLocation(original: root.appendingPathComponent("BookLog.sqlite"))
        let first = BookArchiveSession.shared(for: location)
        let second = BookArchiveSession.shared(for: location)
        let now = Date()
        let generation = first.generation
        let response = try await first.synchronize(window: generation, archive: "original", owner: UUID(),
                                                   automatic: false, saved: true, now: now) { .notModified }
        XCTAssertNotNil(response)
        let repeated = try await second.synchronize(window: generation, archive: "original", owner: UUID(),
                                                    automatic: true, saved: true, now: now.addingTimeInterval(899)) {
            XCTFail("Unexpected second download")
            return .notModified
        }
        XCTAssertNil(repeated)
        do {
            _ = try await first.synchronize(window: generation, archive: "original", owner: UUID(),
                                            automatic: false, saved: true) { throw BackupSyncError.httpStatus(429) }
            XCTFail()
        } catch BackupSyncError.httpStatus(429) {}
        do {
            _ = try await second.synchronize(window: generation, archive: "original", owner: UUID(),
                                             automatic: false, saved: true) {
                XCTFail("Cooldown bypass")
                return .notModified
            }
            XCTFail()
        } catch BackupSyncError.httpStatus(429) {}
    }

    @MainActor func testRevocationInAnotherWindowCancelsReadButHidingUnrelatedWindowDoesNot() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let location = BookArchiveLocation(original: root.appendingPathComponent("BookLog.sqlite"))
        let session = BookArchiveSession.shared(for: location)
        let generation = session.generation
        let other = BookArchiveSession.shared(for: location)
        let started = expectation(description: "synthetic transfer started")
        let task = Task {
            try await session.synchronize(window: generation, archive: "original", owner: UUID(),
                                          automatic: true, saved: true) {
                started.fulfill()
                try await Task.sleep(for: .seconds(10))
                return .notModified
            }
        }
        await fulfillment(of: [started], timeout: 3)
        other.stopDownload(owner: UUID())
        do {
            _ = try await other.synchronize(window: generation, archive: "original", owner: UUID(),
                                            automatic: false, saved: true) {
                XCTFail("Two transfers started")
                return .notModified
            }
            XCTFail()
        } catch BackupSyncError.busy {}
        try other.connectionChanged(window: generation, archive: "original")
        do { _ = try await task.value; XCTFail() }
        catch is CancellationError {}
        let rebound = try await other.synchronize(window: generation, archive: "original", owner: UUID(),
                                                   automatic: true, saved: true) { .notModified }
        XCTAssertNotNil(rebound)
    }

    @MainActor func testHoldAndAcknowledgementExpireEveryOpenWindowWithoutSwitchingArchives() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let location = BookArchiveLocation(original: root.appendingPathComponent("BookLog.sqlite"))
        let session = BookArchiveSession.shared(for: location)
        let other = BookArchiveSession.shared(for: location)
        let store = try ReedenStore(path: ":memory:")
        let old = other.generation
        let pending = try other.beginDigestChange(window: old, archive: "original")
        try await store.holdSource(account: "A")
        try session.visibilityChanged(window: old, archive: "original")
        XCTAssertThrowsError(try other.checkPublication(window: old, archive: "original", revision: pending))
        XCTAssertThrowsError(try other.check(window: old, archive: "original"))
        let activeHold = session.generation
        let current = try await store.sourcePrivacyHold(account: "A")
        let hold = try XCTUnwrap(current)
        try await store.acknowledgeSourceHold(account: "A", expected: hold)
        try session.visibilityChanged(window: activeHold, archive: "original")
        XCTAssertThrowsError(try other.check(window: activeHold, archive: "original"))
        try session.check(window: session.generation, archive: "original")
    }

    @MainActor func testHostPauseCancelsOnlyAutomaticOwnerAndLeavesManualChecksAlone() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let session = BookArchiveSession.shared(for: .init(original: root.appendingPathComponent("A.sqlite")))
        let owner = UUID(), generation = session.generation
        for automatic in [true, false] {
            let started = expectation(description: "started \(automatic)")
            let job = Task {
                try await session.synchronize(window: generation, archive: "original", owner: owner,
                                              automatic: automatic, saved: true) {
                    started.fulfill()
                    try? await Task.sleep(for: .milliseconds(180))
                    return .notModified
                }
            }
            await fulfillment(of: [started], timeout: 3)
            session.stopAutomaticRefresh(owner: owner)
            do {
                let result = try await job.value
                XCTAssertFalse(automatic)
                XCTAssertNotNil(result)
            } catch is CancellationError { XCTAssertTrue(automatic) }
        }
    }
}
