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
}
