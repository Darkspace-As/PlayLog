import Foundation
import XCTest
@testable import BookLogUI
@testable import BookLogCore

private let password = "synthetic-backup-pass"

// These fixtures exercise dispatch and validation. They implement no encryption.
private func fake(_ payload: Data) -> BookLogExchangeProtection {
    let locked = BookBackupEnvelope.header + Data(repeating: 0xa6, count: payload.count + 44)
    return .init(seal: { input, key in
        guard key == password, input == payload else { throw ReedenError.invalidArchive }
        return locked
    }, open: { bytes, key in
        guard key == password, bytes == locked else { throw ReedenError.invalidArchive }
        return payload
    }, recognizes: { $0.starts(with: BookBackupEnvelope.header) }, validPassword: { _ in true })
}

final class ProtectedBackupTests: XCTestCase {
    private func fixtures() throws -> (URL, BookArchiveLocation, ReedenStore) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let location = BookArchiveLocation(original: root.appendingPathComponent("BookLog.sqlite"))
        return (root, location, try ReedenStore(path: location.original.path))
    }

    func testProtectedRoundTripUsesOriginalRecoveryChecksAndNoRestoredReceipts() async throws {
        let (folder, location, store) = try fixtures()
        defer { try? FileManager.default.removeItem(at: folder) }
        let account = "reeden.local-import"
        _ = try await store.createWork(account: account, title: "测试")
        let draft = try await store.prepareExchangeExport(account: account)
        try await store.confirmExchangeExport(draft, account: account)
        let raw = try await store.temporaryBackup(directory: folder)
        XCTAssertNil(try BookBackupEnvelope.selectedEnvelope(raw.file))
        let bytes = try Data(contentsOf: raw.file)
        let host = fake(bytes)
        let item = try await host.protectBackup(raw, password: password, confirmation: password)
        try await store.validateTemporaryBackup(item)
        XCTAssertTrue(item.isProtected)
        XCTAssertEqual(item.file.pathExtension, "bookloglock")
        let data = try XCTUnwrap(BookBackupEnvelope.selectedEnvelope(item.file))
        XCTAssertEqual(data.count, bytes.count + 60)
        let recovery = ArchiveRecoveryCoordinator(location: location, account: account)
        do {
            _ = try await host.unlockBackup(data, password: password + "x")
            XCTFail("Incorrect password unlocked an archive")
        } catch {}
        XCTAssertEqual(try location.choices().count, 1)
        let plaintext = try await host.unlockBackup(data, password: password)
        let preview = try await recovery.prepareUnlocked(plaintext, using: store)
        XCTAssertEqual(preview.personalWorks, 1)
        XCTAssertEqual(try location.activeID(), "original")
        let id = try await recovery.activate(previewID: preview.id, using: store)
        let restored = try ReedenStore(path: location.databaseURL(id: id).path)
        let status = try await restored.exchangeStatus(account: account)
        XCTAssertNil(status)
        XCTAssertEqual(try location.choices().count, 2)
    }

    func testStaleShareAndHoldAcrossAccountsBlockProtectedExport() async throws {
        let (folder, _, store) = try fixtures()
        defer { try? FileManager.default.removeItem(at: folder) }
        let raw = try await store.temporaryBackup(directory: folder)
        let protected = try await fake(Data(contentsOf: raw.file)).protectBackup(raw, password: password, confirmation: password)
        let sibling = try ReedenStore(path: folder.appendingPathComponent("BookLog.sqlite").path)
        _ = try await sibling.createWork(account: "other", title: "变动")
        do {
            try await store.validateTemporaryBackup(protected)
            XCTFail("Accepted outdated content")
        } catch { XCTAssertEqual(error as? ReedenError, .stalePlan) }
        try await sibling.holdSource(account: "other")
        do {
            try await store.validateTemporaryBackup(raw)
            XCTFail("Exported a held archive")
        } catch { XCTAssertEqual(error as? ReedenError, .sourceHeld) }
    }

    func testMismatchedPurposeTruncationAndCorruptPayloadRejected() async throws {
        let (folder, location, store) = try fixtures()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bytes = BookBackupEnvelope.portableHeader + Data([0, 1, 2])
        let host = fake(bytes)
        let locked = try host.seal(bytes, password)
        let renamed = folder.appendingPathComponent("renamed.data")
        try locked.write(to: renamed)
        XCTAssertEqual(try BookBackupEnvelope.selectedEnvelope(renamed), locked)
        let invalid = folder.appendingPathComponent("wrong.bookloglock")
        try bytes.write(to: invalid)
        XCTAssertThrowsError(try BookBackupEnvelope.selectedEnvelope(invalid))
        for malicious in [Data(locked.dropLast()), Data(), BookExchangeFile.header + locked] {
            do {
                _ = try await host.unlockBackup(malicious, password: password)
                XCTFail("Accepted invalid or wrong-purpose envelope")
            } catch {}
        }
        let recovery = ArchiveRecoveryCoordinator(location: location, account: "x")
        do {
            _ = try await recovery.prepareUnlocked(host.unlockBackup(locked, password: password), using: store)
            XCTFail("Bypassed the original BOOKLOG1 validation")
        } catch {}
        XCTAssertEqual(try location.choices().count, 1)
    }

    func testOversizedLockedFileRejectedBeforeReadingAndUnknownOutputNeverShared() async throws {
        let (folder, _, store) = try fixtures()
        defer { try? FileManager.default.removeItem(at: folder) }
        let large = folder.appendingPathComponent("file.bookloglock")
        try BookBackupEnvelope.header.write(to: large)
        let handle = try FileHandle(forWritingTo: large)
        try handle.truncate(atOffset: UInt64(BookBackupEnvelope.limit + BookBackupEnvelope.overhead + 1))
        try handle.close()
        XCTAssertThrowsError(try BookBackupEnvelope.selectedEnvelope(large)) {
            XCTAssertEqual($0 as? ReedenError, .sizeLimit)
        }
        let raw = try await store.temporaryBackup(directory: folder)
        let bad = BookLogExchangeProtection(seal: { data, _ in data }, open: { _, _ in Data() },
                                             recognizes: { _ in true }, validPassword: { _ in true })
        do {
            _ = try await bad.protectBackup(raw, password: password, confirmation: password)
            XCTFail("Leaked unprotected bytes")
        } catch {}
    }
}
