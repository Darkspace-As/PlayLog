import XCTest
import CryptoKit
import BookLogCore
import FilmLogCore
@testable import PlayLog

final class CandidateRestoreTests: XCTestCase {
    /// Use the shipping codecs and encrypted container. Every archive lives
    /// under this test's own directory. Never replace a user's active profile.
    func testExportAndRestoreThreeIndependentArchives() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let original = root.appendingPathComponent("source")
        let restored = root.appendingPathComponent("restored")
        for folder in [original, restored] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        defer { try? fm.removeItem(at: root) }
        let profile = UUID(), secret = UUID().uuidString
        let name = profile.uuidString
        let settings = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        let game = AccountLedger(scope: name, directory: original)
        var player = BrowserProfile(site: .steam, alias: "Fixture", id: UUID())
        try player.receive([Candidate(title: "Synthetic Game", appId: "1", cover: "", minutes: 13)])
        _ = try game.commit([player], at: game.load(defaults: settings).revision)
        let packet = MobileTransfer(device: profile, accounts: try game.read().accounts.map { PortableAccount($0) },
                                    rows: [], personal: PersonalBundle(profiles: [], shelves: []))
        let books = try ReedenStore(path: original.appendingPathComponent("books.sqlite").path)
        let book = try await books.createWork(account: name, title: "Synthetic Book")
        let portable = try await books.exportPortableBackup(directory: original)
        let films = try FilmStore(url: original.appendingPathComponent("film.sqlite"))
        let film = try await films.save(item: .manual(title: "Synthetic Movie", kind: .movie),
                                        status: .completed, profile: profile)
        let file = original.appendingPathComponent("snapshot.sqlite")
        try await films.backup(to: file)
        let sqlite = try Data(contentsOf: file)
        let checks = BackupSet.Checks(digest: { Data(SHA256.hash(data: $0)) }, verifyTransfer: BackupCenter.verifyTransfer)
        var selected = BackupSet()
        try selected.append(packet.encode(), checks: checks)
        try selected.append(Data(contentsOf: portable), checks: checks)
        try selected.append(Data("FilmLog/1\n".utf8) + checks.digest(sqlite) + sqlite, checks: checks)
        let exported = try BackupLock.seal(selected.encode(digest: checks.digest), password: secret)
        let archive = root.appendingPathComponent("fixture.playloglock")
        try exported.write(to: archive, options: .withoutOverwriting)
        let saved = try StableBackupFile(archive, maximum: BackupLock.fileLimit).read()
        XCTAssertThrowsError(try BackupLock.open(saved, password: secret + "x"))
        let roundTrip = try BackupSet.inspect(BackupLock.open(saved, password: secret), checks: checks)
        XCTAssertEqual(Set(roundTrip.items.map(\.id)), [.games, .books, .film])
        func bytes(_ module: ModuleID) throws -> Data {
            try XCTUnwrap(roundTrip.items.first { $0.id == module }).bytes
        }
        let isolatedGame = AccountLedger(scope: name, directory: restored)
        let incoming = try MobileTransfer.decode(bytes(.games))
        _ = try isolatedGame.commit(incoming.accounts.map { $0.local() },
                                    at: isolatedGame.load(defaults: settings).revision)
        XCTAssertEqual(try isolatedGame.read().accounts.first?.library.first?.title, "Synthetic Game")
        XCTAssertNotEqual(try isolatedGame.read().accounts.first?.id, player.id)
        XCTAssertEqual(try game.read().accounts.first?.id, player.id)
        let incomingBook = restored.appendingPathComponent("BookLog.booklogbackup")
        try bytes(.books).write(to: incomingBook, options: .withoutOverwriting)
        let raw = try PortableBackup.unpack(incomingBook, directory: restored)
        let stage = try await books.stageRecovery(from: raw, directory: restored)
        let newShelf = try ReedenStore(path: stage.path)
        let newLibrary = try FilmStore(url: restored.appendingPathComponent("film.sqlite"))
        let plan = try FilmRestorePlan(bytes: Data(bytes(.film).dropFirst(42)), profile: profile)
        try await newLibrary.restoreIntoEmptyArchive(plan, profile: profile)
        _ = try await books.createWork(account: name, title: "Only in source")
        _ = try await films.save(item: .manual(title: "Only in source", kind: .series), status: .planned, profile: profile)
        let recoveredBooks = try await newShelf.works(account: name)
        let recoveredFilms = try await newLibrary.library(profile: profile)
        XCTAssertEqual(recoveredBooks.map(\.id), [book.id])
        XCTAssertEqual(recoveredFilms.map(\.id), [film.id])
        let originalBooks = try await books.works(account: name)
        let originalFilms = try await films.library(profile: profile)
        XCTAssertEqual(originalBooks.count, 2)
        XCTAssertEqual(originalFilms.count, 2)
    }
}
