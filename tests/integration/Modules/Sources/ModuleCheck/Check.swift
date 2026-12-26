import Foundation
import BookLogCore
import FilmLogCore
import BookLogUI
import FilmLogUI

enum Failure: Error { case acceptedForeignData, modifiedSnapshot, wrongRecord }

@main
enum ModuleCheck {
    static func mustReject(_ action: () throws -> Void) throws {
        do { try action() } catch { return }
        throw Failure.acceptedForeignData
    }

    static func main() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }

        #if CHECK_BACKUP_LOCK
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--film-loopback" {
            let root = CommandLine.arguments[2]
            guard root.hasPrefix("https://127.0.0.1:"), URL(string: root)?.host == "127.0.0.1" else { throw Failure.wrongRecord }
            try await FilmCloudTest.run(dir, https: root + "paired/")
            return
        }
        #endif
        let profile = UUID()
        let account = profile.uuidString
        let book = try ReedenStore(path: dir.appendingPathComponent("books.sqlite").path)
        let film = try FilmStore(url: dir.appendingPathComponent("film.sqlite"))
        // Simultaneous writes with identical title and account string must stay separate.
        async let writing = book.createWork(account: account, title: "Synthetic")
        async let watching = film.save(item: .manual(title: "Synthetic", kind: .movie),
                                         status: .planned, profile: profile)
        let (work, movie) = try await (writing, watching)
        let filmCopy = dir.appendingPathComponent("film-backup.sqlite")
        try await film.backup(to: filmCopy)
        let bookCopy = try await book.exportSnapshot(directory: dir)
        let bookBytes = try Data(contentsOf: bookCopy)
        let filmBytes = try Data(contentsOf: filmCopy)

        try mustReject { _ = try FilmStore(url: bookCopy) }
        try mustReject { _ = try ReedenStore(path: filmCopy.path) }
        try mustReject { _ = try FilmRestorePlan(bytes: bookBytes, profile: profile) }
        do {
            _ = try await book.stageRecovery(from: filmCopy, directory: dir)
            throw Failure.acceptedForeignData
        } catch let failure as Failure { throw failure } catch {}
        guard try Data(contentsOf: bookCopy) == bookBytes,
              try Data(contentsOf: filmCopy) == filmBytes else { throw Failure.modifiedSnapshot }

        let destination = try FilmStore(url: dir.appendingPathComponent("film-restored.sqlite"))
        let plan = try FilmRestorePlan(bytes: filmBytes, profile: profile)
        try await destination.restoreIntoEmptyArchive(plan, profile: profile)
        let portable = try await book.exportPortableBackup(directory: dir)
        #if CHECK_HOST_BACKUP
        guard CommandLine.arguments.count == 2 else { throw Failure.wrongRecord }
        let fixture = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        try await Incremental.run(dir: dir, fixture: fixture)
        #if CHECK_BACKUP_LOCK
        try await CloudTest.run(dir)
        try await FilmCloudTest.run(dir)
        try await CloudManagerTest.run()
        #endif
        try await BackupTests.run(dir: dir, portable: portable, filmData: filmBytes, bookData: bookBytes)
        #endif
        let unpacked = try PortableBackup.unpack(portable, directory: dir)
        let staged = try await book.stageRecovery(from: unpacked, directory: dir)
        let restored = try ReedenStore(path: staged.path)
        guard try await destination.library(profile: profile).map(\.id) == [movie.id],
              try await restored.works(account: account).map(\.id) == [work.id],
              try await destination.library(profile: UUID()).isEmpty,
              try await restored.works(account: UUID().uuidString).isEmpty
        else { throw Failure.wrongRecord }
        print("PASS: linked modules, concurrent writes, account boundaries, foreign SQLite rejection and both restore paths")
    }
}
