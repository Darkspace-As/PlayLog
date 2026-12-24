import Foundation

/// The shell transports opaque, already exported files. Only each module can restore them.
struct BackupSet {
    struct Item: Identifiable {
        let id: ModuleID
        let bytes: Data
        var filename: String {
            switch id {
            case .games: return "PlayLog.json"
            case .books: return "BookLog.booklogbackup"
            case .film: return "FilmLog-backup.filmlog"
            case .music: return "Unsupported"
            }
        }
    }

    enum Invalid: Error { case size, format, duplicate, checksum }
    typealias Digest = (Data) -> Data
    private static let magic = Data("PlayLogSet/1\n".utf8)
    static let limit = 64_000_000
    private(set) var items: [Item] = []

    private struct Receipt: Codable {
        let module: String
        let count: Int
        let sha256: Data
    }
    private struct Header: Decodable {
        let format: String
        let version: Int
        let device: UUID
    }

    private struct BookHeader: Decodable {
        let format: String
        let version: Int
        let bytes: Int
        let crc32: UInt32
    }

    private static let sqlite = Data("SQLite format 3\0".utf8)

    mutating func append(_ data: Data, digest: Digest) throws {
        guard !data.isEmpty, data.count <= Self.limit - items.reduce(0, { $0 + $1.bytes.count }) else {
            throw Invalid.size
        }
        let id: ModuleID
        let book = Data("BOOKLOG1\n".utf8)
        let film = Data("FilmLog/1\n".utf8)
        if data.starts(with: book), data.count > book.count + 4 {
            let payload = data.dropFirst(book.count)
            let length = payload.prefix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
            guard (1...4096).contains(length), length <= payload.count - 4 else { throw Invalid.size }
            let manifest = try JSONDecoder().decode(BookHeader.self, from: Data(payload.dropFirst(4).prefix(length)))
            let snapshot = payload.dropFirst(4 + length)
            guard manifest.format == "booklog.portable", manifest.version == 1,
                  manifest.bytes == snapshot.count, snapshot.starts(with: Self.sqlite) else { throw Invalid.format }
            id = .books
        } else if data.starts(with: film), data.count > film.count + 32 {
            let body = data.dropFirst(film.count)
            guard body.dropFirst(32).starts(with: Self.sqlite), Data(body.prefix(32)) == digest(Data(body.dropFirst(32))) else { throw Invalid.checksum }
            id = .film
        } else if data.count <= 24_000_000, let header = try? JSONDecoder().decode(Header.self, from: data),
                  header.format == "playlog-mobile", header.version == 1 {
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  Set(object.keys) == ["format", "version", "device", "accounts", "rows", "personal"],
                  object["rows"] is [Any], object["accounts"] is [Any], object["personal"] is [String: Any]
            else { throw Invalid.format }
            id = .games
        } else { throw Invalid.format }
        guard !items.contains(where: { $0.id == id }) else { throw Invalid.duplicate }
        items.append(Item(id: id, bytes: data))
    }

    func encode(digest: Digest) throws -> Data {
        guard !items.isEmpty else { throw Invalid.format }
        let receipts = items.map { Receipt(module: $0.id.rawValue, count: $0.bytes.count, sha256: digest($0.bytes)) }
        let header = try JSONEncoder().encode(receipts)
        guard header.count <= 4096 else { throw Invalid.size }
        var data = Self.magic
        data.append(UInt8(header.count >> 8))
        data.append(UInt8(truncatingIfNeeded: header.count))
        data.append(header)
        for item in items { data.append(item.bytes) }
        return data
    }

    static func inspect(_ input: Data, digest: Digest) throws -> Self {
        guard input.count <= limit + 8192, input.starts(with: magic) else { throw Invalid.format }
        var bytes = input.dropFirst(magic.count)
        guard bytes.count >= 2 else { throw Invalid.format }
        let length = Int(bytes.removeFirst()) * 256 + Int(bytes.removeFirst())
        guard (1...4096).contains(length), length <= bytes.count else { throw Invalid.size }
        let receipts = try JSONDecoder().decode([Receipt].self, from: Data(bytes.prefix(length)))
        guard (1...3).contains(receipts.count) else { throw Invalid.format }
        bytes = bytes.dropFirst(length)
        var value = Self()
        for receipt in receipts {
            guard receipt.count > 0, receipt.count <= bytes.count else { throw Invalid.size }
            let data = Data(bytes.prefix(receipt.count))
            guard receipt.sha256 == digest(data) else { throw Invalid.checksum }
            try value.append(data, digest: digest)
            guard value.items.last?.id.rawValue == receipt.module else { throw Invalid.format }
            bytes = bytes.dropFirst(receipt.count)
        }
        guard bytes.isEmpty else { throw Invalid.format }
        return value
    }
}
