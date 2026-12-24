import XCTest
import BookLogSQLite
@testable import BookLogCore

final class ArchiveProtectionTests: XCTestCase {
    private func temporaryFolder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return root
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
}
