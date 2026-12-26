import XCTest
import BookLogSQLite
@testable import BookLogCore

final class ArchiveProtectionTests: XCTestCase {
    private func temporaryFolder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return root
    }

    func testCapacityFailureBlocksExportAndUnlockedRestoreWithoutRemovingArchives() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let location = BookArchiveLocation(original: root.appendingPathComponent("original.sqlite"))
        let store = try ReedenStore(path: location.original.path)
        _ = try await store.createWork(account: "A", title: "Synthetic")
        let file = try await store.exportPortableBackup(directory: root)
        let data = try Data(contentsOf: file)
        let recovery = ArchiveRecoveryCoordinator(location: location, account: "A", capacity: { _ in 0 })
        let before = try location.choices()
        do { _ = try await store.temporaryBackup(directory: root, capacity: { _ in 0 }); XCTFail() }
        catch BookCloudStorageIssue.insufficient {}
        do { _ = try await recovery.prepareUnlocked(data, using: store); XCTFail() }
        catch BookCloudStorageIssue.insufficient {}
        do { _ = try await recovery.prepare(from: file, using: store); XCTFail() }
        catch BookCloudStorageIssue.insufficient {}
        XCTAssertEqual(try location.choices(), before)
        XCTAssertEqual(try Data(contentsOf: file), data)
        let works = try await store.works(account: "A")
        XCTAssertEqual(works.map(\.title), ["Synthetic"])
        XCTAssertThrowsError(try BookCloudStorage.preflight(bytes: .max, copies: 5, directory: root,
                                                            available: { _ in .max }))
        let exact = UInt64(data.count * 5 + 8 * 1024 * 1024)
        try BookCloudStorage.preflight(bytes: UInt64(data.count), copies: 5, directory: root, available: { _ in exact })
        XCTAssertThrowsError(try BookCloudStorage.preflight(bytes: UInt64(data.count), copies: 5,
                                                            directory: root, available: { _ in exact - 1 }))
    }

    func testActivationRechecksSpaceAndInventoryNeverFollowsLinksOrDropsOriginal() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let location = BookArchiveLocation(original: root.appendingPathComponent("original.sqlite"))
        let store = try ReedenStore(path: location.original.path)
        let recovery = ArchiveRecoveryCoordinator(location: location, account: "A")
        _ = try await recovery.createEmptyArchive()
        try await recovery.switchTo("original")
        let blocked = ArchiveRecoveryCoordinator(location: location, account: "A", capacity: { url in
            url == location.recoveredDirectory ? 0 : UInt64.max
        })
        let link = location.recoveredDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
        let before = try await blocked.inventory()
        XCTAssertEqual(before.choices.count, 2)
        XCTAssertEqual(before.mainFileBytes.count, 2)
        XCTAssertEqual(before.choices.filter(\.isActive).first?.id, "original")
        XCTAssertEqual(before.mainFileBytes["original"], Int64(try Data(contentsOf: location.original).count))
        let file = try await store.exportPortableBackup(directory: root)
        let preview = try await blocked.prepare(from: file, using: store)
        do { _ = try await blocked.activate(previewID: preview.id, using: store); XCTFail() }
        catch BookCloudStorageIssue.insufficient {}
        await blocked.cancel()
        XCTAssertEqual(try location.choices(), before.choices)
        XCTAssertEqual(try location.activeID(), "original")
    }

    func testStalePreviewCannotReplaceAnotherWindowSelection() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let location = BookArchiveLocation(original: root.appendingPathComponent("original.sqlite"))
        let store = try ReedenStore(path: location.original.path)
        _ = try await store.createWork(account: "A", title: "Synthetic")
        let file = try await store.exportPortableBackup(directory: root)
        let left = ArchiveRecoveryCoordinator(location: location, account: "A")
        let right = ArchiveRecoveryCoordinator(location: location, account: "A")
        let preview = try await left.prepare(from: file, using: store)
        let selected = try await right.createEmptyArchive()
        do { _ = try await left.activate(previewID: preview.id, using: store); XCTFail() }
        catch ArchiveRecoveryError.invalidSelection {}
        XCTAssertEqual(try location.activeID(), selected)
        XCTAssertEqual(try location.choices().count, 2)
        let works = try await store.works(account: "A")
        XCTAssertEqual(works.map(\.title), ["Synthetic"])
    }

    func testRejectsSymlinkedRecoveryDirectoryAndDanglingPointer() async throws {
        let root = try temporaryFolder(), alternate = try temporaryFolder()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: alternate)
        }
        let location = BookArchiveLocation(original: root.appendingPathComponent("original.sqlite"))
        let store = try ReedenStore(path: location.original.path)
        let recovery = ArchiveRecoveryCoordinator(location: location, account: "A")
        try FileManager.default.createSymbolicLink(at: location.recoveredDirectory, withDestinationURL: alternate)
        do { _ = try await recovery.createEmptyArchive(); XCTFail() }
        catch ArchiveRecoveryError.invalidSelection {}
        do { _ = try await store.exportPortableBackup(directory: location.recoveredDirectory); XCTFail() }
        catch ReedenError.invalidArchive {}
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: alternate.path).isEmpty)
        XCTAssertEqual(try location.activeID(), "original")
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("booklog-active-archive.txt"),
                                                  withDestinationURL: alternate.appendingPathComponent("missing"))
        XCTAssertThrowsError(try location.activeID())
        XCTAssertThrowsError(try location.activeURL())
    }

    func testRejectsOutOfSequenceRoundsAndAlteredConflictPayloadsWithoutTouchingLiveArchive() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ReedenStore(path: ":memory:")
        let work = try await store.createWork(account: "A", title: "Synthetic")
        let book = try await store.createEdition(account: "A", workID: work.id, label: "Print")
        let first = try await store.startRound(account: "A", editionID: book.id, day: "2026-01-01")
        try await store.closeRound(account: "A", runID: first.id, day: "2026-01-20", state: .finished)
        let second = try await store.startRound(account: "A", editionID: book.id, day: "2026-01-21")
        for sql in [
            "UPDATE runs_v5 SET started='2026-01-15' WHERE number=2",
            "UPDATE runs_v5 SET started='2026-02-30' WHERE number=2",
            "UPDATE runs_v5 SET number=3 WHERE number=2",
            "INSERT INTO conflicts VALUES('A','book','a','2026-01-01 00:00:00','{}')"
        ] {
            let snapshot = try await store.exportSnapshot(directory: root)
            var connection: OpaquePointer?
            XCTAssertEqual(sqlite3_open(snapshot.path, &connection), SQLITE_OK)
            XCTAssertEqual(sqlite3_exec(connection, sql, nil, nil, nil), SQLITE_OK)
            sqlite3_close(connection)
            XCTAssertThrowsError(try ReedenStore.stageSnapshot(from: snapshot, directory: root))
        }
        let saved = try await store.rounds(account: "A", editionID: book.id)
        XCTAssertEqual(saved.first, second)
    }

    func testBackupAndStagedFileUsePrivatePermissions() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ReedenStore(path: ":memory:")
        let package = try await store.exportPortableBackup(directory: root)
        let raw = try PortableBackup.unpack(package, directory: root)
        let staged = try ReedenStore.stageSnapshot(from: raw, directory: root)
        for file in [package, raw, staged] {
            let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
            XCTAssertEqual(mode?.intValue, 0o600)
            let folder = file.deletingLastPathComponent()
            let access = try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? NSNumber
            XCTAssertEqual(access?.intValue, 0o700)
        }
    }

    func testTemporaryShareDeletesOnlyItsOwnCopyAndRefusesAnyHeldAccount() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ReedenStore(path: ":memory:")
        _ = try await store.createWork(account: "other", title: "Synthetic")
        var share: TemporaryBookBackup? = try await store.temporaryBackup(directory: root)
        let url = try XCTUnwrap(share?.file)
        let externalCopy = root.appendingPathComponent("saved.booklogbackup")
        try FileManager.default.copyItem(at: url, to: externalCopy)
        XCTAssertGreaterThan(share?.bytes ?? 0, 0)
        share = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: externalCopy.path))
        try await store.holdSource(account: "other")
        do { _ = try await store.temporaryBackup(directory: root); XCTFail() }
        catch ReedenError.sourceHeld {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["saved.booklogbackup"])
    }

    func testConcurrentRestoreFromSameArchiveHasOneWinnerAndNoOrphanCopy() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let location = BookArchiveLocation(original: root.appendingPathComponent("original.sqlite"))
        let original = try ReedenStore(path: location.original.path)
        let otherConnection = try ReedenStore(path: location.original.path)
        _ = try await original.createWork(account: "A", title: "Original")
        let first = ArchiveRecoveryCoordinator(location: location, account: "A")
        let second = ArchiveRecoveryCoordinator(location: location, account: "A")
        let source = try ReedenStore(path: ":memory:")
        _ = try await source.createWork(account: "A", title: "One")
        let packageA = try await source.exportPortableBackup(directory: root)
        _ = try await source.createWork(account: "A", title: "Two")
        let packageB = try await source.exportPortableBackup(directory: root)
        let previewA = try await first.prepare(from: packageA, using: original)
        let previewB = try await second.prepare(from: packageB, using: otherConnection)

        @Sendable func activate(_ recovery: ArchiveRecoveryCoordinator, _ preview: RecoveryPreview,
                                _ live: ReedenStore) async throws -> String? {
            do { return try await recovery.activate(previewID: preview.id, using: live) }
            catch ArchiveRecoveryError.invalidSelection { return nil }
        }
        async let left = activate(first, previewA, original)
        async let right = activate(second, previewB, otherConnection)
        let (a,b) = try await (left,right)
        XCTAssertNotEqual(a == nil, b == nil)
        let winner = try XCTUnwrap(a ?? b)
        XCTAssertEqual(try location.activeID(), winner)
        XCTAssertEqual(try location.choices().count, 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: location.recoveredDirectory.path), [winner])
        let chosen = try ReedenStore(path: location.activeURL().path)
        let selected = try await chosen.works(account: "A")
        XCTAssertEqual(selected.map(\.title), a == nil ? ["One","Two"] : ["One"])
        let unchanged = try await original.works(account: "A")
        XCTAssertEqual(unchanged.map(\.title), ["Original"])
    }
}
