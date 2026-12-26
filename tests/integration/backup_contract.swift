import Foundation
import BookLogCore
#if canImport(CryptoKit)
import CryptoKit
#endif

enum BackupTests {
    static func hash(_ bytes: Data) -> Data {
        #if canImport(CryptoKit)
        return Data(SHA256.hash(data: bytes))
        #else
        let task = Process(), input = Pipe(), output = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/sha256sum")
        task.standardInput = input
        task.standardOutput = output
        try! task.run()
        input.fileHandleForWriting.write(bytes)
        input.fileHandleForWriting.closeFile()
        let hex = Array(output.fileHandleForReading.readDataToEndOfFile().prefix(64))
        task.waitUntilExit()
        precondition(task.terminationStatus == 0 && hex.count == 64)
        return Data(stride(from: 0, to: 64, by: 2).map {
            UInt8(String(decoding: hex[$0..<$0+2], as: UTF8.self), radix: 16)!
        })
        #endif
    }

    static func checkDigest(in dir: URL) throws {
        let now = Date(timeIntervalSince1970: 1_735_732_800)
        let zone = TimeZone(secondsFromGMT: 0)!
        let channel = BookLogSummary.channel(in: dir)
        precondition(channel.fileURL.deletingLastPathComponent().lastPathComponent == "Automation")
        let allow = try JSONEncoder().encode(ShellPreferences(last: "film"))
        let disabled = try JSONEncoder().encode(ShellPreferences(disabled: ["books"]))
        func read(_ bytes: Data?, after: Double = 0, in timeZone: TimeZone? = nil) -> String {
            BookLogSummary.response(preferences: bytes, channel: channel, now: now.addingTimeInterval(after), zone: timeZone ?? zone)
        }
        let sample = try ReadingDigest(now: now, zone: zone, sourceSeconds: 2700, sourceWords: nil,
                                       sourceBooks: 1, manualSeconds: 720)
        precondition(read(allow) != sample.shortcutText && !FileManager.default.fileExists(atPath: channel.fileURL.path))
        try channel.enable()
        precondition(read(allow) != sample.shortcutText)
        try channel.publish(sample)
        let original = try Data(contentsOf: channel.fileURL)
        precondition(read(allow) == sample.shortcutText)
        for blocked in [nil, disabled, Data("invalid".utf8)] {
            precondition(read(blocked) != sample.shortcutText)
        }
        var configured = ShellPreferences(last: "film")
        configured.setStartup(.books)
        let pinned = try JSONEncoder().encode(configured)
        precondition(read(pinned) == sample.shortcutText)
        let invalidStates = [
            #"{"order":["books","books"],"disabled":[],"last":"books"}"#,
            #"{"order":["games","books","film"],"disabled":["film","film"],"last":"games"}"#,
            #"{"order":["games","books","film"],"disabled":[],"last":"music"}"#,
            #"{"order":["games","books","film"],"disabled":[],"last":"books","launch":"old"}"#,
            #"{"order":["games","books","film"],"disabled":[],"last":"books","disabled":["books"]}"#,
            #"{"order":["games","books","film"],"disabled":[],"last":"books","version":2}"#
        ]
        for invalid in invalidStates {
            precondition(read(Data(invalid.utf8)) != sample.shortcutText)
        }
        print("PASS: shortcut refuses malformed settings and ambiguous module choices")
        precondition(read(allow, after: ReadingDigest.maximumAge) != sample.shortcutText)
        precondition(read(allow, in: TimeZone(secondsFromGMT: 3600)) != sample.shortcutText)
        let afterReading = try Data(contentsOf: channel.fileURL)
        precondition(original == afterReading)
        try channel.disable()
        precondition(read(allow) != sample.shortcutText)
        print("PASS: summary consent, expiry, timezone, read-only access, module disable and revocation")
    }

    #if CHECK_BACKUP_LOCK
    static func checkEncryption(_ plaintext: Data, checks: BackupSet.Checks) throws {
        let password = "Synthe\u{301}tique-2026!"
        let vector = Data(base64Encoded: "UGxheUxvZ0xvY2tlZC8xCgABAgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhubNS+RpMXtaMXUPDIeYs6MrWyrXHVmdDABZ9Mo2wdvDrDjyBd8GQ==")!
        let opened = try BackupLock.open(vector, password: password)
        precondition(opened == Data("PlayLogSet/1\nsynthetic".utf8))
        for invalid in ["", "short", String(repeating: " ", count: 16),
                        String(repeating: "书", count: 342), password + "\0"] {
            precondition((try? BackupLock.seal(plaintext, password: invalid)) == nil)
        }
        let first = try BackupLock.seal(plaintext, password: password)
        let second = try BackupLock.seal(plaintext, password: password)
        precondition(first.count == plaintext.count + 60 && first != second)
        precondition(first.prefix(32) != second.prefix(32) && first[32..<44] != second[32..<44])
        precondition(first.range(of: Data("BOOKLOG1\n".utf8)) == nil)
        precondition((try? BackupSet.review(first, checks: checks)) == nil)
        // Cross-check serialization in the reverse direction without writing plaintext to disk.
        let node = Process(), input = Pipe()
        node.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        node.arguments = ["node", "-e", #"""
        const crypto = require("node:crypto"), bytes = require("node:fs").readFileSync(0);
        const key = crypto.pbkdf2Sync("Synthétique-2026!", bytes.subarray(16,32), 600000, 32, "sha256");
        const aes = crypto.createDecipheriv("aes-256-gcm", key, bytes.subarray(32,44));
        aes.setAAD(bytes.subarray(0,32));
        aes.setAuthTag(bytes.subarray(-16));
        const hash = crypto.createHash("sha256").update(aes.update(bytes.subarray(44,-16))).update(aes.final());
        if (hash.digest("base64") !== process.argv[1]) process.exit(2);
        """#, hash(plaintext).base64EncodedString()]
        node.standardInput = input
        try node.run()
        try input.fileHandleForWriting.write(contentsOf: first)
        try input.fileHandleForWriting.close()
        node.waitUntilExit()
        precondition(node.terminationStatus == 0)

        let legacy = try BackupLock.open(first, password: "Synthétique-2026!")
        let restored = try BackupSet.inspect(legacy, checks: checks)
        precondition(legacy == plaintext && restored.items.map(\.id) == [.games, .books, .film])
        precondition((try? BackupLock.open(first, password: password + "!")) == nil)
        for index in [0, 14, 16, 32, 44, first.count - 1] {
            var bad = first
            bad[index] ^= 1
            precondition((try? BackupLock.open(bad, password: password)) == nil)
        }
        for bad in [Data(), plaintext, Data(first.prefix(60)), Data(first.dropLast()), first + Data([0])] {
            precondition((try? BackupLock.open(bad, password: password)) == nil)
        }
        print("PASS: encrypted real three-module exports, Node vector, Unicode, wrong password, tampering and truncation")
    }
    #endif

    static func run(dir: URL, portable: URL, filmData: Data, bookData: Data) async throws {
        try checkDigest(in: dir)
        let item = Candidate(title: "Synthetic", appId: "12", cover: "", minutes: 30)
        let account = PortableAccount(uid: String(repeating: "a", count: 64), site: .steam,
                                      alias: "Fixture", nickname: nil, remoteName: nil,
                                      externalID: nil, publicPlayerID: nil, portrait: nil, games: [item],
                                      selected: [item.id], lastRead: Date(timeIntervalSince1970: 100), lastImport: nil)
        let row = Session(id: "entry", title: item.title, platform: "Steam", device: "Synthetic",
                          start: 100, end: 160, rev: 1, appId: item.id)
        let profile = PersonalProfile(identity: PersonalIdentity(row))
        let shelf = SmartShelf(name: "Fixture", platform: "Steam", progress: "", collection: "", search: "")
        let packet = MobileTransfer(device: UUID(), accounts: [account], rows: [row],
                                    personal: PersonalBundle(profiles: [profile], shelves: [shelf]))
        let game = try packet.encode()
        let checks = BackupSet.Checks(digest: hash, verifyTransfer: BackupCenter.verifyTransfer)
        try checks.verifyTransfer(game)
        var duplicateAccount = packet, duplicateRow = packet, duplicateShelf = packet
        duplicateAccount.accounts.append(account)
        duplicateRow.rows.append(row)
        duplicateShelf.personal.shelves.append(shelf)
        for invalid in [duplicateAccount, duplicateRow, duplicateShelf] {
            let data = try invalid.encode()
            precondition((try? checks.verifyTransfer(data)) == nil)
        }
        var object = try JSONSerialization.jsonObject(with: game) as! [String: Any]
        var accounts = object["accounts"] as! [[String: Any]]
        accounts[0]["localOnly"] = "Synthetic"
        object["accounts"] = accounts
        let foreignField = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        precondition((try? checks.verifyTransfer(foreignField)) == nil)
        print("PASS: production transfer codec, accounts, sessions, duplicate shelves and unexpected private fields")
        let film = Data("FilmLog/1\n".utf8) + hash(filmData) + filmData
        let book = try Data(contentsOf: portable)
        var badCRC = book
        badCRC[badCRC.count - 1] ^= 1
        let foreign = Data("FilmLog/1\n".utf8) + hash(bookData) + bookData
        for bytes in [badCRC, Data("BOOKLOG1\nbad-input".utf8), foreign, filmData, bookData, Data("{}".utf8)] {
            var invalid = BackupSet()
            precondition((try? invalid.append(bytes, checks: checks)) == nil && invalid.items.isEmpty)
        }
        let file = dir.appendingPathComponent("film.filmlog")
        try film.write(to: file)
        let link = dir.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        precondition((try? BackupSet.readFile(link, maximum: film.count)) == nil)
        precondition((try? BackupSet.readFile(file, maximum: film.count - 1)) == nil)
        precondition((try? BackupSet.readFile(dir, maximum: BackupSet.limit)) == nil)
        let changing = dir.appendingPathComponent("changing")
        try film.write(to: changing)
        let replaced = try StableBackupFile(changing, maximum: film.count)
        try film.write(to: changing, options: .atomic)
        precondition((try? replaced.read()) == nil)
        let shortened = try StableBackupFile(changing, maximum: film.count)
        try Data(film.prefix(12)).write(to: changing)
        precondition((try? shortened.read()) == nil)
        let extended = try StableBackupFile(changing, maximum: film.count)
        try film.write(to: changing)
        precondition((try? extended.read()) == nil)
        let multipleChunks = Data(repeating: 0xA5, count: 2_097_153)
        try multipleChunks.write(to: changing)
        let multi = try BackupSet.readFile(changing, maximum: multipleChunks.count)
        precondition(multi == multipleChunks)
        print("PASS: stable file identity, replacement, shrink, growth, non-file and multi-chunk reads")
        var selected = BackupSet()
        precondition((try? selected.encode(digest: hash)) == nil)
        try selected.append(game, checks: checks)
        let saved = selected
        precondition((try? selected.adding([file, file], split: false, checks: checks, read: BackupSet.readFile)) == nil)
        precondition((try? selected.adding([file, link], split: false, checks: checks, read: BackupSet.readFile)) == nil)
        precondition(selected.items.map(\.bytes) == [game])
        selected = try selected.adding([portable], split: false, checks: checks, read: BackupSet.readFile)
        selected = try selected.adding([file], split: false, checks: checks, read: BackupSet.readFile)
        let encoded = try selected.encode(digest: hash)
        let restored = try BackupSet.inspect(encoded, checks: checks)
        precondition(restored.items.map(\.bytes) == [game, book, film])
        precondition(restored.items.map(\.id) == [.games, .books, .film])
        let completeReport = try BackupSet.review(encoded, checks: checks)
        precondition(completeReport.identical(in: saved) == [.games])
        var changedTransfer = packet
        changedTransfer.rows.removeAll()
        var old = BackupSet()
        let changedBytes = try changedTransfer.encode()
        try old.append(changedBytes, checks: checks)
        precondition(completeReport.identical(in: old).isEmpty && completeReport.conflicts(in: old) == [.games])
        let replacedFiles = try completeReport.adding([.books, .games], to: old, replacing: [.games])
        precondition(replacedFiles.items.map(\.bytes) == [game, book])
        for wrong: Set<ModuleID> in [[], [.books], [.games, .film], [.music]] {
            precondition((try? completeReport.adding([.games, .books], to: old, replacing: wrong)) == nil)
        }
        precondition(old.items.map(\.bytes) == [changedBytes])
        print("PASS: identical backups, explicit replacement, extra or missing consent, original selection preserved")
        #if CHECK_BACKUP_LOCK
        try checkEncryption(encoded, checks: checks)
        let secret = "Synthetic exchange password"
        let bookFile = try BackupLock.seal(book, password: secret, for: .bookBackup)
        precondition(BackupLock.Purpose.bookBackup.recognizes(bookFile))
        precondition(!BackupLock.Purpose.bookExchange.recognizes(bookFile))
        precondition(bookFile.count == book.count + 60 && bookFile.range(of: book) == nil)
        precondition((try? BackupLock.open(bookFile, password: secret + "x", for: .bookBackup)) == nil)
        let plain = try BackupLock.open(bookFile, password: secret, for: .bookBackup)
        let bookReview = try BackupSet.reviewBook(plain, checks: checks)
        precondition(bookReview.validIDs == [.books] && bookReview.identical(in: selected) == [.books])
        precondition((try? bookReview.adding([.books], to: selected)) == nil)
        let replacement = try bookReview.adding([.books], to: selected, replacing: [.books])
        precondition(replacement.items.last?.bytes == book && selected.items.count == 3)
        for invalid in [badCRC, film, game, encoded, bookFile] {
            precondition((try? BackupSet.reviewBook(invalid, checks: checks)) == nil)
        }
        print("PASS: standalone authenticated BookLog archive, full validation and explicit replacement")
        let protector = HostFileProtection.filmBackup
        let locked = try await protector.protectBackup(film, password: secret, confirmation: secret)
        precondition(BackupLock.backupPurpose(locked) == .filmBackup && locked.count == film.count + 60)
        precondition(BackupLock.backupPurpose(bookFile) == .bookBackup && BackupLock.backupPurpose(film) == nil)
        precondition(BackupLock.Purpose.filmBackup.maximum == 64_000_042)
        precondition(locked.range(of: film) == nil)
        let wrong = try? await protector.unlockBackup(locked, password: secret + "x")
        precondition(wrong == nil)
        var tampered = locked
        tampered[tampered.count - 1] ^= 1
        let corrupt = try? await protector.unlockBackup(tampered, password: secret)
        precondition(corrupt == nil)
        let filmPlain = try await protector.unlockBackup(locked, password: secret)
        let filmReview = try BackupSet.reviewFilm(filmPlain, checks: checks)
        precondition(filmReview.validIDs == [.film] && filmReview.identical(in: selected) == [.film])
        precondition((try? filmReview.adding([.film], to: selected)) == nil)
        let resolved = try filmReview.adding([.film], to: selected, replacing: [.film])
        precondition(resolved.items.map(\.bytes) == [game, book, film] && filmPlain == film)
        var badFilm = film
        badFilm[10] ^= 1
        for invalid in [badFilm, filmData, foreign, locked, book, game, encoded, bookFile] {
            precondition((try? BackupSet.reviewFilm(invalid, checks: checks)) == nil)
        }
        for domain in [BackupLock.Purpose.filmExchange, .bookExchange, .gameRelay] {
            var swapped = locked
            swapped.replaceSubrange(0..<domain.magic.count, with: domain.magic)
            precondition(BackupLock.backupPurpose(swapped) == nil)
            precondition((try? BackupLock.open(swapped, password: secret, for: domain)) == nil)
        }
        print("PASS: standalone FilmLog encryption, tamper rejection, read-only inspection and explicit replacement")
        let rotated = "Synthetic rotated password"
        for (module, target, name) in [(ModuleID.games, BackupLock.Purpose.bundle, "PlayLog-games.playloglock"),
                                        (.books, .bookBackup, "BookLog.bookloglock"),
                                        (.film, .filmBackup, "FilmLog-backup.filmloglock")] {
            let member = try BackupLock.sealMember(module, in: restored, password: rotated, digest: hash)
            precondition(member.filename == name && BackupLock.backupPurpose(member.bytes) == target)
            let receipt = try BackupLock.ExportCheck(member.bytes)
            let savedCopy = dir.appendingPathComponent("copy-" + name)
            try member.bytes.write(to: savedCopy)
            try receipt.verify(StableBackupFile(savedCopy, maximum: receipt.count))
            var altered = member.bytes
            altered[altered.count - 1] ^= 1
            for other in [altered, Data(member.bytes.dropLast()), member.bytes + Data([0])] {
                try other.write(to: savedCopy)
                do {
                    try receipt.verify(StableBackupFile(savedCopy, maximum: receipt.count))
                    throw Failure.wrongRecord
                } catch BackupSet.Invalid.checksum {} catch BackupSet.Invalid.size {}
            }
            precondition((try? BackupLock.open(member.bytes, password: secret, for: target)) == nil)
            let body = try BackupLock.open(member.bytes, password: rotated, for: target)
            switch module {
            case .games:
                let extracted = try BackupSet.inspect(body, checks: checks)
                precondition(extracted.items.map(\.id) == [.games] && extracted.items[0].bytes == game)
            case .books:
                let verified = try BackupSet.reviewBook(body, checks: checks)
                precondition(verified.identical(in: selected) == [.books] && body == book)
            case .film:
                let reopened = try await protector.unlockBackup(member.bytes, password: rotated)
                precondition(body == film && reopened == film)
            default: fatalError("unsupported module")
            }
        }
        precondition((try? BackupLock.sealMember(.music, in: restored, password: rotated, digest: hash)) == nil)
        precondition((try? BackupLock.sealMember(.film, in: saved, password: rotated, digest: hash)) == nil)
        precondition((try? BackupLock.sealMember(.books, in: restored, password: "short", digest: hash)) == nil)
        precondition(restored.items.map(\.bytes) == [game, book, film])
        precondition((try? BackupLock.ExportCheck(encoded)) == nil)
        let large = try BackupLock.seal(Data(repeating: 9, count: 2_097_157), password: rotated)
        let proof = try BackupLock.ExportCheck(large)
        let copy = dir.appendingPathComponent("large-encrypted")
        try large.write(to: copy)
        let prior = try StableBackupFile(copy, maximum: proof.count)
        try large.write(to: copy, options: .atomic)
        do { try proof.verify(prior); throw Failure.wrongRecord } catch BackupSet.Invalid.changed {}
        try proof.verify(StableBackupFile(copy, maximum: proof.count))
        var changed = large
        changed[1_048_576] ^= 1
        try changed.write(to: copy)
        do { try proof.verify(StableBackupFile(copy, maximum: proof.count)); throw Failure.wrongRecord }
        catch BackupSet.Invalid.checksum {}
        print("PASS: encrypted export reread for each app, truncation, changes, growth and stable multichunk identity")
        print("PASS: re-encrypted single members, password rotation, native formats and original selection isolation")
        let rawRelay = try GameRelay(header: .init(session: UUID(), turn: 1, recipient: nil, parent: nil),
                                     changes: packet).encode()
        let adapter = HostFileProtection.gameFiles
        let protected = try adapter.protect(rawRelay, with: secret)
        precondition((try? adapter.password(secret, repeatValue: secret + "wrong")) == nil)
        precondition((try? adapter.unlock(protected, with: secret + "wrong")) == nil)
        precondition(!HostFileProtection.bookFiles.recognizes(protected))
        precondition(protected.count == rawRelay.count + 60 && !BackupLock.recognizes(protected))
        precondition((try? BackupLock.open(protected, password: secret, for: .bookExchange)) == nil)
        precondition((try? GameRelay.decode(protected)) == nil)
        let decoded = try adapter.unlock(protected, with: secret)
        let checked = try decoded.changes.encode()
        precondition(checked == game)
        for domain in [BackupLock.Purpose.bundle, .bookExchange, .bookBackup, .filmBackup, .filmExchange] {
            var swapped = protected
            swapped.replaceSubrange(0..<domain.magic.count, with: domain.magic)
            precondition(domain.recognizes(swapped))
            precondition((try? BackupLock.open(swapped, password: secret, for: domain)) == nil)
        }
        print("PASS: Node decrypts Swift package, Games relay round-trip and authenticated purpose isolation")
        #endif
        selected.remove(.games)
        let partial = try selected.encode(digest: hash)
        let package = dir.appendingPathComponent("combined.playlogset")
        try partial.write(to: package)
        let combined = try saved.adding([package], split: true, checks: checks, read: BackupSet.readFile)
        precondition(combined.items.map(\.bytes) == [game, book, film])
        precondition((try? selected.adding([package], split: true, checks: checks, read: BackupSet.readFile)) == nil)
        let transferred = try MobileTransfer.decode(combined.items[0].bytes)
        precondition(transferred.accounts == [account] && transferred.rows == [row])
        precondition(transferred.personal.profiles == [profile] && transferred.personal.shelves == [shelf])
        let suffix = encoded + Data([0])
        var corrupted = encoded
        corrupted[corrupted.count - 1] ^= 1
        var relabeled = encoded
        let range = relabeled.range(of: Data("games".utf8))!
        relabeled.replaceSubrange(range, with: Data("books".utf8))
        // A fresh outer receipt must not bless a damaged inner BookLog file.
        let forged = [["module": "books", "count": badCRC.count, "sha256": hash(badCRC).base64EncodedString()]] as [[String: Any]]
        let manifest = try JSONSerialization.data(withJSONObject: forged)
        let rewrapped = Data("PlayLogSet/1\n".utf8) + Data([UInt8(manifest.count >> 8), UInt8(truncatingIfNeeded: manifest.count)]) + manifest + badCRC
        for bad in [Data(), game, suffix, corrupted, relabeled, rewrapped, Data(encoded.dropLast()), Data(encoded.prefix(14))] {
            precondition((try? BackupSet.inspect(bad, checks: checks)) == nil)
        }
        let report = try BackupSet.review(corrupted, checks: checks)
        precondition(report.rows.map(\.id) == [.games, .books, .film])
        precondition(report.validIDs == [.games, .books])
        precondition(report.rows.last?.failure == .checksum)
        let extracted = try report.adding([.books], to: saved)
        precondition(extracted.items.map(\.bytes) == [game, book])
        for invalid: Set<ModuleID> in [[], [.games], [.film], [.music], [.film, .books]] {
            precondition((try? report.adding(invalid, to: saved)) == nil)
        }
        precondition(saved.items.map(\.bytes) == [game])
        let rejectedBook = try BackupSet.review(rewrapped, checks: checks)
        precondition(rejectedBook.rows.first?.failure == .book && rejectedBook.validIDs.isEmpty)
        // Invalid layouts must never offer partial extraction, even with other valid data.
        func envelope(_ members: [[String: Any]], payload: Data) throws -> Data {
            let manifest = try JSONSerialization.data(withJSONObject: members)
            return Data("PlayLogSet/1\n".utf8) +
                Data([UInt8(manifest.count >> 8), UInt8(truncatingIfNeeded: manifest.count)]) + manifest + payload
        }
        let receipt: [String: Any] = ["module": "games", "count": game.count, "sha256": hash(game).base64EncodedString()]
        let header = try JSONSerialization.data(withJSONObject: [receipt])
        let repeated = Data("[{\"module\":\"games\",".utf8) + header.dropFirst(2)
        let ambiguous = Data("PlayLogSet/1\n".utf8) +
            Data([UInt8(repeated.count >> 8), UInt8(truncatingIfNeeded: repeated.count)]) + repeated + game
        precondition((try? BackupSet.review(ambiguous, checks: checks)) == nil)
        let mixed = try envelope([receipt] + forged, payload: game + badCRC)
        let reviewed = try BackupSet.review(mixed, checks: checks)
        precondition(reviewed.validIDs == [.games] && reviewed.rows.last?.failure == .book)
        precondition((try? BackupSet.inspect(mixed, checks: checks)) == nil)
        let duplicate = try envelope([receipt, receipt], payload: game + game)
        for bad in [duplicate, relabeled, suffix, Data(encoded.dropLast()), Data(encoded.prefix(14))] {
            precondition((try? BackupSet.review(bad, checks: checks)) == nil)
        }
        let alterations: [[String: Any]] = [
            ["count": Int.max], ["count": 0], ["count": -1], ["module": "music"],
            ["module": "books"], ["sha256": "AA=="], ["unknown": true]
        ]
        for delta in alterations {
            let bytes = try envelope([receipt.merging(delta) { _, new in new }], payload: game)
            precondition((try? BackupSet.review(bytes, checks: checks)) == nil)
        }
        print("PASS: explicit partial extraction, forbidden damaged members, duplicates, invalid manifest and full-set rejection")
        print("PASS: real module exports, CRC, foreign schema, transactional selection, symlinks, limits, split, relabel and corruption")
    }
}
