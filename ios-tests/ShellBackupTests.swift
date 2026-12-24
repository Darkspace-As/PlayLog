import CryptoKit
import XCTest
@testable import PlayLog

final class ShellBackupTests: XCTestCase {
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
        let roundTrip = try BackupSet.inspect(package, checks: checks)
        XCTAssertEqual(roundTrip.items.map(\.bytes), [data])
        XCTAssertEqual(roundTrip.items.map(\.id), [.games])
        XCTAssertEqual(try MobileTransfer.decode(roundTrip.items[0].bytes).accounts, game.accounts)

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
