import XCTest
import FilmLogCore
@testable import FilmLogUI

final class FilmBackupProtectionTests: XCTestCase {
    private var password: String { "Synthetic-archive-" + String(repeating: "x", count: 8) }

    private func fixture() throws -> (Data, Data) {
        let raw = FilmBackupFile.sqlite + Data(repeating: 0, count: 4080)
        let package = FilmBackupFile.magic + Data(repeating: 0, count: 32) + raw
        let locked = FilmBackupFile.protectedMagic + Data(repeating: 1, count: package.count + 44)
        return (package, locked)
    }

    private func rejected(_ work: () async throws -> Void,
                          file: StaticString = #filePath, line: UInt = #line) async {
        do { try await work(); XCTFail("Expected refusal", file: file, line: line) } catch {}
    }

    // Only exercise the host boundary here. Encryption belongs to the host
    // suite. These are length and type sentinels, not restorable backups.
    func testDedicatedOuterPurposePreservesWholePortableEnvelope() async throws {
        let (package, locked) = try fixture()
        let decomposed = String(repeating: "e\u{301}", count: 14)
        let canonical = decomposed.precomposedStringWithCanonicalMapping
        let callbacks = FilmLogBackupProtection(seal: { data, key in
            guard data == package, Data(key.utf8) == Data(canonical.utf8) else { throw FilmError.invalid }
            return locked
        }, open: { data, key in
            guard data == locked, Data(key.utf8) == Data(canonical.utf8) else { throw FilmError.invalid }
            return package
        }, recognizes: { $0.starts(with: FilmBackupFile.protectedMagic) }, validPassword: { _ in true })
        let exported = try await callbacks.protectBackup(package, password: decomposed, confirmation: canonical)
        XCTAssertEqual(exported.count, package.count + 60)
        let clear = try await callbacks.unlockBackup(exported, password: decomposed)
        XCTAssertEqual(clear, package)
        await rejected { _ = try await callbacks.unlockBackup(exported, password: password) }
        var damaged = exported
        damaged[damaged.count - 1] ^= 1
        let corrupt = damaged
        await rejected { _ = try await callbacks.unlockBackup(corrupt, password: canonical) }
    }

    func testMissingPasswordWrongPurposeAndLegacyBytesNeverReachProvider() async throws {
        let (package, locked) = try fixture()
        let refusal = FilmLogBackupProtection(seal: { _, _ in
            XCTFail("Unexpected seal")
            throw FilmError.invalid
        }, open: { _, _ in
            XCTFail("Unexpected unlock")
            throw FilmError.invalid
        }, recognizes: { _ in true }, validPassword: { $0 != "rejected-host-policy" })
        for invalid in ["", "short", String(repeating: " ", count: 15), password + "\0",
                        String(repeating: "z", count: 1025), "rejected-host-policy"] {
            await rejected { _ = try await refusal.protectBackup(package, password: invalid, confirmation: invalid) }
            await rejected { _ = try await refusal.unlockBackup(locked, password: invalid) }
        }
        await rejected { _ = try await refusal.protectBackup(package, password: password, confirmation: password + "x") }
        for invalid in [Data(), Data(locked.prefix(60)), package, Data(package.dropFirst(42)),
                        Data("FilmLogLocked/1\n".utf8) + locked.dropFirst(16),
                        Data("BookBakLocked/1\n".utf8) + locked.dropFirst(16)] {
            await rejected { _ = try await refusal.unlockBackup(invalid, password: password) }
        }
        await rejected {
            _ = try await refusal.protectBackup(Data(package.dropFirst(42)), password: password, confirmation: password)
        }
        let unknown = FilmLogBackupProtection(seal: refusal.seal, open: refusal.open,
                                             recognizes: { _ in false }, validPassword: { _ in true })
        await rejected { _ = try await unknown.unlockBackup(locked, password: password) }
    }

    func testMalformedHostResponsesCannotBecomePlaintextOrBypassPreview() async throws {
        let (package, locked) = try fixture()
        let wrong = FilmLogBackupProtection(seal: { _, _ in Data(locked.dropLast()) },
                                            open: { _, _ in Data(package.dropFirst(42)) },
                                            recognizes: { _ in true }, validPassword: { _ in true })
        await rejected { _ = try await wrong.protectBackup(package, password: password, confirmation: password) }
        await rejected { _ = try await wrong.unlockBackup(locked, password: password) }
        let mislabeled = FilmLogBackupProtection(seal: { _, _ in package + Data(count: 60) },
                                                 open: { _, _ in Data(count: package.count) },
                                                 recognizes: { _ in true }, validPassword: { _ in true })
        await rejected { _ = try await mislabeled.protectBackup(package, password: password, confirmation: password) }
        await rejected { _ = try await mislabeled.unlockBackup(locked, password: password) }
    }

    func testLateUnlockResultIsDiscardedWhenTaskIsCancelled() async throws {
        let (package, locked) = try fixture()
        let callback = FilmLogBackupProtection(seal: { _, _ in throw FilmError.invalid }, open: { _, _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return package
        }, recognizes: { _ in true }, validPassword: { _ in true })
        do {
            _ = try await callback.unlockBackup(locked, password: password)
            XCTFail("cancelled")
        } catch is CancellationError {}
    }

    func testSizeLimitsRawPortableLockedAndBoundedFileRead() throws {
        XCTAssertEqual(FilmBackupFile.magic.count, 10)
        XCTAssertEqual(FilmBackupFile.protectedMagic.count, 16)
        XCTAssertEqual(FilmBackupFile.maximumBytes, 64_000_102)
        for (header, limit) in [(FilmBackupFile.sqlite, 64_000_000),
                                (FilmBackupFile.magic + Data(count: 32) + FilmBackupFile.sqlite, 64_000_042),
                                (FilmBackupFile.protectedMagic, 64_000_102)] {
            var data = Data(count: limit + 1)
            data.replaceSubrange(0..<header.count, with: header)
            XCTAssertThrowsError(try FilmBackupFile.format(data))
            data.removeLast()
            XCTAssertNoThrow(try FilmBackupFile.format(data))
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let link = file.appendingPathExtension("link")
        defer {
            try? FileManager.default.removeItem(at: link)
            try? FileManager.default.removeItem(at: file)
        }
        let data = Data(repeating: 33, count: 300_000)
        try data.write(to: file, options: .withoutOverwriting)
        XCTAssertEqual(try FilmBackupFile.read(file, ceiling: data.count), data)
        XCTAssertThrowsError(try FilmBackupFile.read(file, ceiling: data.count - 1))
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        XCTAssertThrowsError(try FilmBackupFile.read(link))
        XCTAssertThrowsError(try FilmBackupFile.read(file.deletingLastPathComponent()))
    }

    func testExportPreflightsSnapshotLimitAndNeverOverwritesExistingPath() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let backup = file.appendingPathExtension("backup")
        defer {
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: backup)
        }
        let store = try FilmStore(url: file)
        let profile = UUID()
        try await store.save(item: .manual(title: "Synthetic", kind: .movie), status: .planned, profile: profile)
        await rejected { try await store.exportBackup(to: backup, limit: 128) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: backup.path))
        try await store.exportBackup(to: backup)
        let before = try FilmBackupFile.read(backup)
        let plan = try FilmRestorePlan(bytes: before, profile: profile)
        XCTAssertEqual(plan.inspection.libraryRows, 1)
        try await store.save(item: .manual(title: "Other", kind: .movie), status: .completed, profile: profile)
        await rejected { try await store.exportBackup(to: backup) }
        XCTAssertEqual(try FilmBackupFile.read(backup), before)
    }

    #if canImport(CryptoKit)
    func testRestorablePackageChecksumAndExplicitLegacyMode() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let backup = file.appendingPathExtension("backup")
        defer {
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: backup)
        }
        let archive = try FilmStore(url: file)
        let profile = UUID()
        try await archive.save(item: .manual(title: "Synthetic", kind: .movie), status: .planned, profile: profile)
        try await archive.backup(to: backup)
        let raw = try FilmBackupFile.read(backup)
        var package = try FilmBackupFile.wrap(raw)
        XCTAssertEqual(try FilmBackupFile.inspect(package, profile: profile, allowLegacy: false).inspection.libraryRows, 1)
        XCTAssertThrowsError(try FilmBackupFile.inspect(raw, profile: profile, allowLegacy: false))
        XCTAssertEqual(try FilmBackupFile.inspect(raw, profile: profile, allowLegacy: true).inspection.libraryRows, 1)
        package[FilmBackupFile.magic.count] ^= 1
        XCTAssertThrowsError(try FilmBackupFile.inspect(package, profile: profile, allowLegacy: false))
    }
    #endif
}
