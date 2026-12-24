import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

@main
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

    static func main() throws {
        let game = Data(#"{"format":"playlog-mobile","version":1,"device":"00000000-0000-4000-8000-000000000111","accounts":[],"rows":[],"personal":{}}"#.utf8)
        let filmData = Data("SQLite format 3\0synthetic".utf8)
        let film = Data("FilmLog/1\n".utf8) + hash(filmData) + filmData
        let header = Data(#"{"format":"booklog.portable","version":1,"bytes":\#(filmData.count),"crc32":0}"#.utf8)
        let book = Data("BOOKLOG1\n".utf8) + Data([UInt8(header.count),0,0,0]) + header + filmData
        var invalid = BackupSet()
        precondition((try? invalid.append(Data("BOOKLOG1\nbad-input".utf8), digest: hash)) == nil)
        var set = BackupSet()
        precondition((try? set.encode(digest: hash)) == nil)
        for bytes in [game, book, film] { try set.append(bytes, digest: hash) }
        precondition((try? set.append(book, digest: hash)) == nil)
        precondition((try? set.append(filmData, digest: hash)) == nil)
        let encoded = try set.encode(digest: hash)
        let restored = try BackupSet.inspect(encoded, digest: hash)
        precondition(restored.items.map(\.bytes) == [game, book, film])
        precondition(restored.items.map(\.id) == [.games, .books, .film])
        let suffix = encoded + Data([0])
        var corrupted = encoded
        corrupted[corrupted.count - 1] ^= 1
        var relabeled = encoded
        let range = relabeled.range(of: Data("games".utf8))!
        relabeled.replaceSubrange(range, with: Data("books".utf8))
        for bad in [Data(), game, suffix, corrupted, relabeled, Data(encoded.dropLast()), Data(encoded.prefix(14))] {
            precondition((try? BackupSet.inspect(bad, digest: hash)) == nil)
        }
        print("PASS: three-file envelope, duplicate IDs, relabel, foreign input, truncation, corruption and trailing bytes")
    }
}
