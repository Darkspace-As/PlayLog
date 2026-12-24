import CryptoKit
import XCTest
@testable import PlayLog

final class ShellBackupTests: XCTestCase {
    func testEncryptedBackupOpensNodeVectorAndRejectsChanges() throws {
        let secret = "Synthe\u{301}tique-2026!"
        let vector = try XCTUnwrap(Data(base64Encoded: "UGxheUxvZ0xvY2tlZC8xCgABAgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhubNS+RpMXtaMXUPDIeYs6MrWyrXHVmdDABZ9Mo2wdvDrDjyBd8GQ=="))
        let plain = Data("PlayLogSet/1\nsynthetic".utf8)
        XCTAssertEqual(try BackupLock.open(vector, password: secret), plain)
        let locked = try BackupLock.seal(plain, password: secret)
        XCTAssertNotEqual(locked, try BackupLock.seal(plain, password: secret))
        XCTAssertEqual(try BackupLock.open(locked, password: "Synthétique-2026!"), plain)
        XCTAssertThrowsError(try BackupLock.open(locked, password: secret + "x"))
        for index in [0, 16, 32, 44, locked.count - 1] {
            var changed = locked
            changed[index] ^= 1
            XCTAssertThrowsError(try BackupLock.open(changed, password: secret))
        }
        XCTAssertThrowsError(try BackupLock.seal(plain, password: "short"))
    }

    func testExportCheckComparesCoordinatedCiphertextWithoutRestoring() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let secret = "Synthetic export confirmation"
        let body = Data(repeating: 4, count: 1_048_590)
        let encrypted = try BackupLock.seal(body, password: secret)
        let receipt = try BackupLock.ExportCheck(encrypted)
        XCTAssertThrowsError(try BackupLock.ExportCheck(body))
        XCTAssertThrowsError(try BackupLock.ExportCheck(BackupLock.seal(body, password: secret, for: .filmExchange)))
        func verify() throws {
            try StableBackupFile.coordinatedRead(url, maximum: receipt.count) { try receipt.verify($0) }
        }
        try encrypted.write(to: url, options: .atomic)
        try verify()
        var changed = encrypted
        changed[1_048_576] ^= 1
        for data in [changed, Data(encrypted.dropLast()), encrypted + Data([0])] {
            try data.write(to: url, options: .atomic)
            XCTAssertThrowsError(try verify())
            XCTAssertEqual(try Data(contentsOf: url), data)
        }
    }

    func testExchangeFilesCannotBeRelabeledAcrossModules() throws {
        let secret = "Synthetic module isolation"
        for source in [BackupLock.Purpose.gameRelay, .bookExchange, .filmExchange, .filmBackup, .bookBackup, .bundle] {
            let plain = Data("Synthetic round trip".utf8)
            let file = try BackupLock.seal(plain, password: secret, for: source)
            XCTAssertEqual(file.count, plain.count + 60)
            XCTAssertEqual(try BackupLock.open(file, password: secret, for: source), plain)
            for target in [BackupLock.Purpose.bundle, .gameRelay, .bookExchange, .filmExchange, .filmBackup, .bookBackup] where source != target {
                XCTAssertFalse(target.recognizes(file))
                var renamed = file
                renamed.replaceSubrange(0..<target.magic.count, with: target.magic)
                XCTAssertThrowsError(try BackupLock.open(renamed, password: secret, for: target))
            }
        }
    }

    func testExactTransferAndOpaqueRoundTrip() throws {
        var account = BrowserProfile(site: .steam, alias: "Synthetic", id: UUID())
        try account.receive([Candidate(title: "Fixture", appId: "1", cover: "", minutes: 3)])
        let game = MobileTransfer(device: UUID(), accounts: [PortableAccount(account)], rows: [],
                                  personal: PersonalBundle(profiles: [], shelves: []))
        let data = try game.encode()
        let checks = BackupSet.Checks(digest: { Data(SHA256.hash(data: $0)) },
                                      verifyTransfer: BackupCenter.verifyTransfer)
        var picked = BackupSet()
        try picked.append(data, checks: checks)
        let package = try picked.encode(digest: checks.digest)
        let encrypted = try BackupLock.seal(package, password: "Synthetic test phrase")
        let decrypted = try BackupLock.open(encrypted, password: "Synthetic test phrase")
        XCTAssertEqual(package, decrypted)
        let roundTrip = try BackupSet.inspect(decrypted, checks: checks)
        XCTAssertEqual(roundTrip.items.map(\.bytes), [data])
        XCTAssertEqual(roundTrip.items.map(\.id), [.games])
        XCTAssertEqual(try MobileTransfer.decode(roundTrip.items[0].bytes).accounts, game.accounts)

        let single = try BackupLock.sealMember(.games, in: picked, password: "New synthetic password", digest: checks.digest)
        XCTAssertEqual(single.filename, "PlayLog-games.playloglock")
        XCTAssertThrowsError(try BackupLock.open(single.bytes, password: "Synthetic test phrase"))
        let reopened = try BackupLock.open(single.bytes, password: "New synthetic password")
        XCTAssertEqual(try BackupSet.inspect(reopened, checks: checks).items.map(\.bytes), [data])
        XCTAssertThrowsError(try BackupLock.sealMember(.books, in: picked, password: "New synthetic password", digest: checks.digest))

        var extra = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var personal = try XCTUnwrap(extra["personal"] as? [String: Any])
        personal["unrecognizedField"] = "synthetic"
        extra["personal"] = personal
        let altered = try JSONSerialization.data(withJSONObject: extra, options: [.sortedKeys, .withoutEscapingSlashes])
        XCTAssertThrowsError(try BackupCenter.verifyTransfer(altered))
        var invalid = game
        let shelf = SmartShelf(name: "Sample", platform: "", progress: "", collection: "", search: "")
        invalid.personal.shelves = [shelf, shelf]
        XCTAssertThrowsError(try BackupCenter.verifyTransfer(invalid.encode()))
        invalid = game
        invalid.personal.version = 99
        XCTAssertThrowsError(try BackupCenter.verifyTransfer(invalid.encode()))
    }

    func testCoordinatedLocalReadAndRejectedBackupMembers() async throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let url = temporary.appendingPathComponent("Fixture.playlogset")
        let transfer = MobileTransfer(device: UUID(), accounts: [], rows: [],
                                      personal: PersonalBundle(profiles: [], shelves: []))
        let raw = try transfer.encode()
        let checks = BackupSet.Checks(digest: { Data(SHA256.hash(data: $0)) },
                                      verifyTransfer: BackupCenter.verifyTransfer)
        var input = BackupSet()
        try input.append(raw, checks: checks)
        let encoded = try input.encode(digest: checks.digest)
        try encoded.write(to: url, options: .withoutOverwriting)
        let data = try await Task.detached {
            try StableBackupFile.coordinated(url, maximum: encoded.count)
        }.value
        XCTAssertEqual(data, encoded)
        let valid = try BackupSet.review(data, checks: checks)
        let recovered = try valid.adding([.games], to: BackupSet())
        XCTAssertEqual(recovered.items.map(\.bytes), [raw])
        XCTAssertThrowsError(try valid.adding([.games], to: recovered))
        var changed = data
        changed[changed.endIndex - 1] ^= 1
        let review = try BackupSet.review(changed, checks: checks)
        XCTAssertTrue(review.validIDs.isEmpty)
        XCTAssertEqual(review.rows.first?.failure, .checksum)
        XCTAssertThrowsError(try review.adding([.games], to: BackupSet()))
        XCTAssertThrowsError(try BackupSet.inspect(changed, checks: checks))
        XCTAssertEqual(try Data(contentsOf: url), encoded)
    }
}
