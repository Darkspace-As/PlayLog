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
        precondition(read(allow, after: ReadingDigest.maximumAge) != sample.shortcutText)
        precondition(read(allow, in: TimeZone(secondsFromGMT: 3600)) != sample.shortcutText)
        let afterReading = try Data(contentsOf: channel.fileURL)
        precondition(original == afterReading)
        try channel.disable()
        precondition(read(allow) != sample.shortcutText)
        print("PASS: summary consent, expiry, timezone, read-only access, module disable and revocation")
    }

    static func run(dir: URL, portable: URL, filmData: Data, bookData: Data) throws {
        try checkDigest(in: dir)
        let game = Data(#"{"format":"playlog-mobile","version":1,"device":"00000000-0000-4000-8000-000000000111","accounts":[],"rows":[],"personal":{"format":"playlog-personal","version":1,"profiles":[],"shelves":[]}}"#.utf8)
        // Actual MobileTransfer decoding and export compatibility are exercised by iOS XCTest.
        let checks = BackupSet.Checks(digest: hash) { bytes in
            guard bytes == game else { throw BackupSet.Invalid.game }
        }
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
        selected.remove(.games)
        let partial = try selected.encode(digest: hash)
        let package = dir.appendingPathComponent("combined.playlogset")
        try partial.write(to: package)
        let combined = try saved.adding([package], split: true, checks: checks, read: BackupSet.readFile)
        precondition(combined.items.map(\.bytes) == [game, book, film])
        precondition((try? selected.adding([package], split: true, checks: checks, read: BackupSet.readFile)) == nil)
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
        print("PASS: real module exports, CRC, foreign schema, transactional selection, symlinks, limits, split, relabel and corruption")
    }
}
